import Foundation

/// Un événement de défilement à envoyer, et les gestes de trackpad qui le précèdent.
public struct ScrollEmission: Equatable, Sendable {
    /// Geste de trackpad: `begin`/`end` ouvrent et ferment le geste; les autres le mettent à jour avec
    /// leur phase (peut commencer, commencé, changé avec les pixels de l'image, fini).
    public enum Gesture: Equatable, Sendable { case mayBegin, begin, began, changed, ended, end }

    public var vertical = 0
    public var horizontal = 0
    /// Phase du défilement (champ de phase de macOS): 0, 1 début, 2 suite, 4 fin.
    public var phase = 0
    /// Phase de l'élan: 0, 1 début, 2 suite, 3 fin.
    public var momentum = 0
    /// Gestes de trackpad envoyés juste avant, dans l'ordre (mode « trackpad simulé » seulement).
    public var gestures: [Gesture] = []

    public init(vertical: Int = 0, horizontal: Int = 0, phase: Int = 0, momentum: Int = 0, gestures: [Gesture] = []) {
        self.vertical = vertical
        self.horizontal = horizontal
        self.phase = phase
        self.momentum = momentum
        self.gestures = gestures
    }

    public var isMove: Bool { vertical != 0 || horizontal != 0 }
}

/// Un défilement en cours: deux axes lissés et le découpage en « contact » puis « élan » observé sur la
/// référence. Le contact dure jusqu'à 0,18 s après le dernier cran; l'élan finit 0,315 s après le dernier
/// mouvement. Sans trackpad simulé, seuls le début et la fin du contact se signalent, par un événement
/// sans déplacement; avec, chaque événement porte sa phase et des gestes de trackpad l'accompagnent.
public struct ScrollMotion: Sendable {
    public static let contactHold = 0.18
    public static let momentumHold = 0.315

    enum Stage: Sendable { case idle, contact, momentum }

    public var simulatesTrackpad = false
    /// Base de temps: pas d'image fixe (faux) ou pas réel ramené à 60 Hz (« Uniformiser »).
    public var normalizesTiming = false
    public private(set) var vertical: ScrollAnimator
    public private(set) var horizontal: ScrollAnimator
    var stage = Stage.idle
    var lastNotch = 0.0
    var lastMove = 0.0
    var lastFrame: Double?
    /// Part tronquée gardée pour l'image suivante (« Uniformiser » seulement).
    var carry = (vertical: 0.0, horizontal: 0.0)

    public init(duration: Double) {
        vertical = ScrollAnimator(duration: duration)
        horizontal = ScrollAnimator(duration: duration)
    }

    public var isFinished: Bool { stage == .idle }

    /// Un cran: distances déjà orientées. Renvoie les événements à envoyer tout de suite (début du contact).
    public mutating func notch(vertical dv: Double, horizontal dh: Double, duration: Double, deadZone: Double,
                               at time: Double) -> [ScrollEmission] {
        var out: [ScrollEmission] = []
        switch stage {
        case .idle:
            out.append(began())
        case .momentum:
            out.append(ScrollEmission(momentum: simulatesTrackpad ? 3 : 0))
            out.append(began())
        case .contact:
            break
        }
        stage = .contact
        lastNotch = time
        lastMove = time
        let follow = ScrollAnimator.follow(forDuration: duration)
        vertical.follow = follow
        horizontal.follow = follow
        vertical.deadZone = deadZone
        horizontal.deadZone = deadZone
        vertical.add(dv)
        horizontal.add(dh)
        return out
    }

    private func began() -> ScrollEmission {
        simulatesTrackpad ? ScrollEmission(phase: 1, gestures: [.mayBegin, .begin, .began]) : ScrollEmission()
    }

    /// Une image de l'écran: les événements à envoyer.
    public mutating func frame(at time: Double) -> [ScrollEmission] {
        guard stage != .idle else { return [] }
        let elapsed = lastFrame.map { time - $0 } ?? 1.0 / 120
        lastFrame = time
        var dv: Int, dh: Int
        if normalizesTiming {
            let scale = max(elapsed, 0) * 60
            let v = vertical.advance(scale: scale) + carry.vertical
            let h = horizontal.advance(scale: scale) + carry.horizontal
            dv = Int(v); dh = Int(h)
            carry = (v - Double(dv), h - Double(dh))
        } else {
            dv = vertical.step()
            dh = horizontal.step()
        }
        if dv != 0 || dh != 0 { lastMove = time }
        var out: [ScrollEmission] = []
        switch stage {
        case .contact:
            if time - lastNotch >= Self.contactHold {
                stage = .momentum
                if simulatesTrackpad {
                    out.append(ScrollEmission(phase: 4, gestures: [.ended, .end]))
                    out.append(ScrollEmission(vertical: dv, horizontal: dh, momentum: 1))
                } else {
                    out.append(ScrollEmission())
                    if dv != 0 || dh != 0 { out.append(ScrollEmission(vertical: dv, horizontal: dh)) }
                }
            } else if dv != 0 || dh != 0 || normalizesTiming {
                out.append(ScrollEmission(vertical: dv, horizontal: dh, phase: simulatesTrackpad ? 2 : 0,
                                          gestures: simulatesTrackpad ? [.changed] : []))
            }
        case .momentum:
            if dv != 0 || dh != 0 || (normalizesTiming && !(vertical.isIdle && horizontal.isIdle)) {
                out.append(ScrollEmission(vertical: dv, horizontal: dh, momentum: simulatesTrackpad ? 2 : 0))
            } else if time - lastMove >= Self.momentumHold {
                if simulatesTrackpad { out.append(ScrollEmission(momentum: 3)) }
                finish()
            }
        case .idle:
            break
        }
        return out
    }

    /// Plus d'image utile: tout est à moins d'un pixel et l'élan est fini.
    mutating func finish() {
        stage = .idle
        vertical.reset()
        horizontal.reset()
        lastFrame = nil
        carry = (0, 0)
    }
}
