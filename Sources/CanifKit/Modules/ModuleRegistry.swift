import Observation
import SwiftUI

/// Un outil de canif. Chaque module vit dans son dossier (`Sources/Canif/Modules/<Nom>/`,
/// sa logique dans CanifKit) et se déclare au registre.
@MainActor
public protocol CanifModule: AnyObject {
    /// Identifiant stable: sert de clé dans les réglages.
    var id: String { get }
    /// Nom affiché (déjà traduit par `tr`).
    var name: String { get }
    /// Symbole SF de la barre latérale des réglages.
    var symbol: String { get }
    /// Une image à la place du symbole: un dessin d'une seule couleur, teinté comme les symboles.
    var icon: NSImage? { get }
    var permissions: [PermissionKind] { get }
    /// La page du module dans les réglages.
    func settingsPage() -> AnyView
    func start()
    func stop()
    /// Les raccourcis globaux du module, actifs pendant qu'il tourne. Appelés sur le fil principal.
    var hotkeys: [KeyCombo: () -> Void] { get }
    /// Vrai pour une page dont chaque fonction s'active à part: le module tourne toujours, et sa
    /// page n'a pas d'interrupteur général.
    var isAlwaysOn: Bool { get }
    /// Vrai quand la page garde ses réglages à l'écran pendant que le module est éteint.
    var keepsPageWhenOff: Bool { get }
}

public extension CanifModule {
    var icon: NSImage? { nil }
    var hotkeys: [KeyCombo: () -> Void] { [:] }
    var keepsPageWhenOff: Bool { false }
    var isAlwaysOn: Bool { false }
}

/// La liste des modules et leur état. Un module ne tourne que s'il est activé dans les
/// réglages; il est désactivé tant qu'on ne l'a pas activé.
@MainActor
@Observable
public final class ModuleRegistry {
    public let modules: [any CanifModule]
    public private(set) var running: Set<String> = []

    /// Appelé quand un module démarre, s'arrête ou change ses raccourcis.
    @ObservationIgnored public var onChange: (() -> Void)?
    @ObservationIgnored private let defaults: UserDefaults

    public init(modules: [any CanifModule], defaults: UserDefaults = .standard) {
        precondition(Set(modules.map(\.id)).count == modules.count, "Deux modules ont le même identifiant")
        self.modules = modules
        self.defaults = defaults
    }

    public static func enabledKey(_ id: String) -> String { "module.\(id).enabled" }

    public func module(_ id: String) -> (any CanifModule)? {
        modules.first { $0.id == id }
    }

    public func isEnabled(_ id: String) -> Bool {
        module(id)?.isAlwaysOn == true || defaults.bool(forKey: Self.enabledKey(id))
    }

    public func isRunning(_ id: String) -> Bool { running.contains(id) }

    /// Active ou désactive un module: le réglage est retenu et le module démarre ou s'arrête.
    public func setEnabled(_ id: String, _ enabled: Bool) {
        guard module(id) != nil else { return }
        defaults.set(enabled, forKey: Self.enabledKey(id))
        enabled ? start(id) : stop(id)
    }

    /// Au lancement: démarre les modules activés.
    public func startEnabled() {
        for module in modules where isEnabled(module.id) { start(module.id) }
    }

    /// Un module signale que ses raccourcis ont changé.
    public func hotkeysChanged() {
        onChange?()
    }

    public func stopAll() {
        for module in modules { stop(module.id) }
    }

    private func start(_ id: String) {
        guard let module = module(id), !running.contains(id) else { return }
        module.start()
        running.insert(id)
        onChange?()
    }

    private func stop(_ id: String) {
        guard let module = module(id), running.contains(id) else { return }
        module.stop()
        running.remove(id)
        onChange?()
    }
}
