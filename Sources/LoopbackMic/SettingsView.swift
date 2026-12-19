import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    let controller: ConfigController
    let launchAtLogin: LaunchAtLogin

    @State private var name = ""
    @State private var editingName = false
    @State private var renameNote: RenameNote?
    @FocusState private var nameFocused: Bool
    @State private var running = AppCatalog.runningApps()

    private var config: Config { controller.config }

    var body: some View {
        Form {
            general
            device
            capture
            files
        }
        .formStyle(.grouped)
        .frame(minWidth: 460, idealWidth: 480, minHeight: 440, idealHeight: 560)
        .onChange(of: nameFocused) { _, focused in if !focused { commitName() } }
        .task(id: renameNote) {
            // Let a confirmation linger briefly; errors stay until the next rename.
            guard let note = renameNote, !note.isError else { return }
            try? await Task.sleep(for: .seconds(4))
            if renameNote == note { renameNote = nil }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(
            for: NSWorkspace.didLaunchApplicationNotification)) { _ in running = AppCatalog.runningApps() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(
            for: NSWorkspace.didTerminateApplicationNotification)) { _ in running = AppCatalog.runningApps() }
    }

    // MARK: - Sections

    private var general: some View {
        Section("General") {
            Toggle("Launch at login", isOn: Binding(
                get: { launchAtLogin.isEnabled || launchAtLogin.needsApproval },
                set: { launchAtLogin.set($0) }))
            if launchAtLogin.needsApproval {
                HStack {
                    Text("Turned off in System Settings.")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Open Login Items…") { launchAtLogin.openSystemSettings() }
                }
            } else if !launchAtLogin.isInApplicationsFolder {
                Text("Move LoopbackMic to the Applications folder first, so the login item keeps working.")
                    .foregroundStyle(.secondary)
            }
            if let error = launchAtLogin.lastError {
                Text(error).foregroundStyle(.red)
            }
            Toggle("Enable capture when LoopbackMic starts", isOn: binding(\.startOnLaunch))
        }
    }

    private var device: some View {
        Section {
            LabeledContent("Device name") {
                if editingName {
                    TextField("Device name", text: $name)
                        .labelsHidden()
                        .multilineTextAlignment(.trailing)
                        .focused($nameFocused)
                        .onSubmit(commitName)
                        .onExitCommand(perform: cancelRename)
                        .onAppear(perform: focusNameField)
                } else {
                    HStack(spacing: 6) {
                        Text(config.deviceName)
                            .textSelection(.enabled)
                        Button(action: startRename) {
                            Image(systemName: "pencil")
                        }
                        .buttonStyle(.borderless)
                        .help("Rename")
                    }
                }
            }
            if let note = renameNote {
                Label(note.message, systemImage: note.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(note.isError ? .red : .green)
            }
        } header: {
            Text("Device")
        } footer: {
            Text("The input other apps see. Press Return to rename, Escape to cancel. Some apps show the new name only after they refresh their device list.")
                .foregroundStyle(.secondary)
        }
    }

    private var capture: some View {
        Section {
            Picker("Mode", selection: binding(\.mode)) {
                Text("All apps except").tag(Config.Mode.all)
                Text("Only these apps").tag(Config.Mode.only)
            }
            .pickerStyle(.segmented)

            if config.apps.isEmpty {
                Text(config.mode == .only ? "No apps: the device is silent." : "No apps left out.")
                    .foregroundStyle(.secondary)
            }
            ForEach(config.apps, id: \.self) { id in
                HStack {
                    Image(nsImage: AppCatalog.icon(for: id))
                    Text(AppCatalog.displayName(for: id))
                    Spacer()
                    Button {
                        updateApps { $0.removeAll { $0 == id } }
                    } label: {
                        Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help("Remove")
                }
                .help(id)
            }

            Menu("Add App") {
                ForEach(addCandidates) { app in
                    Button {
                        add(app.bundleID)
                    } label: {
                        Label { Text(app.name) } icon: { Image(nsImage: AppCatalog.icon(for: app.bundleID)) }
                    }
                }
                if !addCandidates.isEmpty { Divider() }
                Button("Choose App…", action: chooseApp)
            }
            .fixedSize()
        } header: {
            Text("Capture")
        } footer: {
            Text("Changes apply right away. Browser helper processes (Safari, Chrome, Arc) follow their app.")
                .foregroundStyle(.secondary)
        }
    }

    private var files: some View {
        Section {
            HStack {
                Button("Show Config File in Finder") {
                    if !FileManager.default.fileExists(atPath: Config.fileURL.path) { config.save() }
                    NSWorkspace.shared.activateFileViewerSelecting([Config.fileURL])
                }
                if controller.permissionDenied {
                    Button("Open Privacy Settings…") { AudioPermission.openSettings() }
                }
            }
        }
    }

    // MARK: - Actions

    private var addCandidates: [AppEntry] {
        AppCatalog.addCandidates(
            listed: config.apps,
            suggestions: config.mode == .all ? AppCatalog.commonExclusions : [],
            running: running)
    }

    private func binding<T>(_ keyPath: WritableKeyPath<Config, T>) -> Binding<T> {
        Binding(get: { controller.config[keyPath: keyPath] },
                set: { value in controller.update { $0[keyPath: keyPath] = value } })
    }

    /// Edits the list the current mode uses.
    private func updateApps(_ change: (inout [String]) -> Void) {
        controller.update { c in
            if c.mode == .only { change(&c.include) } else { change(&c.exclude) }
        }
    }

    private func add(_ bundleID: String) {
        guard bundleID != Bundle.main.bundleIdentifier else { return }
        updateApps { if !$0.contains(bundleID) { $0.append(bundleID) } }
    }

    private func startRename() {
        name = config.deviceName
        renameNote = nil
        editingName = true
    }

    /// Puts the cursor in the name field once it appears. Setting `nameFocused` alone doesn't
    /// stick when the field replaces the pencil button mid-click, so after the click is handled
    /// also make the field first responder directly (SwiftUI's focus state follows).
    private func focusNameField() {
        nameFocused = true
        DispatchQueue.main.async {
            guard let window = NSApp.keyWindow, let field = window.contentView?.firstEditableTextField(),
                  field.currentEditor() == nil else { return }
            window.makeFirstResponder(field)
        }
    }

    private func cancelRename() {
        editingName = false
        name = config.deviceName
    }

    private func commitName() {
        guard editingName else { return }   // already committed or cancelled
        editingName = false
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            // An unnamed device would be confusing in other apps.
            renameNote = .failed("The name can't be empty.")
            return
        }
        guard trimmed != config.deviceName else { return }
        controller.update { $0.deviceName = trimmed }
        if !controller.isRunning {
            renameNote = .saved
        } else if controller.device.currentName == trimmed {
            renameNote = .renamed(trimmed)
        } else {
            renameNote = .failed(controller.lastError ?? "Couldn't rename the device.")
        }
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if let id = Bundle(url: url)?.bundleIdentifier {
                add(id)
            } else {
                NSLog("LoopbackMic: no bundle ID in \(url.path)")
                NSSound.beep()
            }
        }
    }
}

/// Feedback shown under the device name after a rename.
private enum RenameNote: Equatable {
    case renamed(String)
    case saved
    case failed(String)

    var isError: Bool { if case .failed = self { true } else { false } }

    var message: String {
        switch self {
        case .renamed(let name): "Renamed. Other apps now see “\(name)”."
        case .saved: "Saved. The device gets this name when capture is enabled."
        case .failed(let reason): reason
        }
    }
}
