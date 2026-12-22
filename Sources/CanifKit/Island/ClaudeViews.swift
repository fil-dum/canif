import IslandKit
import SwiftUI

/// Les couleurs du module Claude.
enum ClaudeColor {
    static let working = Color(.sRGB, red: 0xD9 / 255, green: 0x77 / 255, blue: 0x57 / 255)
    static let question = Color(.sRGB, red: 0xFB / 255, green: 0xB3 / 255, blue: 0x14 / 255)
    static let waiting = Color(.sRGB, red: 0x26 / 255, green: 0x7D / 255, blue: 0xE0 / 255)
    static let done = Color(.sRGB, red: 0x30 / 255, green: 0xD1 / 255, blue: 0x58 / 255)
    static let failed = Color(.sRGB, red: 0xFF / 255, green: 0x45 / 255, blue: 0x3A / 255)
}

extension ClaudeState {
    /// La musique qui joue: sa pochette prend alors la droite de l'île.
    private var playing: MusicState? { music?.track?.isPlaying == true ? music : nil }

    /// La gauche de l'île: les billes dès qu'une session travaille, toujours là et nulle part
    /// ailleurs; sinon ce qui attend. La clé reste la même tant que les billes y sont: elles ne
    /// bougent pas quand la droite change.
    private func leading(_ summary: ClaudeSummary) -> (mark: ClaudeMark, key: String) {
        summary.working > 0
            ? (ClaudeMark(phase: .working), Self.ballsKey)
            : (ClaudeMark(phase: summary.phase, count: summary.count), "\(summary.phase)\(summary.count)")
    }

    static let ballsKey = "balls"

    private func trailing(_ summary: ClaudeSummary) -> (view: ClaudeTrailing, key: String) {
        if summary.phase != .working {
            if summary.working > 0 {
                return (.mark(ClaudeMark(phase: summary.phase, count: summary.count)), "\(summary.phase)\(summary.count)")
            }
            return (.time(summary.time ?? "", summary.phase), summary.time ?? "")
        }
        if let playing { return (.artwork(playing), "art") }
        if let context = summary.context { return (.context(context), "context") }
        return (.time("\(min(9, summary.working))", .working), "n\(summary.working)")
    }

    /// Claude au travail, ou qui attend. Une question passe devant un événement du calendrier;
    /// le travail passe seulement devant la musique.
    public var activity: IslandActivity? {
        guard let summary else { return nil }
        let left = leading(summary), right = trailing(summary)
        var activity = IslandActivity(id: "claude", priority: summary.phase == .working ? 20 : 60, panel: panel) {
            left.mark
        } trailing: {
            right.view
        }
        if let time = summary.time, time.count > 2 {
            // Trois caractères demandent un peu plus de place, comme pour un événement.
            activity.wings = .tight(40, 40)
        }
        activity.leadingKey = left.key
        activity.trailingKey = right.key
        return activity
    }

    public enum Notice: Equatable, Sendable { case question, permission, finished, failed }

    /// Le signal bref d'une session: elle pose une question, finit ou s'arrête.
    public func notice(_ kind: Notice, for session: ClaudeSession) -> IslandActivity {
        kind == .finished ? finished(session) : call(kind, for: session)
    }

    /// Une session finit. Seule, ses billes deviennent un crochet, sur place. Si d'autres roulent
    /// encore, la gauche de l'île ne change pas et la session finie paraît à droite. Les clés sont
    /// celles d'avant: l'île garde les mêmes vues, qui s'animent elles-mêmes.
    private func finished(_ session: ClaudeSession) -> IslandActivity {
        if let summary { return beside(leading(summary), .check, session, id: "claude.finished") }
        let right: (view: ClaudeTrailing, key: String) = playing.map { (.artwork($0), "art") } ?? (.context(session.context ?? 0), "context")
        var activity = IslandActivity(id: "claude.finished", panel: panel) { ClaudeMark(phase: .done) } trailing: { right.view }
        activity.leadingKey = Self.ballsKey
        activity.trailingKey = right.key
        return activity
    }

