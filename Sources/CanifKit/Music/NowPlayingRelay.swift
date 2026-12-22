import Foundation

/// Lance le relais vers la piste en cours et lit ce qu'il écrit. macOS ne donne la piste qu'à un
/// programme signé Apple: `perl` charge une petite bibliothèque de canif, qui la lui demande.
@MainActor
public final class NowPlayingRelay {
    public var onTrack: ((Track?) -> Void)?
    public var onArtwork: ((String, Data) -> Void)?
    /// Faux quand le relais s'arrête sans cesse: macOS l'a peut-être fermé.
    public var onAvailability: ((Bool) -> Void)?

    private let library: URL
    private var process: Process?
    private var input: Pipe?
    private var buffer = Data()
    private var failures = 0
    private var retry: Task<Void, Never>?

    private static let script = """
        use DynaLoader; my $l = DynaLoader::dl_load_file($ARGV[0], 0) or die DynaLoader::dl_error(); \
        DynaLoader::dl_install_xsub("main::run", DynaLoader::dl_find_symbol($l, "canif_relay_run")); run();
        """

    public init(library: URL) { self.library = library }

    public func start() {
        guard process == nil else { return }
        let process = Process(), output = Pipe(), input = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = ["-e", Self.script, library.path]
        process.standardOutput = output
        process.standardInput = input
        process.standardError = FileHandle.nullDevice
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.receive(data) } }
        }
        process.terminationHandler = { [weak self] ended in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.ended(ended) } }
        }
        self.process = process
        self.input = input
        buffer = Data()
        do { try process.run() } catch { ended(process) }
    }

    public func stop() {
        retry?.cancel()
        let running = process
        process = nil
        // Fermer l'entrée suffit: le relais s'arrête de lui-même.
        try? input?.fileHandleForWriting.close()
        input = nil
        running?.terminate()
    }

    private func ended(_ ended: Process) {
        guard ended === process else { return }
        process = nil
        input = nil
        onTrack?(nil)
        failures += 1
        if failures == 4 { onAvailability?(false) }
        let delay = min(60, pow(2, Double(failures)))
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            if !Task.isCancelled { self?.start() }
        }
    }

    private func receive(_ data: Data) {
        buffer.append(data)
        while let end = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<end]
            buffer.removeSubrange(buffer.startIndex...end)
            read(Data(line))
        }
    }

    private struct Artwork: Decodable { var artworkData: Data; var artwork: String }

    private func read(_ line: Data) {
        let decoder = JSONDecoder()
        if let artwork = try? decoder.decode(Artwork.self, from: line) {
            onArtwork?(artwork.artwork, artwork.artworkData)
        } else if let track = try? decoder.decode(Track.self, from: line) {
            if failures >= 4 { onAvailability?(true) }
            failures = 0
            onTrack?(track.title.isEmpty ? nil : track)
        }
    }
}
