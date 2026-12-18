import AppKit

/// Menu-bar UI: on/off toggle, status line, per-app exclusions, quit.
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

    /// Common apps offered as exclusion toggles; any other bundle IDs in the config are listed too.
    private let knownApps: [(name: String, bundleID: String)] = [
        ("Zoom", "us.zoom.xos"),
        ("Microsoft Teams", "com.microsoft.teams2"),
        ("Google Chrome", "com.google.Chrome"),
        ("Safari", "com.apple.Safari"),
        ("Arc", "company.thebrowser.Browser"),
        ("Firefox", "org.mozilla.firefox"),
    ]

    init(device: TapDevice, config: Config) {
        self.device = device
        self.config = config
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        refreshIcon()
    }

    func setEnabled(_ on: Bool) {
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
        }
        refreshIcon()
        if isMenuOpen { startMeter() }
    }

    private func refreshIcon() {
        let name = device.isRunning ? "waveform.circle.fill" : "waveform.circle"
        item.button?.image = NSImage(systemSymbolName: name, accessibilityDescription: "LoopbackMic")
        item.button?.toolTip = device.isRunning ? "LoopbackMic: on" : "LoopbackMic: off"
    }

    // Rebuild the menu each time it opens so it always reflects current state.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let status: String
        if let err = lastError {
            status = "Error: \(err)"
        } else if device.isRunning {
            status = "On: system audio → input “\(config.deviceName)”"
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

        menu.addItem(.separator())
        let header = NSMenuItem(title: "Leave out audio from:", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        var apps = knownApps
        for id in config.exclude where !apps.contains(where: { $0.bundleID == id }) {
            apps.append((id, id))
        }
        for app in apps {
            let mi = NSMenuItem(title: app.name, action: #selector(toggleExclude(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = app.bundleID
            mi.state = config.exclude.contains(app.bundleID) ? .on : .off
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
        item.button?.image = LevelIcon.image(left: levels.0.level, right: levels.1.level)
    }

    @objc private func toggleEnabled() {
        setEnabled(!device.isRunning)
    }

    @objc private func toggleExclude(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        if let i = config.exclude.firstIndex(of: id) {
            config.exclude.remove(at: i)
        } else {
            config.exclude.append(id)
        }
        config.save()
        applyConfigChange()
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
        } else if config.exclude != old.exclude {
            applyConfigChange()
        }
    }

    private func applyConfigChange() {
        guard device.isRunning else { return }
        do {
            try device.updateExclusions(config: config)
            lastError = nil
        } catch {
            NSLog("LoopbackMic: in-place update failed (\(error)), rebuilding device")
            setEnabled(true)
        }
    }
}
