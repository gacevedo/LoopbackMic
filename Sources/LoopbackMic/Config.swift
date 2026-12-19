import Foundation

/// User settings, stored at ~/.config/loopbackmic/config.json. Every key is optional.
struct Config: Codable, Equatable {
    enum Mode: String, Codable {
        /// Capture all system audio except the apps in `exclude`.
        case all
        /// Capture only the apps in `include`.
        case only
    }

    /// Name of the input device other apps will see.
    var deviceName: String = "LoopbackMic"
    /// Which apps are captured: everything except `exclude`, or only `include`.
    var mode: Mode = .all
    /// Bundle IDs of apps whose audio is left out of the capture (e.g. the conferencing app itself).
    var exclude: [String] = ["us.zoom.xos"]
    /// Bundle IDs of the apps captured in `only` mode.
    var include: [String] = []
    /// Create the device as soon as the app launches.
    var startOnLaunch: Bool = true

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Config()
        deviceName = try c.decodeIfPresent(String.self, forKey: .deviceName) ?? d.deviceName
        mode = try c.decodeIfPresent(Mode.self, forKey: .mode) ?? d.mode
        exclude = try c.decodeIfPresent([String].self, forKey: .exclude) ?? d.exclude
        include = try c.decodeIfPresent([String].self, forKey: .include) ?? d.include
        startOnLaunch = try c.decodeIfPresent(Bool.self, forKey: .startOnLaunch) ?? d.startOnLaunch
    }

    /// The bundle IDs that the current mode applies to.
    var apps: [String] { mode == .only ? include : exclude }

    /// What a running device needs after a change from `old` to this config.
    struct ChangeImpact: OptionSet {
        let rawValue: Int
        /// The device name changed.
        static let rename = ChangeImpact(rawValue: 1 << 0)
        /// The mode or app list changed.
        static let apps = ChangeImpact(rawValue: 1 << 1)
    }

    func impact(from old: Config) -> ChangeImpact {
        var impact: ChangeImpact = []
        if deviceName != old.deviceName { impact.insert(.rename) }
        if mode != old.mode || exclude != old.exclude || include != old.include { impact.insert(.apps) }
        return impact
    }

    static var fileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/loopbackmic/config.json")
    }

    /// Loads the config file, falling back to defaults if it is missing or invalid.
    static func load() -> Config {
        guard let data = try? Data(contentsOf: fileURL) else { return Config() }
        do {
            return try JSONDecoder().decode(Config.self, from: data)
        } catch {
            NSLog("LoopbackMic: invalid config at \(fileURL.path), using defaults: \(error)")
            return Config()
        }
    }

    func save() {
        do {
            try FileManager.default.createDirectory(
                at: Self.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            try enc.encode(self).write(to: Self.fileURL, options: .atomic)
        } catch {
            NSLog("LoopbackMic: could not save config: \(error)")
        }
    }
}
