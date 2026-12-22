import AppKit

/// Une app vue par le défilement: son paquet, son exécutable et son identifiant.
public struct AppIdentity: Equatable, Sendable {
    public var bundlePath: String?
    public var executablePath: String?
    public var bundleIdentifier: String?

    public init(bundlePath: String?, executablePath: String?, bundleIdentifier: String?) {
        self.bundlePath = bundlePath
        self.executablePath = executablePath
        self.bundleIdentifier = bundleIdentifier
    }

    public init(_ app: NSRunningApplication) {
        self.init(bundlePath: app.bundleURL?.path, executablePath: app.executableURL?.path,
                  bundleIdentifier: app.bundleIdentifier)
    }

    /// Un profil enregistré par le chemin du paquet ou par celui de l'exécutable.
    public func matches(path: String) -> Bool {
        path == executablePath || path == bundlePath
    }

    /// Le paquet .app qui contient un chemin (lui-même s'il en est un).
    public static func bundlePath(containing path: String) -> String? {
        let parts = (path as NSString).pathComponents
        guard let i = parts.lastIndex(where: { $0.lowercased().hasSuffix(".app") }) else { return nil }
        return NSString.path(withComponents: Array(parts[...i]))
    }

    /// Le nom d'une app d'après son chemin: nom affiché du paquet, sinon nom du fichier.
    public static func name(ofPath path: String) -> String {
        if let bundle = bundlePath(containing: path) {
            return FileManager.default.displayName(atPath: bundle).replacingOccurrences(of: ".app", with: "")
        }
        return (path as NSString).lastPathComponent
    }

    @MainActor
    public static func icon(ofPath path: String) -> NSImage {
        NSWorkspace.shared.icon(forFile: bundlePath(containing: path) ?? path)
    }

    /// L'identifiant du paquet qui contient un chemin.
    public static func bundleIdentifier(ofPath path: String) -> String? {
        bundlePath(containing: path).flatMap { Bundle(path: $0)?.bundleIdentifier }
    }
}
