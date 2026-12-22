import Foundation

/// Les permissions que macOS ne laisse ni lire ni demander par une API publique: le son du Mac
/// et l'Accès complet au disque. Passe par le cadre privé TCC. S'il disparaît d'une version de macOS, l'état reste « non déterminé ».
enum PrivacyService {
    static let audioCapture = "kTCCServiceAudioCapture"

    private typealias Preflight = @convention(c) (CFString, CFDictionary?) -> Int32
    private typealias Request = @convention(c) (CFString, CFDictionary?, @escaping @convention(block) (Bool) -> Void) -> Void

    private static let handle = dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_LAZY)

    static func status(_ service: String) -> PermissionStatus {
        guard let handle, let symbol = dlsym(handle, "TCCAccessPreflight") else { return .notDetermined }
        // 0: accordée; 1: refusée; 2: jamais demandée.
        return switch unsafeBitCast(symbol, to: Preflight.self)(service as CFString, nil) {
        case 0: .granted
        case 1: .denied
        default: .notDetermined
        }
    }

    static func request(_ service: String) async {
        guard let handle, let symbol = dlsym(handle, "TCCAccessRequest") else { return }
        let request = unsafeBitCast(symbol, to: Request.self)
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            request(service as CFString, nil) { _ in done.resume() }
        }
    }
}
