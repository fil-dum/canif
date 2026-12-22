import AppKit
import CanifKit
import SwiftUI
import UniformTypeIdentifiers

/// La page Défilement: les réglages généraux, puis les profils par app.
struct ScrollPage: View {
    @State private var store = ScrollStore.shared

    var body: some View {
        ScrollSettingsSections(store: store, profileID: nil)
        ProfilesSection(store: store)
    }
}

// MARK: - Réglages de défilement (global ou pour une app)

/// Les réglages d'une cible: `profileID` nil pour le global.
struct ScrollSettingsSections: View {
    let store: ScrollStore
    let profileID: String?

    private var settings: ScrollSettings { store.settings(for: profileID) }
    /// Tout est grisé quand l'app hérite des réglages globaux, dont on voit alors les valeurs.
    private var editable: Bool { !store.inherits(profileID) }

    private func binding<T>(_ keyPath: WritableKeyPath<ScrollSettings, T>) -> Binding<T> {
        Binding(
            get: { store.settings(for: profileID)[keyPath: keyPath] },
            set: { value in store.update(for: profileID) { $0[keyPath: keyPath] = value } })
    }

    var body: some View {
        Section {
            ToggleRow(
                title: tr("Défilement doux", "Smooth Scrolling"),
                isOn: binding(\.smooth)
            ) {
                SmoothOptions(store: store, profileID: profileID)
            }
            .disabled(!editable)
            ToggleRow(
                title: tr("Inverser le défilement", "Reverse Scrolling"),
                isOn: binding(\.reverse)
            ) {
                ReverseOptions(store: store, profileID: profileID)
            }
            .disabled(!editable)
        }

        Section {
            HotkeyRow(
                title: tr("Touche rapide", "Fast Key"),
                detail: tr("Tenue, chaque cran va plus loin", "While held, each notch goes further"),
                hotkey: binding(\.dash), store: store)
            HotkeyRow(
                title: tr("Touche de côté", "Sideways Key"),
                detail: tr("Tenue, la molette défile à l'horizontale",
                           "While held, the wheel scrolls horizontally"),
                hotkey: binding(\.toggle), store: store)
            HotkeyRow(
                title: tr("Touche sans douceur", "Raw Key"),
                detail: tr("Tenue, la molette reprend son défilement d'origine", "While held, the wheel scrolls as usual"),
                hotkey: binding(\.block), store: store)
        }
        .disabled(!editable)

        Section {
            StepRow(title: tr("Distance minimale", "Minimum distance"),
                    value: binding(\.step), range: ScrollSettings.stepRange)
            StepRow(title: tr("Vitesse", "Speed"),
                    value: binding(\.speed), range: ScrollSettings.speedRange, step: 0.1)
            StepRow(title: tr("Durée", "Duration"),
                    value: binding(\.duration), range: ScrollSettings.durationRange, step: 0.1)
            if store.canReset(profileID) {
                TrailingRow { Button(tr("Réinitialiser", "Reset to defaults")) { store.reset(profileID) } }
            }
        }
        .disabled(!editable)
    }
}

/// Une case et un bouton qui ouvre ses options.
private struct ToggleRow<Options: View>: View {
    let title: String
    @Binding var isOn: Bool
    @ViewBuilder let options: () -> Options
    @State private var showsOptions = false

