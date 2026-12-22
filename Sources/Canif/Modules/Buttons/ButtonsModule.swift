import AppKit
import CanifKit
import Observation
import SwiftUI

/// Boutons: donne une action aux boutons de souris et aux touches. Les boutons des souris Logitech
/// passent par le module Logitech (HID++), qui tourne avec ce module.
@MainActor
@Observable
final class ButtonsModule: CanifModule {
    let id = "buttons"
    var name: String { tr("Boutons", "Buttons") }
    let symbol = "computermouse"
    let permissions: [PermissionKind] = [.accessibility, .inputMonitoring]

    init() {
        let logi = LogiHub.shared
        logi.notify = { message in
            AppState.shared.island.notify(
                ToolActivities.message(message, symbol: "computermouse"), for: ToolActivities.duration, direct: true)
        }
        let engine = ButtonEngine.shared
        let store = ButtonStore.shared
        engine.runner.scrollRole = { id, down in
            let role: CanifKit.ScrollRole
            switch id {
            case .scrollDash: role = .dash
            case .scrollToggle: role = .toggle
            default: role = .block
            }
            ScrollEngine.shared.setRole(role, down: down)
        }
        engine.onRecordingChange = { logi.setRecording($0) }
        // Un cran de molette pendant qu'un bouton de défilement est tenu: pas de clic rejoué.
        ScrollEngine.shared.onWheel = { engine.wheelMoved() }
        store.didChange = {
            engine.reload()
            logi.refresh()
        }
        logi.boundCodes = {
            Set(store.bindings.filter { $0.isEnabled && $0.trigger.kind == .mouse }.map(\.trigger.code))
        }
        logi.handler = { press, down in
            if down, let action = engine.logitechAction(for: press) { return .logiAction(action.rawValue) }
            return engine.handle(press, down: down) ? .consumed : .unhandled
        }
        ButtonsPageModel.shared.nativeButton = { logi.nativeButton(code: $0) }
    }

    @ObservationIgnored private var logiRetryTimer: Timer?
    @ObservationIgnored private var activeObserver: NSObjectProtocol?

    func start() {
        let engine = ButtonEngine.shared
        engine.usesBindings = true
        if !engine.start() { retryWhenActive() }
        if !LogiHub.shared.start() { startLogiRetryIfNeeded() }
        signal(tr("Boutons activés", "Buttons on"))
    }

    func stop() {
        stopLogiRetry()
        removeActiveObserver()
        let engine = ButtonEngine.shared
        engine.stopBindings()
        LogiHub.shared.stop()
        signal(tr("Boutons désactivés", "Buttons off"))
    }

    /// Sans Accessibilité, l'écoute ne peut pas démarrer: on réessaie quand canif revient devant.
    private func retryWhenActive() {
        guard activeObserver == nil else { return }
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard ButtonEngine.shared.start() else { return }
                self?.removeActiveObserver()
            }
        }
    }

    private func removeActiveObserver() {
        if let activeObserver { NotificationCenter.default.removeObserver(activeObserver) }
        activeObserver = nil
    }

    /// Sans Surveillance des entrées, le module Logitech ne peut pas s'ouvrir. On réessaie chaque
    /// seconde, pour qu'il parte dès que la case est cochée dans Réglages Système.
    private func startLogiRetryIfNeeded() {
        guard logiRetryTimer == nil else { return }
        logiRetryTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                let permissions = AppState.shared.permissions
                permissions.refresh()
                guard permissions.status(.inputMonitoring) == .granted else { return }
                guard LogiHub.shared.start() else { return }
                self?.stopLogiRetry()
            }
        }
    }

    private func stopLogiRetry() {
        logiRetryTimer?.invalidate()
        logiRetryTimer = nil
    }

    /// Un bref signe dans l'île quand on bascule le module, pas au lancement de l'app.
    private func signal(_ text: String) {
        guard NSApp.isActive else { return }
        AppState.shared.island.notify(
                ToolActivities.message(text, symbol: "computermouse.fill"), for: ToolActivities.duration, direct: true)
    }

    func settingsPage() -> AnyView {
        AnyView(ButtonsPage())
    }
}
