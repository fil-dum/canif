import Foundation

/// Les deltas d'un cran de molette, par axe (vertical, horizontal).
public struct WheelDeltas: Equatable, Sendable {
    public var lines: (vertical: Int, horizontal: Int)
    public var fixed: (vertical: Double, horizontal: Double)
    public var points: (vertical: Int, horizontal: Int)
    /// Axes échangés: en écrivant l'événement, les points sont laissés à Quartz, qui les recalcule
    /// d'après les lignes (mesuré sur la référence: 8 points par ligne au lieu des 10 du cran).
    public var pointsFromLines = false

    public init(lines: (Int, Int), fixed: (Double, Double), points: (Int, Int)) {
        self.lines = lines
        self.fixed = fixed
        self.points = points
    }

    public static func == (a: WheelDeltas, b: WheelDeltas) -> Bool {
        a.lines == b.lines && a.fixed == b.fixed && a.points == b.points
    }

    /// Échange les axes (touche de bascule).
    func swapped() -> WheelDeltas {
        var d = WheelDeltas(lines: (lines.horizontal, lines.vertical), fixed: (fixed.horizontal, fixed.vertical),
                            points: (points.horizontal, points.vertical))
        d.pointsFromLines = true
        return d
    }

    func reversed(vertical: Bool, horizontal: Bool) -> WheelDeltas {
        var d = self
        if vertical { d.lines.vertical.negate(); d.fixed.vertical.negate(); d.points.vertical.negate() }
        if horizontal { d.lines.horizontal.negate(); d.fixed.horizontal.negate(); d.points.horizontal.negate() }
        return d
    }

    func keeping(vertical: Bool, horizontal: Bool) -> WheelDeltas {
        var d = self
        if !vertical { d.lines.vertical = 0; d.fixed.vertical = 0; d.points.vertical = 0 }
        if !horizontal { d.lines.horizontal = 0; d.fixed.horizontal = 0; d.points.horizontal = 0 }
        return d
    }

    func moves(vertical: Bool) -> Bool {
        vertical ? (lines.vertical != 0 || points.vertical != 0 || fixed.vertical != 0)
                 : (lines.horizontal != 0 || points.horizontal != 0 || fixed.horizontal != 0)
    }

    /// Sens d'un axe: -1 ou 1.
    func direction(vertical: Bool) -> Double {
        let value = vertical ? (fixed.vertical != 0 ? fixed.vertical : Double(points.vertical + lines.vertical))
                             : (fixed.horizontal != 0 ? fixed.horizontal : Double(points.horizontal + lines.horizontal))
        return value < 0 ? -1 : 1
    }

    var isEmpty: Bool { lines == (0, 0) && fixed == (0, 0) && points == (0, 0) }
}

/// Ce que devient un cran de molette.
public struct WheelDecision: Equatable, Sendable {
    /// Les deltas que garde l'événement d'origine (axes non lissés); nil: l'événement ne passe pas.
    public var passed: WheelDeltas?
    /// Les deltas orientés de l'événement (gabarit des événements lissés).
    public var oriented: WheelDeltas
    /// Distances lissées à ajouter, par axe; nil: aucun axe lissé.
    public var smoothed: (vertical: Double, horizontal: Double)?

    public static func == (a: WheelDecision, b: WheelDecision) -> Bool {
        a.passed == b.passed && a.oriented == b.oriented
            && a.smoothed?.vertical == b.smoothed?.vertical && a.smoothed?.horizontal == b.smoothed?.horizontal
    }
}

/// Les règles mesurées sur la référence: bascule, inversion, blocage, accélération et distance d'un cran.
public enum ScrollRules {
    /// Facteur de la touche d'accélération (mesuré: ×5).
    public static let dashFactor = 5.0

    public static func decide(_ input: WheelDeltas, settings s: ScrollSettings, hotkeys: ScrollHotkeys) -> WheelDecision {
        var d = input
        // Bascule: un cran vertical devient horizontal, et l'inverse.
        if hotkeys.isActive(.toggle, in: s) { d = d.swapped() }
        d = d.reversed(vertical: s.reverses(vertical: true), horizontal: s.reverses(vertical: false))
        let block = hotkeys.isActive(.block, in: s)
        let smoothV = !block && s.smooths(vertical: true) && d.moves(vertical: true)
        let smoothH = !block && s.smooths(vertical: false) && d.moves(vertical: false)
        guard smoothV || smoothH else { return WheelDecision(passed: d, oriented: d, smoothed: nil) }
        let factor = s.speed * (hotkeys.isActive(.dash, in: s) ? dashFactor : 1)
        func distance(vertical: Bool) -> Double {
            let sign: Double = d.direction(vertical: vertical)
            let points = Double(abs(vertical ? d.points.vertical : d.points.horizontal))
            return sign * max(s.step, points) * factor
        }
        let rest = d.keeping(vertical: !smoothV, horizontal: !smoothH)
        return WheelDecision(
            passed: rest.isEmpty ? nil : rest,
            oriented: d,
            smoothed: (smoothV ? distance(vertical: true) : 0, smoothH ? distance(vertical: false) : 0))
    }
}
