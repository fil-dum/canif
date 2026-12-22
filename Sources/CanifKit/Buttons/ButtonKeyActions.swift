import AppKit
import Carbon.HIToolbox

/// Les actions de la liste qui envoient un raccourci clavier: une touche et ses touches de
/// modification. Envoyées d'un coup à l'appui (appui puis relâchement), comme mesuré sur la référence.
public enum ButtonKeyActions {
    public struct Key: Equatable, Sendable {
        public var code: UInt16
        public var flags: UInt64

        init(_ code: Int, _ mods: CGEventFlags = []) {
            self.code = UInt16(code)
            self.flags = mods.rawValue
        }
    }

    private static let cmd = CGEventFlags.maskCommand
    private static let shift = CGEventFlags.maskShift
    private static let opt = CGEventFlags.maskAlternate
    private static let ctrl = CGEventFlags.maskControl

    /// Les raccourcis que macOS laisse choisir (Réglages Système › Clavier › Raccourcis): leur
    /// numéro dans `com.apple.symbolichotkeys`. canif suit le choix de l'utilisateur.
    static let symbolicHotKey: [ButtonActionID: Int] = [
        .moveSpaceLeft: 79, .moveSpaceRight: 81, .spotlight: 64, .nextWindow: 27,
        .screenshot: 28, .screenshotSelection: 30, .screenshotAndRecording: 184,
    ]

    /// Le raccourci par défaut de chaque action clavier.
    static let defaults: [ButtonActionID: Key] = [
        // Touches de fonction (codes des touches du rang du haut des claviers Apple)
        .missionControl: Key(160), .appExpose: Key(131), .spotlightSys: Key(177), .dictation: Key(176),
        .doNotDisturb: Key(178), .showDesktop: Key(kVK_F11), .escapeKey: Key(kVK_Escape),
        .moveSpaceLeft: Key(kVK_LeftArrow, ctrl), .moveSpaceRight: Key(kVK_RightArrow, ctrl),
        // Apps et fenêtres
        .switchApp: Key(kVK_Tab, cmd), .switchAppReverse: Key(kVK_Tab, [cmd, shift]),
        .minimizeWindow: Key(kVK_ANSI_M, cmd), .hideApplication: Key(kVK_ANSI_H, cmd),
        .hideOthers: Key(kVK_ANSI_H, [cmd, opt]), .nextWindow: Key(kVK_ANSI_Grave, cmd),
        .closeWindow: Key(kVK_ANSI_W, cmd), .closeAllWindows: Key(kVK_ANSI_W, [cmd, opt]),
        .quitApp: Key(kVK_ANSI_Q, cmd),
        // Édition (mesuré)
        .copy: Key(kVK_ANSI_C, cmd), .paste: Key(kVK_ANSI_V, cmd), .cut: Key(kVK_ANSI_X, cmd),
        .undo: Key(kVK_ANSI_Z, cmd), .redo: Key(kVK_ANSI_Z, [cmd, shift]), .selectAll: Key(kVK_ANSI_A, cmd),
        .find: Key(kVK_ANSI_F, cmd), .bold: Key(kVK_ANSI_B, cmd), .italic: Key(kVK_ANSI_I, cmd),
        .underline: Key(kVK_ANSI_U, cmd),
        // Finder
        .newFinderWindow: Key(kVK_ANSI_N, cmd), .moveToTrash: Key(kVK_Delete, cmd),
        .emptyTrash: Key(kVK_Delete, [cmd, shift]), .duplicateFile: Key(kVK_ANSI_D, cmd),
        .getInfo: Key(kVK_ANSI_I, cmd), .newFolder: Key(kVK_ANSI_N, [cmd, shift]),
        .goToFolder: Key(kVK_ANSI_G, [cmd, shift]), .viewAsIcons: Key(kVK_ANSI_1, cmd),
        .viewAsList: Key(kVK_ANSI_2, cmd), .viewAsColumns: Key(kVK_ANSI_3, cmd), .viewAsGallery: Key(kVK_ANSI_4, cmd),
        // Système
        .spotlight: Key(kVK_Space, cmd), .characterViewer: Key(kVK_Space, [cmd, ctrl]),
        .forceQuit: Key(kVK_Escape, [cmd, opt]), .lockScreen: Key(kVK_ANSI_Q, [cmd, ctrl]),
        .logout: Key(kVK_ANSI_Q, [cmd, shift]),
        // Captures d'écran
        .screenshot: Key(kVK_ANSI_3, [cmd, shift]), .screenshotSelection: Key(kVK_ANSI_4, [cmd, shift]),
        .screenshotAndRecording: Key(kVK_ANSI_5, [cmd, shift]),
        // Navigation (mesuré)
        .navigateBack: Key(kVK_LeftArrow, cmd), .navigateForward: Key(kVK_RightArrow, cmd),
        .previousTab: Key(kVK_LeftArrow, [cmd, shift]), .nextTab: Key(kVK_RightArrow, [cmd, shift]),
        .switchTabLeft: Key(kVK_LeftArrow, [cmd, opt]), .switchTabRight: Key(kVK_RightArrow, [cmd, opt]),
        // Accessibilité (gardées dans les réglages, absentes du menu)
        .invertColors: Key(kVK_ANSI_8, [cmd, opt, ctrl]), .zoomIn: Key(kVK_ANSI_Equal, [cmd, opt]),
        .zoomOut: Key(kVK_ANSI_Minus, [cmd, opt]),
    ]

    /// Le raccourci d'une action, ou nil si l'action n'en envoie pas.
    public static func key(for id: ButtonActionID) -> Key? {
        guard symbolicHotKey[id] != nil else { return defaults[id] }
        return key(for: id, symbolicHotKeys: currentSymbolicHotKeys())
    }

    public static func key(for id: ButtonActionID, symbolicHotKeys: [String: Any]?) -> Key? {
        if let number = symbolicHotKey[id], let chosen = chosenKey(number, in: symbolicHotKeys) { return chosen }
        return defaults[id]
    }

    /// Le raccourci choisi dans Réglages Système, s'il est activé.
    static func chosenKey(_ number: Int, in hotKeys: [String: Any]?) -> Key? {
        guard let entry = hotKeys?[String(number)] as? [String: Any],
              (entry["enabled"] as? Bool) ?? (entry["enabled"] as? Int).map({ $0 != 0 }) ?? false,
              let value = entry["value"] as? [String: Any],
              let parameters = value["parameters"] as? [Int], parameters.count >= 3,
              parameters[1] >= 0, parameters[1] < 0xFFFF else { return nil }
        var key = Key(parameters[1])
        key.flags = UInt64(parameters[2]) & UInt64(ButtonTrigger.modifierMask)
        return key
    }

    public static func currentSymbolicHotKeys() -> [String: Any]? {
        UserDefaults(suiteName: "com.apple.symbolichotkeys")?.dictionary(forKey: "AppleSymbolicHotKeys")
    }
}