    /// Une question, une permission ou un arrêt. À côté d'une session qui travaille, elle paraît à
    /// droite; sinon le nom est à gauche et ce qui se passe à droite.
    private func call(_ kind: Notice, for session: ClaudeSession) -> IslandActivity {
        let id = kind == .failed ? "claude.finished" : "claude.question", icon: ClaudeName.Icon = kind == .failed ? .failure : .question
        if visible.contains(where: { $0.id != session.id && $0.phase == .working }) {
            return beside((ClaudeMark(phase: .working), Self.ballsKey), icon, session, id: id)
        }
        let (label, color): (String, Color) = switch kind {
        case .question: ("Question", ClaudeColor.question)
        case .permission: ("Permission", ClaudeColor.question)
        case .finished, .failed: (tr("Arrêté", "Stopped"), ClaudeColor.failed)
        }
        // Les deux ailes gardent la même largeur.
        let name = nameWidth(session), wing = max(78, name + 34, width(label) + 22)
        return IslandActivity(id: id, wings: .tight(wing, wing), panel: panel) {
            ClaudeName(icon: icon, name: session.name, width: name)
        } trailing: {
            Text(label).foregroundStyle(color)
        }
        .showing("\(kind) \(session.id)", "\(kind)")
    }

    /// Une session par son nom, à droite, sans toucher à la gauche.
    private func beside(
        _ left: (mark: ClaudeMark, key: String), _ icon: ClaudeName.Icon, _ session: ClaudeSession, id: String
    ) -> IslandActivity {
        let name = nameWidth(session), wing = max(52, name + 34)
        var activity = IslandActivity(id: id, wings: .tight(wing, wing), panel: panel) {
            left.mark
        } trailing: {
            ClaudeName(icon: icon, name: session.name, width: name)
        }
        activity.leadingKey = left.key
        activity.trailingKey = "\(icon) \(session.id)"
        return activity
    }

    private func width(_ text: String) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold)]).width)
    }

    /// Un nom trop long est coupé.
    private func nameWidth(_ session: ClaudeSession) -> CGFloat { min(90, width(session.name)) }

    public var panel: IslandPanel { IslandPanel(id: "claude") { ClaudePanel(state: self) } }
}

/// La droite de l'île, d'un seul type pour garder la même vue quand le travail finit.
private enum ClaudeTrailing: View {
    case mark(ClaudeMark)
    case time(String, ClaudeSession.Phase)
    case context(Double)
    case artwork(MusicState)

    var body: some View {
        switch self {
        case .mark(let mark): mark
        case .time(let text, let phase): ClaudeTime(text: text, phase: phase)
        case .context(let fraction): ContextRing(fraction: fraction)
        case .artwork(let music): MusicThumbnail(state: music)
        }
    }
}

/// Une session par son nom, et ce qui lui arrive.
private struct ClaudeName: View {
    enum Icon { case question, failure, check }

    let icon: Icon
    let name: String
    /// La largeur que le nom prend au plus.
    let width: CGFloat

    var body: some View {
        HStack(spacing: 5) {
            switch icon {
            case .question: QuestionMark()
            case .failure: ClaudeMark(phase: .failed)
            case .check: ClaudeMark(phase: .done)
            }
            Text(name).lineLimit(1).truncationMode(.tail).foregroundStyle(.white).frame(maxWidth: width, alignment: .leading)
        }
    }
}

/// Le contexte de la session: bleu, jaune quand il se remplit, rouge juste avant que Claude résume la
/// conversation (vers 92 %). Le bleu est celui de l'app Claude; les seuils sont ceux de canif.
struct ContextRing: View {
    let fraction: Double
    var size: CGFloat = 15

    static func color(_ fraction: Double) -> Color {
        fraction >= 0.9 ? ClaudeColor.failed : fraction >= 0.75 ? ClaudeColor.question : ClaudeColor.waiting
    }

