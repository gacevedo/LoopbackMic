import Foundation
import Observation

/// Owns the config and the device, so the menu and the Settings window share one state.
/// Every change goes through `update`, which saves the file and applies it to a running device.
@Observable
final class ConfigController {
    private(set) var config: Config
    private(set) var lastError: String?
    private(set) var isRunning = false

    @ObservationIgnored let device: TapDevice
    /// Called before the device is created or destroyed (anything reading it must let go).
    @ObservationIgnored var willSwitchDevice: (() -> Void)?
    /// Called after the device was created or destroyed.
    @ObservationIgnored var didSwitchDevice: (() -> Void)?

    var permissionDenied: Bool { lastError == AudioPermission.deniedMessage }

    init(device: TapDevice, config: Config) {
        self.device = device
        self.config = config
    }

    // MARK: - Config

    /// Changes the config, saves it and applies it to the device if it's running.
    func update(_ change: (inout Config) -> Void) {
        var new = config
        change(&new)
        guard new != config else { return }
        let old = config
        config = new
        config.save()
        apply(config.impact(from: old))
    }

    /// Re-reads the config file (after the user edited it by hand).
    func reload() {
        let old = config
        config = Config.load()
        apply(config.impact(from: old))
    }

    private func apply(_ impact: Config.ChangeImpact) {
        guard device.isRunning, !impact.isEmpty else { return }
        do {
            // Both update the live device; rebuilding is the fallback, since it drops the
            // device from apps using it.
            if impact.contains(.rename) { try device.rename(to: config.deviceName) }
            if impact.contains(.apps) { try device.updateApps(config: config) }
            lastError = nil
        } catch {
            NSLog("LoopbackMic: in-place update failed (\(error)), rebuilding device")
            switchDevice(on: true)
        }
    }

    // MARK: - Device

    func setEnabled(_ on: Bool) {
        if on, !device.isRunning {
            // Ask for (or confirm) permission before showing "enabled": without it the device
            // only carries silence, and macOS would not ask until the menu's meter reads audio.
            switch AudioPermission.status {
            case .authorized:
                break
            case .denied:
                denyPermission()
                return
            case .unknown:
                AudioPermission.request { [weak self] granted in
                    guard let self else { return }
                    if granted { self.switchDevice(on: true) } else { self.denyPermission() }
                }
                return
            }
        }
        switchDevice(on: on)
    }

    private func denyPermission() {
        lastError = AudioPermission.deniedMessage
        NSLog("LoopbackMic: \(AudioPermission.deniedMessage)")
        switchDevice(on: false)
    }

    private func switchDevice(on: Bool) {
        willSwitchDevice?()
        if on {
            do {
                try device.start(config: config)
                lastError = nil
            } catch {
                lastError = "\(error)"
                NSLog("LoopbackMic: \(error)")
            }
        } else {
            device.stop()
            if !permissionDenied { lastError = nil }
        }
        isRunning = device.isRunning
        didSwitchDevice?()
    }
}
