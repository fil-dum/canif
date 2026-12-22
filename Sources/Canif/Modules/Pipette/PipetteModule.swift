import AppKit
import CanifKit
import Observation
import SwiftUI

/// Pipette: un raccourci ouvre la loupe du système; un clic copie le code `#RRGGBB` de la
/// couleur (sRGB) et la montre dans l'île. Échap ne copie rien.
@MainActor
@Observable
final class PipetteModule: CanifModule {
    static let shortcutKey = "module.pipette.shortcut"

    let id = "pipette"
    var name: String { tr("Pipette", "Color Picker") }
    let symbol = "eyedropper"
    /// Le raccourci passe par la tape d'événements du socle; la loupe elle-même n'en demande aucune.
    let permissions: [PermissionKind] = [.accessibility]

    /// Choisi dans les réglages; aucun par défaut.
    var shortcut: KeyCombo? = KeyCombo.load(PipetteModule.shortcutKey) {
        didSet {
            KeyCombo.save(shortcut, Self.shortcutKey)
            AppState.shared.registry.hotkeysChanged()
        }
    }

    @ObservationIgnored private var sampler: NSColorSampler?

    var hotkeys: [KeyCombo: () -> Void] {
        guard let shortcut else { return [:] }
        return [shortcut: { [weak self] in MainActor.assumeIsolated { self?.pick() } }]
    }

    func start() {}

    func stop() {
        sampler = nil
    }

    /// Ouvre la loupe; un second appui pendant qu'elle est ouverte ne fait rien.
    func pick() {
        guard sampler == nil else { return }
        let sampler = NSColorSampler()
        self.sampler = sampler
        sampler.show { [weak self] color in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.sampler = nil
                    if let hex = PipetteCopy.handle(color) {
                        AppState.shared.island.notify(
                            ToolActivities.swatch(hex), for: ToolActivities.duration, direct: true)
                    }
                }
            }
        }
    }

    func settingsPage() -> AnyView {
        AnyView(PipettePage(module: self))
    }
}

private struct PipettePage: View {
    @Bindable var module: PipetteModule

    var body: some View {
        Section {
            LabeledContent(tr("Raccourci", "Shortcut")) {
                KeyComboRecorder(combo: $module.shortcut) { AppState.shared.isRecordingKey = $0 }
            }
        } footer: {
            Text(tr("Un clic copie le code de la couleur. Échap annule.", "Click to copy the color code. Esc cancels."))
        }
    }
}
