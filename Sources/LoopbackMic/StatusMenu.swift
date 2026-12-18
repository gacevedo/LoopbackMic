import AppKit

/// Menu-bar UI: on/off toggle, status line, capture mode and per-app list, quit.
final class StatusMenu: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let device: TapDevice
    private var config: Config
    private var lastError: String?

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
    private let menu = NSMenu()

    /// Common apps offered as exclusion toggles.
    private let knownApps: [(name: String, bundleID: String)] = [
        ("Zoom", "us.zoom.xos"),
        ("Microsoft Teams", "com.microsoft.teams2"),
        ("Google Chrome", "com.google.Chrome"),
        ("Safari", "com.apple.Safari"),
        ("Firefox", "org.mozilla.firefox"),
    ]

    init(device: TapDevice, config: Config) {
        self.device = device
        self.config = config
        super.init()
        menu.delegate = self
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
            setEnabled(!device.isRunning)
            return
        }
        // Attach the menu just for this click so the system shows it in the usual place.
        item.menu = menu
        item.button?.performClick(nil)
    }

    func setEnabled(_ on: Bool) {
        if on, !device.isRunning {
            // Ask for (or confirm) permission before showing "enabled": without it the device
            // only carries silence, and macOS would not ask until the menu's meter reads audio.
            switch AudioPermission.status {
            case .authorized:
                break
            case .denied:
                permissionDenied()
                return
            case .unknown:
                AudioPermission.request { [weak self] granted in
                    guard let self else { return }
                    if granted { self.startDevice() } else { self.permissionDenied() }
                }
                return
            }
        }
        if on { startDevice() } else { stopDevice() }
    }

    private func permissionDenied() {
        lastError = AudioPermission.deniedMessage
        NSLog("LoopbackMic: \(AudioPermission.deniedMessage)")
        stopDevice()
    }

    private func startDevice() { switchDevice(on: true) }
    private func stopDevice() { switchDevice(on: false) }

    private func switchDevice(on: Bool) {
        stopMeter()   // the IOProc belongs to the device about to be destroyed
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
            if lastError != AudioPermission.deniedMessage { lastError = nil }
        }
        refreshIcon()
        if isMenuOpen { startMeter() }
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
        if let err = lastError {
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
        if lastError == AudioPermission.deniedMessage {
            let settings = NSMenuItem(title: "Open Privacy Settings…", action: #selector(openPrivacySettings),
                                      keyEquivalent: "")
            settings.target = self
            menu.addItem(settings)
        }

        menu.addItem(.separator())
        let captureHeader = NSMenuItem(title: "Capture:", action: nil, keyEquivalent: "")
        captureHeader.isEnabled = false
        menu.addItem(captureHeader)
        for (title, mode) in [("All apps except checked", Config.Mode.all), ("Only checked apps", .only)] {
            let mi = NSMenuItem(title: title, action: #selector(selectMode(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = mode.rawValue
            mi.state = config.mode == mode ? .on : .off
            mi.indentationLevel = 1
            menu.addItem(mi)
        }

        menu.addItem(.separator())
        let header = NSMenuItem(
            title: config.mode == .only ? "Capture audio from:" : "Leave out audio from:",
            action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        let apps = config.mode == .only ? includeCandidates() : excludeCandidates()
        if apps.isEmpty {
            let none = NSMenuItem(title: "No apps", action: nil, keyEquivalent: "")
            none.isEnabled = false
            none.indentationLevel = 1
            menu.addItem(none)
        }
        for app in apps {
            let mi = NSMenuItem(title: app.name, action: #selector(toggleApp(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = app.bundleID
            mi.state = config.apps.contains(app.bundleID) ? .on : .off
            mi.indentationLevel = 1
            menu.addItem(mi)
        }

        menu.addItem(.separator())
        let open = NSMenuItem(title: "Open Config File…", action: #selector(openConfig), keyEquivalent: ",")
        open.target = self
        menu.addItem(open)
        let reload = NSMenuItem(title: "Reload Config", action: #selector(reloadConfig), keyEquivalent: "r")
        reload.target = self
        menu.addItem(reload)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit LoopbackMic", action: #selector(NSApplication.terminate(_:)),
                                keyEquivalent: "q"))
    }

    func menuWillOpen(_ menu: NSMenu) {
        isMenuOpen = true
        startMeter()
    }

    func menuDidClose(_ menu: NSMenu) {
        isMenuOpen = false
        item.menu = nil
        stopMeter()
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

    @objc private func toggleEnabled() {
        setEnabled(!device.isRunning)
    }

    @objc private func toggleApp(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        func toggle(_ list: inout [String]) {
            if let i = list.firstIndex(of: id) { list.remove(at: i) } else { list.append(id) }
        }
        if config.mode == .only { toggle(&config.include) } else { toggle(&config.exclude) }
        config.save()
        applyConfigChange()
    }

    @objc private func selectMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let mode = Config.Mode(rawValue: raw),
              mode != config.mode else { return }
        config.mode = mode
        config.save()
        applyConfigChange()
    }

    // MARK: - App lists

    /// Exclusion choices: common apps, bundle IDs already excluded, and every running app with a Dock icon.
    private func excludeCandidates() -> [(name: String, bundleID: String)] {
        var apps = knownApps
        for id in config.exclude where !apps.contains(where: { $0.bundleID == id }) {
            apps.append((Self.displayName(for: id), id))
        }
        return Self.addingRunningApps(to: apps)
    }

    /// Inclusion choices: apps already included, plus every running app with a Dock icon.
    private func includeCandidates() -> [(name: String, bundleID: String)] {
        let apps = config.include.map { (name: Self.displayName(for: $0), bundleID: $0) }
        return Self.addingRunningApps(to: apps)
    }

    /// Appends running apps with a Dock icon (except this one) not already listed, sorted by name.
    private static func addingRunningApps(
        to list: [(name: String, bundleID: String)]
    ) -> [(name: String, bundleID: String)] {
        var apps = list
        let ownID = Bundle.main.bundleIdentifier
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let id = app.bundleIdentifier, id != ownID,
                  !apps.contains(where: { $0.bundleID == id }) else { continue }
            apps.append((app.localizedName ?? id, id))
        }
        return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func displayName(for bundleID: String) -> String {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first,
           let name = app.localizedName {
            return name
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return bundleID
    }

    @objc private func openPrivacySettings() {
        AudioPermission.openSettings()
    }

    @objc private func openConfig() {
        if !FileManager.default.fileExists(atPath: Config.fileURL.path) { config.save() }
        NSWorkspace.shared.open(Config.fileURL)
    }

    @objc private func reloadConfig() {
        let old = config
        config = Config.load()
        if config.deviceName != old.deviceName, device.isRunning {
            setEnabled(true)   // the name is fixed at creation, so rebuild the device
        } else if config.mode != old.mode || config.exclude != old.exclude || config.include != old.include {
            applyConfigChange()
        }
    }

    private func applyConfigChange() {
        guard device.isRunning else { return }
        do {
            try device.updateApps(config: config)
            lastError = nil
        } catch {
            NSLog("LoopbackMic: in-place update failed (\(error)), rebuilding device")
            setEnabled(true)
        }
    }
}
