import AppKit
import CanifKit
import MurmureUI
import Observation
import SwiftUI

/// L'icône et le menu de la barre, en AppKit. `MenuBarExtra` animait chaque changement d'image
/// de son étiquette (le logo glissait); ici l'image se remplace d'un coup.
@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let awake = AwakeModule.shared.awake
    private let settings = SettingsWindowController.shared

    override init() {
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        updateIcon()
        observeAwake()
    }

    /// La pastille orange tant que Garder éveillé est actif.
    private func updateIcon() {
        guard let button = item.button else { return }
        let active = awake.isActive
        // Même largeur dans les deux états: macOS ne replace pas la barre (un
        // changement de largeur faisait déborder la pastille puis sauter les icônes).
        button.image = active ? CanifMark.menuBarAwakeImage : CanifMark.menuBarRestImage
        button.setAccessibilityLabel(active ? tr("canif, garder éveillé actif", "canif, keep awake on") : "canif")
    }

    private func observeAwake() {
        withObservationTracking {
            _ = awake.isActive
        } onChange: { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.updateIcon()
                    self?.observeAwake()
                }
            }
        }
    }

    /// Le menu se reconstruit à chaque ouverture: le temps restant est toujours à jour.
    func menuNeedsUpdate(_ menu: NSMenu) {
        awake.tick()
        menu.removeAllItems()
        if AppState.shared.registry.isRunning(AwakeModule.shared.id) {
            let entry = NSMenuItem(title: AwakeModule.shared.name, action: nil, keyEquivalent: "")
            entry.submenu = awakeMenu()
            menu.addItem(entry)
            menu.addItem(.separator())
        }
        let display = NSMenuItem(title: tr("Écran", "Display"), action: nil, keyEquivalent: "")
        display.submenu = displayMenu()
        menu.addItem(display)
        if let update = AppState.shared.updates.available {
            menu.addItem(ActionItem(tr("Installer la version \(update.version)…", "Install Version \(update.version)…")) { [weak self] in
                self?.settings.show(SettingsView.about)
            })
        }
        menu.addItem(ActionItem(tr("Réglages…", "Settings…"), key: ",") { [weak self] in self?.settings.show() })
        menu.addItem(.separator())
        menu.addItem(ActionItem(tr("Quitter canif", "Quit canif"), key: "q") { NSApp.terminate(nil) })
    }

    /// Sous-menu du choix d'écran de l'île.
    private func displayMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let island = AppState.shared.islandSettings
        for (index, entry) in island.displayChoices.enumerated() {
            if index == 2 { menu.addItem(.separator()) }
            let item = ActionItem(entry.name) { island.display = entry.choice }
            item.state = island.display == entry.choice ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    /// Sous-menu de Garder éveillé: état, les 4 durées (coche sur l'active), Arrêter.
    private func awakeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let status = NSMenuItem(title: awake.statusText, action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(.separator())
        for duration in AwakeDuration.allCases {
            let selected = awake.isActive && awake.duration == duration
            let entry = ActionItem(duration.label) { [awake] in
                if selected { awake.deactivate() } else { awake.activate(duration) }
            }
            entry.state = selected ? .on : .off
            menu.addItem(entry)
        }
        if awake.isActive {
            menu.addItem(.separator())
            menu.addItem(ActionItem(tr("Arrêter", "Stop")) { [awake] in awake.deactivate() })
        }
        return menu
    }
}

/// Une entrée de menu qui appelle une fermeture.
private final class ActionItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, key: String = "", handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: key)
        target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    @objc private func run() { handler() }
}

/// La fenêtre des réglages, ouverte depuis le menu AppKit (l'action `openSettings` de SwiftUI
/// n'est disponible que dans une vue SwiftUI).
@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()
    private let window = SettingsWindow()

    /// `page`: l'identifiant de la page à montrer; nil garde celle qui est ouverte.
    func show(_ page: String? = nil) {
        if window.isCreated, let page { NotificationCenter.default.post(name: SettingsView.pageRequested, object: page) }
        window.show(title: tr("Général", "General")) {
            SettingsView(selection: page ?? SettingsView.general).environment(AppState.shared)
        }
    }
}
