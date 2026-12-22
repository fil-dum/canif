import AppKit
import IslandKit
import SwiftUI

/// Ce que la Tablette montre dans l'île: ses fichiers, la sélection, un dépôt qui approche.
@MainActor
@Observable
public final class ShelfPanelState {
    public let shelf: FileShelf
    public var selection = ShelfSelection()
    /// Des fichiers approchent: la zone de dépôt remplace la rangée.
    public var isDropping = false
    /// Les fichiers qui approchent peuvent aussi être transcrits: deux zones au lieu d'une.
    public var offersTranscription = false
    /// Prévenu quand un glisser part de la Tablette (vrai) et quand il finit (faux).
    @ObservationIgnored public var onDragOut: ((Bool) -> Void)?
    /// Un fichier déposé ailleurs sort de la Tablette.
    @ObservationIgnored public var removesDragged = false

    public init(shelf: FileShelf) { self.shelf = shelf }

    public var panel: IslandPanel {
        IslandPanel(id: "shelf", height: { 132 }) { ShelfPanel(state: self) }
    }

    var order: [UUID] { shelf.items.map(\.id) }

    /// La zone de dépôt quand la dictée tourne sans la Tablette.
    public static func transcriptionOnly() -> IslandPanel {
        IslandPanel(id: "transcription", height: { 132 }) { TranscriptionDrop() }
    }
}

private struct TranscriptionDrop: View {
    @Environment(\.islandGeometry) private var geometry

    var body: some View {
        ShelfDropZone(symbol: "waveform", title: tr("Transcrire", "Transcribe"), isActive: true, width: geometry.panelWidth - 37)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, 18)
    }
}

/// La Tablette ouverte: une rangée d'icônes avec le nom coupé, qui défile au-delà de cinq.
public struct ShelfPanel: View {
    let state: ShelfPanelState
    @Environment(\.islandGeometry) private var geometry
    @Environment(\.islandDropPosition) private var dropPosition

    public init(state: ShelfPanelState) { self.state = state }

    public var body: some View {
        let items = state.shelf.items
        ZStack(alignment: .topLeading) {
            Color.clear
            if state.isDropping, state.offersTranscription {
                let width = (geometry.panelWidth - 45) / 2, transcribes = (dropPosition ?? 0.75) >= 0.5
                HStack(spacing: 8) {
                    ShelfDropZone(symbol: "tray.and.arrow.down", title: tr("Ranger", "Keep"), isActive: !transcribes, width: width)
                    ShelfDropZone(symbol: "waveform", title: tr("Transcrire", "Transcribe"), isActive: transcribes, width: width)
                }
                .animation(.easeOut(duration: 0.12), value: transcribes)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 18)
                .transition(.opacity)
            } else if state.isDropping || items.isEmpty {
                ShelfDropZone(
                    symbol: "tray.and.arrow.down", title: tr("Déposer ici", "Drop here"),
                    isActive: state.isDropping, width: geometry.panelWidth - 37)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 18)
                    .transition(.opacity)
            } else {
                row(items).transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.18), value: state.isDropping)
        .onDisappear { state.selection.clear() }
    }

    @ViewBuilder private func row(_ items: [ShelfItem]) -> some View {
        let width = geometry.panelWidth
        ZStack(alignment: .topLeading) {
            Color.clear
            Text(items.count == 1 ? tr("1 fichier", "1 file") : tr("\(items.count) fichiers", "\(items.count) files"))
                .islandAt(20, 15)
            ClearButton { state.shelf.removeAll() }
                .islandAt(right: width - 20, 15)
            cells(items).frame(width: width).alignmentGuide(.top) { _ in -46 }
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(IslandColor.secondary)
    }

    @ViewBuilder private func cells(_ items: [ShelfItem]) -> some View {
        let row = HStack(spacing: 2) { ForEach(items) { ShelfCell(item: $0, state: state) } }
        if items.count <= (geometry.isPill ? 4 : 5) {
            row
        } else {
            ScrollView(.horizontal, showsIndicators: false) { row.padding(.horizontal, 16) }
        }
    }
}

/// Une zone qui reçoit des fichiers.
struct ShelfDropZone: View {
    let symbol: String, title: String, isActive: Bool, width: CGFloat

