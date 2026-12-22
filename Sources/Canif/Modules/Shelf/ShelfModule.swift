import AppKit
import CanifKit
import IslandKit
import Observation
import SwiftUI

/// Tablette de fichiers: approcher l'île avec des fichiers l'ouvre et les dépose; on les reprend
/// en les glissant vers une autre app (toujours une copie). Renvoi vers le fichier d'origine, sans
/// copie; gardés jusqu'au retrait à la main, même après un relancement.
@MainActor
@Observable
final class ShelfModule: CanifModule {
    let id = "shelf"
    var name: String { tr("Tablette", "File Shelf") }
    let symbol = "tray.full"
    /// Les événements de souris des autres apps se lisent sans permission.
    let permissions: [PermissionKind] = []

    let shelf: FileShelf
    @ObservationIgnored let state: ShelfPanelState
    @ObservationIgnored private var timer: Timer?
    var removesDragged = Stored.value("shelf.removesDragged", false) {
        didSet {
            UserDefaults.standard.set(removesDragged, forKey: "shelf.removesDragged")
            state.removesDragged = removesDragged
        }
    }

    init() {
        shelf = FileShelf()
        state = ShelfPanelState(shelf: shelf)
    }

    func start() {
        guard timer == nil else { return }
        let island = AppState.shared.island
        state.removesDragged = removesDragged
        state.onDragOut = { [weak self] dragging in
            island.keepsPanelOpen = dragging
            // Un fichier glissé vers la corbeille sort de la Tablette.
            if !dragging { self?.refresh() }
        }
        // Un fichier supprimé pendant que la Tablette est fermée sort aussi du signe.
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
        observe()
    }

    /// Module désactivé: plus rien dans l'île, mais les fichiers restent dans la Tablette.
    func stop() {
        timer?.invalidate()
        timer = nil
        let island = AppState.shared.island
        island.keepsPanelOpen = false
        island.setBadge(nil)
        state.selection.clear()
    }

    var isRunning: Bool { timer != nil }

    func refresh() {
        shelf.refresh()
        state.selection.prune(to: shelf.items.map(\.id))
    }

    /// Tient à jour le nombre de fichiers montré par l'île.
    private func observe() {
        guard timer != nil else { return }
        let count = withObservationTracking { shelf.items.count } onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.observe() } }
        }
        AppState.shared.island.setBadge(count > 0 ? IslandBadge(count: count, panel: state.panel) : nil)
    }

    func settingsPage() -> AnyView {
        AnyView(ShelfPage(module: self, shelf: shelf))
    }
}

struct ShelfPage: View {
    @Bindable var module: ShelfModule
    let shelf: FileShelf

    var body: some View {
        Section {
            Toggle(isOn: $module.removesDragged) {
                Text(tr("Retirer un fichier glissé ailleurs", "Remove a file once dragged out"))
                Text(tr("Le fichier d'origine n'est pas touché.", "The original file is not touched."))
            }
            LabeledContent(tr("Fichiers déposés", "Dropped files")) {
                Button(tr("Tout retirer", "Remove All")) { shelf.removeAll() }
                    .disabled(shelf.items.isEmpty)
            }
        } footer: {
            Text(tr("Glisse des fichiers sur l'île pour les garder; clique l'île pour les reprendre.", "Drag files onto the island to keep them; click it to get them back."))
        }
    }
}