    var body: some View {
        HStack {
            Toggle(isOn: $isOn) {
                Text(title)
            }
            Button {
                showsOptions = true
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .buttonStyle(.borderless)
            .help(tr("Options", "Options"))
            .popover(isPresented: $showsOptions, arrowEdge: .trailing) {
                Form { options() }
                    .formStyle(.grouped)
                    .frame(width: 320)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct SmoothOptions: View {
    let store: ScrollStore
    let profileID: String?

    var body: some View {
        let settings = store.settings(for: profileID)
        let dependentEnabled = !store.inherits(profileID) && settings.smooth
        let mirroring = store.usesIPhoneMirroringAdapter(profileID)
        Section {
            Toggle(tr("Douceur verticale", "Smooth vertically"), isOn: Binding(
                get: { store.settings(for: profileID).smoothVertical },
                set: { v in store.update(for: profileID) { $0.smoothVertical = v } }))
                .disabled(!dependentEnabled)
            Toggle(tr("Douceur horizontale", "Smooth horizontally"), isOn: Binding(
                get: { store.settings(for: profileID).smoothHorizontal },
                set: { v in store.update(for: profileID) { $0.smoothHorizontal = v } }))
                .disabled(!dependentEnabled)
            Toggle(isOn: Binding(
                get: { mirroring || store.settings(for: profileID).smoothSimTrackpad },
                set: { v in
                    guard !mirroring else { return }
                    store.update(for: profileID) { $0.smoothSimTrackpad = v }
                })
            ) {
                Text(tr("Se comporter comme un trackpad (expérimental)", "Behave like a trackpad (experimental)"))
                Text(tr("Les apps reçoivent un geste suivi d'un élan, comme avec un trackpad.",
                        "Apps receive a gesture followed by momentum, as they do from a trackpad."))
            }
            .disabled(mirroring || !dependentEnabled)
        }
        // Une seule horloge pour toutes les apps: option des réglages globaux seulement.
        if profileID == nil {
            Section {
                Toggle(isOn: Binding(
                    get: { store.normalizeTiming },
                    set: { store.normalizeTiming = $0 })
                ) {
                    Text(tr("Même douceur sur tous les écrans (expérimental)",
                            "Same smoothness on every display (experimental)"))
                    Text(tr(
                        "Un écran à 60 Hz et un écran à 120 Hz défilent avec la même sensation.",
                        "A 60 Hz display and a 120 Hz display scroll with the same feel."))
                }
                .disabled(!store.settings(for: nil).smooth)
            }
        }
    }
}

private struct ReverseOptions: View {
    let store: ScrollStore
    let profileID: String?

    var body: some View {
        let enabled = !store.inherits(profileID) && store.settings(for: profileID).reverse
        Section {
            Toggle(tr("Inverser à la verticale", "Reverse vertically"), isOn: Binding(
                get: { store.settings(for: profileID).reverseVertical },
                set: { v in store.update(for: profileID) { $0.reverseVertical = v } }))
            Toggle(tr("Inverser à l'horizontale", "Reverse horizontally"), isOn: Binding(
                get: { store.settings(for: profileID).reverseHorizontal },
                set: { v in store.update(for: profileID) { $0.reverseHorizontal = v } }))
        }
        .disabled(!enabled)
    }
}

/// Une touche de défilement: clic pour l'enregistrer, croix pour la retirer.
private struct HotkeyRow: View {
    let title: String
    let detail: String
    @Binding var hotkey: ScrollHotkey?
    let store: ScrollStore
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        LabeledContent {
            HStack(spacing: 6) {
                HotkeyRecordButton(hotkey: $hotkey)
                    .fixedSize()
                if hotkey != nil, isEnabled {
                    Button {
                        hotkey = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .help(tr("Retirer", "Clear"))
                }
            }
        } label: {
            Text(title)
            Text(detail)
        }
    }
}

/// Le bouton d'une touche de défilement: son nom, et au clic la bulle d'enregistrement.
private struct HotkeyRecordButton: View {
    @Binding var hotkey: ScrollHotkey?
    @State private var capture = KeyCapture()

    private var title: String {
        guard let hotkey else { return tr("Aucune", "None") }
        if hotkey.kind == .mouse {
            return LogiHub.shared.name(code: hotkey.code) ?? ButtonKeyNames.mouseName(hotkey.code)
        }
        return ButtonKeyNames.soloKeyName(hotkey.code)
    }

    var body: some View {
        Button(title) {
            AppState.shared.isRecordingKey = true
            capture.start { result in
                AppState.shared.isRecordingKey = false
                if let result { hotkey = ScrollHotkey(result.isMouse ? .mouse : .keyboard, result.code) }
            }
        }
        .onDisappear { capture.cancel() }
        .popover(isPresented: Binding(get: { capture.isActive }, set: { if !$0 { capture.cancel() } }), arrowEdge: .bottom) {
            VStack(spacing: 6) {
                Text(tr("Appuyez sur une touche ou un bouton de souris", "Press a key or a mouse button"))
                Text(tr("Échap pour annuler", "Esc to cancel")).font(.caption).foregroundStyle(.secondary)
            }
            .padding(14)
        }
    }
}

// MARK: - Profils par app

private struct ProfilesSection: View {
    let store: ScrollStore
    @State private var editing: ScrollProfile?

    var body: some View {
        Section {
            Toggle(tr("Seulement dans ces apps", "Only in these apps"),
                   isOn: Binding(get: { store.allowlist }, set: { store.allowlist = $0 }))
            if store.profiles.isEmpty {
                Text(tr("Aucune app n'a de réglages propres.", "No app has its own settings."))
                    .foregroundStyle(.secondary)
            }
            ForEach(store.profiles) { profile in
                HStack {
                    Image(nsImage: profile.icon)
                        .resizable()
                        .frame(width: 20, height: 20)
                        .help(profile.path)
                    Text(profile.name)
                    Spacer()
                    Button(tr("Réglages…", "Settings…")) { editing = profile }
                    Button {
                        store.removeProfile(profile.id)
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .help(tr("Retirer", "Remove"))
                }
            }
            TrailingRow { AddApplicationMenu(store: store) }
        } header: {
            Text(tr("Profils par app", "Per-app profiles"))
        }
        .sheet(item: $editing) { profile in
            ProfileSheet(store: store, profileID: profile.id)
        }
    }
}

/// Apps en cours d'exécution (grisées si déjà ajoutées) ou choix dans le Finder.
private struct AddApplicationMenu: View {
    let store: ScrollStore

    var body: some View {
        Menu(tr("Ajouter une app…", "Add an App…")) {
            Section(tr("Apps ouvertes", "Open Apps")) {
                ForEach(store.runningApps()) { app in
                    Button {
                        store.addProfile(path: app.id)
                    } label: {
                        Label { Text(app.name) } icon: { Image(nsImage: app.icon) }
                    }
                    .disabled(app.isAdded)
                }
            }
            Button(tr("Choisir dans le Finder…", "Choose in Finder…")) { chooseInFinder() }
        }
        .fixedSize()
    }

    // PreferencesApplicationViewController.openFileSelectionPanel
    private func chooseInFinder() {
        let panel = NSOpenPanel()
        panel.directoryURL = FileManager.default.urls(for: .applicationDirectory, in: .localDomainMask).first
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let path = panel.url?.path else { return }
        store.addProfile(path: path)
    }
}

private struct ProfileSheet: View {
    let store: ScrollStore
    let profileID: String
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var originalName = ""

    private func saveName() {
        guard name != originalName else { return }
        store.rename(profileID, to: name)
        originalName = name
    }

    var body: some View {
        let profile = store.profiles.first { $0.id == profileID }
        VStack(spacing: 0) {
            Form {
                Section {
                    HStack {
                        if let profile {
                            Image(nsImage: profile.icon).resizable().frame(width: 32, height: 32)
                                .help(profile.path)
                        }
                        TextField(tr("Nom de l'app", "App Name"), text: $name)
                            .onSubmit { saveName() }
                    }
                    Toggle(tr("Utiliser les réglages généraux", "Use the general settings"), isOn: Binding(
                        get: { store.inherits(profileID) },
                        set: { store.setInherit(profileID, $0) }))
                }
                ScrollSettingsSections(store: store, profileID: profileID)
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button(tr("OK", "Done")) {
                    saveName()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 520, height: 640)
        .onAppear {
            name = profile?.name ?? ""
            originalName = name
        }
    }
}
