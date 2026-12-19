import AppKit

/// Menu-bar UI: status, level meters, on/off toggle, capture mode, Settings, quit.
/// App lists and other settings live in the Settings window.
final class StatusMenu: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let controller: ConfigController
    private let openSettings: () -> Void

    // Live levels, active only while the menu is open.
    private let meter = LevelMeter()
    private let meterView = MeterView()
    private lazy var meterItem: NSMenuItem = {
        let mi = NSMenuItem()
        mi.view = meterView
        return mi
    }()
    private var meterTimer: Timer?
    private var lastTick = Date()
    private var isMenuOpen = false
    private var settingsRequested = false
    private let menu = NSMenu()

    private var device: TapDevice { controller.device }
    private var config: Config { controller.config }

    init(controller: ConfigController, openSettings: @escaping () -> Void) {
        self.controller = controller
        self.openSettings = openSettings
        super.init()
        menu.delegate = self
        // The meter's IOProc belongs to the device, so it must stop before the device goes away.
        controller.willSwitchDevice = { [weak self] in self?.stopMeter() }
        controller.didSwitchDevice = { [weak self] in
            guard let self else { return }
            self.refreshIcon()
            if self.isMenuOpen { self.startMeter() }
        }
        // No permanent item.menu: it would swallow right clicks. Left click shows the menu,
        // right click (or Control-click) toggles capture.
        if let button = item.button {
            button.target = self
            button.action = #selector(statusItemClicked)
            button.sendAction(on: [.leftMouseDown, .rightMouseDown])
        }
        refreshIcon()
    }

    @objc private func statusItemClicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseDown || event?.modifierFlags.contains(.control) == true {
            controller.setEnabled(!device.isRunning)
            return
        }
        // Attach the menu just for this click so the system shows it in the usual place.
        item.menu = menu
        item.button?.performClick(nil)
    }

    private func refreshIcon() {
        let on = device.isRunning
        item.button?.image = on ? StatusIcon.enabled() : StatusIcon.disabled()
        item.button?.toolTip = (on ? "LoopbackMic: enabled" : "LoopbackMic: disabled") + " (right-click to toggle)"
    }

    // Rebuild the menu each time it opens so it always reflects current state.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let status: String
        if let err = controller.lastError {
            status = "Error: \(err)"
        } else if device.isRunning {
            status = config.mode == .only
                ? "On: \(config.include.count) app(s) → input “\(config.deviceName)”"
                : "On: system audio → input “\(config.deviceName)”"
        } else {
            status = "Off"
        }
        let statusItem = NSMenuItem(title: status, action: nil, keyEquivalent: "")
        statusItem.isEnabled = false
        menu.addItem(statusItem)
        if device.isRunning { menu.addItem(meterItem) }

        let toggle = NSMenuItem(title: "Enabled", action: #selector(toggleEnabled), keyEquivalent: "e")
        toggle.target = self
        toggle.state = device.isRunning ? .on : .off
        menu.addItem(toggle)
        if controller.permissionDenied {
            let settings = NSMenuItem(title: "Open Privacy Settings…", action: #selector(openPrivacySettings),
                                      keyEquivalent: "")
            settings.target = self
            menu.addItem(settings)
        }

        menu.addItem(.separator())
        let captureHeader = NSMenuItem(title: "Capture:", action: nil, keyEquivalent: "")
        captureHeader.isEnabled = false
        menu.addItem(captureHeader)
        let modes: [(String, Config.Mode)] = [
            ("All apps" + (config.exclude.isEmpty ? "" : " except \(Self.count(config.exclude))"), .all),
            ("Only \(Self.count(config.include))", .only),
        ]
        for (title, mode) in modes {
            let mi = NSMenuItem(title: title, action: #selector(selectMode(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = mode.rawValue
            mi.state = config.mode == mode ? .on : .off
            mi.indentationLevel = 1
            menu.addItem(mi)
        }

        menu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        let reload = NSMenuItem(title: "Reload Config", action: #selector(reloadConfig), keyEquivalent: "r")
        reload.target = self
        menu.addItem(reload)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit LoopbackMic", action: #selector(NSApplication.terminate(_:)),
                                keyEquivalent: "q"))
    }

    /// "Zoom" for one app, "3 apps" for more.
    private static func count(_ ids: [String]) -> String {
        ids.count == 1 ? AppCatalog.displayName(for: ids[0]) : "\(ids.count) apps"
    }

    func menuWillOpen(_ menu: NSMenu) {
        isMenuOpen = true
        startMeter()
    }

    func menuDidClose(_ menu: NSMenu) {
        isMenuOpen = false
        item.menu = nil
        stopMeter()
        if settingsRequested {
            settingsRequested = false
            // After the menu is gone, so the window isn't sent behind the app that regains focus.
            DispatchQueue.main.async { [openSettings] in openSettings() }
        }
    }

    // MARK: - Meter

    private func startMeter() {
        guard device.isRunning, !meter.isRunning else { return }
        do {
            try meter.start(deviceID: device.aggregateID)
        } catch {
            NSLog("LoopbackMic: level meter unavailable: \(error)")
            return
        }
        meterView.levels = (ChannelLevel(), ChannelLevel())
        lastTick = Date()
        // .common so it keeps firing while the menu is tracking events.
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.tickMeter() }
        RunLoop.main.add(timer, forMode: .common)
        meterTimer = timer
    }

    private func stopMeter() {
        meterTimer?.invalidate()
        meterTimer = nil
        meter.stop()
        refreshIcon()
    }

    private func tickMeter() {
        let now = Date()
        let dt = now.timeIntervalSince(lastTick)
        lastTick = now
        let (l, r) = meter.takePeaks()
        var levels = meterView.levels
        levels.0.update(peak: l, dt: dt)
        levels.1.update(peak: r, dt: dt)
        meterView.levels = levels
        item.button?.image = StatusIcon.levels(left: levels.0.level, right: levels.1.level)
    }

    // MARK: - Actions

    @objc private func toggleEnabled() {
        controller.setEnabled(!device.isRunning)
    }

    @objc private func selectMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let mode = Config.Mode(rawValue: raw) else { return }
        controller.update { $0.mode = mode }
    }

    @objc private func showSettings() {
        // A key equivalent (⌘,) fires while the menu is still open; opening the window then would
        // leave it behind the previously active app once the menu closes. Wait for menuDidClose.
        if isMenuOpen { settingsRequested = true } else { openSettings() }
    }

    @objc private func openPrivacySettings() {
        AudioPermission.openSettings()
    }

    @objc private func reloadConfig() {
        controller.reload()
    }
}
