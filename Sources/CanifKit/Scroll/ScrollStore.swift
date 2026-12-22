import AppKit
import Observation

/// Une app qui a ses propres réglages de défilement (« profils par app »).
public struct ScrollProfile: Identifiable, Equatable, Sendable {
    /// Le chemin enregistré: paquet .app ou exécutable.
    public let id: String
    /// Nom choisi, vide pour le nom de l'app.
    public var displayName: String
    public var inherit: Bool
    public var settings: ScrollSettings

    public var path: String { id }
    public var name: String { displayName.isEmpty ? AppIdentity.name(ofPath: id) : displayName }
    @MainActor public var icon: NSImage { AppIdentity.icon(ofPath: id) }
}

/// Une app ouverte qu'on peut ajouter à la liste.
public struct ScrollRunningApp: Identifiable {
    /// Chemin de l'exécutable: c'est lui qui s'enregistre.
    public let id: String
    public let name: String
    public let icon: NSImage
    /// Déjà dans la liste (grisée).
    public let isAdded: Bool
}

/// Les réglages de défilement, lus et écrits dans les préférences de canif. Les clés sont celles
/// que canif utilise: les réglages déjà enregistrés passent tels quels.
@MainActor
@Observable
public final class ScrollStore {
    public static let shared = ScrollStore()

    /// Appelé après chaque écriture (le moteur relit alors ses réglages).
    @ObservationIgnored public var didChange: (() -> Void)?

    public private(set) var global = ScrollSettings()
    public private(set) var profiles: [ScrollProfile] = []
    public var allowlist = false {
        didSet { guard allowlist != oldValue else { return }; defaults.set(allowlist, forKey: Key.allowlist); changed() }
    }
    /// « Uniformiser le défilement doux »: global seulement.
    public var normalizeTiming = false {
        didSet { guard normalizeTiming != oldValue else { return }; defaults.set(normalizeTiming, forKey: Key.normalize); changed() }
    }

    @ObservationIgnored private let defaults: UserDefaults
    /// Champs d'une app que canif ne connaît pas: gardés tels quels à l'écriture.
    @ObservationIgnored private var rawProfiles: [[String: Any]] = []

    enum Key {
        static let allowlist = "allowlist"
        static let normalize = "scrollFrameSync"
        static let applications = "applications"
        static let exists = "optionsExist"
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        global = Self.readGlobal(defaults)
        allowlist = defaults.bool(forKey: Key.allowlist)
        normalizeTiming = defaults.bool(forKey: Key.normalize)
        rawProfiles = Self.readProfiles(defaults)
        profiles = rawProfiles.compactMap(Self.profile(from:))
        // Premier lancement: enregistre tous les réglages par défaut. Sinon, dès que `optionsExist`
        // existe (les boutons l'écrivent aussi), un interrupteur absent se relirait « non ».
        if defaults.object(forKey: Key.exists) == nil { Self.writeGlobal(global, old: nil, to: defaults) }
    }

    private func changed() { didChange?() }

    // MARK: Lecture des réglages

    public func settings(for profileID: String?) -> ScrollSettings {
        guard let profileID, let profile = profiles.first(where: { $0.id == profileID }), !profile.inherit else { return global }
        return profile.settings
    }

    public func inherits(_ profileID: String?) -> Bool {
        guard let profileID else { return false }
        return profiles.first { $0.id == profileID }?.inherit ?? false
    }

    public func update(for profileID: String?, _ change: (inout ScrollSettings) -> Void) {
        if let profileID, let i = profiles.firstIndex(where: { $0.id == profileID }) {
            var s = profiles[i].settings
            change(&s)
            guard s != profiles[i].settings else { return }
            profiles[i].settings = s
            saveProfiles()
        } else {
            var s = global
            change(&s)
            guard s != global else { return }
            let old = global
            global = s
            Self.writeGlobal(s, old: old, to: defaults)
            changed()
        }
    }

    /// Le bouton « Réinitialiser » ne paraît que hors héritage et hors réglages par défaut.
    public func canReset(_ profileID: String?) -> Bool {
        !inherits(profileID) && settings(for: profileID) != .defaults
    }

    public func reset(_ profileID: String?) {
        update(for: profileID) { $0 = .defaults }
    }

    // MARK: Profils par app

