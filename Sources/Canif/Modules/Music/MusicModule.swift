import AppKit
import CanifKit
import IslandKit
import Observation
import SwiftUI

/// La piste en cours dans l'île, et son panneau.
@MainActor
@Observable
final class MusicModule: CanifModule {
    enum Source: String, CaseIterable { case automatic, music, spotify }

    let id = "music"
    var name: String { tr("Musique", "Music") }
    let symbol = "music.note"
    var permissions: [PermissionKind] { followsSound ? [.systemAudio] : [] }

    @ObservationIgnored let state = MusicState()
    private(set) var isRelayAvailable = true

    var followsSound = Stored.value("music.followsSound", false) { didSet { save("followsSound", followsSound) } }
    var idleDelay = Stored.value("music.idleDelay", 3.0) { didSet { save("idleDelay", idleDelay) } }
    var hidesWithApp = Stored.value("music.hidesWithApp", false) { didSet { save("hidesWithApp", hidesWithApp) } }
    var progress = Stored.choice("music.progress", MusicState.ProgressStyle.gray) { didSet { save("progress", progress.rawValue) } }
    var firstButton = Stored.choice("music.firstButton", MusicState.FirstButton.shuffle) { didSet { save("firstButton", firstButton.rawValue) } }
    var source = Stored.choice("music.source", Source.automatic) { didSet { save("source", source.rawValue) } }

    @ObservationIgnored private lazy var relay = NowPlayingRelay(
        library: Bundle.main.bundleURL.appending(path: "Contents/Frameworks/libNowPlayingRelay.dylib"))
    @ObservationIgnored private lazy var levels = SystemAudioLevels { [weak self] in self?.receive($0) }
    @ObservationIgnored private var idle: Task<Void, Never>?
    @ObservationIgnored private var isIdle = true
    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored private var isRunning = false

    private func save(_ key: String, _ value: Any) {
        UserDefaults.standard.set(value, forKey: "music." + key)
        applySettings()
    }

    private func applySettings() {
        state.progressStyle = progress
        state.firstButton = firstButton
        if isRunning { refresh() }
    }

    func start() {
        isRunning = true
        applySettings()
        relay.onTrack = { [weak self] in self?.receive($0) }
        relay.onArtwork = { [weak self] in self?.state.receiveArtwork($0, $1) }
        relay.onAvailability = { [weak self] in self?.isRelayAvailable = $0 }
        relay.start()
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
    }

    func stop() {
        isRunning = false
        relay.stop()
        levels.stop()
        idle?.cancel()
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observer = nil
        state.update(nil)
        AppState.shared.island.remove("music")
    }

    private func receive(_ track: Track?) {
        let accepted = track.flatMap { isAccepted($0) ? $0 : nil }
        let wasPlaying = state.track?.isPlaying == true
        state.update(accepted)
        if accepted?.isPlaying == true {
            idle?.cancel()
            isIdle = false
        } else if accepted == nil {
            idle?.cancel()
            isIdle = true
        } else if wasPlaying {
            waitForIdle()
        }
        refresh()
    }

    private func isAccepted(_ track: Track) -> Bool {
        switch source {
        case .automatic: true
        case .music: track.app == "com.apple.Music"
        case .spotify: track.app == "com.spotify.client"
        }
    }

    /// Après une pause, l'île se replie au bout du délai choisi.
    private func waitForIdle() {
        idle?.cancel()
        idle = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .seconds(idleDelay))
            guard !Task.isCancelled else { return }
            // Pas sous la souris: on vient peut-être de mettre en pause par le bouton de l'aile.
            while AppState.shared.islandWindow.screens.contains(where: \.isHovering) {
                try? await Task.sleep(for: .seconds(0.5))
                guard !Task.isCancelled else { return }
            }
            isIdle = true
            refresh()
        }
    }

    private func refresh() {
        let island = AppState.shared.island
        let isHidden = hidesWithApp && state.track?.app != nil
            && NSWorkspace.shared.frontmostApplication?.bundleIdentifier == state.track?.app
        // Claude et le calendrier montrent aussi la pochette: ils lisent cet état.
        if state.isHidden != isHidden { state.isHidden = isHidden }
        if state.track != nil, !isIdle, !isHidden { island.set(state.activity) } else { island.remove("music") }
        updateLevels()
    }

    private func updateLevels() {
        guard followsSound, state.track?.isPlaying == true, levels.start() else {
            levels.stop()
            state.levels = nil
            return
        }
    }

    private func receive(_ new: [CGFloat]) {
        if followsSound, state.track?.isPlaying == true { state.levels = new }
    }

    func settingsPage() -> AnyView { AnyView(MusicPage(module: self)) }
}

private struct MusicPage: View {
    @Bindable var module: MusicModule

    var body: some View {
        if !module.isRelayAvailable {
            Section {
                Label(tr("macOS ne donne plus la piste en cours à canif.", "macOS no longer shares the current track with canif."), systemImage: "exclamationmark.triangle")
            }
        }
        Section(tr("Île", "Island")) {
            Toggle(isOn: $module.followsSound) {
                Text(tr("Onde qui suit le son", "Waveform follows the sound"))
                Text(tr("Rien n'est enregistré.", "Nothing is recorded."))
            }
            StepRow(title: tr("Replier après une pause de", "Fold after a pause of"), value: $module.idleDelay, range: 0...10, step: 0.1, unit: " s")
            Toggle(tr("Masquer quand l'app de musique est devant", "Hide while the music app is in front"), isOn: $module.hidesWithApp)
        }
        Section(tr("Panneau", "Panel")) {
            ChoiceTiles(title: tr("Barre de progression", "Progress bar"), selection: $module.progress, choices: [
                (.gray, tr("Grise", "Gray")), (.artwork, tr("Pochette", "Artwork")), (.gradient, tr("Dégradé", "Gradient")),
            ], background: .black) { ProgressPicture(style: $0) }
            ChoiceTiles(title: tr("Premier bouton", "First button"), selection: $module.firstButton, choices: [
                (.favorite, tr("Favori", "Favorite")), (.shuffle, tr("Aléatoire", "Shuffle")),
                (.repeat, tr("Répéter", "Repeat")), (.copy, tr("Lien", "Link")),
            ]) { Image(systemName: Self.symbol($0)).font(.system(size: 15, weight: .medium)) }
        }
        Section {
            Picker("Source", selection: $module.source) {
                Text(tr("Automatique", "Automatic")).tag(MusicModule.Source.automatic)
                Text("Music").tag(MusicModule.Source.music)
                Text("Spotify").tag(MusicModule.Source.spotify)
            }
        }
    }
    private static func symbol(_ button: MusicState.FirstButton) -> String {
        switch button {
        case .favorite: "star"
        case .shuffle: "shuffle"
        case .repeat: "repeat"
        case .copy: "link"
        }
    }
}

/// La barre de progression dans sa vignette, avec les couleurs d'une pochette d'exemple.
private struct ProgressPicture: View {
    let style: MusicState.ProgressStyle

    var body: some View {
        Capsule().fill(.white.opacity(0.18))
            .overlay(alignment: .leading) {
                GeometryReader { Capsule().fill(fill).frame(width: $0.size.width * 0.62) }
            }
            .frame(height: 5)
            .padding(.horizontal, 18)
    }

    private var fill: AnyShapeStyle {
        switch style {
        case .gray: AnyShapeStyle(.white.opacity(0.6))
        case .artwork: AnyShapeStyle(Color.orange)
        case .gradient: AnyShapeStyle(LinearGradient(colors: [.orange, .pink], startPoint: .leading, endPoint: .trailing))
        }
    }
}
