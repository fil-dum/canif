import Foundation

/// Langue de l'interface: celle du système.
/// Français si la langue principale du Mac est le français, anglais sinon.
public enum UILanguage {
    public static let isFrench: Bool = {
        guard let first = Locale.preferredLanguages.first else { return false }
        return Locale(identifier: first).language.languageCode?.identifier == "fr"
    }()
}

/// Texte d'interface dans la langue du système: `tr("Réglages", "Settings")`.
public func tr(_ french: String, _ english: String) -> String {
    UILanguage.isFrench ? french : english
}