    var body: some View {
        let line = size * 0.175
        ZStack {
            Circle().stroke(IslandColor.track, lineWidth: line)
            Circle().trim(from: 0, to: fraction)
                .stroke(Self.color(fraction), style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
                // Le bout rond d'un trait vide ferait un point.
                .opacity(fraction > 0 ? 1 : 0)
        }
        .padding(line / 2)
        .frame(width: size, height: size)
        .animation(.easeInOut(duration: 0.4), value: fraction)
    }
}

/// Le « ? » d'une question.
private struct QuestionMark: View {
    var body: some View {
        Circle().fill(ClaudeColor.question).frame(width: 15, height: 15)
            .overlay { Text("?").font(.system(size: 11, weight: .heavy)).foregroundStyle(.black) }
    }
}

private struct ClaudeTime: View {
    let text: String
    let phase: ClaudeSession.Phase

    var body: some View {
        Text(text).monospacedDigit().foregroundStyle(phase == .done ? ClaudeColor.done : phase == .failed ? ClaudeColor.failed : .white)
    }
}

/// Le symbole d'une phase, avec le nombre de sessions à partir de deux.
struct ClaudeMark: View {
    let phase: ClaudeSession.Phase
    var count = 1
    var size: CGFloat = 1

    var body: some View {
        HStack(spacing: 2) {
            symbol
            if count > 1 {
                Text("\(min(9, count))").monospacedDigit().foregroundStyle(.white)
            }
        }
    }

    @ViewBuilder private var symbol: some View {
        switch phase {
        case .working, .done: ClaudeBalls(isDone: phase == .done, scale: 0.48 * size)
        case .waiting: IslandSymbol("bubble.left.fill", size: (count > 1 ? 10.5 : 12) * size, color: ClaudeColor.waiting)
        case .failed: IslandSymbol("exclamationmark", size: 13 * size, color: ClaudeColor.failed, weight: .bold)
        }
    }
}

// MARK: Les billes

/// Les trois billes de Claude au travail. Mouvement mesuré sur l'app Claude (2026-12-21,
/// 181 images): chacune va et vient sur une droite qui passe par le centre, les droites
/// sont à 60° l'une de l'autre et les billes à un tiers de seconde d'écart. Une bille est minuscule
/// près du centre et grosse aux deux bouts. Unité: le demi-point de l'app d'origine.
enum ClaudeDance {
    static let period = 2.0
    static let radius: CGFloat = 3.95
    /// Un aller, d'un bout de la droite à l'autre, en 1 s: distance au centre et rayon toutes les
    /// 0,04 s, à partir de 0,02 s. Le retour est le même, de l'autre côté.
    static let path: [(distance: CGFloat, radius: CGFloat)] = [
        (12.4, 3.88), (12.53, 3.76), (12.53, 3.65), (12.37, 3.52), (12.07, 3.3), (11.12, 2.92), (10.08, 2.55), (8.79, 2.23),
        (7.48, 1.99), (5.49, 1.48), (3.03, 0.93), (0.01, 0.6), (-0.97, 1.01), (-2.12, 1.39), (-3.53, 1.84), (-5.16, 2.3),
        (-6.71, 2.7), (-7.67, 3.03), (-8.65, 3.41), (-9.46, 3.61), (-10.51, 3.75), (-11.16, 3.86), (-11.61, 3.92),
        (-11.91, 3.94), (-12.19, 3.93),
    ]
    /// Le bout d'où part chaque bille, en degrés (90: en haut), et l'instant où elle y est.
    static let balls: [(angle: Double, start: Double)] = [(90, 0), (210, 1.0 / 3), (150, 5.0 / 3)]

    /// Où est une bille à un instant (y vers le bas), et son rayon.
    static func state(_ ball: Int, at time: Double) -> (point: CGPoint, radius: CGFloat) {
        let count = path.count, (angle, start) = balls[ball]
        let steps = ((time - start) / period).truncatingRemainder(dividingBy: 1)
        let position = (steps < 0 ? steps + 1 : steps) * Double(2 * count) - 0.5
        func key(_ index: Int) -> (distance: CGFloat, radius: CGFloat) {
            let index = (index + 2 * count) % (2 * count), key = path[index % count]
            return (index < count ? key.distance : -key.distance, key.radius)
        }
        let low = Int(position.rounded(.down)), part = CGFloat(position) - CGFloat(low), a = key(low), b = key(low + 1)
        let distance = a.distance + (b.distance - a.distance) * part, radians = angle * .pi / 180
        return (CGPoint(x: distance * cos(radians), y: -distance * sin(radians)), a.radius + (b.radius - a.radius) * part)
    }

