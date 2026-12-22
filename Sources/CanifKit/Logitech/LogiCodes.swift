import Foundation

/// Le code d'un bouton Logitech dans les liaisons (`buttonBindings`).
/// Huit contrôles courants ont un code fixe de 1000 à 1007; les autres valent 2000 + leur
/// identifiant de contrôle (CID) HID++. Les boutons ordinaires restent sous 1000.
public enum LogiCodes {
    private static let fixed: [(cid: UInt16, code: UInt16)] = [
        (0x00C3, 1000), (0x00C4, 1001), (0x00D7, 1002),
        (0x0050, 1003), (0x0051, 1004), (0x0052, 1005), (0x0053, 1006), (0x0056, 1007),
    ]
    static let offset: UInt16 = 2000

    public static func code(forCID cid: UInt16) -> UInt16 {
        if let match = fixed.first(where: { $0.cid == cid }) { return match.code }
        return offset &+ cid
    }

    public static func cid(forCode code: UInt16) -> UInt16? {
        if let match = fixed.first(where: { $0.code == code }) { return match.cid }
        return code >= offset ? code - offset : nil
    }

    public static func isLogitech(_ code: UInt16) -> Bool { code >= 1000 }

    /// Le bouton de souris standard qui a le même sens (milieu, précédent, suivant), s'il y en a un.
    /// Les deux boutons principaux n'en ont pas: canif ne les détourne jamais.
    public static func nativeButton(forCode code: UInt16) -> UInt16? {
        switch cid(forCode: code) {
        case 0x0052: 2
        case 0x0053: 3
        case 0x0056: 4
        default: nil
        }
    }

    /// Le nom d'un bouton Logitech, en français ou en anglais.
    public static func name(forCode code: UInt16) -> String {
        guard let cid = cid(forCode: code) else { return "Logitech \(code)" }
        if let name = names[cid] { return tr(name.fr, name.en) }
        return tr("Bouton Logitech \(hex(cid))", "Logitech button \(hex(cid))")
    }

    static func hex(_ cid: UInt16) -> String { String(format: "0x%04X", cid) }

    /// Les contrôles qu'on trouve sur les souris et les claviers Logitech récents.
    private static let names: [UInt16: (fr: String, en: String)] = [
        0x0050: ("Clic gauche", "Left click"),
        0x0051: ("Clic droit", "Right click"),
        0x0052: ("Clic du milieu", "Middle click"),
        0x0053: ("Précédent", "Back"),
        0x0056: ("Suivant", "Forward"),
        0x005B: ("Molette inclinée à gauche", "Wheel tilt left"),
        0x005D: ("Molette inclinée à droite", "Wheel tilt right"),
        0x00C3: ("Bouton de gestes", "Gesture button"),
        0x00C4: ("Bouton de la molette", "Wheel mode button"),
        0x00D7: ("Geste virtuel", "Virtual gesture"),
        0x00D0: ("Bouton de gestes", "Gesture button"),
        0x00D1: ("Appareil 1", "Device 1"),
        0x00D2: ("Appareil 2", "Device 2"),
        0x00D3: ("Appareil 3", "Device 3"),
        0x00E0: ("Mission Control", "Mission Control"),
        0x00ED: ("Sensibilité", "Sensitivity"),
        0x00FD: ("Sensibilité", "Sensitivity"),
        0x0108: ("Emoji", "Emoji"),
        0x0003: ("Son coupé", "Mute"),
        0x0005: ("Piste suivante", "Next track"),
        0x0006: ("Piste précédente", "Previous track"),
        0x000A: ("Calculette", "Calculator"),
        0x006E: ("Bureau", "Desktop"),
        0x006F: ("Verrouiller l'écran", "Lock screen"),
    ]
}
