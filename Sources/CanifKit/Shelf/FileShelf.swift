import Foundation
import Observation

/// Un fichier de la Tablette: un renvoi (signet) vers le fichier d'origine, jamais une copie.
public struct ShelfItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    /// Où se trouve le fichier aujourd'hui: suit le fichier s'il a été déplacé.
    public internal(set) var url: URL
    var bookmark: Data
}

/// La Tablette de fichiers: les fichiers déposés sur le notch, gardés jusqu'au retrait à la
/// main, et retrouvés au relancement. Un fichier déplacé est suivi; un fichier supprimé (ou mis
/// à la corbeille) sort de la Tablette.
@MainActor
@Observable
public final class FileShelf {
    public static let storageKey = "module.shelf.items"

    public private(set) var items: [ShelfItem] = []
    @ObservationIgnored private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.array(forKey: Self.storageKey) as? [Data] ?? []
        items = saved.compactMap { data in
            guard let found = Self.resolve(data) else { return nil }
            let bookmark = found.stale ? (Self.bookmark(of: found.url) ?? data) : data
            return ShelfItem(id: UUID(), url: found.url, bookmark: bookmark)
        }
        if items.count != saved.count || items.map(\.bookmark) != saved { save() }
    }

    /// Ajoute des fichiers ou des dossiers, à la fin, dans l'ordre reçu. Un fichier déjà dans
    /// la Tablette n'est pas ajouté deux fois. Rend le nombre de fichiers ajoutés.
    @discardableResult
    public func add(_ urls: [URL]) -> Int {
        var known = Set(items.map { $0.url.path })
        var added: [ShelfItem] = []
        for url in urls where url.isFileURL {
            let url = url.standardizedFileURL
            guard !known.contains(url.path),
                  FileManager.default.fileExists(atPath: url.path),
                  let bookmark = Self.bookmark(of: url)
            else { continue }
            known.insert(url.path)
            added.append(ShelfItem(id: UUID(), url: url, bookmark: bookmark))
        }
        guard !added.isEmpty else { return 0 }
        items += added
        save()
        return added.count
    }

    public func remove(_ ids: Set<UUID>) {
        guard items.contains(where: { ids.contains($0.id) }) else { return }
        items.removeAll { ids.contains($0.id) }
        save()
    }

    public func removeAll() {
        guard !items.isEmpty else { return }
        items = []
        save()
    }

    /// Relit chaque renvoi: suit les fichiers déplacés, retire les fichiers supprimés.
    public func refresh() {
        var changed = false
        var kept: [ShelfItem] = []
        var known = Set<String>()
        for var item in items {
            guard let found = Self.resolve(item.bookmark), !known.contains(found.url.path) else {
                changed = true
                continue
            }
            if found.url != item.url || found.stale {
                item.url = found.url
                item.bookmark = Self.bookmark(of: found.url) ?? item.bookmark
                changed = true
            }
            known.insert(found.url.path)
            kept.append(item)
        }
        guard changed else { return }
        items = kept
        save()
    }

    private func save() {
        defaults.set(items.map(\.bookmark), forKey: Self.storageKey)
    }

    static func bookmark(of url: URL) -> Data? {
        try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    /// Le fichier que vise un signet, s'il existe encore hors de la corbeille.
    static func resolve(_ data: Data) -> (url: URL, stale: Bool)? {
        var stale = false
        guard let url = try? URL(
            resolvingBookmarkData: data, options: [.withoutUI, .withoutMounting],
            relativeTo: nil, bookmarkDataIsStale: &stale)
        else { return nil }
        let file = url.standardizedFileURL
        guard FileManager.default.fileExists(atPath: file.path), !isInTrash(file) else { return nil }
        return (file, stale)
    }

    /// La corbeille de l'utilisateur (`~/.Trash`) et celles des autres disques (`.Trashes`).
    static func isInTrash(_ url: URL) -> Bool {
        url.pathComponents.contains { $0 == ".Trash" || $0 == ".Trashes" }
    }
}

/// Le choix de fichiers dans la Tablette, comme dans le Finder: clic seul pour un fichier,
/// ⌘-clic pour en ajouter ou en retirer un, ⇧-clic pour une plage.
public struct ShelfSelection: Equatable, Sendable {
    public private(set) var selected: Set<UUID> = []
    private var anchor: UUID?

    public init() {}

    public mutating func click(_ id: UUID, command: Bool, shift: Bool, order: [UUID]) {
        if command {
            if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
            anchor = id
        } else if shift, let anchor, let from = order.firstIndex(of: anchor), let to = order.firstIndex(of: id) {
            selected = Set(order[min(from, to)...max(from, to)])
        } else {
            selected = [id]
            anchor = id
        }
    }

    /// Ce qu'emporte un glisser parti de `id`: la sélection si `id` en fait partie, sinon
    /// `id` seul. Dans l'ordre de la Tablette.
    public func dragged(from id: UUID, order: [UUID]) -> [UUID] {
        guard selected.contains(id) else { return [id] }
        return order.filter(selected.contains)
    }

    public mutating func clear() {
        selected = []
        anchor = nil
    }

    /// Oublie les fichiers qui ne sont plus dans la Tablette.
    public mutating func prune(to order: [UUID]) {
        let present = Set(order)
        selected.formIntersection(present)
        if let anchor, !present.contains(anchor) { self.anchor = nil }
    }
}
