import CoreGraphics
import Foundation

/// La luminosité de l'écran intégré, par le cadre privé DisplayServices. Un écran externe comme le Dell ne se règle pas ainsi.
@MainActor
public enum ScreenBrightness {
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let handle = dlopen(
        "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)

    private static var builtIn: CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), count: UInt32 = 0
        guard CGGetOnlineDisplayList(16, &ids, &count) == .success else { return nil }
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 && CGDisplayIsActive($0) != 0 }
    }

    /// De 0 à 1; nil sans écran intégré allumé.
    public static var value: Float? {
        get {
            guard let handle, let symbol = dlsym(handle, "DisplayServicesGetBrightness"), let builtIn else { return nil }
            var level: Float = 0
            return unsafeBitCast(symbol, to: Get.self)(builtIn, &level) == 0 ? level : nil
        }
        set {
            guard let handle, let symbol = dlsym(handle, "DisplayServicesSetBrightness"), let builtIn, let newValue else { return }
            _ = unsafeBitCast(symbol, to: Set.self)(builtIn, min(1, max(0, newValue)))
        }
    }
}