    /// Un cycle complet, à intervalles égaux; la dernière image est la première.
    static func cycle(_ ball: Int) -> [(point: CGPoint, radius: CGFloat)] {
        (0...100).map { state(ball, at: Double($0 % 100) / 100 * period) }
    }
}

/// Le crochet de la fin: les trois billes vont sur ses trois points, puis le trait les relie.
/// Géométrie de « checkmark » (SF Symbols, 12 pt, gras), depuis le centre, en points.
enum ClaudeCheck {
    static let points = [CGPoint(x: -4.89, y: 0.44), CGPoint(x: -1.26, y: 4.62), CGPoint(x: 4.88, y: -4.5)]
    static let line: CGFloat = 2.06
    /// L'échelle des billes pour laquelle le crochet a sa taille normale.
    static let scale: CGFloat = 0.48

    static func path(center: CGPoint, scale: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points.map { CGPoint(x: center.x + $0.x * scale, y: center.y + $0.y * scale) })
        return path
    }

    /// Le point du crochet où va chaque bille, pour le moins de chemin en tout.
    static func targets(for balls: [CGPoint], points: [CGPoint]) -> [CGPoint] {
        let orders = [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]]
        func length(_ order: [Int]) -> CGFloat {
            zip(balls, order).reduce(0) { $0 + hypot($1.0.x - points[$1.1].x, $1.0.y - points[$1.1].y) }
        }
        return orders.min { length($0) < length($1) }!.map { points[$0] }
    }
}

struct ClaudeBalls: View {
    /// Le travail est fini: le crochet vert.
    var isDone = false
    /// 0,5: la taille de l'app Claude.
    let scale: CGFloat
    @Environment(\.islandIsStill) private var isStill

    var body: some View {
        Group {
            if isStill {
                Canvas { context, size in
                    let middle = CGPoint(x: size.width / 2, y: size.height / 2)
                    if isDone {
                        let scale = scale / ClaudeCheck.scale
                        context.stroke(
                            Path(ClaudeCheck.path(center: middle, scale: scale)), with: .color(ClaudeColor.done),
                            style: StrokeStyle(lineWidth: ClaudeCheck.line * scale, lineCap: .round, lineJoin: .round))
                        return
                    }
                    for ball in ClaudeDance.balls.indices {
                        let state = ClaudeDance.state(ball, at: 0), radius = state.radius * scale
                        let center = CGPoint(x: middle.x + state.point.x * scale, y: middle.y + state.point.y * scale)
                        context.fill(
                            Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                            with: .color(ClaudeColor.working))
                    }
                }
            } else {
                DancingBalls(isDone: isDone, scale: scale)
            }
        }
        .frame(width: 29 * scale, height: 33 * scale)
    }
}

/// Animées par le système, comme l'onde: elles tournent aussi longtemps que Claude travaille.
private struct DancingBalls: NSViewRepresentable {
    let isDone: Bool
    let scale: CGFloat

    func makeNSView(context: Context) -> BallsView { BallsView(isDone: isDone, scale: scale) }
    func updateNSView(_ view: BallsView, context: Context) { view.setDone(isDone) }

    final class BallsView: NSView {
        private var balls: [CALayer] = []
        private let check = CAShapeLayer()
        private let scale: CGFloat
        private var isDone: Bool

        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        init(isDone: Bool, scale: CGFloat) {
            self.isDone = isDone
            self.scale = scale
            super.init(frame: .zero)
            wantsLayer = true
            let radius = ClaudeDance.radius * scale
            balls = ClaudeDance.balls.map { _ in
                let ball = CALayer()
                ball.bounds = CGRect(x: 0, y: 0, width: radius * 2, height: radius * 2)
                ball.cornerRadius = radius
                layer?.addSublayer(ball)
                return ball
            }
            check.fillColor = nil
            check.strokeColor = NSColor(ClaudeColor.done).cgColor
            check.lineWidth = ClaudeCheck.line * scale / ClaudeCheck.scale
            check.lineCap = .round
            check.lineJoin = .round
            layer?.addSublayer(check)
        }

