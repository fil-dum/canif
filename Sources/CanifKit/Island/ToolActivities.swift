import IslandKit
import SwiftUI

/// Les avis des outils: Pipette et messages brefs.
@MainActor
public enum ToolActivities {
    /// Durée d'un avis d'outil.
    public static let duration = 1.6

    /// Une pastille de la couleur copiée à gauche, son code à droite.
    public static func swatch(_ hex: String) -> IslandActivity {
        IslandActivity(id: "pipette", wings: .tight(35, 71)) {
            Circle()
                .fill(Color(hex: hex))
                .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                .frame(width: 15, height: 15)
        } trailing: {
            Text(hex).monospaced()
        }
        .showing(hex, hex)
    }

    /// Un symbole à gauche, un court texte à droite (bascule d'un module, avis du moteur de
    /// défilement). Aile droite à la largeur du texte. Forme dérivée de celle de Pipette.
    public static func message(_ text: String, symbol: String) -> IslandActivity {
        let font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        let width = ceil((text as NSString).size(withAttributes: [.font: font]).width)
        return IslandActivity(id: "message", wings: .tight(37, min(width + 21, 190))) {
            IslandSymbol(symbol)
        } trailing: {
            Text(text).truncationMode(.tail)
        }
        .showing(symbol, text)
    }
}

public extension Color {
    /// Couleur sRGB d'un code `#RRGGBB`; gris si le code est illisible.
    init(hex: String) {
        if let c = ColorHex.components(hex) {
            self.init(.sRGB, red: c.red, green: c.green, blue: c.blue)
        } else {
            self.init(white: 0.5)
        }
    }
}
