import CoreAudio
import Foundation
import CMoleAudioDSP

/// Swift wrapper around the zero-allocation, lock-free C11 real-time DSP engine (`CMoleAudioDSP`).
///
/// Control methods (`setGain`, `setMuted`, `setDelayMs`) use relaxed C11 atomics and are safe
/// to call from any thread while CoreAudio is running.
///
/// The raw `OpaquePointer` (`rawState`) can be passed directly into an `AudioDeviceIOBlock`
/// without capturing any Swift reference type, guaranteeing zero heap allocations, zero ARC
/// retain/release traffic, and zero mutexes on the real-time audio thread.
public final class RealtimeAudioDSPProcessor: @unchecked Sendable {
    public static let maxSupportedDelayMs: UInt32 = UInt32(MOLE_DSP_MAX_DELAY_MS)
    public static let minGain: Float = MOLE_DSP_MIN_GAIN
    public static let maxGain: Float = MOLE_DSP_MAX_GAIN

    /// Raw C state handle. Valid for the lifetime of this `RealtimeAudioDSPProcessor` instance.
    public let rawState: OpaquePointer
    public let sampleRate: Double

    public init(sampleRate: Double = 48_000.0, maxDelayMs: UInt32 = RealtimeAudioDSPProcessor.maxSupportedDelayMs) {
        let sanitizedSR = (sampleRate.isFinite && sampleRate >= 8_000.0) ? min(sampleRate, Double(MOLE_DSP_MAX_SAMPLE_RATE)) : 48_000.0
        guard let ptr = mole_dsp_create(sanitizedSR, maxDelayMs) else {
            preconditionFailure("Failed to allocate MoleAudioDSPState ring buffer")
        }
        self.rawState = ptr
        self.sampleRate = sanitizedSR
    }

    deinit {
        mole_dsp_destroy(rawState)
    }

    // MARK: - Lock-Free Atomic Controls

    public var gain: Float {
        get { mole_dsp_get_gain(rawState) }
        set { mole_dsp_set_gain(rawState, newValue) }
    }

    public var isMuted: Bool {
        get { mole_dsp_get_muted(rawState) }
        set { mole_dsp_set_muted(rawState, newValue) }
    }

    public func setDelayMs(_ delayMs: Double) {
        mole_dsp_set_delay_ms(rawState, delayMs)
    }

    public var delayFrames: Int {
        Int(mole_dsp_get_delay_frames(rawState))
    }

    public var ringCapacityFrames: Int {
        Int(mole_dsp_get_ring_capacity_frames(rawState))
    }

    /// Resets delay ring buffer and ramp state. Call ONLY when no IOProc is running.
    public func reset() {
        mole_dsp_reset(rawState)
    }

    /// Pure scalar soft limiter exposed for unit testing (transparent <= 0.92, smooth tanhf knee above).
    public static func softLimitSample(_ sample: Float) -> Float {
        mole_dsp_soft_limit_sample(sample)
    }

    // MARK: - Direct Buffer Processing (Testable & Real-Time Safe)

    public func processInterleaved(
        input: UnsafePointer<Float>?,
        inputChannels: Int,
        output: UnsafeMutablePointer<Float>,
        outputChannels: Int,
        frameCount: Int
    ) {
        guard inputChannels >= 0, outputChannels > 0, frameCount > 0 else { return }
        mole_dsp_process_interleaved(
            rawState,
            input,
            UInt32(inputChannels),
            output,
            UInt32(outputChannels),
            UInt32(frameCount)
        )
    }

    public func processPlanar(
        inputLeft: UnsafePointer<Float>?,
        inputRight: UnsafePointer<Float>?,
        outputLeft: UnsafeMutablePointer<Float>?,
        outputRight: UnsafeMutablePointer<Float>?,
        frameCount: Int
    ) {
        guard frameCount > 0 else { return }
        mole_dsp_process_planar(
            rawState,
            inputLeft,
            inputRight,
            outputLeft,
            outputRight,
            UInt32(frameCount)
        )
    }

