import Accelerate
import CoreAudio
import Foundation
import Synchronization

/// Reads the aggregate device as an extra client and records per-channel peak levels.
/// It runs only while started (the menu is open) and sits beside Zoom etc., not in their signal path.
final class LevelMeter {
    // Peak magnitude since the UI last read it, stored as Float bit patterns.
    // Written on the real-time IO thread, read and reset on the main thread.
    private let leftPeak = Atomic<UInt32>(0)
    private let rightPeak = Atomic<UInt32>(0)

    private var deviceID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?

    var isRunning: Bool { procID != nil }

    deinit { stop() }

    func start(deviceID: AudioObjectID) throws {
        stop()
        guard Self.inputIsFloat32(deviceID) else {
            throw CoreAudioError(what: "LevelMeter: input format is not Float32", status: -1)
        }

        var newProc: AudioDeviceIOProcID?
        var status = AudioDeviceCreateIOProcIDWithBlock(&newProc, deviceID, nil) {
            [unowned(unsafe) self] _, inputData, _, _, _ in
            self.measure(inputData)
        }
        guard status == noErr, let proc = newProc else {
            throw CoreAudioError(what: "AudioDeviceCreateIOProcIDWithBlock", status: status)
        }
        status = AudioDeviceStart(deviceID, proc)
        if status != noErr {
            AudioDeviceDestroyIOProcID(deviceID, proc)
            throw CoreAudioError(what: "AudioDeviceStart", status: status)
        }
        self.deviceID = deviceID
        self.procID = proc
    }

    func stop() {
        guard let proc = procID else { return }
        AudioDeviceStop(deviceID, proc)
        AudioDeviceDestroyIOProcID(deviceID, proc)
        procID = nil
        deviceID = AudioObjectID(kAudioObjectUnknown)
        leftPeak.store(0, ordering: .relaxed)
        rightPeak.store(0, ordering: .relaxed)
    }

    /// Returns the (left, right) peak magnitudes since the last call, linear 0...1+, and resets them.
    func takePeaks() -> (Float, Float) {
        (Float(bitPattern: leftPeak.exchange(0, ordering: .relaxed)),
         Float(bitPattern: rightPeak.exchange(0, ordering: .relaxed)))
    }

    // MARK: - Real-time thread: no locks, no allocation.

    private func measure(_ input: UnsafePointer<AudioBufferList>) {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        var peaks: (Float, Float) = (0, 0)
        var channel = 0
        for buffer in buffers {
            guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else {
                channel += Int(buffer.mNumberChannels)
                continue
            }
            let stride = Int(buffer.mNumberChannels)
            guard stride > 0 else { continue }
            let frames = Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * stride)
            for c in 0..<stride where channel < 2 {
                var m: Float = 0
                vDSP_maxmgv(data + c, vDSP_Stride(stride), &m, vDSP_Length(frames))
                if channel == 0 { peaks.0 = m } else { peaks.1 = m }
                channel += 1
            }
        }
        if channel == 1 { peaks.1 = peaks.0 }   // mono: show it on both bars
        Self.raise(leftPeak, to: peaks.0)
        Self.raise(rightPeak, to: peaks.1)
    }

    /// Keeps the larger of the stored and new peak. A lost race with the UI reset only drops one buffer.
    private static func raise(_ slot: borrowing Atomic<UInt32>, to value: Float) {
        if value > Float(bitPattern: slot.load(ordering: .relaxed)) {
            slot.store(value.bitPattern, ordering: .relaxed)
        }
    }

    // MARK: - Format check

    private static func inputIsFloat32(_ deviceID: AudioObjectID) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioObjectPropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &addr, 0, nil, &size) == noErr, size > 0 else {
            return false
        }
        var streams = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &streams) == noErr else {
            return false
        }
        return streams.allSatisfy { stream in
            var fmtAddr = AudioObjectPropertyAddress(
                mSelector: kAudioStreamPropertyVirtualFormat,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain)
            var asbd = AudioStreamBasicDescription()
            var fmtSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
            guard AudioObjectGetPropertyData(stream, &fmtAddr, 0, nil, &fmtSize, &asbd) == noErr else {
                return false
            }
            return asbd.mFormatID == kAudioFormatLinearPCM
                && asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0
                && asbd.mBitsPerChannel == 32
        }
    }
}
