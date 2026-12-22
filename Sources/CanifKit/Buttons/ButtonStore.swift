import Foundation
import Observation

/// Les liaisons de boutons, lues et écrites dans les préférences de canif (clé `buttonBindings`,
/// un tableau JSON). Une liaison illisible est gardée telle quelle à l'écriture: rien ne se perd.
@MainActor
@Observable
public final class ButtonStore {
    public static let shared = ButtonStore()

    public static let key = "buttonBindings"

    /// Appelé après chaque changement (le moteur relit alors ses liaisons).
    @ObservationIgnored public var didChange: (() -> Void)?

    public private(set) var bindings: [ButtonBinding] = []

    @ObservationIgnored private let defaults: UserDefaults
    /// Éléments du tableau stocké qui ne se lisent pas, remis à la fin à chaque écriture.
    @ObservationIgnored private var unreadable: [Any] = []
    /// Les champs lus de chaque liaison, pour garder à l'écriture ceux que canif ne connaît pas.
    @ObservationIgnored private var originals: [UUID: [String: Any]] = [:]
    /// La clé contient autre chose qu'une liste lisible: canif ne l'écrase pas.
    @ObservationIgnored private var keyIsForeign = false

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        reload()
    }

    /// Relit les préférences.
    public func reload() {
        bindings = []
        unreadable = []
        originals = [:]
        keyIsForeign = false
        guard defaults.object(forKey: Self.key) != nil else { return }
        guard let data = defaults.data(forKey: Self.key),
              let items = try? JSONSerialization.jsonObject(with: data) as? [Any] else {
            keyIsForeign = true
            return
        }
        let decoder = JSONDecoder()
        for item in items {
            if let one = try? JSONSerialization.data(withJSONObject: item),
               let binding = try? decoder.decode(ButtonBinding.self, from: one) {
                bindings.append(binding)
                originals[binding.id] = item as? [String: Any]
            } else {
                unreadable.append(item)
            }
        }
    }

    public func binding(_ id: UUID) -> ButtonBinding? { bindings.first { $0.id == id } }

    public func add(_ binding: ButtonBinding) {
        bindings.append(binding)
        save()
    }

    public func update(_ binding: ButtonBinding) {
        guard let i = bindings.firstIndex(where: { $0.id == binding.id }) else { return }
        bindings[i] = binding
        save()
    }

    public func remove(_ id: UUID) {
        bindings.removeAll { $0.id == id }
        save()
    }

    public func replaceAll(_ new: [ButtonBinding]) {
        bindings = new
        save()
    }

    private func save() {
        let encoder = JSONEncoder()
        guard !keyIsForeign else { return }
        var items: [Any] = bindings.compactMap { binding in
            guard let encoded = (try? encoder.encode(binding))
                .flatMap({ try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }) else { return nil }
            return (originals[binding.id] ?? [:]).merging(encoded) { _, new in new }
        }
        items += unreadable
        if let data = try? JSONSerialization.data(withJSONObject: items) {
            defaults.set(data, forKey: Self.key)
        }
        didChange?()
    }
}
