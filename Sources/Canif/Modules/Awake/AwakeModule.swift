import AppKit
import CanifKit
import Observation
import SwiftUI

/// Garder éveillé: empêche la mise en veille du Mac, écran allumé. Bascule par un raccourci
/// (sans limite) et par le menu de la barre (sans limite, 30 min, 1 h, 2 h). Pendant qu'il est
/// actif, l'icône de canif passe sur une pastille orange. Rien dans le notch (
/// l'icône et le menu suffisent).
@MainActor
@Observable
final class AwakeModule: CanifModule {
    static let shared = AwakeModule()
    static let shortcutKey = "module.awake.shortcut"
    /// ⌃⌘E (3 touches, main gauche).
    static let defaultShortcut = KeyCombo(
        keyCode: 14,
        modifiers: CGEventFlags.maskControl.rawValue | CGEventFlags.maskCommand.rawValue,
        keyLabel: "E")

    let id = "awake"
    var name: String { tr("Garder éveillé", "Keep Awake") }
    let symbol = "cup.and.heat.waves"
    /// Le raccourci passe par la tape d'événements du socle.
    let permissions: [PermissionKind] = [.accessibility]

    let awake = KeepAwake()

    /// ⌃⌘E tant qu'on n'en a pas choisi un autre; effacé, il reste vide.
    var shortcut: KeyCombo? = AwakeModule.loadShortcut() {
        didSet {
            if let shortcut {
                KeyCombo.save(shortcut, Self.shortcutKey)
            } else {
                UserDefaults.standard.set(Data(), forKey: Self.shortcutKey)
            }
            AppState.shared.registry.hotkeysChanged()
        }
    }

    private init() {}

    private static func loadShortcut() -> KeyCombo? {
        guard UserDefaults.standard.object(forKey: shortcutKey) != nil else { return defaultShortcut }
        return KeyCombo.load(shortcutKey)
    }

    var hotkeys: [KeyCombo: () -> Void] {
        guard let shortcut else { return [:] }
        return [shortcut: { [weak self] in MainActor.assumeIsolated { self?.awake.toggle() } }]
    }

    func start() {}

    /// Module désactivé: la veille normale revient.
    func stop() {
        awake.deactivate()
    }

    func settingsPage() -> AnyView {
        AnyView(AwakePage(module: self))
    }
}

private struct AwakePage: View {
    @Bindable var module: AwakeModule

    var body: some View {
        Section {
            LabeledContent(tr("Raccourci", "Shortcut")) {
                KeyComboRecorder(combo: $module.shortcut) { AppState.shared.isRecordingKey = $0 }
            }
        } footer: {
            Text(tr("Durées au choix dans le menu de canif. Couvercle fermé, le Mac s'endort quand même.", "Pick a duration in the canif menu. With the lid closed, the Mac still sleeps."))
        }
    }
}
