import Foundation

/// Un signal de Claude Code, tel que `claude-signal` l'envoie: rien du contenu de la conversation.
public struct ClaudeEvent: Codable, Equatable, Sendable {
    public var session: String
    public var name: String
    public var tool: String?
    /// Le dossier du projet.
    public var project: String
    public var pid: Int32
    /// L'app d'où vient la session (Claude, Terminal…).
    public var app: String?
    /// `claude-desktop`, `cli`, `sdk-cli`…
    public var entry: String?
    /// Vrai pour un sous-agent.
    public var isAgent: Bool
    /// Le fichier de la session.
    public var transcript: String?

    public init(
        session: String, name: String, tool: String? = nil, project: String = "", pid: Int32 = 0,
        app: String? = nil, entry: String? = nil, isAgent: Bool = false,
        transcript: String? = nil
    ) {
        self.session = session
        self.name = name
        self.tool = tool
        self.project = project
        self.pid = pid
        self.app = app
        self.entry = entry
        self.isAgent = isAgent
        self.transcript = transcript
    }

    /// Les outils par lesquels Claude attend une réponse.
    public static let askingTools = ["AskUserQuestion", "ExitPlanMode"]

    public var isAsking: Bool {
        name == "PermissionRequest" || (name == "PreToolUse" && tool.map(Self.askingTools.contains) == true)
    }
}

public struct ClaudeSession: Identifiable, Equatable, Sendable {
    /// Dans l'ordre d'urgence.
    public enum Phase: Int, Sendable { case waiting, failed, working, done }

    public let id: String
    public var name: String
    public var app: String?
    public var pid: Int32
    public var phase: Phase
    /// Le début du tour.
    public var started: Date
    /// Le début de la phase.
    public var since: Date
    /// L'outil qui attend une réponse.
    var tool: String?
    /// Le fichier de la session, et la part de son contexte déjà occupée (0 à 1).
    public var transcript: String?
    public var context: Double?

    public init(id: String, name: String, app: String? = nil, pid: Int32 = 0, phase: Phase = .working, started: Date, since: Date? = nil) {
        self.id = id
        self.name = name
        self.app = app
        self.pid = pid
        self.phase = phase
        self.started = started
        self.since = since ?? started
    }

    /// Le temps à montrer: depuis le début du tour, depuis la question, ou la durée du tour fini.
    public func seconds(at now: Date) -> Double {
        switch phase {
        case .working: now.timeIntervalSince(started)
        case .waiting: now.timeIntervalSince(since)
        case .done, .failed: since.timeIntervalSince(started)
        }
    }

    /// « 0m », « 12m », « 2h ».
    public static func text(_ seconds: Double) -> String {
        let minutes = Int(max(0, seconds) / 60)
        return minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h"
    }

    /// Le nom du projet; une copie de travail (`.claude/worktrees/…`) porte celui de son dépôt.
    static func name(_ project: String) -> String {
        let path = project.range(of: "/.claude/worktrees/").map { String(project[..<$0.lowerBound]) } ?? project
        let name = (path as NSString).lastPathComponent
        return name.isEmpty || name == "/" ? "Claude" : name
    }
}

/// Les sessions ouvertes, mises à jour par les signaux.
public struct ClaudeSessions: Equatable, Sendable {
    public enum Change: Equatable, Sendable {
        case asked(String, isPermission: Bool)
        case finished(String)
        case failed(String)
    }

    private(set) var byID: [String: ClaudeSession] = [:]

    public init() {}

    /// Les plus urgentes d'abord; à urgence égale, la plus ancienne.
    public var sorted: [ClaudeSession] {
        byID.values.sorted { ($0.phase.rawValue, $0.since, $0.id) < ($1.phase.rawValue, $1.since, $1.id) }
    }

    public subscript(id: String) -> ClaudeSession? { byID[id] }

    /// - Returns: ce qui mérite d'être annoncé.
    public mutating func apply(_ event: ClaudeEvent, at now: Date) -> Change? {
        defer { if let transcript = event.transcript, !event.isAgent { byID[event.session]?.transcript = transcript } }
        // `claude -p` et les programmes qui pilotent Claude: personne ne les attend à l'écran.
        guard event.entry?.hasPrefix("sdk") != true else { return nil }
        let id = event.session
        if event.isAsking {
            var session = byID[id] ?? new(event, now)
            guard session.phase != .waiting else { return nil }
            session.phase = .waiting
            session.since = now
            session.tool = event.tool
            byID[id] = session
            return .asked(id, isPermission: event.tool.map(ClaudeEvent.askingTools.contains) != true)
        }
        switch event.name {
        case "UserPromptSubmit":
            var session = byID[id] ?? new(event, now)
            if session.phase == .done || session.phase == .failed { session.started = now }
            if session.phase != .working { session.since = now }
            session.phase = .working
            session.pid = event.pid
            session.app = event.app
            byID[id] = session
        case "PostToolUse", "PostToolUseFailure":
            guard !event.isAgent else { return nil }
            guard var session = byID[id] else {
                byID[id] = new(event, now)
                return nil
            }
            let elapsed = now.timeIntervalSince(session.since)
            switch session.phase {
            case .working: return nil
            // Un outil lancé en même temps peut finir pendant que l'autre attend encore.
            case .waiting where session.tool != event.tool && elapsed < 5: return nil
            // Le signal du dernier outil peut arriver juste après celui de la fin.
            case .done where elapsed < 1, .failed where elapsed < 1: return nil
            case .waiting: break
            case .done, .failed: session.started = now
            }
            session.phase = .working
            session.since = now
            byID[id] = session
        case "Stop", "StopFailure":
            guard !event.isAgent, var session = byID[id], session.phase != .done else { return nil }
            let failed = event.name == "StopFailure"
            session.phase = failed ? .failed : .done
            session.since = now
            byID[id] = session
            return failed ? .failed(id) : .finished(id)
        case "Interrupt", "SessionEnd":
            byID[id] = nil
        default: break
        }
        return nil
    }

    public mutating func setContext(_ context: Double, of id: String) { byID[id]?.context = context }

    private func new(_ event: ClaudeEvent, _ now: Date) -> ClaudeSession {
        ClaudeSession(id: event.session, name: ClaudeSession.name(event.project), app: event.app, pid: event.pid, started: now)
    }

    /// Retire les sessions dont le programme est fermé, et celles finies depuis une demi-heure.
    public mutating func prune(at now: Date, isAlive: (Int32) -> Bool) {
        byID = byID.filter { _, session in
            (session.pid <= 0 || isAlive(session.pid)) && !(session.phase == .done && now.timeIntervalSince(session.since) > 1800)
        }
    }

    /// On a vu l'app: ses arrêts n'ont plus à rester dans l'île.
    public mutating func acknowledgeFailures(in app: String?) {
        for (id, session) in byID where session.phase == .failed && session.app == app { byID[id]?.phase = .done }
    }
}