    /// Zero-allocation CoreAudio `AudioBufferList` bridge called directly from the RT IOProc.
    /// Does NOT capture `self`, does NOT allocate, does NOT touch Swift ARC or locks.
    @inline(__always)
    public static func processCoreAudioBuffers(
        rawState: OpaquePointer,
        inputList: UnsafePointer<AudioBufferList>?,
        outputList: UnsafeMutablePointer<AudioBufferList>?
    ) {
        guard let outputList else { return }
        let outBuffers = UnsafeMutableAudioBufferListPointer(outputList)
        guard !outBuffers.isEmpty else { return }

        let outBuf0 = outBuffers[0]
        guard let outData0 = outBuf0.mData, outBuf0.mNumberChannels > 0 else { return }
        let outChannels0 = Int(outBuf0.mNumberChannels)
        let bytesPerFrame0 = outChannels0 * MemoryLayout<Float>.size
        guard bytesPerFrame0 > 0 else { return }
        let frameCount = Int(outBuf0.mDataByteSize) / bytesPerFrame0
        guard frameCount > 0 else { return }

        // Determine input buffer layout (interleaved vs planar vs silent)
        let inBuffers: UnsafeMutableAudioBufferListPointer? = inputList.map {
            UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: $0))
        }

        let isOutPlanar = outBuffers.count >= 2 && outBuf0.mNumberChannels == 1

        if isOutPlanar {
            let outLeft = outData0.assumingMemoryBound(to: Float.self)
            let outRight = outBuffers[1].mData?.assumingMemoryBound(to: Float.self)

            if let inBuffers, !inBuffers.isEmpty {
                let inBuf0 = inBuffers[0]
                if inBuffers.count >= 2 && inBuf0.mNumberChannels == 1 {
                    let inLeft = inBuf0.mData?.assumingMemoryBound(to: Float.self)
                    let inRight = inBuffers[1].mData?.assumingMemoryBound(to: Float.self)
                    mole_dsp_process_planar(rawState, inLeft, inRight, outLeft, outRight, UInt32(frameCount))
                } else if let inPtr = inBuf0.mData?.assumingMemoryBound(to: Float.self), inBuf0.mNumberChannels >= 1 {
                    // Interleaved input -> planar output: process via temporary stack-free path
                    // If interleaved input has >=2 ch, read directly per-frame into planar without heap allocation.
                    let inCh = Int(inBuf0.mNumberChannels)
                    let inFrames = Int(inBuf0.mDataByteSize) / max(1, inCh * MemoryLayout<Float>.size)
                    let count = min(frameCount, inFrames)
                    var scratchInL: Float = 0
                    var scratchInR: Float = 0
                    var scratchOutL: Float = 0
                    var scratchOutR: Float = 0
                    for f in 0..<count {
                        let base = f * inCh
                        scratchInL = inPtr[base]
                        scratchInR = inCh >= 2 ? inPtr[base + 1] : scratchInL
                        mole_dsp_process_planar(rawState, &scratchInL, &scratchInR, &scratchOutL, &scratchOutR, 1)
                        outLeft[f] = scratchOutL
                        outRight?[f] = scratchOutR
                    }
                    if count < frameCount {
                        for f in count..<frameCount {
                            outLeft[f] = 0
                            outRight?[f] = 0
                        }
                    }
                } else {
                    mole_dsp_process_planar(rawState, nil, nil, outLeft, outRight, UInt32(frameCount))
                }
            } else {
                mole_dsp_process_planar(rawState, nil, nil, outLeft, outRight, UInt32(frameCount))
            }

            // Silence any extra planar channels beyond stereo
            if outBuffers.count > 2 {
                for idx in 2..<outBuffers.count {
                    if let ptr = outBuffers[idx].mData {
                        memset(ptr, 0, Int(outBuffers[idx].mDataByteSize))
                    }
                }
            }
            return
        }

        // Interleaved output buffer
        let outInterleaved = outData0.assumingMemoryBound(to: Float.self)
        if let inBuffers, !inBuffers.isEmpty {
            let inBuf0 = inBuffers[0]
            if inBuffers.count >= 2 && inBuf0.mNumberChannels == 1 {
                // Planar input -> interleaved output (zero allocation)
                let inLeft = inBuf0.mData?.assumingMemoryBound(to: Float.self)
                let inRight = inBuffers[1].mData?.assumingMemoryBound(to: Float.self)
                var pairIn: (Float, Float) = (0, 0)
                var pairOut: (Float, Float) = (0, 0)
                for f in 0..<frameCount {
                    pairIn.0 = inLeft?[f] ?? 0
                    pairIn.1 = inRight?[f] ?? pairIn.0
                    withUnsafePointer(to: &pairIn.0) { inL in
                        withUnsafePointer(to: &pairIn.1) { inR in
                            withUnsafeMutablePointer(to: &pairOut.0) { oL in
                                withUnsafeMutablePointer(to: &pairOut.1) { oR in
                                    mole_dsp_process_planar(rawState, inL, inR, oL, oR, 1)
                                }
                            }
                        }
                    }
                    let base = f * outChannels0
                    if outChannels0 == 1 {
                        outInterleaved[base] = 0.5 * (pairOut.0 + pairOut.1)
                    } else {
                        outInterleaved[base] = pairOut.0
                        outInterleaved[base + 1] = pairOut.1
                        if outChannels0 > 2 {
                            for ch in 2..<outChannels0 {
                                outInterleaved[base + ch] = 0
                            }
                        }
                    }
                }
                return
            } else if let inPtr = inBuf0.mData?.assumingMemoryBound(to: Float.self), inBuf0.mNumberChannels >= 1 {
                let inCh = Int(inBuf0.mNumberChannels)
                let inFrames = Int(inBuf0.mDataByteSize) / max(1, inCh * MemoryLayout<Float>.size)
                let safeFrames = min(frameCount, inFrames)
                mole_dsp_process_interleaved(
                    rawState,
                    inPtr,
                    UInt32(inCh),
                    outInterleaved,
                    UInt32(outChannels0),
                    UInt32(safeFrames)
                )
                if safeFrames < frameCount {
                    let remOffset = safeFrames * outChannels0
                    let remBytes = (frameCount - safeFrames) * outChannels0 * MemoryLayout<Float>.size
                    memset(outInterleaved.advanced(by: remOffset), 0, remBytes)
                }
                return
            }
        }

        // Silent input fallback (still drains delayed tail in ring buffer!)
        mole_dsp_process_interleaved(
            rawState,
            nil,
            0,
            outInterleaved,
            UInt32(outChannels0),
            UInt32(frameCount)
        )
    }
}
