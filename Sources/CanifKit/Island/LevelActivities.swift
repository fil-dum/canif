import IslandKit
import SwiftUI

/// Le niveau montré par l'île pendant qu'on règle le volume ou la luminosité.
@MainActor
@Observable
public final class LevelDisplay {
    public var value: CGFloat
    public var symbol: String

    public init(value: CGFloat = 0, symbol: String = "speaker.fill") {
        self.value = value
        self.symbol = symbol
    }

    /// Un symbole à gauche, la barre à droite; aucun libellé.
    public func activity(id: String) -> IslandActivity {
        IslandActivity(id: id, wings: .tight(37, 91)) {
            LevelSymbol(display: self)
        } trailing: {
            LevelBar(display: self)
        }
    }

    /// Le haut-parleur suit le niveau: barré à 0, puis une onde de plus par quart, jusqu'à trois comme
    /// sur la touche du clavier. Un appareil connu garde
    /// son symbole.
    public static func volumeSymbol(_ value: Float, muted: Bool, device: String?) -> String {
        if let device { return device }
        if muted || value < 0.01 { return "speaker.slash.fill" }
        return switch value {
        case ...0.26: "speaker.fill"
        case ...0.51: "speaker.wave.1.fill"
        case ...0.76: "speaker.wave.2.fill"
        default: "speaker.wave.3.fill"
        }
    }
}

private struct LevelSymbol: View {
    let display: LevelDisplay
    var body: some View {
        // Tous les haut-parleurs ont la même clé: entre eux, seules les ondes et le trait changent.
        let symbol = display.symbol
        IslandSwap(SpeakerSymbol(symbol) == nil ? symbol : "speaker") { _ in
            if let speaker = SpeakerSymbol(symbol) {
                speaker
            } else {
                IslandSymbol(symbol, size: symbol.hasPrefix("airpods") ? 14 : 13)
            }
        }
    }
}

/// Le haut-parleur: le corps ne bouge pas, une onde apparaît ou s'efface en fondu
/// (0,1 s), et le trait du muet se dessine par-dessus. Un remplacement de symbole de macOS ferait
/// disparaître le corps, puis le ramènerait un point plus loin.
struct SpeakerSymbol: View {
    let waves: Int
    let slashed: Bool
    var size: CGFloat = 13

    /// nil pour un autre symbole que le haut-parleur.
    init?(_ symbol: String, size: CGFloat = 13) {
        switch symbol {
        case "speaker.slash.fill": (waves, slashed) = (0, true)
        case "speaker.fill": (waves, slashed) = (0, false)
        case "speaker.wave.1.fill": (waves, slashed) = (1, false)
        case "speaker.wave.2.fill": (waves, slashed) = (2, false)
        case "speaker.wave.3.fill": (waves, slashed) = (3, false)
        default: return nil
        }
        self.size = size
    }

    /// Relevé sur le symbole d'Apple, en fraction de la taille: rayon, demi-angle, trait.
    private static let arcs: [(radius: CGFloat, angle: Double, line: CGFloat)] = [
        (0.331, 33.9, 0.1), (0.583, 32.5, 0.106), (0.823, 32.8, 0.108),
    ]

    var body: some View {
        IslandSymbol("speaker.fill", size: size)
            .overlay { slash(Self.gap).opacity(slashed ? 1 : 0).blendMode(.destinationOut) }
            .compositingGroup()
            .overlay { slash(Self.slash).opacity(slashed ? 0.65 : 0) }
            .overlay(alignment: .leading) {
                ZStack {
                    ForEach(0..<3, id: \.self) { index in
                        let arc = Self.arcs[index]
                        WaveArc(radius: arc.radius * size, angle: arc.angle, line: arc.line * size, progress: 1)
                            .fill(.white)
                            .opacity(index < waves && !slashed ? 1 : 0)
                            .animation(.easeInOut(duration: 0.1), value: waves)
                    }
                }
                // Le centre des arcs, depuis le bord gauche du symbole.
                .frame(width: 2 * size, height: 2 * size)
                .offset(x: (0.679 - 1) * size)
            }
            .animation(.easeInOut(duration: 0.19), value: slashed)
            .frame(width: 1.715 * size, alignment: .leading)
    }

    /// Relevé, en fraction de la taille: l'épaisseur du trait, et celle du vide qui le détache du corps.
    private static let slash: CGFloat = 0.114, gap: CGFloat = 0.238

    /// Le trait, centré sur le corps, qui se dessine depuis le haut à gauche.
    private func slash(_ line: CGFloat) -> some View {
        SlashLine()
            .trim(from: 0, to: slashed ? 1 : 0)
            .stroke(.white, style: StrokeStyle(lineWidth: line * size, lineCap: .round))
            .frame(width: 0.86 * size, height: 0.86 * size)
            .offset(x: -0.058 * size)
    }
}

private struct SlashLine: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        }
    }
}

/// Un arc à bouts ronds, centré sur l'origine et ouvert vers la droite.
private struct WaveArc: Shape {
    let radius: CGFloat, angle: Double, line: CGFloat
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        guard progress > 0.01 else { return Path() }
        let half = angle * min(1, progress)
        return Path { path in
            path.addArc(
                center: CGPoint(x: rect.midX, y: rect.midY), radius: radius,
                startAngle: .degrees(-half), endAngle: .degrees(half), clockwise: false)
        }
        // Le trait s'affine aux tout premiers instants: l'onde ne surgit pas comme un point.
        .strokedPath(StrokeStyle(lineWidth: line * min(1, progress * 5), lineCap: .round))
    }
}

private struct LevelBar: View {
    let display: LevelDisplay
    var body: some View {
        IslandBar(display.value).animation(.smooth(duration: 0.2), value: display.value)
    }
}
