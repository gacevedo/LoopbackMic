import AppKit

/// The "System Audio Recording" privacy permission that process taps need.
///
/// Creating a tap and its device succeeds without it; macOS asks only when audio first flows
/// through our process, and until then other apps read silence. So we check (and ask) up front
/// through TCC directly. There is no public API for this permission, so the TCC calls are looked
/// up at runtime; if they are missing, `status` is `.unknown` and enabling proceeds as before.
enum AudioPermission {
    enum Status { case authorized, denied, unknown }

    static let deniedMessage = "Allow LoopbackMic in Privacy & Security → System Audio Recording"

    private static let service = "kTCCServiceAudioCapture" as CFString

    private typealias PreflightFn = @convention(c) (CFString, CFDictionary?) -> Int
    private typealias RequestFn = @convention(c) (CFString, CFDictionary?, @escaping @convention(block) (Bool) -> Void) -> Void

    private static let tcc = dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_NOW)
    private static let preflight: PreflightFn? = tcc.flatMap { dlsym($0, "TCCAccessPreflight") }
        .map { unsafeBitCast($0, to: PreflightFn.self) }
    private static let request: RequestFn? = tcc.flatMap { dlsym($0, "TCCAccessRequest") }
        .map { unsafeBitCast($0, to: RequestFn.self) }

    static var status: Status {
        switch preflight?(service, nil) {
        case 0: return .authorized
        case 1: return .denied
        default: return .unknown   // not asked yet, or TCC unavailable
        }
    }

    /// Shows the system prompt if the user hasn't answered it yet; calls back on the main queue.
    static func request(_ completion: @escaping (Bool) -> Void) {
        guard let request else { completion(true); return }   // can't ask: let the device try
        NSApp.activate()   // accessory app: bring the prompt to the front
        request(service, nil) { granted in
            DispatchQueue.main.async { completion(granted) }
        }
    }

    static func openSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture")!
        NSWorkspace.shared.open(url)
    }
}
