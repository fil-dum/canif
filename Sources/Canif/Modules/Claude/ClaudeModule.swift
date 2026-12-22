import AppKit
import CanifKit
import IslandKit
import Observation
import SwiftUI

/// Les sessions de Claude Code dans l'île: qui travaille, qui attend une réponse, qui a fini.
@MainActor
@Observable
final class ClaudeModule: CanifModule {
    let id = "claude"
    let name = "Claude"
    let symbol = "circle.grid.2x2.fill"
    let icon: NSImage? = ClaudeStar.image(size: 16)
    /// Pour pouvoir retirer les hooks de Claude Code même éteint.
    let keepsPageWhenOff = true
    let permissions: [PermissionKind] = []
    private static let app = "com.anthropic.claudefordesktop"

    @ObservationIgnored let state = ClaudeState()
    /// Les hooks de canif sont dans les réglages de Claude Code.
    private(set) var isConnected = false
    private(set) var connectionFailed = false

    var hidesWithApp = Stored.value("claude.hidesWithApp", true) { didSet { save("hidesWithApp", hidesWithApp) } }

    @ObservationIgnored private var sessions = ClaudeSessions()
    @ObservationIgnored private let socket = ClaudeSocket()
    @ObservationIgnored private var asking: [String: Task<Void, Never>] = [:]
    /// La session dont parle chaque avis, par identifiant d'avis.
    @ObservationIgnored private var announced: [String: String] = [:]
    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var usageDate = Date.distantPast
    @ObservationIgnored private var isReadingUsage = false

    private func save(_ key: String, _ value: Any) {
        UserDefaults.standard.set(value, forKey: "claude." + key)
        if isRunning { refresh() }
    }

    func start() {
        isRunning = true
        installProgram()
        checkConnection()
        state.open = { [weak self] in self?.open($0) }
        state.onPanel = { [weak self] in self?.readUsage(ifOlderThan: 120) }
        if !socket.start(onEvent: { [weak self] in self?.receive($0) }) { NSLog("canif: la prise de Claude Code ne s'ouvre pas") }
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        refresh()
        followMusic()
    }

    func stop() {
        isRunning = false
        socket.stop()
        asking.values.forEach { $0.cancel() }
        asking = [:]
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observer = nil
        timer?.invalidate()
        timer = nil
        sessions = ClaudeSessions()
        state.sessions = []
        let island = AppState.shared.island
        island.remove("claude")
        island.dismissNotice("claude.question")
        island.dismissNotice("claude.finished")
    }

    // MARK: Connexion

    /// Copie le messager à l'adresse que connaissent les hooks, si cette version est nouvelle.
    private func installProgram() {
        let source = Bundle.main.bundleURL.appending(path: "Contents/Helpers/claude-signal"), target = ClaudeHooks.program
        guard let new = try? Data(contentsOf: source), new != (try? Data(contentsOf: target)) else { return }
        do {
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Retiré puis copié: écrire par-dessus un programme signé le rend inutilisable.
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.copyItem(at: source, to: target)
        } catch {
            NSLog("canif: copie de claude-signal impossible: \(error)")
        }
    }

    func checkConnection() { isConnected = ClaudeHooks().isConnected }

    func setConnected(_ connected: Bool) {
        do {
            if connected { try ClaudeHooks().connect() } else { try ClaudeHooks().disconnect() }
            connectionFailed = false
        } catch {
            connectionFailed = true
        }
        checkConnection()
    }

    // MARK: Sessions

