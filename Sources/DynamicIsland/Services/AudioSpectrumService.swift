import Accelerate
import CoreAudio
import Foundation
import Observation

/// Captures real-time system audio via macOS 14.2+ CoreAudio Process Tap
/// and computes 5 frequency band levels (sub-bass, bass, low-mid, high-mid, treble)
/// so the notch waveform dances to the actual beat of the music.
@Observable
final class AudioSpectrumService {
    var bands: [CGFloat] = [0.2, 0.2, 0.2, 0.2, 0.2]
    var isLiveTapActive: Bool = false

    private var tapID: AudioObjectID = kAudioObjectUnknown
    private var aggregateDeviceID: AudioObjectID = kAudioObjectUnknown
    private var ioProcID: AudioDeviceIOProcID?
    private let lock = NSLock()
    private var smoothedBands: [Float] = [0, 0, 0, 0, 0]
    private var uiTimer: Timer?

    init() {
        startCoreAudioTap()
        uiTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            self?.publishBands()
        }
    }

    deinit {
        uiTimer?.invalidate()
        stopCoreAudioTap()
    }

    private func startCoreAudioTap() {
        let tapDesc = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        tapDesc.uuid = UUID()
        tapDesc.muteBehavior = .unmuted

        var newTapID: AudioObjectID = kAudioObjectUnknown
        let tapStatus = AudioHardwareCreateProcessTap(tapDesc, &newTapID)
        guard tapStatus == noErr, newTapID != kAudioObjectUnknown else {
            return
        }
        tapID = newTapID

        let aggUID = "com.dynamicisland.audiotap.\(UUID().uuidString)"
        let aggDesc: [String: Any] = [
            kAudioAggregateDeviceNameKey: "DynamicIsland Audio Tap",
            kAudioAggregateDeviceUIDKey: aggUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapUIDKey: tapDesc.uuid.uuidString,
                    kAudioSubTapDriftCompensationKey: true
                ]
            ]
        ]

        var newAggID: AudioObjectID = kAudioObjectUnknown
        let aggStatus = AudioHardwareCreateAggregateDevice(aggDesc as CFDictionary, &newAggID)
        guard aggStatus == noErr, newAggID != kAudioObjectUnknown else {
            AudioHardwareDestroyProcessTap(newTapID)
            tapID = kAudioObjectUnknown
            return
        }
        aggregateDeviceID = newAggID

        var procID: AudioDeviceIOProcID?
        let status = AudioDeviceCreateIOProcIDWithBlock(&procID, newAggID, nil) { [weak self] _, inInputData, _, _, _ in
            self?.processAudioBufferList(inInputData)
        }
        guard status == noErr, let procID else {
            stopCoreAudioTap()
            return
        }
        ioProcID = procID

        if AudioDeviceStart(newAggID, procID) == noErr {
            isLiveTapActive = true
        } else {
            stopCoreAudioTap()
        }
    }

    private func stopCoreAudioTap() {
        isLiveTapActive = false
        if aggregateDeviceID != kAudioObjectUnknown {
            if let procID = ioProcID {
                AudioDeviceStop(aggregateDeviceID, procID)
                AudioDeviceDestroyIOProcID(aggregateDeviceID, procID)
                ioProcID = nil
            }
            AudioHardwareDestroyAggregateDevice(aggregateDeviceID)
            aggregateDeviceID = kAudioObjectUnknown
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = kAudioObjectUnknown
        }
    }

    /// Real-time audio callback: computes 5-band spectral energy using Goertzel-style
    /// target frequencies (60Hz, 180Hz, 550Hz, 1600Hz, 4500Hz) with fast attack / smooth release.
    private func processAudioBufferList(_ bufferListPtr: UnsafePointer<AudioBufferList>) {
        let bufferList = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: bufferListPtr))
        guard let first = bufferList.first,
              let data = first.mData else { return }

        let sampleCount = Int(first.mDataByteSize) / MemoryLayout<Float>.size
        guard sampleCount >= 64 else { return }

        let floatPtr = data.assumingMemoryBound(to: Float.self)
        let channels = max(1, Int(first.mNumberChannels))
        let frames = min(sampleCount / channels, 512)
        guard frames >= 32 else { return }

        // Mix down to mono
        var mono = [Float](repeating: 0, count: frames)
        if channels == 1 {
            for i in 0..<frames { mono[i] = floatPtr[i] }
        } else {
            for i in 0..<frames {
                mono[i] = 0.5 * (floatPtr[i * channels] + floatPtr[i * channels + 1])
            }
        }

        // Overall RMS energy
        var rms: Float = 0
        vDSP_rmsqv(mono, 1, &rms, vDSP_Length(frames))

        // 5 target frequencies (Hz) assuming ~48kHz sample rate
        let sampleRate: Float = 48000.0
        let freqs: [Float] = [75, 220, 650, 1800, 4800]
        var rawBands = [Float](repeating: 0, count: 5)

        for (idx, freq) in freqs.enumerated() {
            let omega = 2.0 * Float.pi * freq / sampleRate
            let coeff = 2.0 * cos(omega)
            var s0: Float = 0, s1: Float = 0, s2: Float = 0
            for i in 0..<frames {
                s0 = mono[i] + coeff * s1 - s2
                s2 = s1
                s1 = s0
            }
            let power = max(0, s1 * s1 + s2 * s2 - coeff * s1 * s2)
            let mag = sqrt(power) / Float(frames)
            // Combine frequency band energy with overall RMS punch and apply perceptual scaling
            let combined = mag * 9.0 + rms * 1.4
            rawBands[idx] = min(max(pow(combined, 0.72), 0), 1)
        }

        lock.lock()
        for i in 0..<5 {
            let target = rawBands[i]
            let current = smoothedBands[i]
            // Fast attack (0.55) to catch beats, smooth decay (0.22)
            let alpha: Float = target > current ? 0.55 : 0.22
            smoothedBands[i] = current + (target - current) * alpha
        }
        lock.unlock()
    }

    private func publishBands() {
        guard isLiveTapActive else { return }
        lock.lock()
        let copy = smoothedBands
        lock.unlock()
        bands = copy.map { CGFloat($0) }
    }
}
