import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let device = TapDevice()
    private var menu: StatusMenu?
    private var signalSources: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        let config = Config.load()
        menu = StatusMenu(device: device, config: config)
        if config.startOnLaunch { menu?.setEnabled(true) }

        // Remove the device cleanly when killed from a terminal or by launchd.
        for sig in [SIGINT, SIGTERM, SIGHUP] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            src.setEventHandler { NSApp.terminate(nil) }
            src.resume()
            signalSources.append(src)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        device.stop()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
