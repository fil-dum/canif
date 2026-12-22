import IslandKit
import SwiftUI

/// Les alertes de l'île: batterie du Mac, appareils sans fil, modes Concentration.
@MainActor
public enum AlertActivities {
    /// « En charge » à gauche, le niveau en vert à droite.
    public static func charging(_ level: Int) -> IslandActivity {
        battery(tr("En charge", "Charging"), level, IslandColor.charge)
    }

    public static func low(_ level: Int) -> IslandActivity {
        battery(tr("Faible", "Low"), level, IslandColor.alert)
    }

    /// Le mode économie d'énergie: aucun libellé. Jaune à l'activation, gris à
    /// la désactivation.
    public static func lowPower(_ level: Int, isOn: Bool) -> IslandActivity {
        let color = isOn ? IslandColor.lowPower : IslandColor.button
        return IslandActivity(id: "battery", wings: .tight(48, 48)) {
            Text(percent(level)).monospacedDigit().foregroundStyle(color)
        } trailing: {
            IslandBattery(CGFloat(level) / 100, color: color)
        }
        .showing("\(level) \(isOn)", "\(level) \(isOn)")
    }

    /// Un appareil connecté, ou dont la batterie est faible. Sans niveau connu, une coche.
    public static func accessory(_ symbol: String, level: Int?, isLow: Bool) -> IslandActivity {
        IslandActivity(id: "accessory", wings: .small) {
            IslandSymbol(symbol, size: symbol.hasPrefix("airpods") ? 14 : 13)
        } trailing: {
            if let level {
                IslandRing(CGFloat(level) / 100, color: isLow ? IslandColor.alert : IslandColor.charge)
            } else {
                IslandSymbol("checkmark", size: 12, color: IslandColor.charge)
            }
        }
        .showing(symbol, "\(level ?? -1) \(isLow)")
    }

    public static func focus(_ mode: FocusMode, isOn: Bool) -> IslandActivity {
        let color = isOn ? systemColor(mode.color) : IslandColor.off
        return IslandActivity(id: "focus", wings: .small) {
            IslandSymbol(mode.symbol, color: color)
        } trailing: {
            Text(isOn ? tr("Oui", "On") : tr("Non", "Off")).foregroundStyle(color)
        }
        .showing("\(mode.symbol) \(mode.color) \(isOn)", "\(mode.color) \(isOn)")
    }

    private static func battery(_ label: String, _ level: Int, _ color: Color) -> IslandActivity {
        IslandActivity(id: "battery", wings: .wide) {
            Text(label)
        } trailing: {
            HStack(spacing: 5) {
                Text(percent(level)).monospacedDigit().foregroundStyle(color)
                IslandBattery(CGFloat(level) / 100, color: color)
            }
        }
        .showing(label, "\(label) \(level)")
    }

    private static func percent(_ level: Int) -> String { tr("\(level)\u{a0}%", "\(level)%") }

    /// « systemTealColor » donne `Color.teal`.
    static func systemColor(_ name: String) -> Color {
        switch name {
        case "systemRedColor": .red
        case "systemOrangeColor": .orange
        case "systemYellowColor": .yellow
        case "systemGreenColor": .green
        case "systemMintColor": .mint
        case "systemTealColor": .teal
        case "systemCyanColor": .cyan
        case "systemBlueColor": .blue
        case "systemPurpleColor": .purple
        case "systemPinkColor": .pink
        case "systemBrownColor": .brown
        case "systemGrayColor": IslandColor.button
        default: .indigo
        }
    }
}
