import AppKit
import SwiftUI

/// Les couleurs tirées d'une pochette: la dominante et la moyenne.
public struct ArtworkPalette: Equatable, Sendable {
    public struct RGB: Equatable, Sendable {
        public var r: Double, g: Double, b: Double

        var brightness: Double { max(r, g, b) }
        var saturation: Double { brightness > 0 ? (brightness - min(r, g, b)) / brightness : 0 }
        public var color: Color { Color(.sRGB, red: r, green: g, blue: b) }

        /// Éclaircit une couleur trop sombre pour se voir sur le noir de l'île.
        func lifted(to minimum: Double) -> RGB {
            guard brightness < minimum else { return self }
            guard brightness > 0.02 else { return RGB(r: minimum, g: minimum, b: minimum) }
            let factor = minimum / brightness
            return RGB(r: r * factor, g: g * factor, b: b * factor)
        }

        func mixed(with other: RGB, _ amount: Double) -> RGB {
            RGB(r: r + (other.r - r) * amount, g: g + (other.g - g) * amount, b: b + (other.b - b) * amount)
        }
    }

    public var main: RGB
    public var average: RGB

    /// Sans pochette: les gris de l'île.
    public static let gray = ArtworkPalette(main: RGB(r: 0.506, g: 0.506, b: 0.522), average: RGB(r: 0.43, g: 0.43, b: 0.44))

    /// L'onde: la moyenne aux bords, plus claire au centre (observé).
    public func wave(_ index: Int, of count: Int) -> RGB {
        let edge = average.lifted(to: 0.5)
        let center = 1 - abs(Double(index) - Double(count - 1) / 2) / (Double(count) / 2)
        return edge.mixed(with: RGB(r: 1, g: 1, b: 1), center * 0.2)
    }

    public init(main: RGB, average: RGB) {
        self.main = main
        self.average = average
    }

    public init?(_ image: CGImage) {
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(
            data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        self.init(pixels: stride(from: 0, to: pixels.count, by: 4).map {
            RGB(r: Double(pixels[$0]) / 255, g: Double(pixels[$0 + 1]) / 255, b: Double(pixels[$0 + 2]) / 255)
        })
    }

    /// La dominante: la famille de couleurs qui pèse le plus, les couleurs vives comptant davantage.
    init(pixels: [RGB]) {
        var families: [Int: (weight: Double, sum: RGB)] = [:]
        var total = RGB(r: 0, g: 0, b: 0)
        for pixel in pixels {
            total = RGB(r: total.r + pixel.r, g: total.g + pixel.g, b: total.b + pixel.b)
            let key = Int(pixel.r * 5.99) << 6 | Int(pixel.g * 5.99) << 3 | Int(pixel.b * 5.99)
            // Le noir d'une pochette sombre ne compte presque pas: éclairci, il donnerait un gris.
            let weight = 0.0001 + 0.01 * pow(pixel.brightness, 2) + pixel.saturation * pow(pixel.brightness, 4)
            let old = families[key] ?? (0, RGB(r: 0, g: 0, b: 0))
            families[key] = (old.weight + weight, RGB(
                r: old.sum.r + pixel.r * weight, g: old.sum.g + pixel.g * weight, b: old.sum.b + pixel.b * weight))
        }
        let count = Double(max(1, pixels.count))
        let best = families.values.max { $0.weight < $1.weight } ?? (1, RGB(r: 0.5, g: 0.5, b: 0.5))
        main = RGB(r: best.sum.r / best.weight, g: best.sum.g / best.weight, b: best.sum.b / best.weight).lifted(to: 0.5)
        average = RGB(r: total.r / count, g: total.g / count, b: total.b / count)
    }
}
