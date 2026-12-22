import IslandKit
import SwiftUI

extension MusicState {
    /// La piste en cours dans l'île: pochette à gauche, onde à droite.
    public var activity: IslandActivity {
        var activity = IslandActivity(id: "music", priority: 10, panel: panel) {
            MusicThumbnail(state: self)
        } trailing: {
            MusicWaveButton(state: self)
        }
        activity.trailingAction = { [weak self] in self?.togglePlayPause() }
        return activity
    }

    public var panel: IslandPanel {
        IslandPanel(id: "music", height: { self.showsVolume ? 207 : 175 }) { MusicPanel(state: self) }
    }
}

struct MusicThumbnail: View {
    let state: MusicState
    @Environment(\.islandGeometry) private var geometry

    var body: some View {
        let image = state.artwork
        // Une autre piste: les deux pochettes se croisent.
        IslandSwap(ArtworkID(image)) { _ in
            ArtworkTile(
                image: image, size: geometry.isPill ? 15.5 : 20, radius: geometry.isPill ? 4 : 5,
                isDimmed: state.track?.isPlaying == false)
        }
    }
}

/// Distingue une pochette de la suivante.
struct ArtworkID: Hashable {
    private let id: ObjectIdentifier?

    @MainActor init(_ image: NSImage?) { id = image.map(ObjectIdentifier.init) }
}

/// La pochette, ou une note de musique sur une tuile grise.
struct ArtworkTile: View {
    let image: NSImage?, size: CGFloat, radius: CGFloat, isDimmed: Bool

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
            } else {
                Rectangle().fill(IslandColor.hover).overlay {
                    Image(systemName: "music.note").font(.system(size: size * 0.4, weight: .medium)).foregroundStyle(IslandColor.off)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .opacity(isDimmed ? 0.55 : 1)
        .scaleEffect(isDimmed ? 0.88 : 1)
        .animation(.spring(duration: 0.35, bounce: 0.2), value: isDimmed)
    }
}

/// La pochette du panneau pivote sur son axe vertical quand elle change (observé).
struct FlippingArtwork: View {
    let state: MusicState
    var size: CGFloat = 56
    @State private var shown: NSImage?
    @State private var angle: Double = 0

    var body: some View {
        ArtworkTile(image: shown ?? state.artwork, size: size, radius: 12, isDimmed: state.track?.isPlaying == false)
            .rotation3DEffect(.degrees(angle), axis: (0, 1, 0), perspective: 0.4)
            .onAppear { shown = state.artwork }
            .onChange(of: state.artwork) { _, new in flip(to: new) }
    }

    private func flip(to image: NSImage?) {
        let turn = 90 * state.direction
        withAnimation(.easeIn(duration: 0.16)) { angle = turn } completion: {
            shown = image
            angle = -turn
            withAnimation(.spring(duration: 0.34, bounce: 0.25)) { angle = 0 }
        }
    }
}

/// L'onde: 5 barres dans l'île, 6 dans le panneau. Des points pendant une pause.
/// L'onde de l'île fermée. Survolée, elle se floute et reste en halo derrière un bouton lecture ou
/// pause, qui grandit par-dessus (relevé sur vidéo, 120 i/s, 2026-12-21). Entre lecture
/// et pause, macOS échange les symboles, sans flou. Un clic sur l'aile bascule la lecture.
struct MusicWaveButton: View {
    let state: MusicState
    @Environment(\.islandHoversTrailing) private var hovers

    var body: some View {
        ZStack {
            MusicWaveform(state: state, isCompact: true)
                .blur(radius: hovers ? 5 : 0)
            IslandSymbol(state.track?.isPlaying == true ? "pause.fill" : "play.fill", size: 13.5)
                .contentTransition(.symbolEffect(.replace))
                .animation(.smooth(duration: 0.25), value: state.track?.isPlaying)
                .scaleEffect(hovers ? 1 : 0.6)
                .blur(radius: hovers ? 0 : 3)
                .opacity(hovers ? 1 : 0)
        }
        .animation(.spring(response: 0.25, dampingFraction: 1), value: hovers)
        // La même place pour l'onde et le bouton: l'aile ne change pas de largeur.
        .frame(width: 16.25, height: 12)
    }
}

struct MusicWaveform: View {
    let state: MusicState
    let isCompact: Bool
    @Environment(\.islandIsStill) private var isStill

    private var count: Int { isCompact ? 5 : 6 }
    private var bar: CGFloat { isCompact ? 2.25 : 2 }
    private var step: CGFloat { isCompact ? 3.5 : 4 }
    private var height: CGFloat { isCompact ? 12 : 14 }

