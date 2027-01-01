#ifndef MOLE_AUDIO_DSP_H
#define MOLE_AUDIO_DSP_H

#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#define MOLE_DSP_MAX_DELAY_MS 350
#define MOLE_DSP_MAX_SAMPLE_RATE 192000
#define MOLE_DSP_MAX_CHANNELS 2
#define MOLE_DSP_MIN_GAIN 0.0f
#define MOLE_DSP_MAX_GAIN 2.0f

typedef struct MoleAudioDSPState MoleAudioDSPState;

/// Allocates and initializes a lock-free, real-time-safe stereo DSP processor
/// with a pre-allocated ring buffer sized for up to `max_delay_ms` at `sample_rate`.
/// Must be called on a non-realtime control thread.
MoleAudioDSPState *mole_dsp_create(double sample_rate, uint32_t max_delay_ms);

/// Frees all memory owned by the processor.
/// Must ONLY be called after the CoreAudio IOProc has stopped and been destroyed.
void mole_dsp_destroy(MoleAudioDSPState *state);

/// Resets delay buffer contents and ramp state (call only while IOProc is stopped).
void mole_dsp_reset(MoleAudioDSPState *state);

/// Lock-free atomic parameter setters (safe from UI / control threads).
void mole_dsp_set_gain(MoleAudioDSPState *state, float gain);
void mole_dsp_set_muted(MoleAudioDSPState *state, bool muted);
void mole_dsp_set_delay_ms(MoleAudioDSPState *state, double delay_ms);

/// Lock-free atomic parameter getters.
float mole_dsp_get_gain(const MoleAudioDSPState *state);
bool mole_dsp_get_muted(const MoleAudioDSPState *state);
uint32_t mole_dsp_get_delay_frames(const MoleAudioDSPState *state);
uint32_t mole_dsp_get_ring_capacity_frames(const MoleAudioDSPState *state);

/// Pure scalar soft limiter (transparent <= 0.92, C1-continuous tanhf knee above 0.92, NaN/Inf safe).
float mole_dsp_soft_limit_sample(float x);

/// Real-time audio processing (ZERO allocation, ZERO locks, ZERO Objective-C/Swift runtime).
/// Processes `frame_count` frames of interleaved Float32 audio.
/// Supports mono (1 ch) or stereo/multi-channel (>= 2 ch); extra output channels are zeroed.
void mole_dsp_process_interleaved(
    MoleAudioDSPState *state,
    const float *in_interleaved,
    uint32_t in_channels,
    float *out_interleaved,
    uint32_t out_channels,
    uint32_t frame_count
);

/// Real-time audio processing for non-interleaved (planar) Float32 buffers.
/// `in_right` may be NULL (mono input duplicated to stereo). `out_right` may be NULL (mono sum).
void mole_dsp_process_planar(
    MoleAudioDSPState *state,
    const float *in_left,
    const float *in_right,
    float *out_left,
    float *out_right,
    uint32_t frame_count
);

#ifdef __cplusplus
}
#endif

#endif /* MOLE_AUDIO_DSP_H */
