import CanifKit
import MurmureUI
import SwiftUI

extension PageIcon {
    init(_ module: any CanifModule, size: CGFloat = 20) {
        self.init(symbol: module.symbol, image: module.icon, size: size)
    }
}

/// Un choix montré en vignettes: un dessin, son nom dessous, un contour autour de celle qui est choisie.
struct ChoiceTiles<Value: Hashable, Picture: View>: View {
    var title: String?
    @Binding var selection: Value
    let choices: [(value: Value, name: String)]
    var background: Color?
    @ViewBuilder let picture: (Value) -> Picture

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let title { Text(title) }
            HStack(alignment: .top, spacing: 12) {
                ForEach(choices, id: \.value) { choice in
                    let isChosen = choice.value == selection
                    Button { selection = choice.value } label: {
                        VStack(spacing: 7) {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(background.map(AnyShapeStyle.init) ?? AnyShapeStyle(.quaternary.opacity(0.6)))
                                .frame(height: 44)
                                .overlay { picture(choice.value) }
                                .padding(3)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(.primary, lineWidth: 1.5)
                                        .opacity(isChosen ? 1 : 0)
                                }
                            Text(choice.name)
                                .font(.callout.weight(isChosen ? .semibold : .regular))
                                .foregroundStyle(isChosen ? .primary : .secondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(choice.name)
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title ?? "")
    }
}

extension EnvironmentValues {
    /// Les pages dessinées pour juger montrent les réglages d'un module même éteint.
    var showsEveryModule: Bool {
        get { self[ShowsEveryModule.self] }
        set { self[ShowsEveryModule.self] = newValue }
    }
}

private struct ShowsEveryModule: EnvironmentKey {
    static let defaultValue = false
}
