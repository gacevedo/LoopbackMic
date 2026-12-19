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
/// Other apps see the aggregate device as a 2-channel input carrying system audio
/// (all apps except an exclusion list, or only an inclusion list).
final class TapDevice {
    static let deviceUID = "com.local.loopbackmic.device"
    static let tapUUID = UUID(uuidString: "BD0A9D9D-B25E-4346-BAC1-3A25EA795014")!

    private(set) var tapID = AudioObjectID(kAudioObjectUnknown)
    private(set) var aggregateID = AudioObjectID(kAudioObjectUnknown)

    /// Config the tap was last built from, and the process objects its app list resolves to.
    private var config = Config()
    private var tappedProcesses: [AudioObjectID] = []
    private var processListListener: AudioObjectPropertyListenerBlock?

    private static var processListAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyProcessObjectList,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)

    var isRunning: Bool { aggregateID != kAudioObjectUnknown }

    deinit { stop() }

    func start(config: Config) throws {
        stop()
        Self.destroyLeftovers()

        self.config = config
        tappedProcesses = Self.matchingProcesses(config.apps)
        var newTap = AudioObjectID(kAudioObjectUnknown)
        try check(AudioHardwareCreateProcessTap(Self.makeDescription(config, tappedProcesses), &newTap),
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
        watchProcessList()
        NSLog("LoopbackMic: started (tap \(tapID), device \(aggregateID), \(Self.summary(config)))")
    }

    /// Changes the mode or app list without tearing down the device.
    func updateApps(config: Config) throws {
        guard tapID != kAudioObjectUnknown else { return }
        self.config = config
        let processes = Self.matchingProcesses(config.apps)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyDescription,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var desc: CATapDescription = Self.makeDescription(config, processes)
        try withUnsafeMutablePointer(to: &desc) { ptr in
            try check(AudioObjectSetPropertyData(tapID, &addr, 0, nil,
                                                 UInt32(MemoryLayout<CATapDescription>.size), ptr),
                      "Set tap description")
        }
        tappedProcesses = processes
        NSLog("LoopbackMic: now \(Self.summary(config)) (processes \(processes))")
    }

    /// The tap resolves bundle IDs to the processes running when its description is set, and
    /// doesn't pick up ones that start later (e.g. Safari relaunching its WebKit GPU helper).
    /// So re-apply the app list whenever the set of matching processes changes.
    private func watchProcessList() {
        guard processListListener == nil else { return }
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self, self.tapID != kAudioObjectUnknown else { return }
            let now = Self.matchingProcesses(self.config.apps)
            guard now != self.tappedProcesses else { return }
            do {
                try self.updateApps(config: self.config)
            } catch {
                NSLog("LoopbackMic: could not re-apply the app list: \(error)")
            }
        }
        let status = AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject), &Self.processListAddress, .main, block)
        if status == noErr {
            processListListener = block
        } else {
            NSLog("LoopbackMic: could not watch the process list (OSStatus \(status))")
        }
    }

    private func unwatchProcessList() {
        guard let block = processListListener else { return }
        AudioObjectRemovePropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject), &Self.processListAddress, .main, block)
        processListListener = nil
    }

    /// Core Audio process objects whose bundle ID is listed (including known audio helpers), sorted.
    private static func matchingProcesses(_ bundleIDs: [String]) -> [AudioObjectID] {
        let ids = Set(expandedBundleIDs(bundleIDs))
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &processListAddress, 0, nil, &size) == noErr,
              size > 0 else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &processListAddress, 0, nil, &size, &objects) == noErr
        else { return [] }
        objects = Array(objects.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))

        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyBundleID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        return objects.filter { obj in
            var bundleID: Unmanaged<CFString>?
            var sz = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            guard AudioObjectGetPropertyData(obj, &addr, 0, nil, &sz, &bundleID) == noErr,
                  let id = bundleID?.takeRetainedValue() as String? else { return false }
            return ids.contains(id)
        }.sorted()
    }

    /// Renames the running device in place, so apps using it keep it and are told the new name.
    func rename(to name: String) throws {
        guard isRunning else { return }
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var cfName = name as CFString
        try withUnsafeMutablePointer(to: &cfName) { ptr in
            try check(AudioObjectSetPropertyData(aggregateID, &addr, 0, nil,
                                                 UInt32(MemoryLayout<CFString>.size), ptr),
                      "Set device name")
        }
        guard currentName == name else {
            throw CoreAudioError(what: "Set device name (still “\(currentName ?? "?")”)", status: 0)
        }
        config.deviceName = name
        NSLog("LoopbackMic: renamed device to “\(name)”")
    }

    /// The name Core Audio reports for the device, or nil when it isn't running.
    var currentName: String? {
        guard isRunning else { return nil }
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(aggregateID, &addr, 0, nil, &size, &name) == noErr else { return nil }
        return name?.takeRetainedValue() as String?
    }

    func stop() {
        unwatchProcessList()
        if aggregateID != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(aggregateID)
            aggregateID = AudioObjectID(kAudioObjectUnknown)
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = AudioObjectID(kAudioObjectUnknown)
        }
    }

    private static func makeDescription(_ config: Config, _ processes: [AudioObjectID]) -> CATapDescription {
        let desc = config.mode == .only
            ? CATapDescription(stereoMixdownOfProcesses: processes)
            : CATapDescription(stereoGlobalTapButExcludeProcesses: processes)
        desc.name = "\(config.deviceName) Tap"
        desc.uuid = tapUUID
        desc.muteBehavior = .unmuted          // keep audio playing to the real output (M4 headphones)
        desc.isPrivate = false
        desc.isExclusive = config.mode == .all  // true: everything except the listed apps
        desc.bundleIDs = expandedBundleIDs(config.apps)
        desc.isProcessRestoreEnabled = true
        return desc
    }

    /// Some apps never play audio themselves: a helper process with its own bundle ID does it.
    /// The tap matches exact bundle IDs, so listing the app alone would match nothing.
    private static let audioHelpers: [String: [String]] = [
        // Safari's audio comes from WebKit's GPU process. Note this also matches other
        // WebKit-based apps (Mail, in-app web views), which share the same helper bundle ID.
        "com.apple.Safari": ["com.apple.WebKit.GPU"],
        "com.google.Chrome": ["com.google.Chrome.helper"],
        "company.thebrowser.Browser": ["company.thebrowser.browser.helper"],
    ]

    private static func summary(_ config: Config) -> String {
        let ids = expandedBundleIDs(config.apps)
        return config.mode == .only ? "capturing only \(ids)" : "excluding \(ids)"
    }

    static func expandedBundleIDs(_ ids: [String]) -> [String] {
        var result: [String] = []
        for id in ids {
            for x in [id] + (audioHelpers[id] ?? []) where !result.contains(x) { result.append(x) }
        }
        return result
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
