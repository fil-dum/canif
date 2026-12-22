import Foundation
import SwiftUI
import Testing
@testable import CanifKit

@MainActor
private final class FakeModule: CanifModule {
    let id: String
    let name = "Faux"
    let symbol = "star"
    let permissions: [PermissionKind] = []
    var starts = 0
    var stops = 0

    init(id: String) { self.id = id }
    func settingsPage() -> AnyView { AnyView(EmptyView()) }
    func start() { starts += 1 }
    func stop() { stops += 1 }
}

@MainActor @Test func modulesAreOffUntilEnabled() {
    withScratchDefaults { defaults in
        let module = FakeModule(id: "a")
        let registry = ModuleRegistry(modules: [module], defaults: defaults)
        registry.startEnabled()
        #expect(!registry.isEnabled("a"))
        #expect(module.starts == 0)
    }
}

@MainActor @Test func enablingStartsAndDisablingStops() {
    withScratchDefaults { defaults in
        let module = FakeModule(id: "a")
        let registry = ModuleRegistry(modules: [module], defaults: defaults)
        registry.setEnabled("a", true)
        registry.setEnabled("a", true)  // déjà actif: pas de second démarrage
        #expect(module.starts == 1)
        #expect(registry.isRunning("a"))
        registry.setEnabled("a", false)
        #expect(module.stops == 1)
        #expect(!registry.isRunning("a"))
    }
}

@MainActor @Test func enabledStateSurvivesRelaunch() {
    withScratchDefaults { defaults in
        ModuleRegistry(modules: [FakeModule(id: "a"), FakeModule(id: "b")], defaults: defaults).setEnabled("b", true)

        let a = FakeModule(id: "a"), b = FakeModule(id: "b")
        let relaunched = ModuleRegistry(modules: [a, b], defaults: defaults)
        relaunched.startEnabled()
        #expect(a.starts == 0)
        #expect(b.starts == 1)
        relaunched.stopAll()
        #expect(b.stops == 1)
        #expect(a.stops == 0)
    }
}

@MainActor @Test func unknownModuleIsIgnored() {
    withScratchDefaults { defaults in
        let registry = ModuleRegistry(modules: [], defaults: defaults)
        registry.setEnabled("inconnu", true)
        #expect(!registry.isEnabled("inconnu"))
    }
}

@MainActor
@Test func startAndStopAnnounceHotkeyChanges() {
    withScratchDefaults { defaults in
        let module = FakeModule(id: "a")
        let registry = ModuleRegistry(modules: [module], defaults: defaults)
        var changes = 0
        registry.onChange = { changes += 1 }
        registry.setEnabled("a", true)
        registry.setEnabled("a", true)
        registry.setEnabled("a", false)
        registry.hotkeysChanged()
        #expect(changes == 3)
        #expect(module.hotkeys.isEmpty)
    }
}
