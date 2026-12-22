import AppKit
import CoreGraphics

/// Raccourci clavier global: une touche et ses modificateurs.
public struct KeyCombo: Codable, Hashable, Sendable {
    public var keyCode: UInt16
    /// Commande, Option, Contrôle, Majuscule (valeurs brutes de CGEventFlags, masquées).
    public var modifiers: UInt64
    /// Nom de la touche pour l'affichage (ex. « V », « Espace »).
    public var keyLabel: String

    public static let modifierMask: UInt64 =
        CGEventFlags.maskCommand.rawValue | CGEventFlags.maskAlternate.rawValue
        | CGEventFlags.maskControl.rawValue | CGEventFlags.maskShift.rawValue

    public init(keyCode: UInt16, modifiers: UInt64, keyLabel: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers & Self.modifierMask
        self.keyLabel = keyLabel
    }

    public var display: String {
        var text = ""
        if modifiers & CGEventFlags.maskControl.rawValue != 0 { text += "⌃" }
        if modifiers & CGEventFlags.maskAlternate.rawValue != 0 { text += "⌥" }
        if modifiers & CGEventFlags.maskShift.rawValue != 0 { text += "⇧" }
        if modifiers & CGEventFlags.maskCommand.rawValue != 0 { text += "⌘" }
        return text + keyLabel
    }

    /// Lecture et écriture dans les réglages (JSON sous une clé).
    public static func load(_ key: String, from defaults: UserDefaults = .standard) -> KeyCombo? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(KeyCombo.self, from: data)
    }

    public static func save(_ combo: KeyCombo?, _ key: String, to defaults: UserDefaults = .standard) {
        if let combo, let data = try? JSONEncoder().encode(combo) {
            defaults.set(data, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }
}

/// Écoute les raccourcis globaux partout dans macOS, par une tape d'événements.
/// Exige la permission Accessibilité.
public final class HotkeyMonitor {
    /// Raccourcis globaux. La frappe est retirée du flux quand elle correspond.
    public var combos: [KeyCombo: () -> Void] = [:]
    /// Vrai pendant que les réglages enregistrent une touche: rien n'est intercepté.
    public var isSuspended = false

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    public init() {}

    public var isRunning: Bool { tap != nil }

    @discardableResult
    public func start() -> Bool {
        guard tap == nil else { return true }
        let mask: CGEventMask = 1 << CGEventType.keyDown.rawValue
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: hotkeyCallback,
            userInfo: refcon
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
    }

    func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return pass
        }
        guard !isSuspended, type == .keyDown, !combos.isEmpty else { return pass }
        // Les répétitions automatiques d'une touche tenue ne relancent pas l'action.
        guard event.getIntegerValueField(.keyboardEventAutorepeat) == 0 else { return pass }
        let code = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
        let modifiers = event.flags.rawValue & KeyCombo.modifierMask
        guard let action = combos.first(where: { $0.key.keyCode == code && $0.key.modifiers == modifiers })?.value
        else { return pass }
        action()
        return nil
    }
}

private func hotkeyCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let monitor = Unmanaged<HotkeyMonitor>.fromOpaque(refcon).takeUnretainedValue()
    return monitor.handle(type: type, event: event)
}
