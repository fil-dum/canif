import AppKit

/// Les boutons de canif: un bouton de souris ou une touche liée lance son action à l'appui et la
/// termine au relâchement; l'appui et le relâchement d'origine ne passent pas.
@MainActor
public final class ButtonEngine {
    public static let shared = ButtonEngine(store: .shared)

    private let store: ButtonStore
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var bindings: [ButtonBinding] = []
    /// Les appuis en cours, jusqu'à leur relâchement.
    private var running: [ButtonPress.Key: ButtonRun] = [:]
    public let runner: ButtonActionRunner

    /// Pendant un enregistrement: reçoit les appuis au lieu des liaisons. Vrai si l'appui est pris.
    public var recorder: ((ButtonPress, _ down: Bool) -> Bool)? {
        didSet { if (recorder == nil) != (oldValue == nil) { onRecordingChange?(recorder != nil) } }
    }
    /// Pendant un enregistrement: les touches de modification (code de la touche, drapeaux).
    public var modifierRecorder: ((UInt16, CGEventFlags) -> Void)?
    /// Un enregistrement commence ou finit (le code Logitech détourne alors tous les boutons).
    public var onRecordingChange: ((Bool) -> Void)?

    public init(store: ButtonStore, runner: ButtonActionRunner? = nil) {
        self.store = store
        self.runner = runner ?? ButtonActionRunner()
    }

    public var isRunning: Bool { tap != nil }
    /// Faux: l'écoute ne sert qu'aux enregistrements (module Boutons arrêté).
    public var usesBindings = false {
        didSet { if !usesBindings { releaseAll() } }
    }

    /// Un enregistrement a besoin de l'écoute, même module arrêté.
    private var listeners = 0

    public func beginListening() {
        listeners += 1
        if !isRunning { start() }
    }

    public func endListening() {
        listeners = max(0, listeners - 1)
        if listeners == 0 && !usesBindings { stop() }
    }

    /// Relit les liaisons (après un changement dans la page Boutons).
    public func reload() {
        bindings = store.bindings.filter(\.isEnabled)
    }

    @discardableResult
    public func start() -> Bool {
        guard tap == nil else { return true }
        reload()
        let types: [CGEventType] = [.otherMouseDown, .otherMouseUp, .otherMouseDragged, .keyDown, .keyUp, .flagsChanged]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: mask, callback: buttonCallback, userInfo: refcon)
        else { return false }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        return true
    }

    /// Le module s'arrête: l'écoute reste seulement si un enregistrement en a besoin.
    public func stopBindings() {
        usesBindings = false
        if listeners == 0 { stop() }
    }

    public func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        releaseAll()
    }

    /// Termine toutes les actions tenues (rien ne reste appuyé). Un rôle de défilement abandonné
    /// ne rejoue pas de clic.
    public func releaseAll() {
        let runs = running.values
        running = [:]
        for var run in runs {
            if run.isScrollRole { run.scrollUse = .dragged }
            runner.end(run)
        }
    }

    // MARK: Appuis

    /// Un appui ou un relâchement. Vrai s'il est pris (l'événement d'origine ne passe pas).
    @discardableResult
    public func handle(_ press: ButtonPress, down: Bool, isRepeat: Bool = false) -> Bool {
        // Le relâchement d'une action en cours la termine, même pendant un enregistrement.
        if !down, let run = running.removeValue(forKey: press.key) { return !runner.end(run) }
        if let recorder, recorder(press, down) { return true }
        if down {
            if let run = running[press.key] {
                if isRepeat {
                    // Touche qui se répète: l'action est terminée puis relancée, quelle qu'elle soit
                    // (mesuré: raccourcis, touches de modification, ⌘C, « Ouvrir… »).
                    var ended = run
                    if ended.isScrollRole { ended.scrollUse = .dragged }
                    runner.end(ended)
                    running[press.key] = runner.begin(run.action, press: run.press)
                    return true
                }
                // Un nouvel appui sans relâchement (perdu): l'action en cours se termine d'abord.
                running[press.key] = nil
                var lost = run
                if lost.isScrollRole { lost.scrollUse = .dragged }
                runner.end(lost)
            }
            guard usesBindings, let binding = ButtonMatcher.binding(for: press, in: bindings) else { return false }
            // Une action Logitech ne vaut que pour un bouton Logitech (le code Logitech l'exécute).
            if case .named(let id) = binding.action, id.isLogitech { return false }
            running[press.key] = runner.begin(binding.action, press: press)
            return true
        }
        return false
    }

    // MARK: Rôles de défilement

    /// Un cran de molette: les boutons de défilement tenus ont servi (pas de clic rejoué). Un bouton
    /// déjà relâché sans que le relâchement soit arrivé est relâché ici.
    public func wheelMoved() {
        for (key, run) in running where run.isScrollRole {
            // Seuls les boutons ordinaires ont un état dans le système (pas ceux des souris Logitech).
            if key.kind == .mouse, key.code < 32, !buttonIsDown(key.code) {
                running[key] = nil
                var lost = run
                lost.scrollUse = .dragged
                runner.end(lost)
            } else {
                running[key]?.scrollUse = .wheeled
            }
        }
    }

    /// Le bouton est-il enfoncé (état du système)?
    public var buttonIsDown: (UInt16) -> Bool = { code in
        CGEventSource.buttonState(.hidSystemState, button: CGMouseButton(rawValue: UInt32(code)) ?? .center)
    }

    private func dragged(button: UInt16) {
        let key = ButtonPress.Key(kind: .mouse, code: button)
        if running[key]?.isScrollRole == true, running[key]?.scrollUse == ButtonRun.ScrollUse.none {
            running[key]?.scrollUse = .dragged
        }
    }

    /// L'action Logitech (« logi… ») qui répond à l'appui, que le code Logitech exécute lui-même.
    public func logitechAction(for press: ButtonPress) -> ButtonActionID? {
        guard usesBindings, recorder == nil, let binding = ButtonMatcher.binding(for: press, in: bindings),
              case .named(let id) = binding.action, id.isLogitech else { return nil }
        return id
    }

    fileprivate func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // Coupée par le système: des relâchements ont pu se perdre, rien ne doit rester tenu.
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            releaseAll()
            return pass
        case .otherMouseDragged:
            dragged(button: UInt16(truncatingIfNeeded: event.getIntegerValueField(.mouseEventButtonNumber)))
            return pass
        case .flagsChanged:
            guard event.getIntegerValueField(.eventSourceUserData) != ButtonActionRunner.marker else { return pass }
            modifierRecorder?(UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode)), event.flags)
            return pass
        case .otherMouseDown, .otherMouseUp, .keyDown, .keyUp:
            guard event.getIntegerValueField(.eventSourceUserData) != ButtonActionRunner.marker else { return pass }
            let isMouse = type == .otherMouseDown || type == .otherMouseUp
            let code = isMouse ? event.getIntegerValueField(.mouseEventButtonNumber)
                : event.getIntegerValueField(.keyboardEventKeycode)
            let press = ButtonPress(kind: isMouse ? .mouse : .keyboard, code: UInt16(truncatingIfNeeded: code),
                                    modifiers: event.flags.rawValue)
            let down = type == .otherMouseDown || type == .keyDown
            let isRepeat = !isMouse && event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            return handle(press, down: down, isRepeat: isRepeat) ? nil : pass
        default:
            return pass
        }
    }
}

private func buttonCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                            refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let engine = Unmanaged<ButtonEngine>.fromOpaque(refcon).takeUnretainedValue()
    return MainActor.assumeIsolated { engine.handle(type: type, event: event) }
}
