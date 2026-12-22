import AppKit
import CanifKit
import IslandKit
import Observation
import SwiftUI

/// Les alertes de l'île: batterie du Mac, appareils sans fil, modes Concentration. Chacune
/// s'active à part.
@MainActor
@Observable
final class AlertsModule: CanifModule {
    let id = "alerts"
    var name: String { tr("Alertes", "Alerts") }
    let symbol = "bell.badge"
    let isAlwaysOn = true
    let permissions: [PermissionKind] = []

    var charging = Stored.value("alerts.charging", true) { didSet { save("charging", charging) } }
    var lowPower = Stored.value("alerts.lowPower", true) { didSet { save("lowPower", lowPower) } }
    var lowBattery = Stored.value("alerts.lowBattery", true) { didSet { save("lowBattery", lowBattery) } }
    var threshold = Stored.value("alerts.threshold", 10.0) { didSet { save("threshold", threshold) } }

    var connection = Stored.value("alerts.connection", true) { didSet { save("connection", connection) } }
    var lowAccessory = Stored.value("alerts.lowAccessory", true) { didSet { save("lowAccessory", lowAccessory) } }
    var accessoryThreshold = Stored.value("alerts.accessoryThreshold", 20.0) { didSet { save("accessoryThreshold", accessoryThreshold) } }

    /// Éteinte tant qu'on ne l'active pas: elle garde un lecteur du journal de macOS ouvert.
    var focus = Stored.value("alerts.focus", false) {
        didSet {
            save("focus", focus)
            if focus { focusMonitor.start() } else { focusMonitor.stop() }
        }
    }
    /// La même pour toutes les alertes.
    var duration = Stored.value("alerts.duration", 5.0) { didSet { save("duration", duration) } }

    @ObservationIgnored private let power = PowerSourceMonitor()
    @ObservationIgnored private let focusMonitor = FocusMonitor()
    @ObservationIgnored private let bluetooth = BluetoothAudio()
    @ObservationIgnored private var battery = MacBatteryAlerts()
    @ObservationIgnored private var accessories = AccessoryAlerts()
    /// Les connexions montrées il y a peu: macOS en annonce une de deux façons.
    @ObservationIgnored private var announced: [String: Date] = [:]

    private func save(_ key: String, _ value: Any) { UserDefaults.standard.set(value, forKey: "alerts." + key) }

    func start() {
        power.onMacBattery = { [weak self] in self?.update($0) }
        power.onAccessories = { [weak self] in self?.update($0) }
        power.start()
        bluetooth.onConnection = { [weak self] in self?.connected($0) }
        bluetooth.start()
        focusMonitor.onChange = { [weak self] mode, isOn in
            guard let self else { return }
            show(AlertActivities.focus(mode, isOn: isOn))
        }
        if focus { focusMonitor.start() }
    }

    func stop() {
        power.stop()
        bluetooth.stop()
        focusMonitor.stop()
    }

    private func show(_ activity: IslandActivity) {
        AppState.shared.island.notify(activity, for: duration)
    }

    private func update(_ state: MacBattery) {
        for alert in battery.update(state, threshold: Int(threshold)) {
            switch alert {
            case .charging where charging:
                show(AlertActivities.charging(state.level))
            case .lowPower(let isOn) where lowPower:
                show(AlertActivities.lowPower(state.level, isOn: isOn))
            case .low where lowBattery:
                show(AlertActivities.low(state.level))
            default: break
            }
        }
    }

    private func update(_ all: [Accessory]) {
        for alert in accessories.update(all, threshold: Int(accessoryThreshold)) {
            switch alert {
            case .connected(let accessory) where connection: announce(accessory)
            case .low(let accessory) where lowAccessory:
                show(AlertActivities.accessory(accessory.symbol, level: accessory.level, isLow: true))
            default: break
            }
        }
    }

    private func wasAnnounced(_ name: String) -> Bool {
        announced[name].map { Date().timeIntervalSince($0) < 20 } ?? false
    }

    /// L'anneau de batterie, une seule fois par connexion.
    private func announce(_ accessory: Accessory) {
        guard !wasAnnounced(accessory.name) else { return }
        announced[accessory.name] = Date()
        show(AlertActivities.accessory(
            accessory.symbol, level: accessory.level, isLow: accessory.level <= Int(accessoryThreshold)))
    }

    /// macOS publie la batterie quelques secondes après la connexion: on l'attend, plus longtemps
    /// pour des écouteurs d'Apple, qui en ont toujours une. Sans batterie connue, une coche.
    private func connected(_ output: BluetoothOutput) {
        guard connection else { return }
        let name = output.name, hasBattery = output.symbol != nil
        Task {
            for _ in 0..<(hasBattery ? 30 : 8) {
                try? await Task.sleep(for: .seconds(0.5))
                if wasAnnounced(name) { return }
                if let accessory = Accessory.readAll().first(where: { $0.name == name }) { return announce(accessory) }
            }
            guard connection else { return }
            announced[name] = Date()
            show(AlertActivities.accessory(output.symbol ?? "headphones", level: nil, isLow: false))
        }
    }

    func settingsPage() -> AnyView { AnyView(AlertsPage(module: self)) }
}

private struct AlertsPage: View {
    @Bindable var module: AlertsModule

    var body: some View {
        Section(tr("Batterie du Mac", "Mac battery")) {
            Toggle(tr("Mise en charge", "Charging"), isOn: $module.charging)
            Toggle(tr("Mode économie d'énergie", "Low Power Mode"), isOn: $module.lowPower)
            Toggle(tr("Batterie faible", "Low battery"), isOn: $module.lowBattery)
            if module.lowBattery { ThresholdRow(value: $module.threshold) }
        }
        Section(tr("Appareils Bluetooth", "Bluetooth devices")) {
            Toggle(tr("Connexion", "Connection"), isOn: $module.connection)
            Toggle(tr("Batterie faible", "Low battery"), isOn: $module.lowAccessory)
            if module.lowAccessory { ThresholdRow(value: $module.accessoryThreshold) }
        }
        Section(tr("Concentration", "Focus")) {
            Toggle(tr("Activation et désactivation", "Turning on and off"), isOn: $module.focus)
        }
        Section {
            StepRow(title: tr("Durée des alertes", "Alert duration"), value: $module.duration, range: 2.5...6, step: 0.1, unit: " s")
        }
    }
}

private struct ThresholdRow: View {
    @Binding var value: Double
    var body: some View {
        StepRow(title: tr("Seuil", "Threshold"), value: $value, range: 10...30, unit: tr("\u{a0}%", "%"))
    }
}