    var body: some View {
        VStack(spacing: 7) {
            IslandSymbol(symbol, size: 19, color: isActive ? .white : IslandColor.button, weight: .medium)
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isActive ? .white : IslandColor.secondary)
        }
        .frame(width: width, height: 74)
        .background(
            isActive ? IslandColor.selected : Color(white: 0.07),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private struct ShelfCell: View {
    let item: ShelfItem
    let state: ShelfPanelState
    @State private var hovering = false

    private static let size = CGSize(width: 60, height: 66)
    /// La zone du × (en haut à droite de la cellule), en points de la cellule.
    private static let closeRect = CGRect(x: size.width - 20, y: 0, width: 20, height: 20)

    var body: some View {
        let isSelected = state.selection.selected.contains(item.id)
        VStack(spacing: 3) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                .resizable()
                .frame(width: 38, height: 38)
            Text(FileManager.default.displayName(atPath: item.url.path))
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(isSelected ? .white : IslandColor.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 3)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(
            isSelected ? IslandColor.selected : (hovering ? IslandColor.hover : .clear),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(alignment: .topTrailing) {
            if hovering {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.black, .white.opacity(0.85))
                    .padding(3)
            }
        }
        .overlay {
            ShelfMouseArea(
                onHover: { hovering = $0 },
                onClick: { flags, point in click(flags, at: point) },
                dragFiles: { dragged() },
                onDrag: { state.onDragOut?($0) },
                onDropped: { dropped() })
        }
    }

    /// Le glisser a abouti hors de l'île.
    private func dropped() {
        guard state.removesDragged else { return }
        state.shelf.remove(Set(state.selection.dragged(from: item.id, order: state.order)))
        state.selection.prune(to: state.order)
    }

    private func click(_ flags: NSEvent.ModifierFlags, at point: CGPoint) {
        if hovering, Self.closeRect.contains(point) {
            state.shelf.remove([item.id])
            state.selection.prune(to: state.order)
            return
        }
        state.selection.click(
            item.id, command: flags.contains(.command), shift: flags.contains(.shift), order: state.order)
    }

    /// Les fichiers qu'emporte un glisser parti de cette cellule.
    private func dragged() -> [URL] {
        let byID = Dictionary(uniqueKeysWithValues: state.shelf.items.map { ($0.id, $0.url) })
        return state.selection.dragged(from: item.id, order: state.order).compactMap { byID[$0] }
    }
}

private struct ClearButton: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Text(tr("Vider", "Clear"))
            .foregroundStyle(hovering ? .white : IslandColor.secondary)
            .contentShape(Rectangle())
            .overlay { ShelfMouseArea(onHover: { hovering = $0 }, onClick: { _, _ in action() }) }
    }
}

/// La souris dans la Tablette, en AppKit: survol, clic (avec ses touches) et glisser vers une
/// autre app. Le glisser n'offre que la copie: l'original reste en place.
struct ShelfMouseArea: NSViewRepresentable {
    var onHover: (Bool) -> Void
    var onClick: (NSEvent.ModifierFlags, CGPoint) -> Void
    var dragFiles: (() -> [URL])?
    var onDrag: ((Bool) -> Void)?
    var onDropped: (() -> Void)?

    func makeNSView(context: Context) -> ShelfMouseView { ShelfMouseView() }

    func updateNSView(_ view: ShelfMouseView, context: Context) {
        view.onHover = onHover
        view.onClick = onClick
        view.dragFiles = dragFiles
        view.onDrag = onDrag
        view.onDropped = onDropped
    }
}

final class ShelfMouseView: NSView, NSDraggingSource {
    var onHover: (Bool) -> Void = { _ in }
    var onClick: (NSEvent.ModifierFlags, CGPoint) -> Void = { _, _ in }
    var dragFiles: (() -> [URL])?
    var onDrag: ((Bool) -> Void)?
    var onDropped: (() -> Void)?

    private var downEvent: NSEvent?
    private var dragging = false

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { onHover(true) }
    override func mouseExited(with event: NSEvent) { onHover(false) }

    override func mouseDown(with event: NSEvent) {
        downEvent = event
        dragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard !dragging, let downEvent, let dragFiles else { return }
        let start = downEvent.locationInWindow, now = event.locationInWindow
        guard hypot(now.x - start.x, now.y - start.y) > 3 else { return }
        let files = dragFiles()
        guard !files.isEmpty else { return }
        dragging = true
        let items = files.enumerated().map { index, url in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            let side: CGFloat = 36
            let origin = CGPoint(x: (bounds.width - side) / 2 + CGFloat(index) * 4, y: 4 + CGFloat(index) * 4)
            item.setDraggingFrame(CGRect(origin: origin, size: CGSize(width: side, height: side)), contents: icon)
            return item
        }
        let session = beginDraggingSession(with: items, event: downEvent, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        session.draggingFormation = .stack
        onDrag?(true)
    }

    override func mouseUp(with event: NSEvent) {
        defer { downEvent = nil }
        guard !dragging else { return }
        onClick(event.modifierFlags, convert(event.locationInWindow, from: nil))
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        dragging = false
        // L'île refuse ses propres fichiers: relâcher dessus ne compte pas comme un dépôt.
        if !operation.isEmpty { onDropped?() }
        onDrag?(false)
    }
}
