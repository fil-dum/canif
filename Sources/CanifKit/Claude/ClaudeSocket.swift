import Foundation

/// La prise locale où `claude-signal` dépose les signaux. Seul le compte de l'utilisateur y accède.
public final class ClaudeSocket: @unchecked Sendable {
    private var source: DispatchSourceRead?

    public init() {}

    /// - Returns: faux si la prise ne peut pas s'ouvrir.
    public func start(at url: URL = ClaudeHooks.socket, onEvent: @escaping @MainActor (ClaudeEvent) -> Void) -> Bool {
        stop()
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        unlink(url.path)
        let socket = Darwin.socket(AF_UNIX, SOCK_DGRAM, 0)
        guard socket >= 0 else { return false }
        let bound = Self.withAddress(url.path) { Darwin.bind(socket, $0, $1) }
        guard bound == 0 else {
            close(socket)
            return false
        }
        chmod(url.path, 0o600)
        let source = DispatchSource.makeReadSource(fileDescriptor: socket, queue: .main)
        source.setEventHandler {
            var buffer = [UInt8](repeating: 0, count: 8192)
            let count = recv(socket, &buffer, buffer.count, MSG_DONTWAIT)
            guard count > 0, let event = try? JSONDecoder().decode(ClaudeEvent.self, from: Data(buffer[..<count])) else { return }
            MainActor.assumeIsolated { onEvent(event) }
        }
        source.setCancelHandler { close(socket) }
        source.resume()
        self.source = source
        return true
    }

    public func stop() {
        source?.cancel()
        source = nil
    }

    static func withAddress<T>(_ path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T? {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let fits = withUnsafeMutableBytes(of: &address.sun_path) { bytes in
            guard path.utf8.count < bytes.count else { return false }
            bytes.copyBytes(from: path.utf8)
            return true
        }
        guard fits else { return nil }
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
    }
}
