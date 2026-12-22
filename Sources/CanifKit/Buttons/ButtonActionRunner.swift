import AppKit

/// Une action en cours: ce qu'il faut faire au relâchement.
public struct ButtonRun: Sendable {
    public var action: ButtonAction
    public var press: ButtonPress
    /// Le raccourci envoyé à l'appui, à relâcher.
    var heldShortcut: ButtonShortcut?
    /// La touche de modification tenue (action « Touches de modification »).
    var heldModifier: ButtonActionID?
    /// Rôle de défilement: ce que le bouton a fait pendant qu'il était tenu.
    var scrollUse: ScrollUse = .none

    /// Un bouton de défilement tenu: rien (son clic est rejoué au relâchement), un glissement, ou la
    /// molette (le relâchement d'origine passe alors).
    public enum ScrollUse: Sendable { case none, dragged, wheeled }

    init(action: ButtonAction, press: ButtonPress) {
        self.action = action
        self.press = press
    }
}

extension ButtonRun {
    /// Une action qui part d'un coup à l'appui (« Ouvrir… », raccourci de la liste): rien à relâcher.
    var isOneShot: Bool {
        switch action {
        case .open: true
        case .named(let id): !id.isLogitech && ![.scroll, .mouseButtons, .modifierKeys].contains(id.group)
        default: false
        }
    }

    var isScrollRole: Bool {
        if case .named(let id) = action { return id.group == .scroll }
        return false
    }
}

/// Lance les actions des liaisons. Les événements envoyés partent de l'état du système (comme une
/// vraie touche ou un vrai bouton), marqués pour que canif ne les reprenne pas.
@MainActor
public final class ButtonActionRunner {
    /// Identifiant des événements envoyés par canif (le même que le défilement).
    nonisolated public static let marker: Int64 = 0x63_61_6E_69_66 // « canif »

    /// Rôle de défilement tenu ou relâché par un bouton.
    public var scrollRole: ((ButtonActionID, _ down: Bool) -> Void)?
    /// Action d'une souris Logitech, laissée au code Logitech.
    public var logitech: ((ButtonActionID, _ down: Bool) -> Void)?

    /// Où partent les événements (les tests les gardent).
    public var send: (CGEvent) -> Void = { $0.post(tap: .cghidEventTap) }
    /// Position du pointeur au moment de l'envoi.
    public var pointer: () -> CGPoint? = { CGEvent(source: nil)?.location }

    public init() {}

    func begin(_ action: ButtonAction, press: ButtonPress) -> ButtonRun {
        var run = ButtonRun(action: action, press: press)
        switch action {
        case .none:
            break
        case .shortcut(let shortcut):
            post(shortcut, down: true)
            run.heldShortcut = shortcut
        case .named(let id):
            beginNamed(id, run: &run)
        case .open(let target):
            Task { @MainActor in ButtonOpener.open(target) }
        }
        return run
    }

    /// Vrai si le relâchement d'origine doit passer (rôle de défilement après la molette).
    @discardableResult
    func end(_ run: ButtonRun) -> Bool {
        if let shortcut = run.heldShortcut { post(shortcut, down: false) }
        if let modifier = run.heldModifier { postModifier(modifier, down: false) }
        // Une touche du clavier liée à une action d'un coup: son relâchement passe (mesuré).
        if run.isOneShot && run.press.kind == .keyboard { return true }
        guard case .named(let id) = run.action else { return false }
        endNamed(id, run: run)
        // Un bouton de souris Logitech détourné n'a pas de clic à rejouer.
        guard id.group == .scroll, run.press.kind == .mouse, run.press.code < 32 else { return false }
        switch run.scrollUse {
        case .none:
            // Un simple clic: le bouton d'origine est rejoué, appui et relâchement (mesuré).
            let click = ButtonShortcut(kind: .mouse, code: run.press.code, modifiers: 0)
            post(click, down: true)
            post(click, down: false)
            return false
        case .dragged: return false
        case .wheeled: return true
        }
    }

    // MARK: Actions de la liste

    private func beginNamed(_ id: ButtonActionID, run: inout ButtonRun) {
        if id.isLogitech { logitech?(id, true); return }
        switch id.group {
        case .scroll: scrollRole?(id, true)
        case .modifierKeys:
            postModifier(id, down: true)
            run.heldModifier = id
        case .mouseButtons:
            // Un bouton de souris est tenu tant que le déclencheur l'est (mesuré).
            let shortcut = ButtonShortcut(kind: .mouse, code: id.mouseButton, modifiers: 0)
            post(shortcut, down: true)
            run.heldShortcut = shortcut
        default:
            if id == .shutdownDialog {
                // Hors de l'écoute: la fenêtre ne doit pas la bloquer.
                Task { @MainActor in ButtonOpener.showShutdownDialog() }
                return
            }
            // Un raccourci de la liste part d'un coup à l'appui; le relâchement ne fait rien.
            guard let key = ButtonKeyActions.key(for: id) else { return }
            postKey(key.code, down: true, flags: key.flags)
            postKey(key.code, down: false, flags: nil)
        }
    }

