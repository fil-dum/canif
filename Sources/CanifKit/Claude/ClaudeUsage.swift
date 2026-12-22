import Foundation

/// Les limites d'usage de l'abonnement, lues par `claude -p "/usage"`: la commande répond sans
/// appeler de modèle, donc sans rien consommer.
public struct ClaudeUsage: Equatable, Sendable {
    public struct Window: Equatable, Sendable {
        public var percent: Int
        public var resets: Date?

        public init(percent: Int, resets: Date? = nil) {
            self.percent = percent
            self.resets = resets
        }
    }

    public var session: Window?
    public var week: Window?

    public init(session: Window?, week: Window?) {
        self.session = session
        self.week = week
    }

    /// « Current session: 3% used · 2h 4m of 5h · resets Dec 17 at 1:50am (America/Toronto) ».
    /// Nil si le texte ne contient aucune des deux limites.
    public init?(report: String, now: Date = Date()) {
        func window(_ title: String) -> Window? {
            guard let line = report.split(separator: "\n").first(where: { $0.hasPrefix(title) }),
                  let percent = line.firstMatch(of: #/(\d+)(?:\.\d+)?% used/#).flatMap({ Int($0.1) })
            else { return nil }
            let resets = line.firstMatch(of: #/resets (.+?) \((.+?)\)/#).flatMap { Self.date(String($0.1), zone: String($0.2), now: now) }
            return Window(percent: min(100, percent), resets: resets)
        }
        session = window("Current session:")
        week = window("Current week (all models):")
        if session == nil, week == nil { return nil }
    }

    /// « Dec 17 at 1:50am », « Dec 19 at 6pm » ou « 6pm »: la prochaine date qui correspond.
    static func date(_ text: String, zone: String, now: Date) -> Date? {
        guard let zone = TimeZone(identifier: zone),
              let match = text.wholeMatch(of: #/(?:([A-Z][a-z]{2}) (\d+) at )?(\d+)(?::(\d+))?(am|pm)/#),
              let hour = Int(match.3)
        else { return nil }
        var parts = DateComponents(hour: hour % 12 + (match.5 == "pm" ? 12 : 0), minute: match.4.flatMap { Int($0) } ?? 0)
        if let month = match.1, let day = match.2 {
            let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
            guard let index = months.firstIndex(of: String(month)) else { return nil }
            parts.month = index + 1
            parts.day = Int(day)
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.nextDate(after: now, matching: parts, matchingPolicy: .nextTime)
    }

    /// Où l'installateur de Claude Code et Homebrew posent la commande.
    static var command: URL? {
        [FileManager.default.homeDirectoryForCurrentUser.path + "/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
            .map { URL(fileURLWithPath: $0) }
    }

    /// Nil sans la commande `claude`, sans connexion, ou si sa réponse a changé de forme.
    public static func read() async -> ClaudeUsage? {
        guard let command else { return nil }
        return await Task.detached(priority: .utility) {
            let process = Process(), output = Pipe()
            process.executableURL = command
            // Sans les réglages de l'utilisateur: ni ses hooks, ni ses serveurs, ni de trace de session.
            process.arguments = ["-p", "/usage", "--setting-sources", "", "--strict-mcp-config", "--no-session-persistence"]
            process.currentDirectoryURL = FileManager.default.temporaryDirectory
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return nil }
            let limit = DispatchWorkItem { process.terminate() }
            DispatchQueue.global().asyncAfter(deadline: .now() + 20, execute: limit)
            let data = output.fileHandleForReading.readDataToEndOfFile()
            limit.cancel()
            return ClaudeUsage(report: String(decoding: data, as: UTF8.self))
        }.value
    }
}
