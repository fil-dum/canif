import Foundation

/// Un domaine de réglages vidé avant chaque test. Un seul nom fixe: macOS laisse un fichier vide
/// dans ~/Library/Preferences pour chaque domaine créé, même effacé, donc un nom par test en
/// accumulait des dizaines. Sûr parce que scripts/test.sh lance les tests en série.
func withScratchDefaults<T>(_ body: (UserDefaults) throws -> T) rethrows -> T {
    let name = "canif.tests"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    defer { defaults.removePersistentDomain(forName: name) }
    return try body(defaults)
}
