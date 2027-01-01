#include "mole_audio_dsp.h"

#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

static inline uint32_t float_to_bits(float v) {
    uint32_t bits = 0;
    memcpy(&bits, &v, sizeof(bits));
    return bits;
}

static inline float bits_to_float(uint32_t bits) {
    float v = 0.0f;
    memcpy(&v, &bits, sizeof(v));
    return v;
}

static inline float clampf_val(float v, float lo, float hi) {
    if (!isfinite(v)) return lo;
    if (v < lo) return lo;
    if (v > hi) return hi;
    return v;
}

struct MoleAudioDSPState {
    double sample_rate;
    uint32_t max_delay_frames;
    uint32_t ring_capacity; // frames (>= max_delay_frames + 1)

    // Pre-allocated interleaved stereo ring buffer [frame * 2 + ch]
    float *ring_buffer;

    // Atomic control parameters written by UI/control thread, read by RT audio thread
    _Atomic uint32_t target_gain_bits;
    _Atomic uint32_t target_muted;
    _Atomic uint32_t target_delay_frames;
    _Atomic uint32_t has_processed_first_block;

    // RT-thread-only state (never mutated by control thread while IOProc is active)
    uint32_t write_index;
    float current_gain;
    float gain_ramp_step;

    uint32_t active_delay_frames;
    uint32_t previous_delay_frames;
    uint32_t delay_xfade_remaining;
    uint32_t delay_xfade_total;
};

float mole_dsp_soft_limit_sample(float x) {
    if (!isfinite(x)) {
        return 0.0f;
    }
    const float knee = 0.92f;
    const float ceiling = 0.998f;
    const float headroom = ceiling - knee; // 0.078f (-0.017 dBFS true-peak headroom)
    float ax = fabsf(x);
    if (ax <= knee) {
        return x;
    }
    float excess = (ax - knee) / headroom;
    float limited = knee + headroom * tanhf(excess);
    return copysignf(limited, x);
}

MoleAudioDSPState *mole_dsp_create(double sample_rate, uint32_t max_delay_ms) {
    double sr = sample_rate;
    if (!isfinite(sr) || sr < 8000.0) {
        sr = 48000.0;
    } else if (sr > (double)MOLE_DSP_MAX_SAMPLE_RATE) {
        sr = (double)MOLE_DSP_MAX_SAMPLE_RATE;
    }

    uint32_t clamped_max_ms = max_delay_ms;
    if (clamped_max_ms == 0) {
        clamped_max_ms = MOLE_DSP_MAX_DELAY_MS;
    } else if (clamped_max_ms > MOLE_DSP_MAX_DELAY_MS) {
        clamped_max_ms = MOLE_DSP_MAX_DELAY_MS;
    }

    uint32_t max_delay_frames = (uint32_t)ceil(sr * ((double)clamped_max_ms / 1000.0));
    uint32_t ring_capacity = max_delay_frames + 16u;

    MoleAudioDSPState *state = (MoleAudioDSPState *)calloc(1, sizeof(MoleAudioDSPState));
    if (!state) {
        return NULL;
    }

    size_t sample_count = (size_t)ring_capacity * (size_t)MOLE_DSP_MAX_CHANNELS;
    state->ring_buffer = (float *)calloc(sample_count, sizeof(float));
    if (!state->ring_buffer) {
        free(state);
        return NULL;
    }

    state->sample_rate = sr;
    state->max_delay_frames = max_delay_frames;
    state->ring_capacity = ring_capacity;

    atomic_init(&state->target_gain_bits, float_to_bits(1.0f));
    atomic_init(&state->target_muted, 0u);
    atomic_init(&state->target_delay_frames, 0u);
    atomic_init(&state->has_processed_first_block, 0u);

    uint32_t ramp_frames = (uint32_t)llround(sr * 0.010); // ~10ms smooth ramp
    if (ramp_frames < 16u) {
        ramp_frames = 16u;
    }
    state->gain_ramp_step = 1.0f / (float)ramp_frames;
    state->current_gain = 1.0f;

    state->write_index = 0u;
    state->active_delay_frames = 0u;
    state->previous_delay_frames = 0u;
    state->delay_xfade_remaining = 0u;
    state->delay_xfade_total = ramp_frames;

    return state;
}

void mole_dsp_destroy(MoleAudioDSPState *state) {
    if (!state) return;
    if (state->ring_buffer) {
        free(state->ring_buffer);
        state->ring_buffer = NULL;
    }
    free(state);
}

