import Foundation
import Testing
@testable import CanifKit

@Suite struct ClaudeSessionsTests {
    let start = Date(timeIntervalSince1970: 1_797_000_000)

    private func event(_ name: String, _ session: String = "a", tool: String? = nil, entry: String = "claude-desktop", isAgent: Bool = false) -> ClaudeEvent {
        ClaudeEvent(session: session, name: name, tool: tool, project: "/Users/x/dev/canif", pid: 10, app: "claude", entry: entry, isAgent: isAgent)
    }

    @Test func aTurnGoesFromWorkToQuestionToDone() {
        var sessions = ClaudeSessions()
        #expect(sessions.apply(event("UserPromptSubmit"), at: start) == nil)
        #expect(sessions["a"]?.phase == .working)
        #expect(sessions["a"]?.name == "canif")
        #expect(sessions.apply(event("PreToolUse", tool: "AskUserQuestion"), at: start + 60) == .asked("a", isPermission: false))
        // La demande de permission du même outil ne s'annonce pas deux fois.
        #expect(sessions.apply(event("PermissionRequest", tool: "AskUserQuestion"), at: start + 60) == nil)
        #expect(sessions["a"]?.seconds(at: start + 180) == 120)
        #expect(sessions.apply(event("PostToolUse", tool: "AskUserQuestion"), at: start + 180) == nil)
        #expect(sessions["a"]?.phase == .working)
        // Le temps du tour continue depuis le début.
        #expect(sessions["a"]?.seconds(at: start + 240) == 240)
        #expect(sessions.apply(event("Stop"), at: start + 360) == .finished("a"))
        #expect(sessions["a"]?.seconds(at: start + 9999) == 360)
    }

    @Test func permissionIsAnnounced() {
        var sessions = ClaudeSessions()
        #expect(sessions.apply(event("PermissionRequest", tool: "Bash"), at: start) == .asked("a", isPermission: true))
    }

    @Test func aParallelToolDoesNotHideTheQuestion() {
        var sessions = ClaudeSessions()
        _ = sessions.apply(event("PermissionRequest", tool: "Bash"), at: start)
        _ = sessions.apply(event("PostToolUse", tool: "Read"), at: start + 1)
        #expect(sessions["a"]?.phase == .waiting)
        // Refusée, puis Claude continue avec un autre outil.
        _ = sessions.apply(event("PostToolUse", tool: "Read"), at: start + 20)
        #expect(sessions["a"]?.phase == .working)
    }

    @Test func lateSignalsAndAgentsDoNotReviveAFinishedTurn() {
        var sessions = ClaudeSessions()
        _ = sessions.apply(event("UserPromptSubmit"), at: start)
        _ = sessions.apply(event("Stop", isAgent: true), at: start + 5)
        #expect(sessions["a"]?.phase == .working)
        _ = sessions.apply(event("Stop"), at: start + 10)
        _ = sessions.apply(event("PostToolUse", tool: "Bash"), at: start + 10.2)
        _ = sessions.apply(event("PostToolUse", tool: "Bash", isAgent: true), at: start + 60)
        #expect(sessions["a"]?.phase == .done)
        #expect(sessions.apply(event("Stop"), at: start + 61) == nil)
    }

    @Test func endsInterruptionsAndProgramsAreLeftOut() {
        var sessions = ClaudeSessions()
        _ = sessions.apply(event("UserPromptSubmit"), at: start)
        _ = sessions.apply(event("UserPromptSubmit", "b"), at: start)
        _ = sessions.apply(event("UserPromptSubmit", "c", entry: "sdk-cli"), at: start)
        #expect(sessions.sorted.map(\.id) == ["a", "b"])
        _ = sessions.apply(event("Interrupt"), at: start)
        _ = sessions.apply(event("SessionEnd", "b"), at: start)
        #expect(sessions.sorted.isEmpty)
    }

    @Test func theMostUrgentComesFirst() {
        var sessions = ClaudeSessions()
        for (index, id) in ["done", "work", "fail", "ask"].enumerated() { _ = sessions.apply(event("UserPromptSubmit", id), at: start + Double(index)) }
        _ = sessions.apply(event("Stop", "done"), at: start + 10)
        #expect(sessions.apply(event("StopFailure", "fail"), at: start + 10) == .failed("fail"))
        _ = sessions.apply(event("PermissionRequest", "ask", tool: "Bash"), at: start + 10)
        #expect(sessions.sorted.map(\.id) == ["ask", "fail", "work", "done"])
        sessions.acknowledgeFailures(in: "claude")
        #expect(sessions["fail"]?.phase == .done)
    }

