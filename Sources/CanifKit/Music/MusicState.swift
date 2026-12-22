import AppKit
import Observation

/// Ce que l'île sait de la musique: la piste, sa pochette, ses couleurs, et les réglages des vues.
@MainActor
@Observable
public final class MusicState {
    public enum ProgressStyle: String, CaseIterable, Sendable { case gray, artwork, gradient }
    public enum FirstButton: String, CaseIterable, Sendable { case favorite, shuffle, `repeat`, copy }

    public private(set) var track: Track?
    /// L'app de musique est devant et le réglage demande alors de la cacher: ni pochette ni lecteur,
    /// même à côté de Claude ou du calendrier.
    public var isHidden = false
    /// La musique joue et peut paraître dans l'île.
    public var isShowing: Bool { track?.isPlaying == true && !isHidden }
    public private(set) var artwork: NSImage?
    public private(set) var palette = ArtworkPalette.gray
    /// -1 après « précédent », 1 sinon: le sens du pivot de la pochette.
    public private(set) var direction: Double = 1

    // Réglages.
    public var progressStyle = ProgressStyle.gray
    public var firstButton = FirstButton.shuffle
    /// Les niveaux du son en direct, de 0 à 1; nil: l'onde est dessinée sans écouter.
    public var levels: [CGFloat]?

    // Le curseur de volume, sous le bouton de sortie audio.
    public var showsVolume = false
    public var volume: Double = 0
    public var outputSymbol = "laptopcomputer"

    /// Faux pour les aperçus: aucune commande n'est envoyée.
    @ObservationIgnored private let sendsCommands: Bool
    /// Ce que Music répond quand le système ne dit rien de l'ordre de lecture de la file.
    private var musicShuffle: Bool?
    private var musicRepeat: Track.RepeatMode?
    @ObservationIgnored private var artworkID: String?
    @ObservationIgnored private var waiting: Task<Void, Never>?

    public init(sendsCommands: Bool = true) { self.sendsCommands = sendsCommands }

    public var title: String {
        track.map { Track.shortened($0.title) } ?? ""
    }

    // MARK: Relais

    public func update(_ new: Track?) {
        guard var new else {
            track = nil
            return
        }
        if new.isLiked == nil, new.app == MusicFavorite.app, sendsCommands {
            // L'état ne change qu'avec la piste: on ne le relit pas à chaque seconde.
            new.isLiked = new.title == track?.title ? track?.isLiked : MusicFavorite.read()
        }
        if new.title != track?.title {
            waiting?.cancel()
            if track == nil { readPlaybackOrder(of: new) }
        }
        track = new
        guard new.artworkID != artworkID else { return }
        // La pochette arrive un peu après le titre. Sans nouvelle d'elle, une tuile la remplace.
        waiting?.cancel()
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(new.artworkID == nil ? 600 : 1500))
            guard !Task.isCancelled, let self, self.track?.artworkID != self.artworkID else { return }
            self.setArtwork(nil, id: self.track?.artworkID)
        }
    }

    public func receiveArtwork(_ id: String, _ data: Data) {
        waiting?.cancel()
        setArtwork(NSImage(data: data), id: id)
    }

    public func setArtwork(_ image: NSImage?, id: String?) {
        artworkID = id
        artwork = image
        palette = image?.cgImage(forProposedRect: nil, context: nil, hints: nil).flatMap(ArtworkPalette.init) ?? .gray
    }

    // MARK: Gestes

    public func togglePlayPause() { if sendsCommands { MediaCommands.togglePlayPause() } }

    public func next() {
        direction = 1
        if sendsCommands { MediaCommands.next() }
    }

    public func previous() {
        direction = -1
        if sendsCommands { MediaCommands.previous() }
    }

    public func seek(to fraction: Double) {
        guard let duration = track?.duration, duration > 0 else { return }
        track?.seek(to: duration * fraction, at: Date())
        if sendsCommands { MediaCommands.seek(to: duration * fraction) }
    }

    /// Ouvre l'app qui joue.
    public func openApp() {
        guard sendsCommands, let app = track?.app,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app)
        else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    /// Relit l'ordre de lecture dans Music, sans jamais demander l'autorisation.
    public func refreshPlaybackOrder() {
        if let track { readPlaybackOrder(of: track) }
    }

    private func readPlaybackOrder(of track: Track) {
        guard sendsCommands, track.app == MusicFavorite.app else { return }
        switch firstButton {
        case .shuffle where track.isShuffled == nil: if let on = MusicOrder.readShuffle() { musicShuffle = on }
        case .repeat where track.repeatMode == nil: if let mode = MusicOrder.readRepeat() { musicRepeat = mode }
        default: break
        }
    }

    /// Ce que montre le premier bouton; grisé quand l'app de musique ne gère pas la fonction.
    public var firstButtonLook: (symbol: String, isActive: Bool, isEnabled: Bool)? {
        guard let track else { return nil }
        switch firstButton {
        case .shuffle:
            let isMusic = track.app == MusicFavorite.app
            return ("shuffle", track.isShuffled ?? (isMusic ? musicShuffle : nil) ?? false, track.isShuffled != nil || isMusic)
        case .repeat:
            let isMusic = track.app == MusicFavorite.app
            let mode = track.repeatMode ?? (isMusic ? musicRepeat : nil) ?? .off
            return (mode == .one ? "repeat.1" : "repeat", mode != .off, track.repeatMode != nil || isMusic)
        case .favorite:
            guard track.isLiked != nil || track.app == MusicFavorite.app else { return nil }
            return (track.isLiked == true ? "star.fill" : "star", false, true)
        case .copy: return ("link", false, track.link != nil)
        }
    }

    public func pressFirstButton() {
        guard let track, sendsCommands else { return }
        switch firstButton {
        case .shuffle:
            guard let on = track.isShuffled else {
                if track.app == MusicFavorite.app, let on = MusicOrder.toggleShuffle() { musicShuffle = on }
                return
            }
            MediaCommands.setShuffle(!on)
            self.track?.isShuffled = !on
        case .repeat:
            guard let mode = track.repeatMode else {
                if track.app == MusicFavorite.app, let mode = MusicOrder.cycleRepeat() { musicRepeat = mode }
                return
            }
            let next = mode.next
            MediaCommands.setRepeat(next)
            self.track?.repeatMode = next
        case .favorite:
            if track.app == MusicFavorite.app {
                if let liked = MusicFavorite.toggle() { self.track?.isLiked = liked }
            } else {
                MediaCommands.like()
                self.track?.isLiked = !(track.isLiked ?? false)
            }
        case .copy:
            guard let link = track.link else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(link.absoluteString, forType: .string)
        }
    }

    public func toggleVolume() {
        refreshOutput()
        showsVolume.toggle()
    }

    public func refreshOutput() {
        guard sendsCommands else { return }
        volume = Double(AudioOutput.isMuted ? 0 : AudioOutput.volume ?? 0)
        outputSymbol = AudioOutput.outputSymbol
    }

    public func setVolume(_ value: Double) {
        volume = min(1, max(0, value))
        guard sendsCommands else { return }
        if AudioOutput.isMuted { AudioOutput.isMuted = false }
        AudioOutput.volume = Float(volume)
    }
}
