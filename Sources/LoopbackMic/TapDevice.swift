import CoreAudio
import Foundation

struct CoreAudioError: Error, CustomStringConvertible {
    let what: String
    let status: OSStatus
    var description: String { "\(what) failed (OSStatus \(status))" }
}

private func check(_ status: OSStatus, _ what: String) throws {
    if status != noErr { throw CoreAudioError(what: what, status: status) }
}

/// Owns a global system-audio tap and a public aggregate device that wraps it.
/// Other apps see the aggregate device as a 2-channel input carrying system audio.
final class TapDevice {
    static let deviceUID = "com.local.loopbackmic.device"
    static let tapUUID = UUID(uuidString: "BD0A9D9D-B25E-4346-BAC1-3A25EA795014")!

    private(set) var tapID = AudioObjectID(kAudioObjectUnknown)
    private(set) var aggregateID = AudioObjectID(kAudioObjectUnknown)

    var isRunning: Bool { aggregateID != kAudioObjectUnknown }

    deinit { stop() }

    func start(config: Config) throws {
        stop()
        Self.destroyLeftovers()

        var newTap = AudioObjectID(kAudioObjectUnknown)
        try check(AudioHardwareCreateProcessTap(Self.makeDescription(config), &newTap),
                  "AudioHardwareCreateProcessTap")
        tapID = newTap

        let dict: [String: Any] = [
            kAudioAggregateDeviceNameKey: config.deviceName,
            kAudioAggregateDeviceUIDKey: Self.deviceUID,
            kAudioAggregateDeviceIsPrivateKey: false,   // visible to other apps
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [] as [Any],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapUIDKey: Self.tapUUID.uuidString,
                kAudioSubTapDriftCompensationKey: true,
            ]],
        ]
        var newAgg = AudioObjectID(kAudioObjectUnknown)
        let status = AudioHardwareCreateAggregateDevice(dict as CFDictionary, &newAgg)
        if status != noErr {
            stop()
            throw CoreAudioError(what: "AudioHardwareCreateAggregateDevice", status: status)
        }
        aggregateID = newAgg
        NSLog("LoopbackMic: started (tap \(tapID), device \(aggregateID), excluding \(config.exclude))")
    }

    /// Changes which apps are excluded without tearing down the device.
    func updateExclusions(config: Config) throws {
        guard tapID != kAudioObjectUnknown else { return }
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyDescription,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var desc: CATapDescription = Self.makeDescription(config)
        try withUnsafeMutablePointer(to: &desc) { ptr in
            try check(AudioObjectSetPropertyData(tapID, &addr, 0, nil,
                                                 UInt32(MemoryLayout<CATapDescription>.size), ptr),
                      "Set tap description")
        }
        NSLog("LoopbackMic: exclusions now \(config.exclude)")
    }

    func stop() {
        if aggregateID != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(aggregateID)
            aggregateID = AudioObjectID(kAudioObjectUnknown)
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = AudioObjectID(kAudioObjectUnknown)
        }
    }

    private static func makeDescription(_ config: Config) -> CATapDescription {
        let desc = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        desc.name = "\(config.deviceName) Tap"
        desc.uuid = tapUUID
        desc.muteBehavior = .unmuted          // keep audio playing to the real output (M4 headphones)
        desc.isPrivate = false
        desc.isExclusive = true               // tap everything except the listed apps
        desc.bundleIDs = config.exclude
        desc.isProcessRestoreEnabled = true
        return desc
    }

    /// Removes a device or tap left behind by a previous run that crashed.
    private static func destroyLeftovers() {
        if let dev = translate(uid: deviceUID, selector: kAudioHardwarePropertyTranslateUIDToDevice) {
            NSLog("LoopbackMic: removing leftover device \(dev)")
            AudioHardwareDestroyAggregateDevice(dev)
        }
        if let tap = translate(uid: tapUUID.uuidString, selector: kAudioHardwarePropertyTranslateUIDToTap) {
            NSLog("LoopbackMic: removing leftover tap \(tap)")
            AudioHardwareDestroyProcessTap(tap)
        }
    }

    private static func translate(uid: String, selector: AudioObjectPropertySelector) -> AudioObjectID? {
        var addr = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var cfUID = uid as CFString
        var result = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = withUnsafeMutablePointer(to: &cfUID) { q in
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr,
                                       UInt32(MemoryLayout<CFString>.size), q, &size, &result)
        }
        guard status == noErr, result != kAudioObjectUnknown else { return nil }
        return result
    }
}
