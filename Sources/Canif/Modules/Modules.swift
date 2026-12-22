import CanifKit

/// La liste des modules de canif, dans l'ordre des réglages.
@MainActor
enum Modules {
    /// Les groupes de la barre latérale des réglages, après Général.
    static let groups: [(name: String, modules: [String])] = [
        (tr("Île", "Island"), ["music", "calendar", "claude", "alerts", "volume", "shelf"]),
        (tr("Outils", "Tools"), ["dictation", "pipette", "awake"]),
        (tr("Souris", "Mouse"), ["scroll", "buttons"]),
    ]

    static func all() -> [any CanifModule] {
        let music = MusicModule()
        return [DictationModule(music: music), PipetteModule(), ScrollModule(), ButtonsModule(), AwakeModule.shared, ShelfModule(), LevelsModule(), AlertsModule(), music, ClaudeModule(), CalendarModule(music: music.state)]
    }
}
