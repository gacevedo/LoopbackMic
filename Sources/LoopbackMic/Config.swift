import Foundation

/// User settings, stored at ~/.config/loopbackmic/config.json. Every key is optional.
struct Config: Codable, Equatable {
    /// Name of the input device other apps will see.
    var deviceName: String = "LoopbackMic"
    /// Bundle IDs of apps whose audio is left out of the capture (e.g. the conferencing app itself).
    var exclude: [String] = ["us.zoom.xos"]
    /// Create the device as soon as the app launches.
    var startOnLaunch: Bool = true

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Config()
        deviceName = try c.decodeIfPresent(String.self, forKey: .deviceName) ?? d.deviceName
        exclude = try c.decodeIfPresent([String].self, forKey: .exclude) ?? d.exclude
        startOnLaunch = try c.decodeIfPresent(Bool.self, forKey: .startOnLaunch) ?? d.startOnLaunch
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
