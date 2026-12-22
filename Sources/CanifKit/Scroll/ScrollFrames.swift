import AppKit
import QuartzCore

/// L'envoi des images du défilement lissé, sur un fil à lui: le fil principal de canif (île, réglages)
/// rendrait les images irrégulières. Mesuré sur la référence: une image toutes les 8,3 ms à 120 Hz, à
/// ±1 ms près, et le premier mouvement deux images après le début du contact.
final class ScrollFrames: NSObject, @unchecked Sendable {
    private let lock = NSLock()
    // Gardés par `lock`.
    private var motion: ScrollMotion?
    private var template: CGEvent?
    private var swapAxes = false
    private var linkActive = false
    // Fil des images seulement.
    private var link: CADisplayLink?
    /// Images à laisser passer avant le premier mouvement (mesuré: 13 à 20 ms après le début du contact).
    private var skipFrames = 0
    private var runLoop: CFRunLoop?

    override init() {
        super.init()
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [unowned self] in
            self.runLoop = CFRunLoopGetCurrent()
            RunLoop.current.add(NSMachPort(), forMode: .default) // garde la boucle en vie
            ready.signal()
            while true { _ = RunLoop.current.run(mode: .default, before: .distantFuture) }
        }
        thread.name = "canif.defilement"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
    }

    /// Un cran lissé, en axes physiques (avant l'échange de la touche de bascule). Envoie tout de suite
    /// le début du contact, puis démarre les images sur l'écran de `screen` si elles sont arrêtées.
    @MainActor
    func notch(vertical: Double, horizontal: Double, settings: ScrollSettings, normalizesTiming: Bool,
               template: CGEvent, swapAxes: Bool, screen: NSScreen?) {
        lock.lock()
        self.template = template
        self.swapAxes = swapAxes
        var motion = self.motion ?? ScrollMotion(duration: settings.duration)
        motion.simulatesTrackpad = settings.smoothSimTrackpad
        motion.normalizesTiming = normalizesTiming
        let immediate = motion.notch(vertical: vertical, horizontal: horizontal, duration: settings.duration,
                                     deadZone: settings.deadZone, at: CACurrentMediaTime())
        self.motion = motion
        post(immediate)
        let start = !linkActive
        linkActive = true
        lock.unlock()
        guard start, let runLoop,
              let link = screen?.displayLink(target: self, selector: #selector(tick(_:))) else { return }
        let box = LinkBox(link)
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.defaultMode.rawValue) { [self] in
            box.link.add(to: .current, forMode: .default)
            self.link = box.link
            skipFrames = 2
        }
        CFRunLoopWakeUp(runLoop)
    }

    /// La touche de bascule tenue ou non: elle s'applique à ce qui reste à envoyer.
    func setSwap(_ swap: Bool) {
        lock.lock()
        swapAxes = swap
        lock.unlock()
    }

    func stop() {
        lock.lock()
        motion = nil
        template = nil
        lock.unlock()
        // La prochaine image voit qu'il n'y a plus rien et arrête l'horloge.
    }

    @objc private func tick(_ link: CADisplayLink) {
        if skipFrames > 0 {
            skipFrames -= 1
            return
        }
        lock.lock()
        var finished = true
        if var motion {
            let out = motion.frame(at: link.timestamp)
            self.motion = motion
            post(out)
            finished = motion.isFinished
        }
        if finished {
            motion = nil
            template = nil
            linkActive = false
        }
        lock.unlock()
        if finished {
            link.invalidate()
            self.link = nil
        }
    }

    /// Sous `lock`: l'ordre des événements reste celui du mouvement.
    private func post(_ emissions: [ScrollEmission]) {
        guard let template else { return }
        // Position actuelle du pointeur: un événement envoyé à l'ancienne position y ramène le curseur,
        // qui resterait figé pendant tout le défilement.
        let pointer = CGEvent(source: nil)?.location ?? template.location
        for var e in emissions {
            if swapAxes { swap(&e.vertical, &e.horizontal) }
            for g in e.gestures {
                TrackpadGesture.post(g, vertical: e.vertical, horizontal: e.horizontal, like: template, at: pointer)
            }
            guard let event = template.copy() else { continue }
            event.location = pointer
            event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(e.vertical))
            event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(e.horizontal))
            event.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(e.phase))
            event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: Int64(e.momentum))
            event.setIntegerValueField(.eventSourceUserData, value: ScrollEngine.marker)
            event.post(tap: .cgSessionEventTap)
        }
    }
}

private final class LinkBox: @unchecked Sendable {
    let link: CADisplayLink
    init(_ link: CADisplayLink) { self.link = link }
}