        required init?(coder: NSCoder) { nil }

        private var middle: CGPoint { CGPoint(x: bounds.midX, y: bounds.midY) }

        override func layout() {
            super.layout()
            place()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { place() }
        }

        func setDone(_ done: Bool) {
            guard done != isDone else { return }
            isDone = done
            let from = balls.map { ($0.presentation() ?? $0).position }
            let sizes = balls.map { ($0.presentation() ?? $0).value(forKeyPath: "transform.scale") as? CGFloat ?? 1 }
            place(from: from)
            guard window != nil else { return }
            if done { finish(from: from, sizes: sizes) } else { restart() }
        }

        /// Pose tout dans son état final, sans animation autre que la danse.
        private func place(from: [CGPoint]? = nil) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            check.frame = bounds
            check.path = ClaudeCheck.path(center: middle, scale: scale / ClaudeCheck.scale)
            check.opacity = isDone ? 1 : 0
            if isDone {
                let points = ClaudeCheck.points.map {
                    CGPoint(x: middle.x + $0.x * scale / ClaudeCheck.scale, y: middle.y + $0.y * scale / ClaudeCheck.scale)
                }
                // Un nouveau passage garde à chaque bille le point qu'elle a déjà.
                let targets = ClaudeCheck.targets(for: from ?? balls.map(\.position), points: points)
                let size = ClaudeCheck.line / 2 / (ClaudeDance.radius * ClaudeCheck.scale)
                for (ball, target) in zip(balls, targets) {
                    ball.removeAnimation(forKey: "dance.position")
                    ball.removeAnimation(forKey: "dance.transform.scale")
                    ball.position = target
                    ball.setValue(size, forKeyPath: "transform.scale")
                    ball.backgroundColor = NSColor(ClaudeColor.done).cgColor
                }
            } else {
                dance()
            }
            CATransaction.commit()
        }

        private func dance() {
            for (index, ball) in balls.enumerated() {
                let cycle = ClaudeDance.cycle(index)
                let points = cycle.map { CGPoint(x: middle.x + $0.point.x * scale, y: middle.y + $0.point.y * scale) }
                let move = CAKeyframeAnimation(keyPath: "position"), grow = CAKeyframeAnimation(keyPath: "transform.scale")
                move.values = points.map { NSValue(point: $0) }
                grow.values = cycle.map { $0.radius / ClaudeDance.radius }
                ball.position = points[0]
                ball.setValue(1, forKeyPath: "transform.scale")
                ball.backgroundColor = NSColor(ClaudeColor.working).cgColor
                for animation in [move, grow] {
                    animation.duration = ClaudeDance.period
                    animation.repeatCount = .infinity
                    animation.isRemovedOnCompletion = false
                    // Toutes les billes de l'écran dansent ensemble.
                    animation.beginTime = 0.001
                    animation.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
                    ball.add(animation, forKey: "dance." + animation.keyPath!)
                }
            }
        }