    var body: some View {
        let isPlaying = state.track?.isPlaying == true
        if isStill {
            HStack(spacing: step - bar) {
                ForEach(0..<count, id: \.self) { index in
                    Capsule().fill(color(index).color)
                        .frame(width: bar, height: isPlaying ? bar + (height - bar) * WaveformBars.drawn(index, at: 0.7) : bar)
                }
            }
            .frame(height: height)
        } else {
            WaveformBars(
                colors: (0..<count).map(color), isPlaying: isPlaying, levels: state.levels, bar: bar, step: step, height: height)
                .frame(width: step * CGFloat(count - 1) + bar, height: height)
        }
    }

    private func color(_ index: Int) -> ArtworkPalette.RGB {
        state.track?.isPlaying == true ? state.palette.wave(index, of: count) : ArtworkPalette.gray.main
    }
}

private struct StillKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// Vrai pour un aperçu figé: rien n'y bouge, et tout se dessine en SwiftUI.
    var islandIsStill: Bool {
        get { self[StillKey.self] }
        set { self[StillKey.self] = newValue }
    }
}

/// Les barres, animées par le système et non image par image par canif: l'onde tourne tant que la
/// musique joue, elle ne doit presque rien coûter.
private struct WaveformBars: NSViewRepresentable {
    let colors: [ArtworkPalette.RGB]
    let isPlaying: Bool
    let levels: [CGFloat]?
    let bar: CGFloat, step: CGFloat, height: CGFloat

    /// Une hauteur qui semble suivre la musique: trois oscillations sans commune mesure.
    static func drawn(_ index: Int, at time: Double) -> CGFloat {
        let i = Double(index)
        let value = sin(time * 5.1 + i * 2.3) * 0.35 + sin(time * 8.7 + i * 4.1) * 0.3 + sin(time * 3.3 - i * 1.7) * 0.2
        return CGFloat(min(1, max(0, 0.48 + value)))
    }

    func makeNSView(context: Context) -> BarsView { BarsView() }
    func updateNSView(_ view: BarsView, context: Context) { view.update(self) }

    final class BarsView: NSView {
        private var bars: [CALayer] = []
        private enum Mode: Equatable { case still, drawn, live }
        private var mode: Mode?

        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func update(_ wave: WaveformBars) {
            wantsLayer = true
            if bars.count != wave.colors.count {
                bars.forEach { $0.removeFromSuperlayer() }
                bars = wave.colors.indices.map { index in
                    let layer = CALayer()
                    layer.cornerRadius = wave.bar / 2
                    layer.bounds = CGRect(x: 0, y: 0, width: wave.bar, height: wave.bar)
                    layer.position = CGPoint(x: wave.step * CGFloat(index) + wave.bar / 2, y: wave.height / 2)
                    self.layer?.addSublayer(layer)
                    return layer
                }
                mode = nil
            }
            let new: Mode = !wave.isPlaying ? .still : wave.levels == nil ? .drawn : .live
            CATransaction.begin()
            CATransaction.setAnimationDuration(new == .live ? 0.09 : 0.3)
            for (index, layer) in bars.enumerated() {
                let color = wave.colors[index]
                layer.backgroundColor = CGColor(srgbRed: color.r, green: color.g, blue: color.b, alpha: 1)
                if new == .live, let levels = wave.levels, !levels.isEmpty {
                    let level = levels[min(levels.count - 1, index * levels.count / bars.count)]
                    layer.bounds.size.height = wave.bar + (wave.height - wave.bar) * min(1, max(0, level))
                }
                guard new != mode else { continue }
                if new == .drawn {
                    layer.add(Self.animation(index, wave), forKey: "wave")
                } else {
                    let current = layer.presentation()?.bounds.height
                    layer.removeAnimation(forKey: "wave")
                    if new == .still {
                        if let current {
                            let fall = CABasicAnimation(keyPath: "bounds.size.height")
                            fall.fromValue = current
                            layer.add(fall, forKey: "fall")
                        }
                        layer.bounds.size.height = wave.bar
                    }
                }
            }
            CATransaction.commit()
            mode = new
        }

        private static func animation(_ index: Int, _ wave: WaveformBars) -> CAAnimation {
            let seconds = 24.0, step = 0.14
            var values = stride(from: 0, to: seconds, by: step).map { wave.bar + (wave.height - wave.bar) * drawn(index, at: $0) }
            values[values.count - 1] = values[0]
            let animation = CAKeyframeAnimation(keyPath: "bounds.size.height")
            animation.values = values
            animation.duration = seconds
            animation.calculationMode = .cubic
            animation.repeatCount = .infinity
            animation.isRemovedOnCompletion = false
            // Vingt images par seconde suffisent à des barres de 12 points.
            animation.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 24)
            return animation
        }
    }
}

// MARK: Panneau

struct MusicPanel: View {
    let state: MusicState
    @Environment(\.islandGeometry) private var geometry

