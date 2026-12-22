import CoreGraphics
import Foundation

/// Un appui reçu: bouton de souris ou touche du clavier, avec les touches de modification tenues.
public struct ButtonPress: Hashable, Sendable {
    public var kind: ButtonTrigger.Kind
    public var code: UInt16
    public var modifiers: UInt64
    /// Fabricant et modèle de l'appareil, quand on les connaît (souris Logitech).
    public var vendorId: UInt16?
    public var productId: UInt16?

    public init(kind: ButtonTrigger.Kind, code: UInt16, modifiers: UInt64 = 0, vendorId: UInt16? = nil, productId: UInt16? = nil) {
        self.kind = kind
        self.code = code
        self.modifiers = modifiers
        self.vendorId = vendorId
        self.productId = productId
    }

    /// Ce qui identifie l'appui jusqu'à son relâchement.
    public var key: Key { Key(kind: kind, code: code) }

    public struct Key: Hashable, Sendable {
        public var kind: ButtonTrigger.Kind
        public var code: UInt16
    }
}

/// Choisit la liaison d'un appui (mesuré, voir `docs/boutons.md`).
public enum ButtonMatcher {
    /// La liaison activée qui répond à l'appui, ou nil.
    /// - Un déclencheur répond si ses touches de modification sont toutes tenues (d'autres peuvent
    ///   l'être aussi): sans touche de modification, il répond toujours.
    /// - Entre plusieurs liaisons du même bouton, celle qui demande le plus de touches passe d'abord.
    public static func binding(for press: ButtonPress, in bindings: [ButtonBinding]) -> ButtonBinding? {
        let held = UInt(press.modifiers) & ButtonTrigger.modifierMask
        let candidates = bindings.filter { b in
            b.isEnabled && b.trigger.kind == press.kind && b.trigger.code == press.code
                && b.trigger.relevantModifiers & held == b.trigger.relevantModifiers
                && (b.trigger.deviceFilter?.matches(vendorId: press.vendorId, productId: press.productId) ?? true)
                && b.action != .none
        }
        return candidates.max { $0.trigger.relevantModifiers.nonzeroBitCount < $1.trigger.relevantModifiers.nonzeroBitCount }
    }
}