    @Test func closedProgramsAndOldTurnsGoAway() {
        var sessions = ClaudeSessions()
        _ = sessions.apply(event("UserPromptSubmit"), at: start)
        _ = sessions.apply(event("UserPromptSubmit", "b"), at: start)
        _ = sessions.apply(event("Stop", "b"), at: start + 10)
        sessions.prune(at: start + 60) { _ in true }
        #expect(sessions.sorted.count == 2)
        sessions.prune(at: start + 3600) { _ in true }
        #expect(sessions.sorted.map(\.id) == ["a"])
        sessions.prune(at: start + 3600) { _ in false }
        #expect(sessions.sorted.isEmpty)
    }

    @Test func names() {
        #expect(ClaudeSession.name("/Users/x/dev/canif/.claude/worktrees/bleu-123") == "canif")
        #expect(ClaudeSession.name("/Users/x/dev/canif/") == "canif")
        #expect(ClaudeSession.name("") == "Claude")
        #expect([0, 59, 60, 3599, 7300].map(ClaudeSession.text) == ["0m", "0m", "1m", "59m", "2h"])
    }
}

@MainActor @Suite struct ClaudeStateTests {
    @Test func theFrontAppHidesItsSessions() {
        let state = ClaudeState()
        state.sessions = [ClaudeSession(id: "a", name: "a", app: "claude", started: state.now), ClaudeSession(id: "b", name: "b", app: "terminal", started: state.now)]
        #expect(state.summary?.working == 2)
        state.hiddenApp = "claude"
        #expect(state.summary?.working == 1)
        #expect(!state.isVisible("a") && state.isVisible("b"))
        state.sessions.removeLast()
        #expect(state.activity == nil)
    }

    @Test func questionsPassBeforeEventsAndWorkBeforeMusic() {
        #expect(IslandSample.claude(waiting: [1]).activity?.priority == 60)
        #expect(IslandSample.claude(working: [1]).activity?.priority == 20)
        #expect(IslandSample.claude(done: [1]).activity == nil)
    }

    @Test func theDanceLoops() {
        for ball in ClaudeDance.balls.indices {
            let cycle = ClaudeDance.cycle(ball)
            #expect(cycle.first!.point == cycle.last!.point && cycle.first!.radius == cycle.last!.radius)
            // Aucun saut d'une image à l'autre, et tout tient dans le cadre.
            for (a, b) in zip(cycle, cycle.dropFirst()) {
                #expect(hypot(a.point.x - b.point.x, a.point.y - b.point.y) < 2)
                #expect(abs(a.point.x) + a.radius <= 14.9 && abs(a.point.y) + a.radius <= 16.6)
            }
        }
    }

    /// Seule, la session finie garde les vues de l'île: les billes deviennent le crochet sur place.
    @Test func aLoneFinishKeepsTheIslandInPlace() throws {
        let state = IslandSample.claude(working: [4]), before = try #require(state.activity)
        state.sessions[0].phase = .done
        state.sessions[0].since = state.now
        let notice = state.notice(.finished, for: state.sessions[0])
        #expect(notice.leadingKey == before.leadingKey && notice.trailingKey == before.trailingKey)
    }

    /// Avec une autre au travail, la gauche ne bouge pas: la session finie paraît à droite.
    @Test func aFinishBesideWorkShowsOnTheRight() throws {
        let state = IslandSample.claude(working: [4, 12]), before = try #require(state.activity)
        state.sessions[0].phase = .done
        let notice = state.notice(.finished, for: state.sessions[0])
        #expect(notice.leadingKey == before.leadingKey && notice.trailingKey != before.trailingKey)
    }

    /// Dès qu'une session travaille, les billes sont à gauche; le reste passe à droite.
    @Test func ballsAreAlwaysOnTheLeft() throws {
        let music: (ClaudeState) -> Void = { $0.music = IslandSample.music() }
        for state in [
            IslandSample.claude(working: [4]), IslandSample.claude(working: [4, 12, 3]), IslandSample.claude(working: [4], waiting: [2]),
            IslandSample.claude(working: [4, 12], waiting: [2, 5]), IslandSample.claude(working: [4], failed: [2]),
            IslandSample.claude(working: [4], music), IslandSample.claude(working: [4], waiting: [2], music),
        ] {
            #expect(try #require(state.activity).leadingKey == ClaudeState.ballsKey)
            let other = try #require(state.sessions.first)
            if state.sessions.count > 1, other.phase != .working {
                for kind in [ClaudeState.Notice.question, .permission, .failed] {
                    #expect(state.notice(kind, for: other).leadingKey == ClaudeState.ballsKey)
                }
            }
        }
        #expect(IslandSample.claude(waiting: [2]).activity?.leadingKey != ClaudeState.ballsKey)
    }

