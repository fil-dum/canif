import CanifKit
import SwiftUI

@main
struct CanifApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        // L'icône et les réglages vivent en AppKit (StatusItemController); SwiftUI exige une scène.
        Settings { EmptyView() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Aucune icône dans le Dock ni dans Cmd+Tab, même lancé hors du bundle.
        NSApp.setActivationPolicy(.accessory)
        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: "--snapshot"), index + 1 < arguments.count {
            IslandSnapshot.write(to: URL(fileURLWithPath: arguments[index + 1]))
            exit(0)
        }
        AppState.shared.start()
        statusItem = StatusItemController()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { MurmureCheck.askOnce() }
        // Toutes les demandes d'accès d'un coup, au lieu d'une à une au fil des modules.
        if arguments.contains("--permissions") {
            NSApp.activate(ignoringOtherApps: true)
            Task {
                let permissions = AppState.shared.permissions
                await permissions.requestAllMissing()
                for kind in PermissionKind.allCases { print(kind.rawValue, permissions.status(kind)) }
                fflush(stdout)
            }
        }
        if arguments.contains("--demo-notch") {
            runNotchDemo()
        }
    }

    /// Fait défiler les avis de l'île en boucle: pour juger l'animation.
    private func runNotchDemo() {
        let island = AppState.shared.island
        Task { @MainActor in
            let steps = [
                ToolActivities.swatch("#1A2B3C"),
                ToolActivities.message(tr("Module activé", "Module on"), symbol: "checkmark.circle"),
            ]
            while true {
                for step in steps {
                    try? await Task.sleep(for: .seconds(1.2))
                    island.notify(step, for: ToolActivities.duration, direct: true)
                    try? await Task.sleep(for: .seconds(ToolActivities.duration))
                }
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppState.shared.registry.stopAll()
    }
}
