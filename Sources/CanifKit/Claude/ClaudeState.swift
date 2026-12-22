import Foundation
import Observation

/// Ce que l'île sait de Claude: les sessions et les limites.
@MainActor
@Observable
public final class ClaudeState {
    public var sessions: [ClaudeSession] = []
    public var usage: ClaudeUsage?
    public var now: Date
    /// L'app au premier plan, dont les sessions n'ont pas à paraître dans l'île; nil: tout paraît.
    public var hiddenApp: String?
    /// Pour partager l'île et le panneau, quand ces modules tournent.
    public var music: MusicState?
    public var calendar: CalendarState?
    @ObservationIgnored public var open: (ClaudeSession) -> Void = { _ in }
    /// Le panneau s'ouvre: les limites peuvent être à relire.
    @ObservationIgnored public var onPanel: () -> Void = {}

    public init(now: Date = Date()) { self.now = now }

    var visible: [ClaudeSession] { hiddenApp == nil ? sessions : sessions.filter { $0.app != hiddenApp } }

    public func isVisible(_ id: String) -> Bool { visible.contains { $0.id == id } }

    /// Ce que l'île montre quand rien ne s'annonce; nil: elle est libre.
    var summary: ClaudeSummary? {
        func all(_ phase: ClaudeSession.Phase) -> [ClaudeSession] { visible.filter { $0.phase == phase } }
        let working = all(.working), urgent = [all(.waiting), all(.failed)].first { !$0.isEmpty }
        if let urgent {
            return ClaudeSummary(
                phase: urgent[0].phase, count: urgent.count, working: working.count,
                time: working.isEmpty ? ClaudeSession.text(urgent[0].seconds(at: now)) : nil)
        }
        guard !working.isEmpty else { return nil }
        return ClaudeSummary(
            phase: .working, count: working.count, working: working.count, time: nil,
            context: working.count == 1 ? working[0].context ?? 0 : nil)
    }
}

struct ClaudeSummary: Equatable {
    /// La phase la plus urgente, et combien de sessions y sont.
    var phase: ClaudeSession.Phase
    var count: Int
    var working: Int
    /// À droite quand il n'y a pas de nombre à montrer.
    var time: String?
    /// Une seule session au travail: la part de son contexte déjà occupée.
    var context: Double?
}
