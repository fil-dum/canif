import AppKit
import CanifKit
import IslandKit
import MurmureUI
import Observation
import SwiftUI

/// Ce qu'un clic ouvre quand rien ne se passe dans l'île.
enum RestChoice: String, CaseIterable { case none, music, calendar, duo }

/// Les réglages de l'île (page Général), retenus et appliqués aussitôt.
@MainActor
@Observable
final class IslandSettings {
    @ObservationIgnored private let window: IslandWindowController
    @ObservationIgnored private let defaults = UserDefaults.standard

    var display: IslandDisplayChoice { didSet { defaults.set(display.stored, forKey: "island.display"); apply() } }
    /// Une encoche dessinée à la place de la pilule, sur un écran sans encoche.
    var simulatesNotch: Bool { didSet { defaults.set(simulatesNotch, forKey: "island.simulatesNotch"); apply() } }
    /// Le panneau s'ouvre sans clic, dès que la souris touche l'île.
    var opensOnHover: Bool { didSet { defaults.set(opensOnHover, forKey: "island.opensOnHover"); apply() } }
    var rest: RestChoice { didSet { defaults.set(rest.rawValue, forKey: "island.rest") } }
    /// La dernière activité commencée l'emporte sur la plus importante.
    var hiding: IslandHidingRules { didSet { defaults.set(hiding.rawValue, forKey: "island.hiding"); apply() } }
    /// Un cadenas dans l'île pendant que le Mac est verrouillé.
    var showsOnLockScreen: Bool { didSet { defaults.set(showsOnLockScreen, forKey: "island.lockScreen"); apply() } }
    @ObservationIgnored let lockScreen: LockScreenPresenter

    init(window: IslandWindowController) {
        self.window = window
        defaults.register(defaults: ["island.lockScreen": true])
        lockScreen = LockScreenPresenter(island: window.model) { [weak window] in window?.aboveLockScreen = $0 }
        display = IslandDisplayChoice(stored: defaults.string(forKey: "island.display"))
        simulatesNotch = defaults.bool(forKey: "island.simulatesNotch")
        opensOnHover = defaults.bool(forKey: "island.opensOnHover")
        rest = Stored.choice("island.rest", .duo)
        hiding = IslandHidingRules(rawValue: defaults.integer(forKey: "island.hiding"))
        showsOnLockScreen = defaults.bool(forKey: "island.lockScreen")
        apply()
        lockScreen.start()
    }

    private func apply() {
        window.display = display
        window.simulatesNotch = simulatesNotch
        window.hiding = hiding
        window.model.opensOnHover = opensOnHover
        lockScreen.isEnabled = showsOnLockScreen
    }

    /// Les choix d'écran, dans l'ordre du menu: principal, tous, puis chaque écran branché.
    var displayChoices: [(choice: IslandDisplayChoice, name: String)] {
        var choices: [(IslandDisplayChoice, String)] = [
            (.main, tr("Écran principal", "Main display")),
            (.all, tr("Tous les écrans", "All displays")),
        ]
        let screens = NSScreen.screens.map { (IslandDisplayChoice.display($0.stableID), $0.localizedName) }
        choices += screens
        // L'écran choisi est débranché: il reste dans la liste, pour ne pas perdre le choix.
        if case .display = display, !screens.contains(where: { $0.0 == display }) {
            choices.append((display, tr("Écran débranché", "Disconnected display")))
        }
        return choices
    }
}

/// La section Masquer de la page Général.
struct IslandHidingSection: View {
    @Bindable var settings: IslandSettings

    var body: some View {
        Section(tr("Masquer", "Hide")) {
            toggle(tr("En plein écran", "In full screen"), .fullscreen)
            toggle(tr("Dans Mission Control", "In Mission Control"), .missionControl)
            toggle(tr("Pendant un jeu", "While gaming"), .games)
            toggle(tr("Dans les captures d'écran", "In screenshots and recordings"), .screenCapture)
        }
    }

    private func toggle(_ title: String, _ rule: IslandHidingRules) -> some View {
        Toggle(title, isOn: Binding(
            get: { settings.hiding.contains(rule) },
            set: { if $0 { settings.hiding.insert(rule) } else { settings.hiding.remove(rule) } }))
    }
}

/// Où l'île paraît, ce qu'un clic ouvre au repos, et comment elle réagit.
struct IslandDisplaySection: View {
    @Bindable var settings: IslandSettings

    var body: some View {
        Section(tr("Au repos, un clic ouvre", "At rest, a click opens")) {
            ChoiceTiles(selection: $settings.rest, choices: [
                (.none, tr("Rien", "Nothing")), (.music, tr("Musique", "Music")),
                (.calendar, tr("Calendrier", "Calendar")), (.duo, tr("Les deux", "Both")),
            ]) { RestPicture(rest: $0) }
        }
        Section(tr("Île", "Island")) {
            Picker(tr("Écran", "Display"), selection: $settings.display) {
                ForEach(settings.displayChoices, id: \.choice) { Text($0.name).tag($0.choice) }
            }
            Toggle(tr("Encoche sur les écrans qui n'en ont pas", "Notch on displays without one"), isOn: $settings.simulatesNotch)
            Toggle(tr("Ouvrir au survol", "Open on hover"), isOn: $settings.opensOnHover)
            Toggle(tr("Cadenas sur l'écran verrouillé", "Padlock on the lock screen"), isOn: $settings.showsOnLockScreen)
        }
    }
}

private struct RestPicture: View {
    let rest: RestChoice

    var body: some View {
        HStack(spacing: 4) {
            if rest == .none { Image(systemName: "nosign").foregroundStyle(.secondary) }
            if rest == .music || rest == .duo { badge("music") }
            if rest == .calendar || rest == .duo { badge("calendar") }
        }
    }

    @ViewBuilder private func badge(_ id: String) -> some View {
        if let module = AppState.shared.registry.module(id) { PageIcon(module, size: 22) }
    }
}
