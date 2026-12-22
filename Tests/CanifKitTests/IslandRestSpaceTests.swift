import AppKit
import IslandKit
import MurmureUI
import SwiftUI
import Testing
@testable import CanifKit

/// L'espace de l'île au repos (185 pt sur le notch, 74 pt sur la pilule) reste vierge dans tous
/// les états sans panneau (toujours vierge). Vérifié au pixel.
@MainActor
@Suite struct IslandRestSpaceTests {
    @Test(arguments: [IslandGeometry.notch, .pill, .simulatedNotch(menuBarHeight: 29)])
    func restSpaceStaysBlank(_ geometry: IslandGeometry) throws {
        let dictation = DictationSamples.closed.map { IslandSample(name: $0.name, activity: $0.activity) }
        for sample in IslandSample.closed + dictation {
            let bright = try brightColumns(sample, geometry)
            #expect(bright.isEmpty, "\(sample.name): contenu de \(bright.min() ?? 0) à \(bright.max() ?? 0) pt du centre")
        }
    }

    /// Le test voit bien un contenu qui dépasse.
    @Test func overflowingContentIsSeen() throws {
        let wide = IslandActivity(id: "x", wings: .small) { Text("Beaucoup trop long pour une aile") } trailing: { EmptyView() }
        #expect(try !brightColumns(IslandSample(name: "x", activity: wide), .notch).isEmpty)
    }

    private func brightColumns(_ sample: IslandSample, _ geometry: IslandGeometry) throws -> [CGFloat] {
        let size = CGSize(width: 460, height: 60)
        let renderer = ImageRenderer(content: sample.view(geometry).frame(width: size.width, height: size.height).background(.white))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let w = image.width, h = image.height
        var pixels = [UInt8](repeating: 0, count: w * h)
        let context = try #require(CGContext(
            data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let half = Int(geometry.rest.width), center = w / 2
        // Les bouts arrondis ne sont pas du contenu: on lit le milieu de la hauteur, et on saute
        // le bord de l'île quand elle n'a pas d'aile de ce côté.
        let top = Int((geometry.topInset + 7) * 2), bottom = Int((geometry.topInset + geometry.rest.height - 7) * 2)
        let wings = sample.activity?.wings.widths(geometry) ?? (leading: 0, trailing: 0)
        let leading = wings.leading > 0 ? 0 : 12, trailing = wings.trailing > 0 || sample.badge > 0 ? 0 : 12
        return (center - half + leading..<center + half - trailing).filter { x in
            (top..<bottom).contains { pixels[$0 * w + x] > 12 }
        }.map { CGFloat($0 - center) / 2 }
    }
}
