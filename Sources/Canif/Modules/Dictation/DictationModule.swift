import AppKit
import CanifKit
import MurmureUI
import SwiftUI

/// La dictée: tenir une touche, parler, relâcher. Le centre de dictée (touches, micro, moteur,
/// nettoyage, historique, île, palette) est commun à canif et à Murmure.
@MainActor
@Observable
final class DictationModule: CanifModule {
    let id = "dictation"
    var name: String { tr("Dictée", "Dictation") }
    let symbol = "mic"
    let permissions: [PermissionKind] = [.microphone, .accessibility]
    /// Le dictionnaire et l'historique se consultent même éteint.
    let keepsPageWhenOff = true
    /// L'onglet ouvert de la page.
    var tab = DictationTab.dictation

    @ObservationIgnored private weak var music: MusicModule?
    @ObservationIgnored private var madeCenter: DictationCenter?
    /// Créé au besoin: c'est là que les données de Murmure sont reprises.
    var center: DictationCenter {
        if let madeCenter { return madeCenter }
        let center = makeCenter()
        madeCenter = center
        return center
    }

    init(music: MusicModule) { self.music = music }

    func start() { center.start(in: AppState.shared.island) }
    func stop() { madeCenter?.stop() }

    /// Les réglages enregistrent un raccourci: la dictée n'écoute plus ses touches.
    func suspend(_ suspended: Bool) { madeCenter?.isSuspended = suspended }

    func settingsPage() -> AnyView { AnyView(DictationPage(module: self)) }

    private func makeCenter() -> DictationCenter {
        let folder = URL.applicationSupportDirectory.appendingPathComponent("canif/Dictation", isDirectory: true)
        MurmureData.importOnce(into: folder, prefix: "dictation.")
        let center = DictationCenter(host: DictationHost(
            appName: "canif", folder: folder, prefix: "dictation.", offersSounds: false, suggestsShortcuts: false,
            openSettings: { SettingsWindowController.shared.show() },
            pauseMusic: { [weak self] in self?.pauseMusic() },
            resumeMusic: { [weak self] in
                if let state = self?.music?.state, state.track?.isPlaying == false { state.togglePlayPause() }
            }))
        center.onRecordingKey = { AppState.shared.isRecordingKey = $0 }
        return center
    }

    /// Le module Musique sait si une piste joue; sans lui, nil.
    private func pauseMusic() -> Bool? {
        guard let state = AppState.shared.running(MusicModule.self)?.state else { return nil }
        guard state.track?.isPlaying == true else { return false }
        state.togglePlayPause()
        return true
    }
}

private struct DictationPage: View {
    @Bindable var module: DictationModule
    @Environment(AppState.self) private var state

    var body: some View {
        Section {
            Picker("", selection: $module.tab) {
                ForEach(DictationTab.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        DictationSettings(center: module.center, tab: module.tab, isActive: state.registry.isRunning(module.id))
    }
}

/// L'app autonome Murmure fait la même chose que la dictée de canif, avec la même touche.
@MainActor
enum MurmureCheck {
    private static let askedKey = "dictation.askedAboutMurmure"

    /// Au premier lancement de canif sur un Mac où Murmure est installé: propose de le désinstaller.
    static func askOnce() {
        guard !UserDefaults.standard.bool(forKey: askedKey) else { return }
        // Toutes les copies: une seule oubliée suffirait à coller le texte deux fois.
        let apps = NSWorkspace.shared.urlsForApplications(withBundleIdentifier: MurmureData.bundleID)
            .filter { !$0.path.contains("/.Trash") }
        guard !apps.isEmpty else { return }
        let paths = apps.map(\.path).joined(separator: "\n")
        UserDefaults.standard.set(true, forKey: askedKey)
        let alert = NSAlert()
        alert.messageText = tr("Désinstaller Murmure?", "Uninstall Murmure?")
        alert.informativeText = tr(
            "La dictée est maintenant dans canif, avec tes réglages, ton dictionnaire et ton historique. Les deux apps écoutent la même touche: garde-en une seule.\n\nL'app va à la corbeille; ses données restent sur ce Mac.\n\(paths)",
            "Dictation is now in canif, with your settings, dictionary and history. Both apps listen to the same key: keep only one.\n\nThe app goes to the Trash; its data stays on this Mac.\n\(paths)")
        alert.addButton(withTitle: tr("Désinstaller Murmure", "Uninstall Murmure"))
        alert.addButton(withTitle: tr("Garder Murmure", "Keep Murmure"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        NSRunningApplication.runningApplications(withBundleIdentifier: MurmureData.bundleID).forEach { $0.terminate() }
        NSWorkspace.shared.recycle(apps) { _, error in
            DispatchQueue.main.async {
                if let error { NSAlert(error: error).runModal() }
                AppState.shared.registry.setEnabled("dictation", true)
            }
        }
    }
}