        /// Les billes glissent vers les points du crochet en verdissant; le trait part de la gauche
        /// quand elles arrivent.
        private func finish(from: [CGPoint], sizes: [CGFloat]) {
            func add(_ path: String, _ from: Any, _ duration: Double, _ curve: CAMediaTimingFunction, after delay: Double = 0, to layer: CALayer) {
                let animation = CABasicAnimation(keyPath: path)
                animation.fromValue = from
                animation.duration = duration
                animation.timingFunction = curve
                animation.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + delay
                animation.fillMode = .backwards
                animation.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
                layer.add(animation, forKey: "finish." + path)
            }
            let slide = CAMediaTimingFunction(controlPoints: 0.45, 0, 0.15, 1)
            for (ball, (point, size)) in zip(balls, zip(from, sizes)) {
                add("position", NSValue(point: point), 0.38, slide, to: ball)
                add("transform.scale", size, 0.38, slide, to: ball)
                add("backgroundColor", NSColor(ClaudeColor.working).cgColor, 0.38, slide, to: ball)
            }
            // Le bout rond d'un trait vide se verrait: il paraît au moment où il part.
            add("opacity", 0, 0.01, CAMediaTimingFunction(name: .linear), after: 0.27, to: check)
            add("strokeEnd", 0, 0.34, CAMediaTimingFunction(controlPoints: 0.4, 0, 0.1, 1), after: 0.27, to: check)
        }

        /// Une nouvelle demande: le crochet s'efface et les billes reviennent.
        private func restart() {
            check.removeAllAnimations()
            for (layer, from) in [(check as CALayer, 1.0)] + balls.map({ ($0, 0.0) }) {
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = from
                fade.duration = 0.2
                layer.add(fade, forKey: "restart")
            }
        }
    }
}

// MARK: Panneau

/// Claude à droite; à gauche, la musique qui joue, la journée s'il y a un événement, sinon les
/// sessions prennent la gauche et les limites la droite.
struct ClaudePanel: View {
    private enum Layout { case music, day, limits }

    let state: ClaudeState
    /// Choisi à l'ouverture: une pause ne change pas le panneau sous la souris.
    @State private var layout: Layout
    @Environment(\.islandGeometry) private var geometry

    init(state: ClaudeState) {
        self.state = state
        _layout = State(initialValue: state.music?.track?.isPlaying == true ? .music : state.calendar?.today.isEmpty == false ? .day : .limits)
    }

    var body: some View {
        let width = geometry.panelWidth, isPill = geometry.isPill
        let line: CGFloat = layout == .limits ? (isPill ? 198 : 212) : isPill ? 160 : 172
        ZStack(alignment: .topLeading) {
            Color.clear
            if layout == .limits {
                let hasLimits = state.usage != nil
                header("Sessions").islandAt(18, 18)
                SessionRows(state: state, limit: 4, spells: true, width: (hasLimits ? line : width - 2) - 34).islandAt(18, 42)
                if let usage = state.usage {
                    PanelSeparator().islandAt(line, isPill ? 18 : 50)
                    header(tr("Limites", "Limits")).islandAt(right: width - 18, 18)
                    VStack(alignment: .leading, spacing: 13) {
                        if let session = usage.session { LimitRing(title: "5 h", window: session, now: state.now) }
                        if let week = usage.week { LimitRing(title: tr("Semaine", "Week"), window: week, now: state.now) }
                    }
                    .islandAt(line + 14, 48)
                }
            } else {
                if layout == .music, let music = state.music {
                    MusicColumn(music: music, width: line)
                } else if let calendar = state.calendar {
                    DayColumn(state: calendar, alignment: .leading, width: line - 34, short: !isPill).islandAt(18, 18)
                }
                PanelSeparator().islandAt(line, isPill ? 18 : 50)
                header("Claude").islandAt(right: width - 18, 18)
                SessionRows(state: state, limit: state.usage?.session == nil ? 4 : 3, spells: false, width: width - line - 33).islandAt(line + 15, 42)
                if let session = state.usage?.session {
                    HStack(spacing: 7) {
                        Text("5 h")
                        IslandBar(CGFloat(session.percent) / 100, width: width - line - 33 - 62, height: 4, track: IslandColor.track, color: Color(white: 0.82))
                        Text(percent(session.percent)).monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(IslandColor.secondary)
                    .frame(width: width - line - 33, alignment: .leading)
                    .islandAt(line + 15, 138)
                }
            }
        }
        .frame(width: width, height: 175, alignment: .topLeading)
        .onAppear { state.onPanel() }
    }

    private func header(_ text: String) -> some View {
        Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(IslandColor.secondary)
    }

    private func percent(_ value: Int) -> String { tr("\(value)\u{a0}%", "\(value)%") }
}

private struct SessionRows: View {
    let state: ClaudeState
    let limit: Int
    /// Écrit la phase au lieu du temps.
    let spells: Bool
    let width: CGFloat

