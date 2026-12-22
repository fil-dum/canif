import CanifKit
import MurmureUI
import ServiceManagement
import SwiftUI

/// Réglages natifs: des groupes de pages à gauche, chacune avec son icône.
struct SettingsView: View {
    @Environment(AppState.self) private var state
    @State private var selection: String?

    static let general = "general", about = "about"
    /// Demande à la fenêtre déjà ouverte de changer de page; l'objet est l'identifiant.
    static let pageRequested = Notification.Name("canif.settings.page")

    init(selection: String = SettingsView.general) {
        _selection = State(initialValue: selection)
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section { row(Self.general) }
                ForEach(Modules.groups, id: \.name) { group in
                    Section(group.name) { ForEach(group.modules, id: \.self, content: row) }
                }
                Section("canif") { row(Self.about) }
            }
            .settingsSidebar()
        } detail: {
            detail.titleIcon(badge(selection ?? Self.general, size: 22))
        }
        .frame(minWidth: 640, minHeight: 420)
        .onReceive(NotificationCenter.default.publisher(for: Self.pageRequested)) { selection = $0.object as? String ?? selection }
    }

    @ViewBuilder private var detail: some View {
        if let id = selection, let module = state.registry.module(id) {
            ModulePage(module: module).id(id)
        } else if selection == Self.about {
            AboutPage()
        } else {
            GeneralPage()
        }
    }

    private func row(_ id: String) -> some View {
        Label { Text(name(id)) } icon: { badge(id) }.tag(id)
    }

    private func name(_ id: String) -> String {
        state.registry.module(id)?.name ?? (id == Self.about ? tr("À propos", "About") : tr("Général", "General"))
    }

    @ViewBuilder private func badge(_ id: String, size: CGFloat = 20) -> some View {
        if let module = state.registry.module(id) {
            PageIcon(module, size: size)
        } else {
            PageIcon(symbol: id == Self.about ? "info.circle" : "gearshape", size: size)
        }
    }
}

/// La version de canif et ses mises à jour.
struct AboutPage: View {
    @Environment(AppState.self) private var state

    var body: some View {
        Form { AppUpdateSection(state.updates) }
            .formStyle(.grouped)
            .navigationTitle(tr("À propos", "About"))
    }
}

/// La page Général: affichage de l'île, permissions.
struct GeneralPage: View {
    @Environment(AppState.self) private var state

    var body: some View {
        Form {
            LoginItemSection()
            IslandDisplaySection(settings: state.islandSettings)
            IslandHidingSection(settings: state.islandSettings)
            Section(tr("Permissions", "Permissions")) {
                ForEach(PermissionKind.allCases) { kind in
                    PermissionRow(kind: kind)
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(tr("Général", "General"))
        .onAppear { state.permissions.startPolling() }
        .onDisappear { state.permissions.stopPolling() }
    }
}

/// Ouvrir canif à l'ouverture de session: macOS garde le réglage, on le relit.
struct LoginItemSection: View {
    @State private var isOn = SMAppService.mainApp.status == .enabled
    @State private var failure: String?

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { isOn }, set: set)) {
                Text(tr("Ouvrir canif à l'ouverture de session", "Open canif at login"))
                if let failure { Text(failure) }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            isOn = SMAppService.mainApp.status == .enabled
        }
    }

    private func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
        isOn = SMAppService.mainApp.status == .enabled
        if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }
}

struct PermissionRow: View {
    @Environment(AppState.self) private var state
    let kind: PermissionKind

    var body: some View {
        let granted = state.permissions.status(kind) == .granted
        LabeledContent {
            if granted {
                Label(tr("Accordée", "Granted"), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.secondary)
            } else {
                Button(tr("Autoriser…", "Allow…")) {
                    state.permissions.request(kind)
                    state.permissions.openSystemSettings(kind)
                }
            }
        } label: {
            Label {
                Text(kind.title)
                Text(kind.reason)
            } icon: {
                Image(systemName: kind.symbol).frame(width: 22)  // les noms partent tous du même point
            }
        }
    }
}

/// La page d'un module: l'interrupteur d'activation, puis ses réglages propres.
struct ModulePage: View {
    @Environment(AppState.self) private var state
    @Environment(\.showsEveryModule) private var showsEveryModule
    let module: any CanifModule

    private var isOn: Bool { showsEveryModule || state.registry.isRunning(module.id) }

    var body: some View {
        Form {
            if !module.isAlwaysOn { Section {
                Toggle(module.name, isOn: Binding(get: { isOn }, set: { state.registry.setEnabled(module.id, $0) }))
            } }
            // Éteint, un module ne montre que son interrupteur.
            if isOn || module.isAlwaysOn || module.keepsPageWhenOff { module.settingsPage() }
        }
        .formStyle(.grouped)
        .navigationTitle(module.name)
    }
}
