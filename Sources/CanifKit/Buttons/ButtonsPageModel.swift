import AppKit
import Observation

/// L'état de la page Boutons: la liste des liaisons et l'enregistrement d'un déclencheur.
@MainActor
@Observable
public final class ButtonsPageModel {
    public static let shared = ButtonsPageModel(store: .shared, engine: .shared)

    public enum RecordingHint: Equatable, Sendable {
        /// Déclencheur déjà dans la liste.
        case duplicate
        /// Une touche seule: il faut d'abord une touche de modification.
        case modifierFirst
    }

    public let store: ButtonStore
    @ObservationIgnored private let engine: ButtonEngine

    public private(set) var isRecording = false
    public private(set) var hint: RecordingHint?
    /// Les touches de modification tenues pendant l'enregistrement (aperçu).
    public private(set) var heldModifiers: UInt64 = 0
    /// La ligne mise en évidence (doublon ou ligne qui vient d'être ajoutée).
    public private(set) var highlightedID: UUID?

    @ObservationIgnored private var flagsMonitor: Any?
    @ObservationIgnored private var highlightTask: Task<Void, Never>?

    public init(store: ButtonStore, engine: ButtonEngine) {
        self.store = store
        self.engine = engine
    }

    public var bindings: [ButtonBinding] { store.bindings }

    // MARK: Liste

    public func remove(_ id: UUID) { store.remove(id) }

    public func setAction(_ name: String, for id: UUID) {
        guard var b = store.binding(id) else { return }
        b.actionName = name
        if name != ButtonBinding.openTargetName { b.openTarget = nil }
        store.update(b)
    }

    public func setOpenTarget(_ target: OpenTarget, for id: UUID) {
        guard var b = store.binding(id) else { return }
        b.actionName = ButtonBinding.openTargetName
        b.openTarget = target
        store.update(b)
    }

    public func setEnabled(_ enabled: Bool, for id: UUID) {
        guard var b = store.binding(id) else { return }
        b.isEnabled = enabled
        store.update(b)
    }

    /// Remplace le bouton d'une liaison par son équivalent standard (souris Logitech).
    public func useNativeButton(for id: UUID) {
        guard var b = store.binding(id), let native = nativeButton?(b.trigger.code) else { return }
        b.trigger = ButtonTrigger(kind: .mouse, code: native, modifiers: b.trigger.modifiers)
        store.update(b)
    }

    /// Le bouton standard qui répond comme un bouton Logitech (fourni par le code Logitech).
    @ObservationIgnored public var nativeButton: ((UInt16) -> UInt16?)?

    // MARK: Raccourci à envoyer

    /// Capte le prochain appui (touche avec ses touches de modification, ou bouton de souris)
    /// sans lancer de liaison, jusqu'à `endCapture`.
    public func beginCapture(_ received: @escaping (ButtonShortcut) -> Void) {
        guard !isCapturing, !isRecording else { return }
        isCapturing = true
        engine.beginListening()
        engine.recorder = { press, down in
            if down {
                let mods = press.modifiers & UInt64(ButtonTrigger.modifierMask)
                received(ButtonShortcut(kind: press.kind, code: press.code, modifiers: mods))
            }
            return true
        }
    }

    @ObservationIgnored private var isCapturing = false

    public func endCapture() {
        guard isCapturing else { return }
        isCapturing = false
        engine.recorder = nil
        engine.endListening()
    }

    // MARK: Enregistrement

    public func startRecording() {
        guard !isRecording, !isCapturing else { return }
        isRecording = true
        hint = nil
        heldModifiers = UInt64(NSEvent.modifierFlags.rawValue) & UInt64(ButtonTrigger.modifierMask)
        engine.beginListening()
        engine.recorder = { [weak self] press, down in
            self?.recorded(press, down: down) ?? false
        }
        flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.heldModifiers = UInt64(event.modifierFlags.rawValue) & UInt64(ButtonTrigger.modifierMask)
            return event
        }
    }

    public func stopRecording() {
        guard isRecording else { return }
        isRecording = false
        hint = nil
        engine.recorder = nil
        engine.endListening()
        if let flagsMonitor { NSEvent.removeMonitor(flagsMonitor) }
        flagsMonitor = nil
    }

    /// Un appui pendant l'enregistrement. Vrai: l'appui est pris (il ne lance rien d'autre).
    private func recorded(_ press: ButtonPress, down: Bool) -> Bool {
        guard down else { return true }
        if press.kind == .keyboard && press.code == 53 && press.modifiers & UInt64(ButtonTrigger.modifierMask) == 0 {
            stopRecording() // Échap annule
            return true
        }
        let mods = UInt(press.modifiers) & ButtonTrigger.modifierMask
        if press.kind == .keyboard && mods == 0 && !Self.standsAlone(press.code) {
            hint = .modifierFirst
            return true
        }
        let trigger = ButtonTrigger(kind: press.kind, code: press.code, modifiers: mods)
        if let existing = store.bindings.first(where: { $0.trigger.kind == trigger.kind && $0.trigger.code == trigger.code
            && $0.trigger.relevantModifiers == trigger.relevantModifiers }) {
            hint = .duplicate
            highlight(existing.id)
            return true
        }
        let binding = ButtonBinding(trigger: trigger)
        store.add(binding)
        stopRecording()
        highlight(binding.id)
        return true
    }

    /// Touches enregistrables sans touche de modification: les touches de fonction.
    static func standsAlone(_ code: UInt16) -> Bool {
        [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90].contains(code)
    }

    private func highlight(_ id: UUID) {
        highlightedID = id
        highlightTask?.cancel()
        highlightTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            self?.highlightedID = nil
        }
    }
}