    private func endNamed(_ id: ButtonActionID, run: ButtonRun) {
        if id.isLogitech { logitech?(id, false); return }
        switch id.group {
        case .scroll: scrollRole?(id, false)
        default: break
        }
    }

    // MARK: Envoi

    /// Envoie une touche ou un bouton de souris, avec exactement les touches de modification du raccourci.
    func post(_ shortcut: ButtonShortcut, down: Bool) {
        switch shortcut.kind {
        case .keyboard:
            postKey(shortcut.code, down: down, flags: shortcut.modifiers)
        case .mouse:
            postMouse(button: shortcut.code, down: down, flags: shortcut.modifiers)
        }
    }

    /// `flags` nil: les touches de modification que le système tient à ce moment.
    func postKey(_ code: UInt16, down: Bool, flags: UInt64?) {
        let source = CGEventSource(stateID: .hidSystemState)
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { return }
        if let flags { event.flags = CGEventFlags(rawValue: flags) }
        event.setIntegerValueField(.eventSourceUserData, value: Self.marker)
        send(event)
    }

    /// Une touche de modification seule: celles que le système tient, plus ou moins celle-ci.
    func postModifier(_ id: ButtonActionID, down: Bool) {
        let (code, mask): (UInt16, CGEventFlags) = switch id {
        case .modifierShift: (56, .maskShift)
        case .modifierOption: (58, .maskAlternate)
        case .modifierControl: (59, .maskControl)
        case .modifierCommand: (55, .maskCommand)
        default: (63, .maskSecondaryFn)
        }
        let source = CGEventSource(stateID: .hidSystemState)
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { return }
        event.type = .flagsChanged
        let held = CGEventSource.flagsState(.hidSystemState).intersection(Self.modifierFlags)
        event.flags = down ? held.union(mask) : held.subtracting(mask)
        event.setIntegerValueField(.eventSourceUserData, value: Self.marker)
        send(event)
    }

    nonisolated static let modifierFlags: CGEventFlags = [.maskShift, .maskControl, .maskAlternate, .maskCommand, .maskSecondaryFn]

    /// Un bouton de souris, toujours là où se trouve le pointeur au moment de l'envoi: un événement
    /// de souris ramène le pointeur à sa position.
    func postMouse(button: UInt16, down: Bool, flags: UInt64) {
        let source = CGEventSource(stateID: .hidSystemState)
        guard let at = pointer() else { return }
        let type: CGEventType = switch button {
        case 0: down ? .leftMouseDown : .leftMouseUp
        case 1: down ? .rightMouseDown : .rightMouseUp
        default: down ? .otherMouseDown : .otherMouseUp
        }
        guard let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: at,
                                  mouseButton: CGMouseButton(rawValue: UInt32(button)) ?? .center) else { return }
        event.setIntegerValueField(.mouseEventButtonNumber, value: Int64(button))
        // Mesuré: 1 à l'appui, 0 au relâchement, sans compte de double-clic.
        event.setIntegerValueField(.mouseEventClickState, value: down ? 1 : 0)
        event.flags = CGEventFlags(rawValue: flags)
        event.setIntegerValueField(.eventSourceUserData, value: Self.marker)
        send(event)
    }
}

/// L'action « Ouvrir… »: lance une app, un script ou ouvre un fichier, une fois à l'appui.
enum ButtonOpener {
    /// La fenêtre « Voulez-vous éteindre l'ordinateur? » de macOS.
    @MainActor static func showShutdownDialog() {
        NSAppleScript(source: "tell application \"loginwindow\" to «event aevtrsdn»")?.executeAndReturnError(nil)
    }

    @MainActor static func open(_ target: OpenTarget) {
        let url = URL(fileURLWithPath: target.path)
        switch target.kind {
        case .script:
            let process = Process()
            process.executableURL = url
            process.arguments = splitArguments(target.arguments)
            process.currentDirectoryURL = URL(fileURLWithPath: "/")
            try? process.run()
        case .application:
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.arguments = splitArguments(target.arguments)
            let app = target.bundleID.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
            NSWorkspace.shared.openApplication(at: FileManager.default.fileExists(atPath: target.path) ? url : (app ?? url),
                                               configuration: configuration)
        case .file:
            NSWorkspace.shared.open(url)
        }
    }

    /// Découpe les arguments tapés: les espaces séparent, les guillemets doubles regroupent
    /// (mesuré: `un "deux trois" 'quatre'` donne `un`, `deux trois`, `'quatre'`).
    /// Mesuré: les espaces séparent, les guillemets doubles regroupent, la barre oblique inverse
    /// garde le caractère suivant tel quel, les guillemets simples restent des caractères, et un
    /// argument vide (« "" ») disparaît.
    static func splitArguments(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        var inQuotes = false
        var escaped = false
        for c in text {
            if escaped {
                current.append(c)
                escaped = false
            } else if c == "\\" {
                escaped = true
            } else if c == "\"" {
                inQuotes.toggle()
            } else if c.isWhitespace && !inQuotes {
                if !current.isEmpty { result.append(current) }
                current = ""
            } else {
                current.append(c)
            }
        }
        if escaped { current.append("\\") }
        if !current.isEmpty { result.append(current) }
        return result
    }
}
