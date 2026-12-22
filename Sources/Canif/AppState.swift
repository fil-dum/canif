import AppKit
import CanifKit
import IslandKit
import MurmureUI
import Observation
import SwiftUI

/// L'état partagé de l'app: permissions, modules, raccourcis globaux, île.
@MainActor
@Observable
final class AppState {
    static let shared = AppState()

    let permissions = Permissions()
    let registry = ModuleRegistry(modules: Modules.all())
    let island = IslandModel()
    let islandWindow: IslandWindowController
    let islandSettings: IslandSettings
    let updates = AppUpdates(
        appName: "canif", repository: "fil-dum/canif", archiveName: "Canif.zip", lastCheckKey: "update.lastCheck")

    /// Vrai pendant que les réglages enregistrent un raccourci: rien n'est intercepté.
    var isRecordingKey = false {
        didSet {
            hotkey.isSuspended = isRecordingKey
            module(DictationModule.self)?.suspend(isRecordingKey)
        }
    }

    var hotkeysRunning: Bool { hotkey.isRunning }

    @ObservationIgnored private let fileDrops = FileDrops()
    @ObservationIgnored private let hotkey = HotkeyMonitor()
    @ObservationIgnored private var retryTimer: Timer?

    private init() {
        islandWindow = IslandWindowController(model: island)
        islandSettings = IslandSettings(window: islandWindow)
        registry.onChange = { [weak self] in self?.updateHotkeys() }
    }

    func start() {
        island.restPanel = { [weak self] in self?.restPanel }
        island.panelCycle = { [weak self] in self?.panelCycle ?? [] }
        islandWindow.start()
        registry.startEnabled()
        updateHotkeys()
        updates.start { [weak self] in
            // Une relance couperait la dictée, et laisserait le Mac s'endormir.
            self?.running(DictationModule.self)?.center.isBusy == true || self?.module(AwakeModule.self)?.awake.isActive == true
        }
    }

    /// Le module de ce type, qu'il tourne ou non.
    func module<M: CanifModule>(_ type: M.Type) -> M? { registry.modules.lazy.compactMap { $0 as? M }.first }

    /// Le module de ce type, s'il tourne.
    func running<M: CanifModule>(_ type: M.Type) -> M? {
        module(type).flatMap { registry.isRunning($0.id) ? $0 : nil }
    }

    /// Les panneaux qu'un balayage à deux doigts fait défiler: la journée avec la musique, la musique,
    /// la journée (relevé), puis Claude et la Tablette s'ils ont quelque chose à montrer.
    private var panelCycle: [IslandPanel] {
        let music = running(MusicModule.self).flatMap { $0.state.track == nil ? nil : $0.state }
        let calendar = running(CalendarModule.self)?.state
        var panels: [IslandPanel] = []
        if let calendar, music != nil { panels.append(calendar.duoPanel) }
        if let music { panels.append(music.panel) }
        if let calendar { panels.append(calendar.panel) }
        if let claude = running(ClaudeModule.self)?.state, claude.activity != nil { panels.append(claude.panel) }
        if let shelf = running(ShelfModule.self), !shelf.shelf.items.isEmpty { panels.append(shelf.state.panel) }
        return panels
    }

    /// Le panneau qu'un clic ouvre au repos, selon le choix de la page Général et les modules actifs.
    private var restPanel: IslandPanel? {
        let music = running(MusicModule.self).flatMap { $0.state.track == nil ? nil : $0.state.panel }
        let calendar = running(CalendarModule.self)?.state
        return switch islandSettings.rest {
        case .none: nil
        case .music: music
        case .calendar: calendar?.panel
        case .duo: calendar?.duoPanel ?? music
        }
    }

    /// Réunit les raccourcis des modules qui tournent et démarre la tape d'événements s'il y en a.
    /// Sans Accessibilité, la tape ne démarre pas: on réessaie chaque seconde, pour qu'elle
    /// parte dès que la case est cochée dans Réglages Système.
    func updateHotkeys() {
        island.dropTarget = running(ShelfModule.self) != nil || running(DictationModule.self) != nil ? fileDrops : nil
        var combos: [KeyCombo: () -> Void] = [:]
        for module in registry.modules where registry.isRunning(module.id) {
            combos.merge(module.hotkeys) { first, _ in first }
        }
        hotkey.combos = combos
        if combos.isEmpty {
            hotkey.stop()
            stopRetrying()
        } else if !hotkey.start() {
            startRetrying()
        } else {
            stopRetrying()
        }
    }

    private func startRetrying() {
        guard retryTimer == nil else { return }
        retryTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.permissions.refresh()
                if self.hotkey.start() { self.stopRetrying() }
            }
        }
    }

    private func stopRetrying() {
        retryTimer?.invalidate()
        retryTimer = nil
    }
}
