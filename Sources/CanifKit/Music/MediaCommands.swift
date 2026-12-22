import AppKit

/// Les gestes envoyés à l'app de musique, par MediaRemote: aucune permission.
@MainActor
public enum MediaCommands {
    private static let library = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY)

    private static func function<T>(_ name: String, as type: T.Type) -> T? {
        guard let library, let symbol = dlsym(library, name) else { return nil }
        return unsafeBitCast(symbol, to: type)
    }

    private static func send(_ command: Int) {
        _ = function("MRMediaRemoteSendCommand", as: (@convention(c) (Int, CFDictionary?) -> Bool).self)?(command, nil)
    }

    public static func togglePlayPause() { send(2) }
    public static func next() { send(4) }
    public static func previous() { send(5) }
    public static func like() { send(21) }

    public static func seek(to seconds: Double) {
        function("MRMediaRemoteSetElapsedTime", as: (@convention(c) (Double) -> Void).self)?(seconds)
    }

    public static func setShuffle(_ on: Bool) {
        function("MRMediaRemoteSetShuffleMode", as: (@convention(c) (Int32) -> Void).self)?(on ? 3 : 1)
    }

    public static func setRepeat(_ mode: Track.RepeatMode) {
        function("MRMediaRemoteSetRepeatMode", as: (@convention(c) (Int32) -> Void).self)?(Int32(mode.rawValue))
    }
}

/// Le favori de Music. MediaRemote le refuse pour un fichier de la bibliothèque: il faut alors
/// demander à Music, et macOS demande d'autoriser canif, au premier clic seulement.
@MainActor
public enum MusicFavorite {
    public static let app = "com.apple.Music"

    /// L'état, si canif a déjà l'autorisation; ne la demande jamais.
    public static func read() -> Bool? {
        guard isAllowed else { return nil }
        return run("get favorited of current track")?.booleanValue
    }

    /// Bascule, et donne le nouvel état. Peut faire paraître la demande de macOS.
    public static func toggle() -> Bool? {
        run("set favorited of current track to not (favorited of current track)")
        return run("get favorited of current track")?.booleanValue
    }

    static var isAllowed: Bool {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: app).isEmpty else { return false }
        var target = AEDesc()
        let data = Data(app.utf8)
        let status = data.withUnsafeBytes { AECreateDesc(typeApplicationBundleID, $0.baseAddress, data.count, &target) }
        guard status == noErr else { return false }
        defer { AEDisposeDesc(&target) }
        return AEDeterminePermissionToAutomateTarget(&target, typeWildCard, typeWildCard, false) == noErr
    }

    @discardableResult
    static func run(_ line: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = NSAppleScript(source: "tell application id \"\(app)\" to \(line)")?.executeAndReturnError(&error)
        return error == nil ? result : nil
    }
}

/// L'ordre de lecture de Music, demandé à Music lui-même: le système ne l'annonce pas pour toutes
/// ses files.
@MainActor
enum MusicOrder {
    /// Ne demandent jamais l'autorisation.
    static func readShuffle() -> Bool? {
        MusicFavorite.isAllowed ? MusicFavorite.run("get shuffle enabled")?.booleanValue : nil
    }

    static func readRepeat() -> Track.RepeatMode? { MusicFavorite.isAllowed ? mode() : nil }

    /// Changent le réglage et donnent le nouvel état. Peuvent faire paraître la demande de macOS.
    static func toggleShuffle() -> Bool? {
        MusicFavorite.run("set shuffle enabled to not shuffle enabled")
        return MusicFavorite.run("get shuffle enabled")?.booleanValue
    }

    static func cycleRepeat() -> Track.RepeatMode? {
        guard let next = mode()?.next else { return nil }
        let name = switch next { case .off: "off"; case .one: "one"; case .all: "all" }
        MusicFavorite.run("set song repeat to \(name)")
        return mode()
    }

    private static func mode() -> Track.RepeatMode? {
        switch MusicFavorite.run("get (song repeat as text)")?.stringValue {
        case "off": .off
        case "one": .one
        case "all": .all
        default: nil
        }
    }
}
