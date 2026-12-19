import Foundation
import Observation
import ServiceManagement

/// "Launch at login", backed by the system's Login Items (not the config file), so it stays in
/// step with System Settings → General → Login Items.
@Observable
final class LaunchAtLogin {
    private(set) var status: SMAppService.Status = .notRegistered
    private(set) var lastError: String?

    var isEnabled: Bool { status == .enabled }
    /// Registered, but the user turned it off in System Settings (or hasn't approved it yet).
    var needsApproval: Bool { status == .requiresApproval }

    /// Login Items point at the app's current location, so it should live in /Applications.
    var isInApplicationsFolder: Bool {
        let path = Bundle.main.bundleURL.resolvingSymlinksInPath().path
        return path.hasPrefix("/Applications/")
            || path.hasPrefix(FileManager.default.homeDirectoryForCurrentUser.path + "/Applications/")
    }

    init() { refresh() }

    /// Re-reads the status; the user can change it in System Settings at any time.
    func refresh() {
        status = SMAppService.mainApp.status
    }

    func set(_ on: Bool) {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            lastError = nil
        } catch {
            lastError = error.localizedDescription
            NSLog("LoopbackMic: could not \(on ? "enable" : "disable") launch at login: \(error)")
        }
        refresh()
    }

    func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
