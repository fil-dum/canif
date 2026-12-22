import Foundation

// Cette bibliothèque tourne dans `perl`, pas dans canif: macOS ne donne la piste en cours qu'à un
// programme signé Apple. Elle écrit sur la sortie standard une
// ligne JSON par changement, et s'arrête quand canif ferme l'entrée standard.

private typealias InfoBlock = @convention(block) (CFDictionary?) -> Void
private typealias BoolBlock = @convention(block) (Bool) -> Void
private typealias ClientBlock = @convention(block) (AnyObject?) -> Void

@_cdecl("canif_relay_run")
public func canifRelayRun() {
    guard let relay = Relay() else { exit(1) }
    relay.start()
    RunLoop.main.run()
}

private final class Relay {
    private let library: UnsafeMutableRawPointer
    private var lastLine = ""
    private var lastArtwork = ""
    private var pending = false

    init?() {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW) else { return nil }
        library = handle
    }

    private func function<T>(_ name: String, as type: T.Type) -> T? {
        dlsym(library, name).map { unsafeBitCast($0, to: type) }
    }

    func start() {
        function("MRMediaRemoteRegisterForNowPlayingNotifications", as: (@convention(c) (DispatchQueue) -> Void).self)?(.main)
        for name in ["NowPlayingInfoDidChange", "NowPlayingApplicationDidChange", "NowPlayingApplicationIsPlayingDidChange"] {
            NotificationCenter.default.addObserver(
                forName: .init("kMRMediaRemote\(name)Notification"), object: nil, queue: .main
            ) { [weak self] _ in self?.readSoon() }
        }
        // Filet de sécurité: une notification manquée se rattrape en deux secondes.
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.read() }
        FileHandle.standardInput.readabilityHandler = { handle in
            if handle.availableData.isEmpty { exit(0) }
        }
        read()
    }

    private func readSoon() {
        guard !pending else { return }
        pending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
            self?.pending = false
            self?.read()
        }
    }

    private func read() {
        guard let getInfo = function("MRMediaRemoteGetNowPlayingInfo", as: (@convention(c) (DispatchQueue, @escaping InfoBlock) -> Void).self),
              let getPlaying = function("MRMediaRemoteGetNowPlayingApplicationIsPlaying", as: (@convention(c) (DispatchQueue, @escaping BoolBlock) -> Void).self),
              let getClient = function("MRMediaRemoteGetNowPlayingClient", as: (@convention(c) (DispatchQueue, @escaping ClientBlock) -> Void).self)
        else { return }
        getClient(.main) { client in
            let app = client?.perform(NSSelectorFromString("bundleIdentifier"))?.takeUnretainedValue() as? String
            let parent = client?.perform(NSSelectorFromString("parentApplicationBundleIdentifier"))?.takeUnretainedValue() as? String
            getPlaying(.main) { playing in
                getInfo(.main) { info in
                    self.readCommands { commands in
                        self.send(info as? [String: Any] ?? [:], app: parent ?? app, playing: playing, commands: commands)
                    }
                }
            }
        }
    }

    /// Ce que l'app de musique accepte, et l'état de l'aléatoire, de la répétition et du favori.
    private func readCommands(_ done: @escaping ([String: Any]) -> Void) {
        typealias Get = @convention(c) (DispatchQueue, @escaping @convention(block) (CFArray?) -> Void) -> Void
        guard let get = function("MRMediaRemoteGetSupportedCommands", as: Get.self) else { return done([:]) }
        get(.main) { list in
            var result: [String: Any] = [:]
            for command in list as? [NSObject] ?? [] {
                guard let number = command.value(forKey: "command") as? Int,
                      let enabled = command.value(forKey: "isEnabled") as? Bool, enabled
                else { continue }
                let options = command.value(forKey: "options") as? [String: Any] ?? [:]
                switch number {
                case 21: result["liked"] = options["kMRMediaRemoteCommandInfoIsActiveKey"] as? Bool ?? false
                case 24: result["canSeek"] = true
                case 25: result["repeat"] = options["kMRMediaRemoteCommandInfoRepeatMode"] as? Int ?? 1
                case 26: result["shuffle"] = options["kMRMediaRemoteCommandInfoShuffleMode"] as? Int ?? 1
                default: break
                }
            }
            done(result)
        }
    }

    /// L'identifiant du morceau chez Apple Music.
    private func readDetails() -> [String: Any] {
        guard let request = NSClassFromString("MRNowPlayingRequest") as AnyObject?,
              let item = request.perform(NSSelectorFromString("localNowPlayingItem"))?.takeUnretainedValue() as? NSObject,
              let metadata = item.value(forKey: "metadata") as? NSObject
        else { return [:] }
        func read(_ object: NSObject, _ key: String) -> Any? {
            object.responds(to: NSSelectorFromString(key)) ? object.value(forKey: key) : nil
        }
        var result: [String: Any] = [:]
        if let store = read(metadata, "iTunesStoreIdentifier") as? Int, store > 0 { result["storeID"] = store }
        return result
    }

    private func send(_ info: [String: Any], app: String?, playing: Bool, commands: [String: Any]) {
        func value(_ key: String) -> Any? { info["kMRMediaRemoteNowPlayingInfo" + key] }
        var message: [String: Any] = ["playing": playing]
        message.merge(commands) { $1 }
        message.merge(readDetails()) { $1 }
        message["app"] = app
        for (name, key) in [("title", "Title"), ("artist", "Artist"), ("album", "Album"), ("id", "ContentItemIdentifier")] {
            message[name] = value(key) as? String
        }
        for (name, key) in [("duration", "Duration"), ("elapsed", "ElapsedTime"), ("rate", "PlaybackRate")] {
            message[name] = value(key) as? Double
        }
        message["timestamp"] = (value("Timestamp") as? Date)?.timeIntervalSince1970
        message["explicit"] = value("IsExplicitTrack") as? Bool
        let artwork = value("ArtworkData") as? Data
        let artworkID = value("ArtworkIdentifier") as? String ?? artwork.map { "\($0.count)-\($0.hashValue)" }
        message["artwork"] = artworkID
        // La pochette part seule, une fois, avant la piste qui la cite.
        if let artwork, let artworkID, artworkID != lastArtwork {
            lastArtwork = artworkID
            write(["artworkData": artwork.base64EncodedString(), "artwork": artworkID])
        }
        guard let line = Self.json(message), line != lastLine else { return }
        lastLine = line
        write(message)
    }

    private static func json(_ object: [String: Any]) -> String? {
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])).map { String(decoding: $0, as: UTF8.self) }
    }

    private func write(_ message: [String: Any]) {
        guard let line = Self.json(message) else { return }
        FileHandle.standardOutput.write(Data((line + "\n").utf8))
    }
}