    public func setInherit(_ profileID: String, _ inherit: Bool) {
        guard let i = profiles.firstIndex(where: { $0.id == profileID }), profiles[i].inherit != inherit else { return }
        profiles[i].inherit = inherit
        saveProfiles()
    }

    public func rename(_ profileID: String, to name: String) {
        guard !name.isEmpty, let i = profiles.firstIndex(where: { $0.id == profileID }) else { return }
        profiles[i].displayName = name
        saveProfiles()
    }

    /// Une app ajoutée hérite des réglages globaux; ses propres réglages partent des défauts.
    public func addProfile(path: String) {
        guard !profiles.contains(where: { $0.id == path }) else { return }
        profiles.append(ScrollProfile(id: path, displayName: "", inherit: true, settings: .defaults))
        rawProfiles.append([:])
        saveProfiles()
    }

    public func removeProfile(_ profileID: String) {
        guard let i = profiles.firstIndex(where: { $0.id == profileID }) else { return }
        profiles.remove(at: i)
        rawProfiles.remove(at: i)
        saveProfiles()
    }

    /// Les apps ouvertes (avec une fenêtre au Dock), pour l'ajout depuis la liste.
    public func runningApps() -> [ScrollRunningApp] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, let path = app.executableURL?.path else { return nil }
            return ScrollRunningApp(
                id: path,
                name: AppIdentity.name(ofPath: path),
                icon: app.icon ?? AppIdentity.icon(ofPath: path),
                isAdded: profile(matching: AppIdentity(app)) != nil)
        }
    }

    /// La Recopie de l'iPhone reçoit toujours le trackpad simulé (case cochée et grisée).
    public func usesIPhoneMirroringAdapter(_ profileID: String?) -> Bool {
        guard let profileID, let id = AppIdentity.bundleIdentifier(ofPath: profileID) else { return false }
        return ScrollTarget.forcesTrackpad(bundleIdentifier: id)
    }

    /// Le profil d'une app, retrouvé par son paquet ou son exécutable.
    public func profile(matching app: AppIdentity) -> ScrollProfile? {
        profiles.first { app.matches(path: $0.id) }
    }

    /// Les réglages qui valent pour une app; nil quand le défilement ne s'y applique pas (liste autorisée).
    public func effectiveSettings(for app: AppIdentity?) -> ScrollSettings? {
        let profile = app.flatMap(profile(matching:))
        if allowlist && profile == nil { return nil }
        guard let profile, !profile.inherit else { return global }
        return profile.settings
    }

    // MARK: Stockage

    private func saveProfiles() {
        for (i, profile) in profiles.enumerated() {
            var raw = rawProfiles[i]
            raw["path"] = profile.id
            raw["displayName"] = profile.displayName
            raw["inherit"] = profile.inherit
            var scroll = raw["scroll"] as? [String: Any] ?? [:]
            Self.encode(profile.settings, into: &scroll)
            raw["scroll"] = scroll
            rawProfiles[i] = raw
        }
        if let data = try? JSONSerialization.data(withJSONObject: rawProfiles) {
            defaults.set(data, forKey: Key.applications)
        }
        changed()
    }

    private static func readProfiles(_ defaults: UserDefaults) -> [[String: Any]] {
        guard let data = defaults.data(forKey: Key.applications),
              let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return list.filter { $0["path"] is String }
    }

    private static func profile(from raw: [String: Any]) -> ScrollProfile? {
        guard let path = raw["path"] as? String else { return nil }
        return ScrollProfile(
            id: path,
            displayName: raw["displayName"] as? String ?? "",
            inherit: raw["inherit"] as? Bool ?? true,
            settings: decode(raw["scroll"] as? [String: Any] ?? [:]))
    }

    /// Réglages d'une app: chaque champ absent prend sa valeur par défaut.
    static func decode(_ d: [String: Any]) -> ScrollSettings {
        var s = ScrollSettings()
        func bool(_ k: String, _ v: inout Bool) { if let b = d[k] as? Bool { v = b } }
        func num(_ k: String, _ v: inout Double) { if let n = d[k] as? NSNumber { v = n.doubleValue } }
        bool("smooth", &s.smooth); bool("smoothVertical", &s.smoothVertical)
        bool("smoothHorizontal", &s.smoothHorizontal); bool("smoothSimTrackpad", &s.smoothSimTrackpad)
        bool("reverse", &s.reverse); bool("reverseVertical", &s.reverseVertical)
        bool("reverseHorizontal", &s.reverseHorizontal)
        num("step", &s.step); num("speed", &s.speed); num("duration", &s.duration); num("deadZone", &s.deadZone)
        s.dash = d.keys.contains("dash") ? ScrollHotkey(stored: d["dash"]) : nil
        s.toggle = d.keys.contains("toggle") ? ScrollHotkey(stored: d["toggle"]) : nil
        s.block = d.keys.contains("block") ? ScrollHotkey(stored: d["block"]) : nil
        return s
    }

    static func encode(_ s: ScrollSettings, into d: inout [String: Any]) {
        d["smooth"] = s.smooth; d["smoothVertical"] = s.smoothVertical
        d["smoothHorizontal"] = s.smoothHorizontal; d["smoothSimTrackpad"] = s.smoothSimTrackpad
        d["reverse"] = s.reverse; d["reverseVertical"] = s.reverseVertical
        d["reverseHorizontal"] = s.reverseHorizontal
        d["step"] = s.step; d["speed"] = s.speed; d["duration"] = s.duration; d["deadZone"] = s.deadZone
        d["dash"] = s.dash?.stored; d["toggle"] = s.toggle?.stored; d["block"] = s.block?.stored
    }

    private static let boolKeys: [(String, WritableKeyPath<ScrollSettings, Bool>)] = [
        ("smooth", \.smooth), ("smoothVertical", \.smoothVertical), ("smoothHorizontal", \.smoothHorizontal),
        ("smoothSimTrackpad", \.smoothSimTrackpad), ("reverse", \.reverse),
        ("reverseVertical", \.reverseVertical), ("reverseHorizontal", \.reverseHorizontal),
    ]
    private static let numberKeys: [(String, WritableKeyPath<ScrollSettings, Double>)] = [
        ("step", \.step), ("speed", \.speed), ("duration", \.duration), ("deadZone", \.deadZone),
    ]
    private static let hotkeyKeys: [(String, WritableKeyPath<ScrollSettings, ScrollHotkey?>)] = [
        ("dash", \.dash), ("toggle", \.toggle), ("block", \.block),
    ]

    /// Une clé absente: sa valeur par défaut; mais un interrupteur absent vaut « non » une fois des
    /// réglages enregistrés (mesuré sur la référence: plus ni lissage ni inversion).
    private static func readGlobal(_ defaults: UserDefaults) -> ScrollSettings {
        var s = ScrollSettings()
        let saved = defaults.object(forKey: Key.exists) != nil
        for (k, p) in boolKeys where saved || defaults.object(forKey: k) != nil { s[keyPath: p] = defaults.bool(forKey: k) }
        for (k, p) in numberKeys where defaults.object(forKey: k) != nil { s[keyPath: p] = defaults.double(forKey: k) }
        for (k, p) in hotkeyKeys { s[keyPath: p] = readHotkey(defaults, k, default: s[keyPath: p]) }
        return s
    }

    /// Une touche globale: une clé absente vaut « aucune touche » une fois des réglages enregistrés,
    /// la touche par défaut avant.
    private static func readHotkey(_ defaults: UserDefaults, _ key: String, default value: ScrollHotkey?) -> ScrollHotkey? {
        guard let data = defaults.data(forKey: key) else {
            return defaults.object(forKey: Key.exists) == nil ? value : nil
        }
        return ScrollHotkey(stored: try? JSONSerialization.jsonObject(with: data))
    }

    /// Écrit les clés qui ont changé depuis `old`, ou toutes sans `old`.
    private static func writeGlobal(_ s: ScrollSettings, old: ScrollSettings?, to defaults: UserDefaults) {
        for (k, p) in boolKeys where s[keyPath: p] != old?[keyPath: p] { defaults.set(s[keyPath: p], forKey: k) }
        for (k, p) in numberKeys where s[keyPath: p] != old?[keyPath: p] { defaults.set(s[keyPath: p], forKey: k) }
        for (k, p) in hotkeyKeys where old == nil || s[keyPath: p] != old?[keyPath: p] {
            if let h = s[keyPath: p], let data = try? JSONSerialization.data(withJSONObject: h.stored, options: .sortedKeys) {
                defaults.set(data, forKey: k)
            } else {
                defaults.removeObject(forKey: k)
            }
        }
        defaults.set(Key.exists, forKey: Key.exists)
    }
}