void mole_dsp_reset(MoleAudioDSPState *state) {
    if (!state || !state->ring_buffer) return;
    size_t byte_count = (size_t)state->ring_capacity * (size_t)MOLE_DSP_MAX_CHANNELS * sizeof(float);
    memset(state->ring_buffer, 0, byte_count);
    state->write_index = 0u;
    bool muted = atomic_load_explicit(&state->target_muted, memory_order_relaxed) != 0u;
    float gain = bits_to_float(atomic_load_explicit(&state->target_gain_bits, memory_order_relaxed));
    state->current_gain = muted ? 0.0f : gain;
    uint32_t target_delay = atomic_load_explicit(&state->target_delay_frames, memory_order_relaxed);
    state->active_delay_frames = target_delay;
    state->previous_delay_frames = target_delay;
    state->delay_xfade_remaining = 0u;
    atomic_store_explicit(&state->has_processed_first_block, 0u, memory_order_relaxed);
}

void mole_dsp_set_gain(MoleAudioDSPState *state, float gain) {
    if (!state) return;
    float clamped = clampf_val(gain, MOLE_DSP_MIN_GAIN, MOLE_DSP_MAX_GAIN);
    atomic_store_explicit(&state->target_gain_bits, float_to_bits(clamped), memory_order_relaxed);
}

void mole_dsp_set_muted(MoleAudioDSPState *state, bool muted) {
    if (!state) return;
    atomic_store_explicit(&state->target_muted, muted ? 1u : 0u, memory_order_relaxed);
}

void mole_dsp_set_delay_ms(MoleAudioDSPState *state, double delay_ms) {
    if (!state) return;
    double ms = isfinite(delay_ms) ? delay_ms : 0.0;
    if (ms < 0.0) ms = 0.0;
    uint32_t frames = (uint32_t)llround(state->sample_rate * (ms / 1000.0));
    if (frames > state->max_delay_frames) {
        frames = state->max_delay_frames;
    }
    atomic_store_explicit(&state->target_delay_frames, frames, memory_order_relaxed);
}

float mole_dsp_get_gain(const MoleAudioDSPState *state) {
    if (!state) return 1.0f;
    return bits_to_float(atomic_load_explicit(&state->target_gain_bits, memory_order_relaxed));
}

bool mole_dsp_get_muted(const MoleAudioDSPState *state) {
    if (!state) return false;
    return atomic_load_explicit(&state->target_muted, memory_order_relaxed) != 0u;
}

uint32_t mole_dsp_get_delay_frames(const MoleAudioDSPState *state) {
    if (!state) return 0u;
    return atomic_load_explicit(&state->target_delay_frames, memory_order_relaxed);
}

uint32_t mole_dsp_get_ring_capacity_frames(const MoleAudioDSPState *state) {
    if (!state) return 0u;
    return state->ring_capacity;
}

static inline void mole_dsp_prepare_block(MoleAudioDSPState *state, float *out_target_gain) {
    bool muted = atomic_load_explicit(&state->target_muted, memory_order_relaxed) != 0u;
    float gain = bits_to_float(atomic_load_explicit(&state->target_gain_bits, memory_order_relaxed));
    *out_target_gain = muted ? 0.0f : clampf_val(gain, MOLE_DSP_MIN_GAIN, MOLE_DSP_MAX_GAIN);

    uint32_t requested_delay = atomic_load_explicit(&state->target_delay_frames, memory_order_relaxed);
    if (requested_delay > state->max_delay_frames) {
        requested_delay = state->max_delay_frames;
    }

    uint32_t started = atomic_load_explicit(&state->has_processed_first_block, memory_order_relaxed);
    if (started == 0u) {
        // Snap initial delay cleanly before first audio frame so initial delay offset is exact without spurious fade.
        state->active_delay_frames = requested_delay;
        state->previous_delay_frames = requested_delay;
        state->delay_xfade_remaining = 0u;
        atomic_store_explicit(&state->has_processed_first_block, 1u, memory_order_relaxed);
    } else if (requested_delay != state->active_delay_frames) {
        state->previous_delay_frames = state->active_delay_frames;
        state->active_delay_frames = requested_delay;
        state->delay_xfade_remaining = state->delay_xfade_total;
    }
}

