import AppKit

/// Une touche de volume ou de luminosité du clavier.
public enum LevelKey: Equatable, Sendable {
    case volumeUp, volumeDown, mute, brightnessUp, brightnessDown

    /// Les touches de fonction passent par un événement système (type 8), sauf la luminosité de
    /// certains claviers externes, qui envoient une touche ordinaire.
    static func system(_ code: Int) -> LevelKey? {
        switch code {
        case 0: .volumeUp
        case 1: .volumeDown
        case 2: .brightnessUp
        case 3: .brightnessDown
        case 7: .mute
        default: nil
        }
    }

    static func keyboard(_ code: Int64) -> LevelKey? {
        switch code {
        case 144: .brightnessUp
        case 145: .brightnessDown
        default: nil
        }
    }
}

/// Le pas d'un appui: un seizième, comme macOS, ou un soixante-quatrième avec ⌥⇧.
public enum LevelStep {
    public static func next(_ value: Float, up: Bool, fine: Bool) -> Float {
        let steps: Float = fine ? 64 : 16
        // On se cale sur la grille: un volume réglé à la main rejoint le pas suivant.
        let position = value * steps
        let target = up ? (position + 0.01).rounded(.down) + 1 : (position - 0.01).rounded(.up) - 1
        return min(1, max(0, target / steps))
    }

    /// Vrai quand le niveau est déjà au bout et qu'on pousse encore.
    public static func isPastEnd(_ value: Float, up: Bool) -> Bool { up ? value > 0.999 : value < 0.001 }
}

/// Intercepte les touches de volume et de luminosité avant macOS, pour que son affichage ne
/// paraisse pas. Exige la permission Accessibilité.
public final class LevelKeyMonitor {
    /// Traite une touche; faux pour la laisser à macOS.
    public var handler: ((LevelKey, _ fine: Bool) -> Bool)?
    /// Prévenu quand une touche traitée se relâche.
    public var onRelease: ((LevelKey) -> Void)?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    /// Les touches prises à l'appui: leur relâchement l'est aussi.
    private var taken: [LevelKey] = []

    public init() {}

    @discardableResult
    public func start() -> Bool {
        guard tap == nil else { return true }
        let system = CGEventMask(1) << CGEventMask(NSEvent.EventType.systemDefined.rawValue)
        let keys = CGEventMask(1) << CGEventType.keyDown.rawValue | CGEventMask(1) << CGEventType.keyUp.rawValue
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: system | keys,
            callback: { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                return Unmanaged<LevelKeyMonitor>.fromOpaque(refcon).takeUnretainedValue().handle(type, event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        return true
    }

    public func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        taken = []
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return pass
        }
        guard let (key, isDown) = Self.read(type, event) else { return pass }
        if isDown {
            let fine = event.flags.contains([.maskAlternate, .maskShift])
            guard handler?(key, fine) == true else { return pass }
            if !taken.contains(key) { taken.append(key) }
            return nil
        }
        guard let index = taken.firstIndex(of: key) else { return pass }
        taken.remove(at: index)
        onRelease?(key)
        return nil
    }

    private static func read(_ type: CGEventType, _ event: CGEvent) -> (LevelKey, Bool)? {
        if type == .keyDown || type == .keyUp {
            return LevelKey.keyboard(event.getIntegerValueField(.keyboardEventKeycode)).map { ($0, type == .keyDown) }
        }
        guard let event = NSEvent(cgEvent: event), event.type == .systemDefined, event.subtype.rawValue == 8,
              let key = LevelKey.system((event.data1 & 0xFFFF_0000) >> 16)
        else { return nil }
        return (key, (event.data1 & 0xFF00) >> 8 == 0x0A)
    }
}