    var body: some View {
        let width = geometry.panelWidth, isPill = geometry.isPill
        ZStack(alignment: .topLeading) {
            Color.clear
            OpenAppButton(state: state, shrinks: true) { FlippingArtwork(state: state) }.islandAt(18, 18)
            OpenAppButton(state: state) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        MarqueeText(state.title, font: .systemFont(ofSize: 14, weight: .medium), color: .white, width: titleWidth)
                        badge
                    }
                    MarqueeText(state.track?.artist ?? "", font: .systemFont(ofSize: 13), color: IslandColor.secondary, width: textWidth)
                }
            }
            .islandAt(88, isPill ? 28 : 29)
            MusicWaveform(state: state, isCompact: false).islandAt(right: width - 24, isPill ? 32 : 33)
            ProgressRow(state: state, barWidth: isPill ? 210 : 234).frame(width: width - 42).islandAt(21, 82)
            buttons(width).islandAt(0, 112.5)
            if state.showsVolume {
                VolumeRow(state: state).frame(width: width).islandAt(0, 161).transition(.opacity)
            }
        }
        .frame(width: width, height: state.showsVolume ? 207 : 175, alignment: .topLeading)
        .onAppear { state.refreshOutput() }
        .task {
            // Après l'ouverture: la question à Music ne doit pas la ralentir.
            try? await Task.sleep(for: .seconds(0.7))
            if !Task.isCancelled { state.refreshPlaybackOrder() }
        }
        .onDisappear { state.showsVolume = false }
    }

    private var textWidth: CGFloat { geometry.panelWidth - 88 - 24 - 22 - 12 }
    private var badgeText: String? { state.track?.isExplicit == true ? "E" : nil }
    private var titleWidth: CGFloat {
        guard let badgeText else { return textWidth }
        return textWidth - (badgeText as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 9, weight: .bold)]).width - 12
    }

    @ViewBuilder private var badge: some View {
        if let badgeText {
            Text(badgeText)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.black)
                .padding(.horizontal, 3.5)
                .frame(minWidth: 13, minHeight: 13)
                .background(IslandColor.secondary, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
        }
    }

    private func buttons(_ width: CGFloat) -> some View {
        let isPlaying = state.track?.isPlaying == true
        return HStack(spacing: 0) {
            slot {
                if let look = state.firstButtonLook {
                    PanelButton { state.pressFirstButton() } label: {
                        IslandSymbol(look.symbol, size: 17, color: IslandColor.button, weight: .medium)
                            .contentTransition(.symbolEffect(.replace))
                            .opacity(look.isEnabled ? 1 : 0.5)
                            .overlay(alignment: .bottom) {
                                if look.isActive { Circle().fill(IslandColor.button).frame(width: 3.5).offset(y: 8) }
                            }
                    }
                    .disabled(!look.isEnabled)
                }
            }
            slot { PanelButton { state.previous() } label: { IslandSymbol("backward.fill", size: 19) } }
            slot {
                PanelButton { state.togglePlayPause() } label: {
                    IslandSymbol(isPlaying ? "pause.fill" : "play.fill", size: 27).contentTransition(.symbolEffect(.replace))
                }
            }
            slot { PanelButton { state.next() } label: { IslandSymbol("forward.fill", size: 19) } }
            slot {
                PanelButton(isSelected: state.showsVolume) {
                    withAnimation(IslandMotion.drawer) { state.toggleVolume() }
                } label: {
                    IslandSymbol(state.outputSymbol, size: 17, color: IslandColor.button, weight: .medium)
                }
            }
        }
        .frame(width: width)
    }

    private func slot(@ViewBuilder _ content: () -> some View) -> some View {
        ZStack { content() }.frame(width: geometry.isPill ? 58 : 65.5, height: 45)
    }
}

/// La pochette et le titre ouvrent l'app qui joue.
struct OpenAppButton<Label: View>: View {
    let state: MusicState
    /// La pochette rétrécit sous le bouton.
    var shrinks = false
    @ViewBuilder let label: Label

    var body: some View {
        let button = Button { state.openApp() } label: { label.contentShape(Rectangle()) }
        if shrinks { button.buttonStyle(PressStyle(scale: 0.93)) } else { button.buttonStyle(.plain) }
    }
}

/// Un bouton rétrécit sous la souris et revient sur un ressort de 0,25 s.
struct PressStyle: ButtonStyle {
    var scale = 0.88

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.spring(duration: 0.25, bounce: 0.35), value: configuration.isPressed)
    }
}

/// Un bouton du panneau: un fond gris arrondi au survol (observé: 47 × 45, coins de 14).
struct PanelButton<Label: View>: View {
    var isSelected = false
    var width: CGFloat = 47, height: CGFloat = 45
    let action: () -> Void
    @ViewBuilder let label: Label
    @State private var isHovering = false
    @Environment(\.isEnabled) private var isEnabled

