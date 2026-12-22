import CoreGraphics

/// Les rôles d'une touche de défilement.
public enum ScrollRole: Sendable, CaseIterable { case dash, toggle, block }

/// Ce que tiennent les touches et boutons en ce moment, pour décider des rôles actifs.
public struct ScrollHotkeys: Sendable {
    var keys: Set<UInt16> = []
    var buttons: Set<UInt16> = []
    /// Rôles tenus par une liaison de bouton (« défilement » dans la page Boutons).
    var roles: [ScrollRole: Int] = [:]

    public init() {}

    /// Touche de modification: son état vient du drapeau de l'événement.
    static let modifierFlag: [UInt16: CGEventFlags] = [
        KeyCodes.commandLeft: .maskCommand, KeyCodes.commandRight: .maskCommand,
        KeyCodes.shiftLeft: .maskShift, KeyCodes.shiftRight: .maskShift,
        KeyCodes.optionLeft: .maskAlternate, KeyCodes.optionRight: .maskAlternate,
        KeyCodes.controlLeft: .maskControl, KeyCodes.controlRight: .maskControl,
        KeyCodes.function: .maskSecondaryFn,
    ]

    public mutating func flagsChanged(key: UInt16, flags: CGEventFlags) {
        guard let flag = Self.modifierFlag[key] else { return }
        if flags.contains(flag) {
            // Une touche de modification qui change d'état sans son drapeau: relâchée.
            if keys.contains(key) { keys.remove(key) } else { keys.insert(key) }
        } else {
            keys.remove(key)
            // Les deux touches d'une même famille sont relâchées quand le drapeau tombe.
            for (other, f) in Self.modifierFlag where f == flag { keys.remove(other) }
        }
    }

    public mutating func key(_ code: UInt16, down: Bool) {
        if down { keys.insert(code) } else { keys.remove(code) }
    }

    public mutating func button(_ code: UInt16, down: Bool) {
        if down { buttons.insert(code) } else { buttons.remove(code) }
    }

    public mutating func role(_ role: ScrollRole, down: Bool) {
        let n = max(0, (roles[role] ?? 0) + (down ? 1 : -1))
        roles[role] = n == 0 ? nil : n
    }

    public mutating func releaseAll() {
        keys = []
        buttons = []
        roles = [:]
    }

    func holds(_ hotkey: ScrollHotkey?) -> Bool {
        guard let hotkey else { return false }
        switch hotkey.kind {
        case .keyboard: return keys.contains(hotkey.code)
        case .mouse: return buttons.contains(hotkey.code)
        }
    }

    public func isActive(_ role: ScrollRole, in settings: ScrollSettings) -> Bool {
        if roles[role] != nil { return true }
        switch role {
        case .dash: return holds(settings.dash)
        case .toggle: return holds(settings.toggle)
        case .block: return holds(settings.block)
        }
    }
}