    /// « Masquer quand l'app de musique est devant »: la pochette quitte aussi l'île de Claude, et le
    /// lecteur, le panneau du calendrier.
    @Test func hiddenMusicLeavesClaudeAndCalendar() throws {
        let alone = try #require(IslandSample.claude(working: [4]).activity)
        let music = IslandSample.music(), claude = IslandSample.claude(working: [4]) { $0.music = music }
        let calendar = CalendarState(music: music)
        #expect(try #require(claude.activity).trailingKey != alone.trailingKey)
        #expect(calendar.duoPanel.id == "duo")
        music.isHidden = true
        #expect(try #require(claude.activity).trailingKey == alone.trailingKey)
        #expect(calendar.duoPanel.id == "calendar")
        music.isHidden = false
        #expect(try #require(claude.activity).trailingKey != alone.trailingKey)
    }

    /// Deux avis de suite n'ont jamais la même clé: l'île passe de l'un à l'autre par un fondu.
    @Test func successiveNoticesHaveTheirOwnKeys() throws {
        let state = IslandSample.claude(working: [4, 12, 3]), a = state.sessions[0], b = state.sessions[1]
        #expect(state.notice(.finished, for: a).trailingKey != state.notice(.finished, for: b).trailingKey)
        #expect(state.notice(.question, for: a).trailingKey != state.notice(.failed, for: a).trailingKey)
        let alone = IslandSample.claude(waiting: [2, 5]), c = alone.sessions[0], d = alone.sessions[1]
        #expect(alone.notice(.question, for: c).leadingKey != alone.notice(.question, for: d).leadingKey)
        #expect(alone.notice(.question, for: c).trailingKey != alone.notice(.permission, for: c).trailingKey)
        #expect(ToolActivities.swatch("#FF0000").trailingKey != ToolActivities.swatch("#00FF00").trailingKey)
        #expect(AlertActivities.charging(50).trailingKey != AlertActivities.lowPower(50, isOn: true).trailingKey)
    }

    @Test func eachBallGoesToItsOwnPointOfTheCheck() {
        for step in 0..<20 {
            let balls = (0..<3).map { ClaudeDance.state($0, at: Double(step) / 10).point }
            let targets = ClaudeCheck.targets(for: balls, points: ClaudeCheck.points)
            #expect(Set(targets.map(\.x)) == Set(ClaudeCheck.points.map(\.x)))
        }
    }

    /// Relevé sur la vidéo à 0,303 s du départ: la première presque au centre, les autres aux bouts.
    @Test func ballsFollowTheVideo() {
        let seen: [(CGFloat, CGFloat, CGFloat)] = [(0, -8.1, 2.1), (-10.4, 6.1, 4), (4.9, 2.8, 2.7)]
        for (ball, expected) in seen.enumerated() {
            let state = ClaudeDance.state(ball, at: 0.303)
            #expect(hypot(state.point.x - expected.0, state.point.y - expected.1) < 1 && abs(state.radius - expected.2) < 0.4)
        }
    }
}

@Suite struct ClaudeContextTests {
    private func answer(_ read: Int, isSidechain: Bool = false) -> String {
        #"{"type":"assistant","isSidechain":\#(isSidechain),"message":{"usage":{"input_tokens":2,"cache_creation_input_tokens":100,"cache_read_input_tokens":\#(read),"output_tokens":900}}}"#
    }

    private func tokens(_ lines: String...) -> Int? { ClaudeContext.tokens(in: Data(lines.joined(separator: "\n").utf8)) }

    @Test func theLastAnswerCounts() {
        #expect(tokens(answer(1000), answer(2000), #"{"type":"user","message":{"content":"\"usage\""}}"#) == 2102)
        #expect(tokens(answer(1000), answer(9000, isSidechain: true)) == 1102)
        #expect(tokens(answer(1000), #"{"type":"assistant","message":{"usage":{"input_tokens":0}}}"#) == 1102)
        #expect(tokens(answer(1000), #"{"type":"system","compactMetadata":{"preTokens":369839,"postTokens":50486}}"#) == 50486)
        #expect(tokens(#"{"type":"user"}"#) == nil)
    }

