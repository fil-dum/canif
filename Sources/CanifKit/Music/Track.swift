import Foundation

/// La piste en cours, telle que le relais la décrit (Sources/NowPlayingRelay).
public struct Track: Equatable, Sendable, Decodable {
    /// Les valeurs de MediaRemote.
    public enum RepeatMode: Int, Sendable, Decodable {
        case off = 1, one = 2, all = 3

        /// L'ordre du bouton: tout, une seule, rien.
        var next: Self {
            switch self {
            case .off: .all
            case .all: .one
            case .one: .off
            }
        }
    }

    public var app: String?
    public var id: String?
    public var title: String
    public var artist: String
    public var isPlaying: Bool
    public var duration: Double
    public var isExplicit: Bool
    public var artworkID: String?
    /// Nil quand l'app de musique ne gère pas la fonction.
    public var isShuffled: Bool?
    public var repeatMode: RepeatMode?
    public var isLiked: Bool?
    public var canSeek: Bool
    public var storeID: Int?
    private var elapsed: Double
    private var timestamp: Double?
    private var rate: Double

    public init(
        app: String? = nil, title: String, artist: String = "", isPlaying: Bool = true, duration: Double = 0,
        elapsed: Double = 0, timestamp: Double? = nil, isExplicit: Bool = false, isShuffled: Bool? = nil,
        repeatMode: RepeatMode? = nil, isLiked: Bool? = nil, storeID: Int? = nil
    ) {
        self.app = app
        self.title = title
        self.artist = artist
        self.isPlaying = isPlaying
        self.duration = duration
        self.elapsed = elapsed
        self.timestamp = timestamp
        self.isExplicit = isExplicit
        self.isShuffled = isShuffled
        self.repeatMode = repeatMode
        self.isLiked = isLiked
        self.storeID = storeID
        canSeek = true
        rate = 1
    }

    private enum CodingKeys: String, CodingKey {
        case app, id, title, artist, playing, duration, elapsed, timestamp, rate, explicit, artwork
        case shuffle, `repeat`, liked, canSeek, storeID
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        app = try values.decodeIfPresent(String.self, forKey: .app)
        id = try values.decodeIfPresent(String.self, forKey: .id)
        title = try values.decodeIfPresent(String.self, forKey: .title) ?? ""
        artist = try values.decodeIfPresent(String.self, forKey: .artist) ?? ""
        isPlaying = try values.decodeIfPresent(Bool.self, forKey: .playing) ?? false
        duration = try values.decodeIfPresent(Double.self, forKey: .duration) ?? 0
        elapsed = try values.decodeIfPresent(Double.self, forKey: .elapsed) ?? 0
        timestamp = try values.decodeIfPresent(Double.self, forKey: .timestamp)
        rate = try values.decodeIfPresent(Double.self, forKey: .rate) ?? 1
        isExplicit = try values.decodeIfPresent(Bool.self, forKey: .explicit) ?? false
        artworkID = try values.decodeIfPresent(String.self, forKey: .artwork)
        isShuffled = try values.decodeIfPresent(Int.self, forKey: .shuffle).map { $0 > 1 }
        repeatMode = try values.decodeIfPresent(Int.self, forKey: .repeat).map { RepeatMode(rawValue: $0) ?? .off }
        isLiked = try values.decodeIfPresent(Bool.self, forKey: .liked)
        canSeek = try values.decodeIfPresent(Bool.self, forKey: .canSeek) ?? false
        storeID = try values.decodeIfPresent(Int.self, forKey: .storeID)
    }

    /// Où en est la lecture, en secondes. Le relais donne une position et l'heure où elle était vraie.
    public func position(at date: Date) -> Double {
        var position = elapsed
        if isPlaying, let timestamp { position += max(0, date.timeIntervalSince1970 - timestamp) * max(rate, 0) }
        return duration > 0 ? min(position, duration) : position
    }

    public mutating func seek(to position: Double, at date: Date) {
        elapsed = position
        timestamp = date.timeIntervalSince1970
    }

    /// Le lien à copier: Apple Music ou Spotify; nil pour une piste sans lien (fichier local, navigateur).
    public var link: URL? {
        if let storeID { return URL(string: "https://music.apple.com/song/\(storeID)") }
        if let id, id.hasPrefix("spotify:track:") {
            return URL(string: "https://open.spotify.com/track/" + id.dropFirst("spotify:track:".count))
        }
        return nil
    }

    /// « Titre (feat. Untel) [Remix] » donne « Titre ». Un titre tout entre parenthèses reste tel quel.
    public static func shortened(_ title: String) -> String {
        let short = title
            .replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+(feat\.|ft\.|featuring)\s.*$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespaces)
        return short.isEmpty ? title : short
    }

    /// 75 donne « 1:15 ».
    public static func time(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.isFinite ? seconds : 0))
        let (hours, minutes, rest) = (total / 3600, total / 60 % 60, total % 60)
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
    }
}