    init(isSelected: Bool = false, width: CGFloat = 47, height: CGFloat = 45, action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        self.isSelected = isSelected
        self.width = width
        self.height = height
        self.action = action
        self.label = label()
    }

    var body: some View {
        Button(action: action) {
            label
                .frame(width: width, height: height)
                .background {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(IslandColor.hover)
                        .opacity(isEnabled && (isHovering || isSelected) ? 1 : 0)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovering)
    }
}

/// Temps écoulé, barre de progression, temps restant. Un clic ou un glisser déplace la lecture.
private struct ProgressRow: View {
    let state: MusicState
    let barWidth: CGFloat
    @State private var dragged: Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let duration = state.track?.duration ?? 0
            let position = dragged.map { $0 * duration } ?? state.track?.position(at: context.date) ?? 0
            let fraction = duration > 0 ? position / duration : 0
            HStack(spacing: 0) {
                Text(Track.time(position))
                Spacer(minLength: 0)
                bar(fraction)
                Spacer(minLength: 0)
                Text(duration > 0 ? "-" + Track.time(duration - position) : "")
            }
            .font(.system(size: 10, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(IslandColor.button)
            .frame(height: 24)
        }
    }

    private func bar(_ fraction: Double) -> some View {
        ZStack(alignment: .leading) {
            Rectangle().fill(IslandColor.track)
            Rectangle().fill(fill).frame(width: barWidth * fraction)
        }
        .frame(width: barWidth, height: 6)
        .clipShape(Capsule())
        .frame(height: 24)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { dragged = min(1, max(0, $0.location.x / barWidth)) }
            .onEnded { _ in
                if let dragged { state.seek(to: dragged) }
                dragged = nil
            }, including: state.track?.canSeek == true ? .all : .none)
    }

    private var fill: AnyShapeStyle {
        switch state.progressStyle {
        case .gray: AnyShapeStyle(IslandColor.secondary)
        case .artwork: AnyShapeStyle(state.palette.main.color)
        case .gradient: AnyShapeStyle(LinearGradient(
            colors: [state.palette.main.color, state.palette.average.lifted(to: 0.5).color], startPoint: .leading, endPoint: .trailing))
        }
    }
}

private struct VolumeRow: View {
    let state: MusicState
    private let width: CGFloat = 230

    var body: some View {
        HStack(spacing: 10) {
            IslandSymbol("speaker.fill", size: 11, color: IslandColor.button).frame(width: 16)
            IslandBar(state.volume, width: width, height: 6, track: IslandColor.track, color: IslandColor.secondary)
                .frame(height: 22)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { state.setVolume($0.location.x / width) })
            IslandSymbol("speaker.wave.2.fill", size: 11, color: IslandColor.button).frame(width: 16)
        }
    }
}

/// Un texte sur une ligne. Trop long, il défile en boucle vers la gauche, suivi de lui-même.
struct MarqueeText: View {
    let text: String, font: NSFont, color: Color, width: CGFloat
    private let gap: CGFloat = 36
    @State private var offset: CGFloat = 0

    init(_ text: String, font: NSFont, color: Color, width: CGFloat) {
        self.text = text
        self.font = font
        self.color = color
        self.width = width
    }

    private var length: CGFloat { ceil((text as NSString).size(withAttributes: [.font: font]).width) + 1 }

    var body: some View {
        let overflows = length > width
        HStack(spacing: gap) {
            label
            if overflows { label }
        }
        .offset(x: offset)
        .frame(width: overflows ? width : length, alignment: .leading)
        .clipped()
        .mask {
            if overflows {
                LinearGradient(stops: [
                    .init(color: offset == 0 ? .black : .clear, location: 0), .init(color: .black, location: 0.06),
                    .init(color: .black, location: 0.92), .init(color: .clear, location: 1),
                ], startPoint: .leading, endPoint: .trailing)
            } else {
                Rectangle()
            }
        }
        .id(text)
        .transition(.islandBlur)
        .animation(.easeInOut(duration: 0.25), value: text)
        .task(id: text) {
            offset = 0
            guard overflows else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.6))
                if Task.isCancelled { return }
                let seconds = Double((length + gap) / 32)
                withAnimation(.linear(duration: seconds)) { offset = -(length + gap) }
                try? await Task.sleep(for: .seconds(seconds))
                if Task.isCancelled { return }
                var still = Transaction()
                still.disablesAnimations = true
                withTransaction(still) { offset = 0 }
            }
        }
    }

    private var label: some View {
        Text(text).font(Font(font)).foregroundStyle(color).lineLimit(1).fixedSize()
    }
}