    /// La dernière réponse est loin de la fin: une image ou un long résultat la suit.
    @Test func aLongResultAfterTheAnswerIsSkipped() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "canif-contexte-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: url) }
        let long = #"{"type":"user","message":""# + String(repeating: "x", count: 400_000) + #""}"#
        try Data([answer(5), answer(156_753), long].joined(separator: "\n").utf8).write(to: url)
        #expect(ClaudeContext.tokens(at: url) == 156_855)
        #expect(ClaudeContext.tokens(at: url.appending(path: "absent")) == nil)
    }

    /// L'app Claude montre 39 % pour ces 156 855 jetons.
    @Test func theFractionMatchesTheApp() {
        #expect(Int(ClaudeContext.fraction(156_855) * 100) == 39)
        #expect(ClaudeContext.fraction(500_000) == 0.5)
        #expect(ContextRing.color(0.74) == ClaudeColor.waiting && ContextRing.color(0.75) == ClaudeColor.question && ContextRing.color(0.9) == ClaudeColor.failed)
    }
}

@Suite struct ClaudeUsageTests {
    let report = """
    You are currently using your subscription to power your Claude Code usage

    Current session: 3% used · 2h 4m of 5h · resets Dec 17 at 1:50am (America/Toronto)
    Current week (all models): 46% used · day 5 of 7 · resets Dec 19 at 6pm (America/Toronto)
    Current week (Fable): 37% used · resets Dec 19 at 6pm (America/Toronto)
    """
    let now = ISO8601DateFormatter().date(from: "2026-12-16T23:00:00-05:00")!

    @Test func readsBothLimits() throws {
        let usage = try #require(ClaudeUsage(report: report, now: now))
        #expect(usage.session?.percent == 3 && usage.week?.percent == 46)
        #expect(usage.session?.resets == ISO8601DateFormatter().date(from: "2026-12-17T01:50:00-05:00"))
        #expect(usage.week?.resets == ISO8601DateFormatter().date(from: "2026-12-19T18:00:00-05:00"))
    }

    @Test func datesWithoutADay() {
        #expect(ClaudeUsage.date("12:05am", zone: "America/Toronto", now: now) == ISO8601DateFormatter().date(from: "2026-12-17T00:05:00-05:00"))
        #expect(ClaudeUsage.date("bientôt", zone: "America/Toronto", now: now) == nil)
    }

    @Test func anotherTextGivesNothing() {
        #expect(ClaudeUsage(report: "Please run /login", now: now) == nil)
        #expect(ClaudeUsage(report: "Current session: 5% used", now: now)?.session == ClaudeUsage.Window(percent: 5))
    }
}

@Suite struct ClaudeHooksTests {
    let settings = """
    {
      "model": "opus",
      "hooks": {
        "UserPromptSubmit": [
          {
            "hooks": [
              {
                "type": "command",
                "command": "node rappel.mjs",
                "timeout": 5
              }
            ]
          }
        ]
      },
      "env": {
        "B": "1",
        "A": "é"
      }
    }

    """

    @Test func connectingThenDisconnectingLeavesTheFileIntact() throws {
        let connected = try ClaudeHooks.edited(settings, adding: true)
        #expect(connected.contains("node rappel.mjs") && connected.contains(ClaudeHooks.marker))
        #expect(try ClaudeHooks.edited(connected, adding: true) == connected)
        #expect(try ClaudeHooks.edited(connected, adding: false) == settings)
        #expect(try ClaudeHooks.edited(ClaudeHooks.edited("{}", adding: true), adding: false) == "{}")
    }

    @Test func anUnreadableFileIsLeftAlone() {
        #expect(throws: ClaudeHooks.Failure.self) { try ClaudeHooks.edited("{ // commentaire\n}", adding: true) }
        #expect(throws: ClaudeHooks.Failure.self) { try ClaudeHooks.edited("[]", adding: true) }
    }

    @Test func aLinkStaysALink() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let real = folder.appending(path: "vrai.json"), link = folder.appending(path: "settings.json")
        try settings.write(to: real, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        let hooks = ClaudeHooks(file: link)
        #expect(!hooks.isConnected)
        try hooks.connect()
        #expect(hooks.isConnected)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == real.path)
        try hooks.disconnect()
        #expect(try String(contentsOf: real, encoding: .utf8) == settings)
    }
}
