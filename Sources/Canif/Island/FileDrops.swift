import CanifKit
import Foundation
import IslandKit
import MurmureUI

/// Les fichiers déposés sur l'île: à la Tablette, ou à la dictée pour un fichier audio. Quand les
/// deux modules tournent, deux zones laissent choisir.
@MainActor
final class FileDrops: IslandDropTarget {
    private var shelf: ShelfModule? { AppState.shared.running(ShelfModule.self) }
    private var dictation: DictationCenter? { AppState.shared.running(DictationModule.self)?.center }
    private lazy var transcription = ShelfPanelState.transcriptionOnly()

    func islandPanel(forDropping files: [URL]) -> IslandPanel? {
        let transcribes = dictation != nil && files.contains(where: DictationCenter.canTranscribe)
        if let shelf {
            shelf.refresh()
            shelf.state.offersTranscription = transcribes
            shelf.state.isDropping = true
            return shelf.state.panel
        }
        return transcribes ? transcription : nil
    }

    func islandDrop(_ files: [URL], at position: CGFloat) -> Bool {
        let audio = dictation == nil ? nil : files.first(where: DictationCenter.canTranscribe)
        defer { shelf?.state.isDropping = false }
        if let audio, shelf == nil || position >= 0.5 {
            // Les autres fichiers du même dépôt vont à la Tablette, comme l'audio si une dictée est en cours.
            let others = files.filter { $0 != audio }
            guard dictation?.transcribeFile(audio) == true else { return (shelf?.shelf.add(files) ?? 0) > 0 }
            if !others.isEmpty { shelf?.shelf.add(others) }
            AppState.shared.island.closePanels()
            return true
        }
        return (shelf?.shelf.add(files) ?? 0) > 0
    }

    func islandDropCancelled() { shelf?.state.isDropping = false }
}
