import CanifKit
import SwiftUI

/// Lecture d'un réglage avec sa valeur par défaut.
enum Stored {
    static func value<T>(_ key: String, _ fallback: T) -> T {
        UserDefaults.standard.object(forKey: key) as? T ?? fallback
    }

    static func choice<T: RawRepresentable>(_ key: String, _ fallback: T) -> T where T.RawValue == String {
        UserDefaults.standard.string(forKey: key).flatMap(T.init) ?? fallback
    }
}

/// Le seul curseur des réglages: le nom à gauche, la valeur à droite, le curseur dessous.
/// Les durées et la vitesse se règlent au dixième (`step` 0,1), le reste à l'unité.
struct StepRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step = 1.0
    var unit = ""

    private var text: String { value.formatted(.number.precision(.fractionLength(0...1))) + unit }
    /// Une valeur gardée entre deux pas reste telle quelle tant qu'on ne bouge pas le curseur.
    private var stepped: Binding<Double> {
        Binding(
            get: { min(max(value, range.lowerBound), range.upperBound) },
            set: { value = (($0 / step).rounded() * step * 10).rounded() / 10 })
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Text(text)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .accessibilityHidden(true)
            // Pas de `step` au curseur: il dessinerait des traits, en nombre différent d'un curseur à l'autre.
            Slider(value: stepped, in: range) { Text(title) }
                .labelsHidden()
                .accessibilityValue(text)
        }
    }
}

/// Le bouton du bas d'une liste (ajouter, réinitialiser): toujours à droite.
struct TrailingRow<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack {
            Spacer()
            content
        }
    }
}
