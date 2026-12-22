import AppKit

/// L'app que vise un cran de molette.
@MainActor
enum ScrollTarget {
    /// Apps qui reçoivent toujours le trackpad simulé (Recopie de l'iPhone).
    static let trackpadApps: Set<String> = ["com.apple.ScreenContinuity"]

    static func forcesTrackpad(bundleIdentifier: String) -> Bool {
        trackpadApps.contains(bundleIdentifier)
    }

    private static var cache: (pid: pid_t, app: AppIdentity?)?

    /// L'app de la fenêtre sous le pointeur, même quand une autre app est devant (mesuré): celle que
    /// le système désigne dans l'événement, sinon la fenêtre la plus haute sous le point, quel que soit
    /// son niveau (mesuré: une fenêtre au niveau de l'économiseur d'écran compte).
    static func app(for event: CGEvent) -> AppIdentity? {
        let pid = owner(ofWindow: event.getIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent))
            ?? owner(ofWindow: event.getIntegerValueField(.mouseEventWindowUnderMousePointer))
            ?? windowOwner(at: event.location)
            ?? NSWorkspace.shared.frontmostApplication?.processIdentifier
        guard let pid else { return nil }
        if let cache, cache.pid == pid { return cache.app }
        let app = NSRunningApplication(processIdentifier: pid).map(AppIdentity.init)
        cache = (pid, app)
        return app
    }

    private static func owner(ofWindow id: Int64) -> pid_t? {
        guard id > 0, let info = CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(id)) as? [[String: Any]],
              let pid = info.first?[kCGWindowOwnerPID as String] as? pid_t, !isSystem(pid) else { return nil }
        return pid
    }

    /// Couches du système (Dock, barre des menus, centre de contrôle): jamais la cible d'un défilement.
    private static let systemApps: Set<String> = [
        "com.apple.dock", "com.apple.controlcenter", "com.apple.systemuiserver",
        "com.apple.notificationcenterui", "com.apple.Spotlight", "com.apple.WindowManager",
    ]

    private static func isSystem(_ pid: pid_t) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return false }
        return app.bundleIdentifier.map(systemApps.contains) ?? false
    }

    private static func windowOwner(at point: CGPoint) -> pid_t? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] else { return nil }
        // De la plus haute à la plus basse.
        for w in list {
            let layer = w[kCGWindowLayer as String] as? Int ?? 0
            guard let bounds = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t,
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  w[kCGWindowOwnerName as String] as? String != "Window Server" else { continue }
            let rect = CGRect(x: bounds["X"] ?? 0, y: bounds["Y"] ?? 0, width: bounds["Width"] ?? 0, height: bounds["Height"] ?? 0)
            // L'île et les barres de canif flottent au-dessus; ses fenêtres ordinaires (réglages) comptent.
            guard layer >= 0, rect.contains(point), !(pid == getpid() && layer > 0), !isSystem(pid) else { continue }
            return pid
        }
        return nil
    }

    /// Point de Quartz vers point de Cocoa (origine en bas à gauche de l'écran principal).
    static func cocoaPoint(_ p: CGPoint) -> CGPoint {
        let height = NSScreen.screens.first?.frame.height ?? 0
        return CGPoint(x: p.x, y: height - p.y)
    }
}

/// Les gestes de trackpad qui accompagnent le trackpad simulé. Champs relevés sur la référence
/// (numéros de champs de Quartz non documentés).
enum TrackpadGesture {
    private static func field(_ n: UInt32) -> CGEventField { CGEventField(rawValue: n)! }
    private static func setFloat(_ e: CGEvent, _ n: UInt32, _ v: Float) {
        e.setIntegerValueField(field(n), value: Int64(v.bitPattern))
    }

    static func post(_ gesture: ScrollEmission.Gesture, vertical: Int, horizontal: Int, like template: CGEvent, at pointer: CGPoint) {
        guard let e = CGEvent(source: nil) else { return }
        e.location = pointer
        e.flags = template.flags
        e.timestamp = template.timestamp
        switch gesture {
        case .begin, .end:
            e.type = CGEventType(rawValue: gesture == .begin ? 19 : 20)!
            e.setIntegerValueField(field(110), value: gesture == .begin ? 61 : 62)
            for n: UInt32 in [113, 115, 117, 164] { e.setIntegerValueField(field(n), value: 6) }
        case .mayBegin, .began, .changed, .ended:
            e.type = CGEventType(rawValue: 29)!
            e.setIntegerValueField(field(110), value: 6)
            e.setIntegerValueField(field(124), value: 1)
            e.setIntegerValueField(field(135), value: 1)
            let phase: Int64 = switch gesture {
            case .mayBegin: 128
            case .began: 1
            case .changed: 2
            default: 4
            }
            e.setIntegerValueField(field(132), value: phase)
            if gesture == .changed {
                for n: UInt32 in [116, 118] { e.setIntegerValueField(field(n), value: Int64(horizontal)) }
                setFloat(e, 117, Float(horizontal))
                for n: UInt32 in [119, 139] { e.setIntegerValueField(field(n), value: Int64(vertical)) }
                setFloat(e, 123, Float(vertical))
                setFloat(e, 165, Float(vertical))
            }
        }
        e.setIntegerValueField(.eventSourceUserData, value: ScrollEngine.marker)
        e.post(tap: .cgSessionEventTap)
    }
}
