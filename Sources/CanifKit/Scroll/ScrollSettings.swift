import Foundation

/// Une touche de défilement: une touche du clavier ou un bouton de souris (accélération, bascule, blocage).
public struct ScrollHotkey: Hashable, Sendable {
    public enum Kind: String, Sendable { case keyboard, mouse }
    public var kind: Kind
    /// Code de touche du clavier (kVK) ou numéro de bouton de souris; les boutons Logitech ont leurs propres codes.
    public var code: UInt16

    public init(_ kind: Kind, _ code: UInt16) {
        self.kind = kind
        self.code = code
    }

    public static func keyboard(_ code: UInt16) -> ScrollHotkey { ScrollHotkey(.keyboard, code) }

    /// Forme stockée: `{"code":55,"type":"keyboard"}`.
    var stored: [String: Any] { ["code": Int(code), "type": kind.rawValue] }

    init?(stored: Any?) {
        guard let dict = stored as? [String: Any], let code = (dict["code"] as? NSNumber)?.intValue,
              let kind = Kind(rawValue: dict["type"] as? String ?? "") else { return nil }
        self.init(kind, UInt16(clamping: code))
    }
}

/// Les réglages de défilement d'une cible: le global, ou une app qui n'hérite pas.
public struct ScrollSettings: Equatable, Sendable {
    public var smooth = true
    public var smoothVertical = true
    public var smoothHorizontal = true
    public var smoothSimTrackpad = false
    public var reverse = true
    public var reverseVertical = true
    public var reverseHorizontal = true
    public var dash: ScrollHotkey? = .keyboard(KeyCodes.optionLeft)
    public var toggle: ScrollHotkey? = .keyboard(KeyCodes.shiftLeft)
    public var block: ScrollHotkey? = .keyboard(KeyCodes.commandLeft)
    /// Distance minimale d'un cran.
    public var step = 33.6
    /// Accélération sur les longues pages.
    public var speed = 2.7
    /// Durée de l'animation.
    public var duration = 4.35
    /// Zone morte: stockée, absente de l'interface.
    public var deadZone = 1.0

    public init() {}

    public static let defaults = ScrollSettings()
    public static let stepRange: ClosedRange<Double> = 1...100
    public static let speedRange: ClosedRange<Double> = 1...10
    public static let durationRange: ClosedRange<Double> = 1...5

    /// Le lissage vaut-il pour cet axe (vertical: `true`)?
    public func smooths(vertical: Bool) -> Bool { smooth && (vertical ? smoothVertical : smoothHorizontal) }
    public func reverses(vertical: Bool) -> Bool { reverse && (vertical ? reverseVertical : reverseHorizontal) }
}

/// Codes de touches utilisés par les réglages.
public enum KeyCodes {
    public static let commandLeft: UInt16 = 55
    public static let shiftLeft: UInt16 = 56
    public static let optionLeft: UInt16 = 58
    public static let controlLeft: UInt16 = 59
    public static let commandRight: UInt16 = 54
    public static let shiftRight: UInt16 = 60
    public static let optionRight: UInt16 = 61
    public static let controlRight: UInt16 = 62
    public static let function: UInt16 = 63
}
