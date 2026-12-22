import AppKit
import Carbon.HIToolbox

/// Les noms affichés des touches et des boutons, en pastilles: d'abord les touches de
/// modification (⌃⌥⇧⌘ fn), puis la touche ou le bouton.
public enum ButtonKeyNames {
    public static func components(of trigger: ButtonTrigger) -> [String] {
        let main = trigger.kind == .mouse ? mouseName(trigger.code) : keyName(trigger.code)
        let mods = modifierSymbols(UInt64(trigger.modifiers))
        return mods.isEmpty ? [main] : [mods, main]
    }

    public static func components(of shortcut: ButtonShortcut) -> [String] {
        components(of: ButtonTrigger(kind: shortcut.kind, code: shortcut.code, modifiers: UInt(shortcut.modifiers)))
    }

    public static func modifierSymbols(_ flags: UInt64) -> String {
        var s = ""
        if flags & CGEventFlags.maskSecondaryFn.rawValue != 0 { s += "fn" }
        if flags & CGEventFlags.maskControl.rawValue != 0 { s += "⌃" }
        if flags & CGEventFlags.maskAlternate.rawValue != 0 { s += "⌥" }
        if flags & CGEventFlags.maskShift.rawValue != 0 { s += "⇧" }
        if flags & CGEventFlags.maskCommand.rawValue != 0 { s += "⌘" }
        return s
    }

    public static func mouseName(_ button: UInt16) -> String {
        switch button {
        case 0: "🖱 " + tr("Gauche", "Left")
        case 1: "🖱 " + tr("Droit", "Right")
        case 2: "🖱 " + tr("Milieu", "Middle")
        case 3: "🖱 " + tr("Précédent", "Back")
        case 4: "🖱 " + tr("Suivant", "Forward")
        default: "🖱 \(button)"
        }
    }

    private static let special: [Int: String] = [
        kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: tr("Espace", "Space"), kVK_Delete: "⌫",
        kVK_Escape: "⎋", kVK_ForwardDelete: "⌦", kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞",
        kVK_PageDown: "⇟", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_DownArrow: "↓", kVK_UpArrow: "↑",
        kVK_ANSI_KeypadEnter: "⌤", kVK_ANSI_KeypadClear: "⌧", kVK_Help: "?⃝",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7",
        kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13",
        kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19",
        kVK_F20: "F20", kVK_Command: "⌘", kVK_RightCommand: "⌘", kVK_Shift: "⇧", kVK_RightShift: "⇧",
        kVK_Option: "⌥", kVK_RightOption: "⌥", kVK_Control: "⌃", kVK_RightControl: "⌃", kVK_Function: "fn",
        kVK_CapsLock: "⇪",
    ]

    /// Le nom d'une touche: un symbole pour les touches spéciales, sinon le caractère de la
    /// disposition de clavier en cours.
    public static func keyName(_ code: UInt16) -> String {
        if let name = special[Int(code)] { return name }
        if let typed = character(code) { return typed.uppercased() }
        return tr("Touche \(code)", "Key \(code)")
    }

    /// Le nom d'une touche seule (touches de défilement): une touche de modification garde son mot.
    public static func soloKeyName(_ code: UInt16) -> String {
        let words: [Int: String] = [
            kVK_Command: tr("Commande", "Command"), kVK_RightCommand: tr("Commande", "Command"),
            kVK_Shift: tr("Maj", "Shift"), kVK_RightShift: tr("Maj", "Shift"),
            kVK_Option: "Option", kVK_RightOption: "Option",
            kVK_Control: tr("Contrôle", "Control"), kVK_RightControl: tr("Contrôle", "Control"),
            kVK_CapsLock: tr("Verr. maj", "Caps Lock"),
        ]
        guard let word = words[Int(code)] else { return keyName(code) }
        return keyName(code) + " " + word
    }

    private static func character(_ code: UInt16) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var dead: UInt32 = 0
        var length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { buffer -> OSStatus in
            guard let layout = buffer.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return -1 }
            return UCKeyTranslate(layout, code, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                  OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, chars.count, &length, &chars)
        }
        guard status == noErr, length > 0 else { return nil }
        let s = String(utf16CodeUnits: chars, count: length).trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? nil : s
    }
}

/// Une image de pastilles (« ⇧⌘ » + « K »), pour un menu.
@MainActor
public enum KeyBadges {
    public static func image(_ components: [String], leading symbol: String? = nil) -> NSImage {
        let font = NSFont.systemFont(ofSize: 11, weight: .medium)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor]
        let plus = NSAttributedString(string: "+", attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor])
        let height: CGFloat = 18
        let lead = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
        var width: CGFloat = lead == nil ? 0 : 24
        let texts = components.map { NSAttributedString(string: $0, attributes: attrs) }
        for (i, t) in texts.enumerated() { width += t.size().width + 12 + (i > 0 ? plus.size().width + 8 : 0) }
        let image = NSImage(size: NSSize(width: ceil(width), height: height), flipped: false) { _ in
            var x: CGFloat = 0
            if let lead {
                lead.withSymbolConfiguration(.init(pointSize: 12, weight: .regular))?
                    .draw(in: NSRect(x: 0, y: 3, width: 18, height: 12))
                x = 24
            }
            for (i, t) in texts.enumerated() {
                if i > 0 {
                    plus.draw(at: NSPoint(x: x + 4, y: (height - plus.size().height) / 2))
                    x += plus.size().width + 8
                }
                let w = t.size().width + 12
                NSColor.quaternaryLabelColor.setFill()
                NSBezierPath(roundedRect: NSRect(x: x, y: 0, width: w, height: height), xRadius: 4, yRadius: 4).fill()
                t.draw(at: NSPoint(x: x + 6, y: (height - t.size().height) / 2))
                x += w
            }
            return true
        }
        return image
    }
}

/// Nom et icône de la cible d'« Ouvrir… ».
@MainActor
public enum OpenTargetInfo {
    public static func exists(_ target: OpenTarget) -> Bool {
        FileManager.default.fileExists(atPath: target.path)
            || target.bundleID.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) } != nil
    }

    public static func title(_ target: OpenTarget) -> String {
        let name = FileManager.default.displayName(atPath: target.path)
        let shown = target.kind == .application && name.hasSuffix(".app") ? String(name.dropLast(4)) : name
        return exists(target) ? shown : "\(shown) " + tr("(introuvable)", "(missing)")
    }

    public static func icon(_ target: OpenTarget) -> NSImage {
        if FileManager.default.fileExists(atPath: target.path) { return NSWorkspace.shared.icon(forFile: target.path) }
        if let url = target.bundleID.flatMap({ NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSImage(systemSymbolName: "questionmark.square.dashed", accessibilityDescription: nil) ?? NSImage()
    }
}