    private func receive(_ event: ClaudeEvent) {
        asking.removeValue(forKey: event.session)?.cancel()
        guard event.isAsking else { return apply(event) }
        // Une permission accordée d'office est réglée aussitôt: on n'annonce que ce qui attend.
        asking[event.session] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.6))
            guard !Task.isCancelled, let self else { return }
            asking[event.session] = nil
            apply(event)
        }
    }

    private func apply(_ event: ClaudeEvent) {
        let change = sessions.apply(event, at: Date())
        refresh()
        readContext(event.session)
        // Un avis, montré ou en attente, tombe dès que sa session est passée à autre chose.
        if let id = announced["claude.question"], sessions[id]?.phase != .waiting { dismiss("claude.question") }
        if let id = announced["claude.finished"], let phase = sessions[id]?.phase, phase == .working || phase == .waiting {
            dismiss("claude.finished")
        }
        switch change {
        case .asked(let id, let isPermission): announce(isPermission ? .permission : .question, id, for: 6)
        case .finished(let id): announce(.finished, id, for: 6)
        case .failed(let id): announce(.failed, id, for: 6)
        case nil: break
        }
        if event.name == "UserPromptSubmit" || event.name == "Stop" { readUsage(ifOlderThan: 600) }
    }

    private func announce(_ notice: ClaudeState.Notice, _ id: String, for seconds: Double) {
        guard state.isVisible(id), let session = sessions[id] else { return }
        let activity = state.notice(notice, for: session)
        announced[activity.id] = id
        AppState.shared.island.notify(activity, for: seconds)
    }

    private func dismiss(_ notice: String) {
        announced[notice] = nil
        AppState.shared.island.dismissNotice(notice)
    }

    private func tick() {
        refresh()
        for session in state.sessions where session.phase == .working { readContext(session.id) }
    }

    /// Relit le contexte d'une session, hors du fil principal.
    private func readContext(_ id: String) {
        guard let path = sessions[id]?.transcript else { return }
        Task { [weak self] in
            let tokens = await Task.detached(priority: .utility) { ClaudeContext.tokens(at: URL(fileURLWithPath: path)) }.value
            guard let self, isRunning, let tokens, let session = sessions[id] else { return }
            let context = ClaudeContext.fraction(tokens)
            guard session.context != context else { return }
            sessions.setContext(context, of: id)
            refresh()
        }
    }

    private func refresh() {
        guard isRunning else { return }
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        sessions.acknowledgeFailures(in: front)
        sessions.prune(at: Date()) { kill($0, 0) == 0 || errno == EPERM }
        state.now = Date()
        state.hiddenApp = hidesWithApp ? front : nil
        state.music = AppState.shared.running(MusicModule.self)?.state
        state.calendar = AppState.shared.running(CalendarModule.self)?.state
        if state.sessions != sessions.sorted { state.sessions = sessions.sorted }
        if let activity = state.activity { AppState.shared.island.set(activity) } else { AppState.shared.island.remove("claude") }
        updateTimer()
    }

    /// Les minutes avancent et les programmes fermés s'en vont, tant qu'il y a des sessions.
    private func updateTimer() {
        guard !state.sessions.isEmpty else {
            timer?.invalidate()
            timer = nil
            return
        }
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// La pochette prend la place des billes dès que la musique joue.
    private func followMusic() {
        let music = AppState.shared.module(MusicModule.self)?.state
        withObservationTracking { _ = music?.track?.isPlaying } onChange: { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.isRunning else { return }
                    self.refresh()
                    self.followMusic()
                }
            }
        }
    }

    private func open(_ session: ClaudeSession) {
        let app = session.app ?? Self.app
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    private func readUsage(ifOlderThan age: Double) {
        guard !isReadingUsage, Date().timeIntervalSince(usageDate) > age else { return }
        isReadingUsage = true
        usageDate = Date()
        Task {
            if let usage = await ClaudeUsage.read() { state.usage = usage }
            isReadingUsage = false
        }
    }

    func settingsPage() -> AnyView { AnyView(ClaudePage(module: self)) }
}

/// L'étoile de Claude en une seule couleur, pour la barre latérale des réglages.
private enum ClaudeStar {
    /// Le bout et l'épaisseur de chaque rayon, relevés sur l'icône de l'app (1024 × 1024, y vers le bas).
    private static let center = CGPoint(x: 525, y: 505)
    private static let rays: [(x: CGFloat, y: CGFloat, width: CGFloat)] = [
        (384, 245, 66), (560, 250, 52), (704, 306, 62), (787, 469, 42), (782, 570, 54), (733, 703, 30),
        (655, 742, 48), (498, 783, 52), (362, 749, 36), (293, 660, 42), (231, 508, 36), (286, 350, 54),
    ]

    static func image(size: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { _ in
            let scale = size / 600
            func place(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: (x - 512) * scale + size / 2, y: (y - 511) * scale + size / 2) }
            NSColor.black.set()
            for ray in rays {
                let path = NSBezierPath()
                path.lineWidth = ray.width * scale
                path.lineCapStyle = .round
                path.move(to: place(center.x, center.y))
                path.line(to: place(ray.x, ray.y))
                path.stroke()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

private struct ClaudePage: View {
    @Bindable var module: ClaudeModule

    var body: some View {
        Section {
            LabeledContent {
                Button(module.isConnected ? tr("Déconnecter", "Disconnect") : tr("Connecter", "Connect")) {
                    module.setConnected(!module.isConnected)
                }
            } label: {
                Text("Claude Code")
                Text(module.isConnected
                    ? tr("Connecté", "Connected")
                    : tr(
                        "Ajoute des hooks à ~/.claude/settings.json. Tes conversations restent sur ce Mac.",
                        "Adds hooks to ~/.claude/settings.json. Your conversations stay on this Mac."))
            }
            if module.connectionFailed {
                Label(
                    tr("Le fichier ~/.claude/settings.json n'a pas pu être modifié.", "The file ~/.claude/settings.json could not be changed."),
                    systemImage: "exclamationmark.triangle")
            }
        }
        .onAppear { module.checkConnection() }
        Section {
            Toggle(tr("Masquer quand Claude est devant", "Hide while Claude is in front"), isOn: $module.hidesWithApp)
        }
    }
}
