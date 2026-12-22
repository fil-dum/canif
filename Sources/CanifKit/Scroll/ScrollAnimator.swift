import Foundation

/// Le lissage d'un axe, image par image. Modèle tiré des mesures de la référence (voir
/// `docs/defilement.md`): chaque cran ajoute sa distance à une cible; une première position suit la
/// cible, une seconde suit la première; l'écart de la seconde d'une image à l'autre est envoyé, tronqué
/// au pixel, s'il atteint la zone morte. Ce qui n'est pas envoyé est perdu.
public struct ScrollAnimator: Sendable {
    /// Part de l'écart rattrapée à chaque image par la position qui suit la cible (dépend de la durée).
    public var follow: Double
    /// Part de l'écart rattrapée à chaque image par la position envoyée (constante mesurée).
    public static let settle = 0.23
    /// En dessous, une image n'envoie rien (réglage caché, 1 par défaut).
    public var deadZone = 1.0

    private(set) var target = 0.0
    private(set) var lead = 0.0
    private(set) var position = 0.0

    public init(duration: Double) {
        follow = Self.follow(forDuration: duration)
    }

    /// Tout est à moins d'un pixel de la cible.
    public var isIdle: Bool { abs(target - position) < 1 && abs(target - lead) < 1 }

    public mutating func add(_ distance: Double) {
        // Un cran dans l'autre sens efface ce que la première position n'avait pas encore rattrapé
        // (mesuré: aller-retour, image pour image).
        if distance * (target - position) < 0 {
            target = lead
        }
        target += distance
    }

    /// Avance d'une image; renvoie le déplacement à envoyer (0: rien).
    public mutating func step() -> Int {
        let moved = advance(scale: 1)
        return abs(moved) >= max(deadZone, 1) ? Int(moved) : 0
    }

    /// Avance de `scale` images (fraction permise) et renvoie le déplacement exact, non tronqué.
    public mutating func advance(scale: Double) -> Double {
        if scale == 1 {
            lead += (target - lead) * follow
        } else {
            lead = target - (target - lead) * pow(1 - follow, scale)
        }
        let before = position
        if scale == 1 {
            position += (lead - position) * Self.settle
        } else {
            position = lead - (lead - position) * pow(1 - Self.settle, scale)
        }
        return position - before
    }

    public mutating func reset() {
        target = 0
        lead = 0
        position = 0
    }

    /// Part rattrapée par image selon la durée réglée (1 à 5), relevée sur la référence à 120 Hz,
    /// interpolée en ligne droite entre deux mesures.
    public static func follow(forDuration duration: Double) -> Double {
        let d = min(max(duration, durationTable.first!.0), durationTable.last!.0)
        guard let i = durationTable.firstIndex(where: { $0.0 >= d }), i > 0 else { return durationTable[0].1 }
        let (d0, f0) = durationTable[i - 1], (d1, f1) = durationTable[i]
        return f0 + (f1 - f0) * (d - d0) / (d1 - d0)
    }

    /// (durée, part par image), mesurés un par un sur la référence (pas 100, vitesse 2,7).
    static let durationTable: [(Double, Double)] = [
        (1.00, 0.561), (1.25, 0.505), (1.50, 0.461), (1.75, 0.421), (2.00, 0.380), (2.25, 0.3417),
        (2.50, 0.307), (2.75, 0.272), (3.00, 0.240), (3.25, 0.2085), (3.50, 0.180), (3.75, 0.1505),
        (4.00, 0.123), (4.25, 0.096), (4.35, 0.085), (4.50, 0.070), (4.75, 0.0442), (5.00, 0.019),
    ]
}
