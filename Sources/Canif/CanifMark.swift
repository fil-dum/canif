import AppKit
import CanifKit
import SwiftUI

/// Le canif sans sa tuile: quatre lames en éventail sur un pivot.
/// Géométrie reprise de design/logo/canif.svg.
struct CanifMark: Shape {
    /// Pivot et bouts des lames dans le SVG (boîte: x 272 à 752, y 352 à 650).
    private static let pivot = CGPoint(x: 272, y: 650)
    private static let tips = [
        CGPoint(x: 752, y: 650), CGPoint(x: 690, y: 481), CGPoint(x: 540, y: 352), CGPoint(x: 334, y: 357),
    ]
    static let aspect: CGFloat = 480 / 298

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width / 480, rect.height / 298)
        let origin = CGPoint(x: rect.midX - 240 * scale, y: rect.midY - 149 * scale)
        func point(_ p: CGPoint) -> CGPoint {
            CGPoint(x: origin.x + (p.x - 272) * scale, y: origin.y + (p.y - 352) * scale)
        }
        var path = Path()
        for tip in Self.tips {
            path.move(to: point(Self.pivot))
            path.addLine(to: point(tip))
        }
        return path
    }

    /// Image modèle pour la barre de menus: macOS la teinte selon le thème.
    @MainActor static let menuBarImage: NSImage = {
        let lineWidth: CGFloat = 2.2
        let size = CGSize(width: 19, height: 19 / aspect)
        let image = NSImage(size: size, flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let inset = rect.insetBy(dx: lineWidth / 2, dy: lineWidth / 2)
            context.addPath(CanifMark().path(in: inset).cgPath)
            context.setStrokeColor(NSColor.black.cgColor)
            context.setLineWidth(lineWidth)
            context.setLineCap(.round)
            context.strokePath()
            return true
        }
        image.isTemplate = true
        return image
    }()

    /// Cadre commun aux deux états de l'icône: la pastille réduite. Une largeur
    /// qui change fait replacer la barre par macOS (débordement puis saut); une largeur fixe non.
    /// Même hauteur que le voyant du micro (24), plus étroite (28 au lieu de 36) pour limiter le
    /// vide autour du logo au repos.
    static let menuBarSlot = CGSize(width: 28, height: 24)
    /// Orange du voyant du micro, mesuré sur une capture (sRGB).
    static let pillOrange = NSColor(srgbRed: 255 / 255, green: 146 / 255, blue: 48 / 255, alpha: 1)

    /// Au repos: le logo seul, centré dans le cadre commun. Image modèle.
    @MainActor static let menuBarRestImage: NSImage = menuBarSlotImage(pill: false)

    /// Garder éveillé actif: le logo blanc sur la pastille orange. Pas une image modèle: elle
    /// garde sa couleur dans les deux thèmes.
    @MainActor static let menuBarAwakeImage: NSImage = menuBarSlotImage(pill: true)

    /// Le logo, même taille et même trait qu'en `menuBarImage`, centré dans le cadre commun;
    /// blanc sur la pastille, ou noir (modèle) sans elle.
    @MainActor private static func menuBarSlotImage(pill: Bool) -> NSImage {
        let lineWidth: CGFloat = 2.2
        let image = NSImage(size: menuBarSlot, flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            if pill {
                let radius = rect.height / 2
                context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
                context.setFillColor(pillOrange.cgColor)
                context.fillPath()
            }
            let markSize = menuBarImage.size
            let markRect = CGRect(
                x: rect.midX - markSize.width / 2, y: rect.midY - markSize.height / 2,
                width: markSize.width, height: markSize.height)
            context.addPath(CanifMark().path(in: markRect.insetBy(dx: lineWidth / 2, dy: lineWidth / 2)).cgPath)
            context.setStrokeColor(pill ? NSColor.white.cgColor : NSColor.black.cgColor)
            context.setLineWidth(lineWidth)
            context.setLineCap(.round)
            context.strokePath()
            return true
        }
        image.isTemplate = !pill
        return image
    }
}
