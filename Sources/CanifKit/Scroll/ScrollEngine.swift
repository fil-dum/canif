import AppKit
import QuartzCore

/// Le défilement de canif: intercepte les crans de molette, les oriente et les lisse, puis envoie des
/// événements continus à chaque image de l'écran. Le trackpad et le défilement continu passent tels quels.
@MainActor
public final class ScrollEngine {
    public static let shared = ScrollEngine(store: .shared)

    private let store: ScrollStore
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var hotkeys = ScrollHotkeys()
    private lazy var frames = ScrollFrames()
    /// Réglages du dernier cran lissé: la touche de bascule s'y lit pendant le mouvement.
    private var lastSettings: ScrollSettings?
    /// Identifiant des événements envoyés par canif.
    nonisolated static let marker: Int64 = 0x63_61_6E_69_66 // « canif »

    public init(store: ScrollStore) {
        self.store = store
    }

    public var isRunning: Bool { tap != nil }

    /// Appelé à chaque cran de molette, avant son traitement: les boutons liés à un rôle de
    /// défilement savent ainsi qu'ils ont servi (pas de clic rejoué au relâchement).
    public var onWheel: (() -> Void)?

    @discardableResult
    public func start() -> Bool {
        guard tap == nil else { return true }
        let types: [CGEventType] = [.scrollWheel, .flagsChanged, .keyDown, .keyUp, .otherMouseDown, .otherMouseUp]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: mask, callback: scrollCallback, userInfo: refcon)
        else { return false }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        return true
    }

    public func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        frames.stop()
        lastSettings = nil
        hotkeys.releaseAll()
    }

    /// Après un changement des touches: la bascule s'applique aussi à ce qui reste à envoyer.
    private func hotkeysChanged() {
        guard let lastSettings else { return }
        frames.setSwap(hotkeys.isActive(.toggle, in: lastSettings))
    }

    /// Une liaison de bouton « défilement » tenue ou relâchée.
    public func setRole(_ role: ScrollRole, down: Bool) {
        hotkeys.role(role, down: down)
        hotkeysChanged()
    }

    /// Un bouton venu d'ailleurs (Logitech) choisi comme touche de défilement. Vrai s'il en est une
    /// pour l'app sous le pointeur, défilement en marche (sinon le bouton garde son clic).
    @discardableResult
    public func externalButton(_ code: UInt16, down: Bool) -> Bool {
        var used = false
        if isRunning, let event = CGEvent(source: nil),
           let s = store.effectiveSettings(for: ScrollTarget.app(for: event)) {
            used = [s.dash, s.toggle, s.block].contains(ScrollHotkey(.mouse, code))
        }
        hotkeys.button(code, down: down)
        hotkeysChanged()
        return used
    }

    // MARK: Événements

    fileprivate func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            hotkeys.releaseAll()
            hotkeysChanged()
            return pass
        case .flagsChanged:
            hotkeys.flagsChanged(key: UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode)),
                                 flags: event.flags)
            hotkeysChanged()
            return pass
        case .keyDown, .keyUp:
            if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                hotkeys.key(UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode)), down: type == .keyDown)
                hotkeysChanged()
            }
            return pass
        case .otherMouseDown, .otherMouseUp:
            hotkeys.button(UInt16(truncatingIfNeeded: event.getIntegerValueField(.mouseEventButtonNumber)),
                           down: type == .otherMouseDown)
            hotkeysChanged()
            return pass
        case .scrollWheel:
            return scroll(event) ? nil : pass
        default:
            return pass
        }
    }

    /// Vrai si le cran est pris en charge (l'événement d'origine ne passe pas tel quel).
    private func scroll(_ event: CGEvent) -> Bool {
        guard event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0,
              event.getIntegerValueField(.eventSourceUserData) != Self.marker else { return false }
        onWheel?()
        let app = ScrollTarget.app(for: event)
        guard var settings = store.effectiveSettings(for: app) else { return false }
        if let id = app?.bundleIdentifier, ScrollTarget.forcesTrackpad(bundleIdentifier: id) {
            settings.smoothSimTrackpad = true
        }
        let input = WheelDeltas(event)
        let decision = ScrollRules.decide(input, settings: settings, hotkeys: hotkeys)
        guard let smoothed = decision.smoothed else {
            decision.oriented.write(to: event)
            return false
        }
        let template = event.copy() ?? event
        decision.oriented.write(to: template)
        // La bascule s'applique à la sortie (mesuré: la relâcher en plein mouvement envoie le reste sur
        // l'autre axe). Le mouvement garde donc les axes physiques.
        let swap = hotkeys.isActive(.toggle, in: settings)
        lastSettings = settings
        let screen = NSScreen.screens.first { $0.frame.contains(ScrollTarget.cocoaPoint(event.location)) } ?? NSScreen.main
        frames.notch(vertical: swap ? smoothed.horizontal : smoothed.vertical,
                     horizontal: swap ? smoothed.vertical : smoothed.horizontal,
                     settings: settings, normalizesTiming: store.normalizeTiming,
                     template: template, swapAxes: swap, screen: screen)
        if let passed = decision.passed {
            passed.write(to: event)
            return false
        }
        return true
    }
}

private func scrollCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                            refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let engine = Unmanaged<ScrollEngine>.fromOpaque(refcon).takeUnretainedValue()
    return MainActor.assumeIsolated { engine.handle(type: type, event: event) }
}

extension WheelDeltas {
    init(_ e: CGEvent) {
        self.init(
            lines: (Int(e.getIntegerValueField(.scrollWheelEventDeltaAxis1)), Int(e.getIntegerValueField(.scrollWheelEventDeltaAxis2))),
            fixed: (e.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1), e.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2)),
            points: (Int(e.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)), Int(e.getIntegerValueField(.scrollWheelEventPointDeltaAxis2))))
    }

    func write(to e: CGEvent) {
        e.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: Int64(lines.vertical))
        e.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: Int64(lines.horizontal))
        e.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: fixed.vertical)
        e.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: fixed.horizontal)
        guard !pointsFromLines else { return }
        e.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(points.vertical))
        e.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(points.horizontal))
    }
}
