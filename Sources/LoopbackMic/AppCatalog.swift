import AppKit
import UniformTypeIdentifiers

/// An app that can be put in the include or exclude list.
struct AppEntry: Identifiable, Hashable {
    let bundleID: String
    let name: String
    var id: String { bundleID }
}

/// Names, icons and suggestions for the apps shown in Settings.
enum AppCatalog {
    /// Common apps offered for exclusion even when they aren't running.
    static let commonExclusions: [AppEntry] = [
        AppEntry(bundleID: "us.zoom.xos", name: "Zoom"),
        AppEntry(bundleID: "com.microsoft.teams2", name: "Microsoft Teams"),
        AppEntry(bundleID: "com.google.Chrome", name: "Google Chrome"),
        AppEntry(bundleID: "com.apple.Safari", name: "Safari"),
        AppEntry(bundleID: "org.mozilla.firefox", name: "Firefox"),
    ]

    /// Running apps with a Dock icon, except LoopbackMic itself.
    static func runningApps() -> [AppEntry] {
        let ownID = Bundle.main.bundleIdentifier
        return NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, let id = app.bundleIdentifier, id != ownID else { return nil }
            return AppEntry(bundleID: id, name: app.localizedName ?? id)
        }
    }

    /// Apps to offer for adding: suggestions and running apps that aren't listed yet, without
    /// duplicates (the first entry for a bundle ID wins), sorted by name.
    static func addCandidates(listed: [String], suggestions: [AppEntry], running: [AppEntry]) -> [AppEntry] {
        var seen = Set(listed)
        var result: [AppEntry] = []
        for app in suggestions + running where seen.insert(app.bundleID).inserted {
            result.append(app)
        }
        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func displayName(for bundleID: String) -> String {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first,
           let name = app.localizedName {
            return name
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        if let known = commonExclusions.first(where: { $0.bundleID == bundleID }) { return known.name }
        return bundleID
    }

    /// The app's icon at 16 pt, or a generic app icon if it isn't installed.
    static func icon(for bundleID: String) -> NSImage {
        let image: NSImage
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            image = NSWorkspace.shared.icon(forFile: url.path)
        } else {
            image = NSWorkspace.shared.icon(for: .applicationBundle)
        }
        let sized = image.copy() as! NSImage   // don't resize an image NSWorkspace may share
        sized.size = NSSize(width: 16, height: 16)
        return sized
    }
}