static inline void mole_dsp_step_stereo_frame(
    MoleAudioDSPState *state,
    float in_l,
    float in_r,
    float target_gain,
    float *out_l,
    float *out_r
) {
    const uint32_t cap = state->ring_capacity;
    const uint32_t w = state->write_index;
    float *ring = state->ring_buffer;

    // 1. Write incoming dry frame to ring buffer
    ring[(size_t)w * 2u] = isfinite(in_l) ? in_l : 0.0f;
    ring[(size_t)w * 2u + 1u] = isfinite(in_r) ? in_r : 0.0f;

    // 2. Read delayed frame (with click-free crossfade during delay transition)
    uint32_t r_cur = (w + cap - state->active_delay_frames) % cap;
    float sample_l = ring[(size_t)r_cur * 2u];
    float sample_r = ring[(size_t)r_cur * 2u + 1u];

    if (state->delay_xfade_remaining > 0u) {
        uint32_t r_prev = (w + cap - state->previous_delay_frames) % cap;
        float prev_l = ring[(size_t)r_prev * 2u];
        float prev_r = ring[(size_t)r_prev * 2u + 1u];

        float alpha = 1.0f - ((float)state->delay_xfade_remaining / (float)state->delay_xfade_total);
        sample_l = prev_l + (sample_l - prev_l) * alpha;
        sample_r = prev_r + (sample_r - prev_r) * alpha;
        state->delay_xfade_remaining--;
    }

    // 3. Advance ring write cursor
    uint32_t next_w = w + 1u;
    state->write_index = (next_w >= cap) ? 0u : next_w;

    // 4. Per-sample linear gain ramp (~10ms) to eliminate clicks on volume/mute changes
    float g = state->current_gain;
    float diff = target_gain - g;
    float step = state->gain_ramp_step;
    if (diff > step) {
        g += step;
    } else if (diff < -step) {
        g -= step;
    } else {
        g = target_gain;
    }
    state->current_gain = g;

    // 5. Apply gain and C1-continuous soft limiter (prevents clipping at up to 200% boost)
    *out_l = mole_dsp_soft_limit_sample(sample_l * g);
    *out_r = mole_dsp_soft_limit_sample(sample_r * g);
}

void mole_dsp_process_interleaved(
    MoleAudioDSPState *state,
    const float *in_interleaved,
    uint32_t in_channels,
    float *out_interleaved,
    uint32_t out_channels,
    uint32_t frame_count
) {
    if (!state || !out_interleaved || out_channels == 0u || frame_count == 0u) {
        return;
    }

    float target_gain = 1.0f;
    mole_dsp_prepare_block(state, &target_gain);

    for (uint32_t f = 0u; f < frame_count; f++) {
        float in_l = 0.0f;
        float in_r = 0.0f;
        if (in_interleaved && in_channels > 0u) {
            size_t base_in = (size_t)f * (size_t)in_channels;
            in_l = in_interleaved[base_in];
            in_r = (in_channels >= 2u) ? in_interleaved[base_in + 1u] : in_l;
        }

        float out_l = 0.0f;
        float out_r = 0.0f;
        mole_dsp_step_stereo_frame(state, in_l, in_r, target_gain, &out_l, &out_r);

        size_t base_out = (size_t)f * (size_t)out_channels;
        if (out_channels == 1u) {
            out_interleaved[base_out] = 0.5f * (out_l + out_r);
        } else {
            out_interleaved[base_out] = out_l;
            out_interleaved[base_out + 1u] = out_r;
            for (uint32_t ch = 2u; ch < out_channels; ch++) {
                out_interleaved[base_out + (size_t)ch] = 0.0f;
            }
        }
    }
}

void mole_dsp_process_planar(
    MoleAudioDSPState *state,
    const float *in_left,
    const float *in_right,
    float *out_left,
    float *out_right,
    uint32_t frame_count
) {
    if (!state || frame_count == 0u) {
        return;
    }

    float target_gain = 1.0f;
    mole_dsp_prepare_block(state, &target_gain);

    for (uint32_t f = 0u; f < frame_count; f++) {
        float in_l = in_left ? in_left[f] : 0.0f;
        float in_r = in_right ? in_right[f] : in_l;

        float out_l = 0.0f;
        float out_r = 0.0f;
        mole_dsp_step_stereo_frame(state, in_l, in_r, target_gain, &out_l, &out_r);

        if (out_left && out_right) {
            out_left[f] = out_l;
            out_right[f] = out_r;
        } else if (out_left) {
            out_left[f] = 0.5f * (out_l + out_r);
        } else if (out_right) {
            out_right[f] = 0.5f * (out_l + out_r);
        }
    }
}
