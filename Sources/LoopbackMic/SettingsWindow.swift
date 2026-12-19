import AppKit
import SwiftUI

/// The Settings window, created on first use and reused afterwards.
final class SettingsWindow: NSObject, NSWindowDelegate {
    private let controller: ConfigController
    private let launchAtLogin = LaunchAtLogin()
    private var window: NSWindow?

    init(controller: ConfigController) {
        self.controller = controller
    }

    func show() {
        launchAtLogin.refresh()   // it may have changed in System Settings
        if window == nil {
            let host = NSHostingController(
                rootView: SettingsView(controller: controller, launchAtLogin: launchAtLogin))
            let w = EndsEditingWindow(contentViewController: host)
            w.title = "LoopbackMic Settings"
            w.styleMask = [.titled, .closable, .resizable]
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.setFrameAutosaveName("Settings")
            if !w.setFrameUsingName("Settings") { w.center() }
            window = w
        }
        // An accessory app isn't frontmost when its menu-bar item is used: bring it forward.
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()   // in case activation is refused, still show it in front
    }

    /// The window is only hidden, so end editing now: a half-typed name is committed rather
    /// than still being edited when the window reopens.
    func windowWillClose(_ notification: Notification) {
        window?.makeFirstResponder(nil)
    }
}

/// Ends text editing when the user clicks anywhere outside the field being edited. AppKit
/// keeps a text field focused when an empty part of the window is clicked, so the field would
/// otherwise never learn that the user is done.
private final class EndsEditingWindow: NSWindow {
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown,
           let editor = firstResponder as? NSTextView, editor.isFieldEditor,
           let frame = contentView?.superview,
           let hit = frame.hitTest(event.locationInWindow) {
            let field = editor.delegate as? NSView
            let insideField = hit.isDescendant(of: editor) || field.map { hit.isDescendant(of: $0) } == true
            if !insideField { makeFirstResponder(nil) }
        }
        super.sendEvent(event)
    }
}

extension NSView {
    /// The first editable text field in this view's subtree (SwiftUI's TextField is one).
    func firstEditableTextField() -> NSTextField? {
        for view in subviews {
            if let field = view as? NSTextField, field.isEditable { return field }
            if let field = view.firstEditableTextField() { return field }
        }
        return nil
    }
}
