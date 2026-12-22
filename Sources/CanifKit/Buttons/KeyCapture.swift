import AppKit
import Observation

/// Enregistre une seule touche ou un seul bouton de souris (touches de défilement): une touche
/// ordinaire, une touche de modification seule (au relâchement, si rien d'autre n'a été pressé)
/// ou un bouton de souris autre que gauche et droit. Échap annule.
@MainActor
@Observable
public final class KeyCapture {
    public struct Result: Equatable, Sendable {
        public var isMouse: Bool
        public var code: UInt16
    }

    public private(set) var isActive = false
    @ObservationIgnored private let engine: ButtonEngine
    @ObservationIgnored private var done: ((Result?) -> Void)?
    @ObservationIgnored private var pendingModifier: UInt16?

    public init(engine: ButtonEngine = .shared) {
        self.engine = engine
    }

    public func start(_ done: @escaping (Result?) -> Void) {
        finish(nil)
        self.done = done
        isActive = true
        engine.beginListening()
        engine.recorder = { [weak self] press, down in
            guard let self else { return false }
            if down {
                if press.kind == .keyboard && press.code == 53 { self.finish(nil) }
                else { self.finish(Result(isMouse: press.kind == .mouse, code: press.code)) }
            }
            return true
        }
        engine.modifierRecorder = { [weak self] code, flags in
            guard let self else { return }
            let mask = CGEventFlags(rawValue: CGEventFlags.maskShift.rawValue | CGEventFlags.maskControl.rawValue
                | CGEventFlags.maskAlternate.rawValue | CGEventFlags.maskCommand.rawValue | CGEventFlags.maskSecondaryFn.rawValue)
            if flags.intersection(mask).isEmpty {
                if let pending = self.pendingModifier { self.finish(Result(isMouse: false, code: pending)) }
            } else if self.pendingModifier == nil {
                self.pendingModifier = code
            }
        }
    }

    public func cancel() { finish(nil) }

    private func finish(_ result: Result?) {
        guard isActive else { return }
        isActive = false
        pendingModifier = nil
        engine.recorder = nil
        engine.modifierRecorder = nil
        engine.endListening()
        let done = done
        self.done = nil
        done?(result)
    }
}