    var body: some View {
        let sessions = state.sessions
        let shown = sessions.count > limit ? limit - 1 : sessions.count
        VStack(alignment: .leading, spacing: 0) {
            ForEach(sessions.prefix(shown)) { session in
                Button { state.open(session) } label: { row(session) }.buttonStyle(.plain).transition(.islandBlur)
            }
            if sessions.count > shown {
                Text(tr("et \(sessions.count - shown) autres", "and \(sessions.count - shown) more"))
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(IslandColor.secondary)
                    .frame(height: 27)
                    .transition(.islandBlur)
            }
            if sessions.isEmpty {
                Text(tr("Aucune session", "No sessions")).font(.system(size: 11, weight: .semibold)).foregroundStyle(IslandColor.tertiary)
                    .frame(height: 27)
                    .transition(.islandBlur)
            }
        }
        // Une session arrive, part ou change de rang: les lignes glissent à leur place.
        .animation(IslandMotion.swap, value: sessions.map(\.id))
    }

    private func row(_ session: ClaudeSession) -> some View {
        HStack(spacing: 0) {
            // Les billes font elles-mêmes leur crochet; un autre symbole arrive par un fondu.
            IslandSwap(session.phase == .done ? .working : session.phase) { shown in
                ClaudeMark(phase: shown == .working ? session.phase : shown, size: 0.94)
            }
            .frame(width: 15)
            Text(session.name).foregroundStyle(.white).lineLimit(1).padding(.leading, 8)
            Spacer(minLength: 6)
            IslandSwap(spells || session.phase == .done ? session.phase : .working) { shown in
                if shown != .done { status(session, shown).monospacedDigit().fixedSize() }
            }
            ContextRing(fraction: session.context ?? 0, size: 13).padding(.leading, 6)
        }
        .font(.system(size: 12.5, weight: .semibold))
        .frame(width: width, height: 27)
        .contentShape(Rectangle())
    }

    @ViewBuilder private func status(_ session: ClaudeSession, _ phase: ClaudeSession.Phase) -> some View {
        switch phase {
        case .working, .done:
            let time = ClaudeSession.text(session.seconds(at: state.now))
            Text(time).foregroundStyle(IslandColor.secondary)
                .contentTransition(.numericText()).animation(.smooth(duration: 0.3), value: time)
        case .waiting: Text(tr("t'attend", "waiting")).foregroundStyle(ClaudeColor.waiting)
        case .failed: Text(tr("arrêté", "stopped")).foregroundStyle(ClaudeColor.failed)
        }
    }
}

/// Une limite d'usage: le pourcentage dans un anneau, et le moment où elle repart à zéro.
private struct LimitRing: View {
    let title: String
    let window: ClaudeUsage.Window
    let now: Date

    var body: some View {
        HStack(spacing: 9) {
            ZStack {
                Circle().stroke(IslandColor.track, lineWidth: 3.4)
                Circle().trim(from: 0, to: CGFloat(window.percent) / 100)
                    .stroke(Color(white: 0.82), style: StrokeStyle(lineWidth: 3.4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(window.percent)").font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(.white)
                    .contentTransition(.numericText(value: Double(window.percent)))
            }
            .animation(.smooth(duration: 0.4), value: window.percent)
            .frame(width: 33, height: 33)
            .padding(1.7)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white)
                if let resets = window.resets {
                    Text("→ " + Self.text(resets, now: now)).font(.system(size: 11, weight: .medium)).foregroundStyle(IslandColor.secondary)
                }
            }
        }
    }

    /// L'heure dans les prochaines 24 heures, sinon le jour.
    static func text(_ date: Date, now: Date) -> String {
        date.timeIntervalSince(now) < 86400
            ? date.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute().locale(CalendarText.locale))
            : date.formatted(.dateTime.weekday(.abbreviated).locale(CalendarText.locale))
    }
}
