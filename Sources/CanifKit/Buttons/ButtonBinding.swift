import CoreGraphics
import Foundation

/// Ce qui déclenche une liaison: une touche du clavier ou un bouton de souris, avec les touches de
/// modification tenues au même moment. Les noms des champs sont ceux des liaisons déjà enregistrées
/// dans les préférences de canif (clé `buttonBindings`): elles passent telles quelles.
public struct ButtonTrigger: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case keyboard
        case mouse
    }

    /// Limite à un appareil (souris Logitech): fabricant et modèle, nil pour « tous ».
    public struct DeviceFilter: Codable, Hashable, Sendable {
        public var vendorId: UInt16?
        public var productId: UInt16?

        public init(vendorId: UInt16?, productId: UInt16?) {
            self.vendorId = vendorId
            self.productId = productId
        }

        public func matches(vendorId: UInt16?, productId: UInt16?) -> Bool {
            if let wanted = self.vendorId, wanted != vendorId { return false }
            if let wanted = self.productId, wanted != productId { return false }
            return true
        }
    }

    public var kind: Kind
    /// Code de touche (clavier) ou numéro de bouton (souris: 2 molette, 3 précédent, 4 suivant…).
    public var code: UInt16
    /// Drapeaux de modification (⇧ ⌃ ⌥ ⌘ fn), comme dans `CGEventFlags`.
    public var modifiers: UInt
    public var deviceFilter: DeviceFilter?

    public init(kind: Kind, code: UInt16, modifiers: UInt = 0, deviceFilter: DeviceFilter? = nil) {
        self.kind = kind
        self.code = code
        self.modifiers = modifiers
        self.deviceFilter = deviceFilter
    }

    enum CodingKeys: String, CodingKey {
        case kind = "type"
        case code, modifiers, deviceFilter
    }

    /// Seules les quatre touches de modification et fn comptent pour comparer un déclencheur.
    public static let modifierMask: UInt = UInt(
        CGEventFlags.maskShift.rawValue | CGEventFlags.maskControl.rawValue
            | CGEventFlags.maskAlternate.rawValue | CGEventFlags.maskCommand.rawValue
            | CGEventFlags.maskSecondaryFn.rawValue)

    public var relevantModifiers: UInt { modifiers & Self.modifierMask }
}

/// Un raccourci à envoyer: une touche ou un bouton de souris, avec ses touches de modification.
public struct ButtonShortcut: Hashable, Sendable {
    public var kind: ButtonTrigger.Kind
    public var code: UInt16
    public var modifiers: UInt64

    public init(kind: ButtonTrigger.Kind, code: UInt16, modifiers: UInt64) {
        self.kind = kind
        self.code = code
        self.modifiers = modifiers
    }

    private static let prefix = "custom::"
    private static let mousePrefix = "custom::mouse:"

    /// Forme stockée: `custom::<touche>:<drapeaux>` ou `custom::mouse:<bouton>:<drapeaux>`.
    public var storedName: String {
        switch kind {
        case .keyboard: "\(Self.prefix)\(code):\(modifiers)"
        case .mouse: "\(Self.mousePrefix)\(code):\(modifiers)"
        }
    }

    public init?(storedName: String) {
        let kind: ButtonTrigger.Kind
        let rest: Substring
        if storedName.hasPrefix(Self.mousePrefix) {
            kind = .mouse
            rest = storedName.dropFirst(Self.mousePrefix.count)
        } else if storedName.hasPrefix(Self.prefix) {
            kind = .keyboard
            rest = storedName.dropFirst(Self.prefix.count)
        } else {
            return nil
        }
        let parts = rest.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let code = UInt16(parts[0]), let flags = UInt64(parts[1]) else { return nil }
        self.init(kind: kind, code: code, modifiers: flags)
    }
}

/// La cible de l'action « Ouvrir… »: une app, un script ou un fichier, avec des arguments.
public struct OpenTarget: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case application
        case script
        case file
    }

    public var path: String
    public var bundleID: String?
    /// Arguments tels que tapés (séparés comme dans un terminal), pour une app ou un script.
    public var arguments: String
    public var kind: Kind

    public init(path: String, bundleID: String? = nil, arguments: String = "", kind: Kind) {
        self.path = path
        self.bundleID = bundleID
        self.arguments = arguments
        self.kind = kind
    }

    /// La cible d'un fichier choisi: une app (paquet .app), un script (fichier exécutable) ou un fichier.
    public init(pickedURL url: URL, arguments: String = "") {
        let path = url.path
        if url.pathExtension == "app" {
            self.init(path: path, bundleID: Bundle(url: url)?.bundleIdentifier, arguments: arguments, kind: .application)
        } else if FileManager.default.isExecutableFile(atPath: path) {
            self.init(path: path, arguments: arguments, kind: .script)
        } else {
            self.init(path: path, kind: .file)
        }
    }

    public var takesArguments: Bool { kind != .file }

    enum CodingKeys: String, CodingKey {
        case path, bundleID, arguments, kind
        case isApplication
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        path = try c.decode(String.self, forKey: .path)
        bundleID = try c.decodeIfPresent(String.self, forKey: .bundleID)
        arguments = try c.decodeIfPresent(String.self, forKey: .arguments) ?? ""
        if let kind = try c.decodeIfPresent(Kind.self, forKey: .kind) {
            self.kind = kind
        } else {
            // Liaisons plus anciennes: seulement « est une app ».
            let isApp = try c.decodeIfPresent(Bool.self, forKey: .isApplication) ?? path.hasSuffix(".app")
            kind = isApp ? .application : .file
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(path, forKey: .path)
        try c.encodeIfPresent(bundleID, forKey: .bundleID)
        try c.encode(arguments, forKey: .arguments)
        try c.encode(kind, forKey: .kind)
    }
}

/// Une liaison: un déclencheur et l'action qu'il lance.
public struct ButtonBinding: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var trigger: ButtonTrigger
    /// Nom stocké de l'action: identifiant d'une action de la liste, raccourci (`custom::…`),
    /// « openTarget », ou vide tant qu'aucune action n'est choisie.
    public var actionName: String
    public var isEnabled: Bool
    public var createdAt: Date
    public var openTarget: OpenTarget?

    public static let openTargetName = "openTarget"

    public init(id: UUID = UUID(), trigger: ButtonTrigger, actionName: String = "", isEnabled: Bool = true,
                createdAt: Date = Date(), openTarget: OpenTarget? = nil) {
        self.id = id
        self.trigger = trigger
        self.actionName = actionName
        self.isEnabled = isEnabled
        self.createdAt = createdAt
        self.openTarget = openTarget
    }

    enum CodingKeys: String, CodingKey {
        case id
        case trigger = "triggerEvent"
        case actionName = "systemShortcutName"
        case isEnabled, createdAt, openTarget
    }

    /// L'action à lancer, lue dans le nom stocké.
    public var action: ButtonAction {
        if actionName == Self.openTargetName {
            return openTarget.map(ButtonAction.open) ?? .none
        }
        if let shortcut = ButtonShortcut(storedName: actionName) { return .shortcut(shortcut) }
        if let known = ButtonActionID(storedName: actionName) { return .named(known) }
        return .none
    }
}

/// Ce que fait une liaison.
public enum ButtonAction: Hashable, Sendable {
    case none
    case named(ButtonActionID)
    case shortcut(ButtonShortcut)
    case open(OpenTarget)
}
