import AppKit
import CanifKit
import IslandKit
import Observation
import SwiftUI

/// Volume et luminosité: l'île les affiche à la place de macOS. Chacun s'active à part.
@MainActor
@Observable
final class LevelsModule: CanifModule {
    let id = "volume"
    var name: String { tr("Volume et luminosité", "Volume and Brightness") }
    let symbol = "speaker.wave.2"
    let permissions: [PermissionKind] = [.accessibility]
    let isAlwaysOn = true

    var replacesVolume = Stored.value("volume.replaces", false) { didSet { save("volume.replaces", replacesVolume) } }
    var replacesBrightness = Stored.value("brightness.replaces", false) { didSet { save("brightness.replaces", replacesBrightness) } }

    @ObservationIgnored private let keys = LevelKeyMonitor()
    @ObservationIgnored private let volume = LevelDisplay()
    @ObservationIgnored private let brightness = LevelDisplay(symbol: "sun.max.fill")
    @ObservationIgnored private var retry: Timer?

    private func save(_ key: String, _ value: Any) {
        UserDefaults.standard.set(value, forKey: key)
        updateKeys()
    }

    func start() {
        keys.handler = { [weak self] key, fine in
            MainActor.assumeIsolated { self?.handle(key, fine: fine) ?? false }
        }
        keys.onRelease = { key in
            MainActor.assumeIsolated {
                AppState.shared.island.strain(key == .brightnessUp || key == .brightnessDown ? "brightness" : "volume", toward: nil)
            }
        }
        updateKeys()
    }

    func stop() {
        retry?.invalidate()
        retry = nil
        keys.stop()
    }

    /// Les touches ne sont interceptées que si un affichage est activé. Sans Accessibilité, on
    /// réessaie jusqu'à ce que la case soit cochée.
    private func updateKeys() {
        retry?.invalidate()
        retry = nil
        guard replacesVolume || replacesBrightness else { return keys.stop() }
        guard !keys.start() else { return }
        retry = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated { if self?.keys.start() != false { timer.invalidate() } }
        }
    }

    private func handle(_ key: LevelKey, fine: Bool) -> Bool {
        switch key {
        case .volumeUp, .volumeDown, .mute: replacesVolume && changeVolume(key, fine: fine)
        case .brightnessUp, .brightnessDown: replacesBrightness && changeBrightness(up: key == .brightnessUp, fine: fine)
        }
    }

    private func changeVolume(_ key: LevelKey, fine: Bool) -> Bool {
        // Une sortie sans volume réglable reste à macOS.
        guard let current = AudioOutput.volume else { return false }
        var value = current
        if key == .mute {
            AudioOutput.isMuted.toggle()
        } else {
            value = LevelStep.next(current, up: key == .volumeUp, fine: fine)
            AudioOutput.volume = value
            if AudioOutput.isMuted, key == .volumeUp { AudioOutput.isMuted = false }
        }
        let muted = AudioOutput.isMuted
        volume.symbol = LevelDisplay.volumeSymbol(value, muted: muted, device: AudioOutput.deviceSymbol)
        volume.value = muted ? 0 : CGFloat(value)
        AppState.shared.island.notify(volume.activity(id: "volume"), for: 2, direct: true)
        strain("volume", key != .mute && LevelStep.isPastEnd(current, up: key == .volumeUp), up: key == .volumeUp)
        return true
    }

    private func changeBrightness(up: Bool, fine: Bool) -> Bool {
        guard let current = ScreenBrightness.value else { return false }
        let value = LevelStep.next(current, up: up, fine: fine)
        ScreenBrightness.value = value
        brightness.value = CGFloat(value)
        AppState.shared.island.notify(brightness.activity(id: "brightness"), for: 1.5, direct: true)
        strain("brightness", LevelStep.isPastEnd(current, up: up), up: up)
        return true
    }

    /// Au bout du niveau, l'île s'étire du côté où l'on pousse, tant que la touche est enfoncée.
    private func strain(_ id: String, _ isPastEnd: Bool, up: Bool) {
        AppState.shared.island.strain(id, toward: isPastEnd ? (up ? .trailing : .leading) : nil)
    }

    func settingsPage() -> AnyView { AnyView(LevelsPage(module: self)) }
}

private struct LevelsPage: View {
    @Bindable var module: LevelsModule

    var body: some View {
        Section {
            Toggle(tr("Volume", "Volume"), isOn: $module.replacesVolume)
            Toggle(tr("Luminosité de l'écran intégré", "Built-in display brightness"), isOn: $module.replacesBrightness)
        } footer: {
            Text(tr("Dans l'île, à la place de l'affichage de macOS.", "In the island, instead of the macOS display."))
        }
    }
}
