import AppKit

/// Conversion d'une couleur en code `#RRGGBB` (sRGB, majuscules), et retour.
public enum ColorHex {
    /// Le code d'une couleur, convertie en sRGB. Hors gamut, chaque composante est ramenée
    /// entre 0 et 1. Nil si la couleur n'a pas de composantes (motif, couleur nommée sans espace).
    public static func string(from color: NSColor) -> String? {
        guard let srgb = color.usingColorSpace(.sRGB) else { return nil }
        return string(red: srgb.redComponent, green: srgb.greenComponent, blue: srgb.blueComponent)
    }

    /// Le code de composantes sRGB entre 0 et 1 (arrondies à l'octet le plus proche).
    public static func string(red: Double, green: Double, blue: Double) -> String {
        String(format: "#%02X%02X%02X", byte(red), byte(green), byte(blue))
    }

    /// Les composantes sRGB (0 à 1) d'un code `#RRGGBB`; nil si le code est mal formé.
    public static func components(_ hex: String) -> (red: Double, green: Double, blue: Double)? {
        var digits = Substring(hex)
        if digits.hasPrefix("#") { digits = digits.dropFirst() }
        guard digits.count == 6, digits.allSatisfy(\.isHexDigit), let value = UInt32(digits, radix: 16) else {
            return nil
        }
        return (Double((value >> 16) & 0xFF) / 255, Double((value >> 8) & 0xFF) / 255, Double(value & 0xFF) / 255)
    }

    private static func byte(_ component: Double) -> Int {
        Int((min(max(component, 0), 1) * 255).rounded())
    }
}

/// Ce que fait la Pipette quand la loupe se ferme.
public enum PipetteCopy {
    /// Copie le code de la couleur choisie et le renvoie. Sans couleur (Échap), le
    /// presse-papiers n'est pas touché et le résultat est nil.
    @discardableResult
    public static func handle(_ color: NSColor?, pasteboard: NSPasteboard = .general) -> String? {
        guard let color, let hex = ColorHex.string(from: color) else { return nil }
        pasteboard.clearContents()
        pasteboard.setString(hex, forType: .string)
        return hex
    }
}
