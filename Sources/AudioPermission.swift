import AppKit
import Foundation

/// The "System Audio Recording" permission (TCC service kTCCServiceAudioCapture).
///
/// Core Audio only applies a tap's mute while this permission is granted, but macOS only shows the
/// permission prompt when an app starts *reading* a tap. A muted app is never read, so without an
/// explicit request the prompt never appears and muting silently does nothing.
/// There is no public API for this permission, so we use the TCC framework's request functions
/// (the same approach Apple's own sample-adjacent projects use).
enum AudioPermission {
    enum Status { case authorized, denied, unknown }

    private typealias PreflightFn = @convention(c) (CFString, CFDictionary?) -> Int
    private typealias RequestFn = @convention(c) (CFString, CFDictionary?, @escaping @convention(block) (Bool) -> Void) -> Void

    private static let tcc = dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_NOW)
    private static let service = "kTCCServiceAudioCapture" as CFString

    private static let preflightFn: PreflightFn? = {
        guard let tcc, let sym = dlsym(tcc, "TCCAccessPreflight") else { return nil }
        return unsafeBitCast(sym, to: PreflightFn.self)
    }()

    private static let requestFn: RequestFn? = {
        guard let tcc, let sym = dlsym(tcc, "TCCAccessRequest") else { return nil }
        return unsafeBitCast(sym, to: RequestFn.self)
    }()

    static var status: Status {
        guard let preflightFn else { return .unknown }
        switch preflightFn(service, nil) {
        case 0: return .authorized
        case 1: return .denied
        default: return .unknown
        }
    }

    /// Shows the system prompt if the user hasn't decided yet. Calls back on the main queue.
    static func request(_ completion: @escaping (Bool) -> Void) {
        guard let requestFn else { completion(false); return }
        requestFn(service, nil) { granted in
            DispatchQueue.main.async { completion(granted) }
        }
    }

    static func openSystemSettings() {
        let urls = [
            "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture",
            "x-apple.systempreferences:com.apple.preference.security?Privacy",
        ]
        for string in urls {
            if let url = URL(string: string), NSWorkspace.shared.open(url) { return }
        }
    }
}
