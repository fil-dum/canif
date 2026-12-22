import AppKit
import CanifKit
import IslandKit
import MurmureUI
import SwiftUI

/// Rend les états de l'île et les pages de réglages dans des PNG (`--snapshot <dossier>`), pour
/// juger le dessin sans capture d'écran. `-p`: sur un écran sans encoche.
@MainActor
enum IslandSnapshot {
    static func write(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let files = ["PLAN.md", "README.md", "design/logo/canif.svg", "Package.swift", "Sources"]
            .map { cwd.appendingPathComponent($0) }
        let dictation = DictationSamples.center(appName: "canif")
        let closed = IslandSample.closed + DictationSamples.closed.map { IslandSample(name: $0.name, activity: $0.activity) }
        let panels = IslandSample.panels(files: files) + [IslandSample(name: "p-dictee", panel: dictation.panel)]
        for (suffix, geometry) in [("", IslandGeometry.notch), ("-p", .pill)] {
            for sample in closed {
                save(IslandScene(view: sample.view(geometry), geometry: geometry, height: 74), as: sample.name + suffix, in: folder)
            }
            for sample in panels {
                let height = (sample.panel?.height() ?? 175) + 46
                saveWindow(
                    IslandScene(view: sample.view(geometry), geometry: geometry, height: height),
                    as: sample.name + suffix, size: NSSize(width: 460, height: height), in: folder)
            }
        }
        save(MenuBarPreview(), as: "icone-barre", in: folder)
        saveWindow(
            DictationSamples.palette(dictation).background(Color(white: 0.55)), as: "palette", size: NSSize(width: 756, height: 556), in: folder)
        if let module = AppState.shared.module(DictationModule.self) {
            for (tab, height) in zip(DictationTab.allCases, [1180, 760, 760, 820] as [CGFloat]) {
                module.tab = tab
                saveWindow(
                    SettingsView(selection: module.id).environment(AppState.shared).environment(\.showsEveryModule, true), as: "r-dictee-" + tab.rawValue,
                    size: NSSize(width: 762, height: height), in: folder)
            }
            module.tab = .dictation
        }
        for (name, id, height) in settingsPages {
            saveWindow(
                SettingsView(selection: id).environment(AppState.shared).environment(\.showsEveryModule, true), as: "r-" + name,
                size: NSSize(width: 762, height: height), in: folder)
        }
    }

    private static let settingsPages: [(String, String, CGFloat)] = [
        ("general", SettingsView.general, 820), ("apropos", SettingsView.about, 420), ("tablette", "shelf", 420), ("volume", "volume", 420), ("alertes", "alerts", 720), ("musique", "music", 720), ("calendrier", "calendar", 760), ("claude", "claude", 480), ("pipette", "pipette", 420),
        ("eveille", "awake", 420), ("defilement", "scroll", 900), ("boutons", "buttons", 480),
    ]

    private static func save(_ view: some View, as name: String, in folder: URL) {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        // Un premier rendu mesure le contenu des ailes; le second les dessine à cette largeur.
        _ = renderer.nsImage
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
        else { return }
        try? png.write(to: folder.appendingPathComponent("\(name).png"))
    }

    /// Les pages de réglages contiennent des vues AppKit qu'ImageRenderer ne dessine pas: on les
    /// rend dans une fenêtre hors écran.
    private static func saveWindow(_ view: some View, as name: String, size: NSSize, in folder: URL) {
        let hosting = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        hosting.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
    }
}

/// L'icône de la barre de menus, en thème clair et sombre.
private struct MenuBarPreview: View {
    var body: some View {
        HStack(spacing: 0) {
            ForEach([false, true], id: \.self) { dark in
                HStack(spacing: 14) {
                    Image(systemName: "wifi")
                    Image(nsImage: CanifMark.menuBarRestImage)
                        .renderingMode(.template)
                    Image(nsImage: CanifMark.menuBarAwakeImage)
                    Image(systemName: "battery.75percent")
                    Text("Ven. 19:58").font(.system(size: 13))
                }
                .foregroundStyle(dark ? .white : .black)
                .padding(.horizontal, 16)
                .frame(height: 32)
                .background(dark ? Color(white: 0.16) : Color(white: 0.9))
            }
        }
    }
}

/// Un fond d'écran et une barre de menus, pour juger l'île en place.
private struct IslandScene<Island: View>: View {
    let view: Island
    let geometry: IslandGeometry
    let height: CGFloat

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                colors: [Color(red: 0.56, green: 0.64, blue: 0.72), Color(red: 0.36, green: 0.44, blue: 0.53)],
                startPoint: .topLeading, endPoint: .bottomTrailing)
            Rectangle().fill(.white.opacity(0.10)).frame(height: geometry.isPill ? 29.5 : 32)
            view
        }
        .frame(width: 460, height: height)
        .clipped()
    }
}
