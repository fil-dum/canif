import AppKit
import CanifKit
import SwiftUI
import UniformTypeIdentifiers

/// La page Boutons. Une liaison par ligne: le bouton ou la touche enregistrés, puis l'action.
struct ButtonsPage: View {
    @State private var model = ButtonsPageModel.shared
    @State private var openTargetFor: OpenTargetRequest?
    @State private var shortcutFor: OpenTargetRequest?

    var body: some View {
        Section {
            if model.bindings.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Aucune liaison", "No bindings yet"))
                    Text(tr("Enregistrez un bouton de souris ou une touche, puis choisissez son action",
                            "Record a mouse button or a key, then choose what it does"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(model.bindings) { binding in
                BindingRow(model: model, binding: binding,
                           onOpen: { refresh in openTargetFor = OpenTargetRequest(id: binding.id, refresh: refresh) },
                           onCustom: { refresh in shortcutFor = OpenTargetRequest(id: binding.id, refresh: refresh) })
            }
            TrailingRow { RecordButton(model: model) }
        } header: {
            Text(tr("Boutons", "Buttons"))
        }
        .sheet(item: $openTargetFor) { request in
            OpenTargetSheet(model: model, request: request)
        }
        .sheet(item: $shortcutFor) { request in
            ShortcutSheet(model: model, request: request)
        }
    }
}

/// « Ouvrir… » ou « Raccourci… » demandé pour une liaison; `refresh` remet à jour son menu.
struct OpenTargetRequest: Identifiable {
    let id: UUID
    let refresh: () -> Void
}

// MARK: - Une liaison

private struct BindingRow: View {
    let model: ButtonsPageModel
    let binding: ButtonBinding
    let onOpen: (_ refresh: @escaping () -> Void) -> Void
    let onCustom: (_ refresh: @escaping () -> Void) -> Void

    private var logiStatus: LogiButtonStatus? {
        binding.trigger.kind == .mouse ? LogiHub.shared.status(code: binding.trigger.code) : nil
    }

    var body: some View {
        HStack(spacing: 10) {
            TriggerKeys(components: TriggerNames.components(binding.trigger))
            Spacer(minLength: 8)
            if let status = logiStatus {
                LogiStatusIndicator(status: status) { model.useNativeButton(for: binding.id) }
                Spacer(minLength: 8)
            }
            ActionMenu(model: model, binding: binding, onOpen: onOpen, onCustom: onCustom)
                .id(binding.trigger)
                .frame(width: 220)
            Button {
                model.remove(binding.id)
            } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .help(tr("Retirer", "Remove"))
        }
        .padding(.vertical, 2)
        .background(model.highlightedID == binding.id ? Color.accentColor.opacity(0.2) : .clear)
        .animation(.easeOut(duration: 0.3), value: model.highlightedID)
    }
}

/// Les noms affichés d'un déclencheur: ceux de canif, ou ceux des boutons Logitech.
@MainActor
enum TriggerNames {
    static func components(_ trigger: ButtonTrigger) -> [String] {
        var parts = ButtonKeyNames.components(of: trigger)
        if trigger.kind == .mouse, let name = LogiHub.shared.name(code: trigger.code) {
            parts[parts.count - 1] = name
        }
        return parts
    }
}

/// L'indicateur Logitech: une icône au milieu de la ligne, et au survol une bulle avec le titre,
/// l'explication et, pour un bouton qui a son équivalent standard, « utiliser le bouton natif ».
private struct LogiStatusIndicator: View {
    let status: LogiButtonStatus
    let useNativeMouse: () -> Void
    @State private var isShown = false

    var body: some View {
        Image(systemName: status.symbol)
            .font(.system(size: 14))
            .foregroundStyle(status.isInformational ? Color.blue : Color.orange)
            .frame(width: 22, height: 22)
            .contentShape(Rectangle())
            .accessibilityLabel(status.title)
            .onHover { inside in
                if inside { isShown = true } else if !status.keepsOpenOnExit { isShown = false }
            }
            .popover(isPresented: $isShown, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(status.title).font(.system(size: NSFont.systemFontSize, weight: .semibold))
                    Text(status.detail)
                        .font(.system(size: NSFont.smallSystemFontSize))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let title = status.nativeMouseActionTitle {
                        Button(title) {
                            isShown = false
                            useNativeMouse()
                        }
                        .controlSize(.small)
                        .padding(.top, 4)
                    }
                }
                .padding(12)
                .frame(width: 300, alignment: .leading)
            }
    }
}

/// Les touches du déclencheur, en pastilles.
struct TriggerKeys: View {
    let components: [String]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(components.enumerated()), id: \.offset) { _, key in
                Text(key)
                    .font(.system(.callout, design: .rounded).weight(.medium))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 5).fill(.quaternary))
            }
        }
    }
}

/// Le menu des actions (un NSPopUpButton, avec ses sous-menus et ses icônes).
private struct ActionMenu: NSViewRepresentable {
    let model: ButtonsPageModel
    let binding: ButtonBinding
    let onOpen: (_ refresh: @escaping () -> Void) -> Void
    let onCustom: (_ refresh: @escaping () -> Void) -> Void

    func makeNSView(context: Context) -> NSPopUpButton {
        var menu: ButtonActionMenu?
        let made = ButtonActionMenu(
            model: model, id: binding.id,
            showsLogitech: binding.trigger.kind == .mouse && LogiHub.shared.isLogitech(code: binding.trigger.code),
            onOpen: { onOpen { menu?.refresh() } },
            onCustom: { onCustom { menu?.refresh() } })
        menu = made
        context.coordinator.menu = made
        made.button.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return made.button
    }

    func updateNSView(_ nsView: NSPopUpButton, context: Context) {
        context.coordinator.menu?.refresh()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor
    final class Coordinator {
        var menu: ButtonActionMenu?
    }
}

/// « Enregistrer un bouton »: la bulle d'enregistrement s'affiche sous lui.
private struct RecordButton: View {
    let model: ButtonsPageModel

    var body: some View {
        Button(tr("Ajouter un bouton…", "Add a Button…")) { model.startRecording() }
            .disabled(model.isRecording)
            .onDisappear { model.stopRecording() }
            .popover(isPresented: Binding(get: { model.isRecording }, set: { if !$0 { model.stopRecording() } }),
                     arrowEdge: .bottom) {
                RecordingBubble(model: model)
            }
    }
}

/// La bulle d'enregistrement: ce qu'on tient, l'aide, et comment annuler.
private struct RecordingBubble: View {
    let model: ButtonsPageModel

    var body: some View {
        VStack(spacing: 8) {
            let mods = ButtonKeyNames.modifierSymbols(model.heldModifiers)
            TriggerKeys(components: mods.isEmpty ? ["…"] : [mods, "…"])
            switch model.hint {
            case .duplicate:
                Text(tr("Déjà dans la liste", "Already in the list")).foregroundStyle(.orange)
            case .modifierFirst:
                Text(tr("Ajoutez une touche: ⌘, ⌥, ⌃ ou ⇧", "Add a modifier key: ⌘, ⌥, ⌃ or ⇧")).foregroundStyle(.orange)
            case nil:
                Text(tr("Appuyez sur un bouton de souris ou une touche", "Press a mouse button or a key"))
            }
            Text(tr("Échap pour annuler · clics gauche et droit exclus", "Esc to cancel · left and right clicks excluded"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(minWidth: 260)
    }
}

// MARK: - « Ouvrir… »

private struct OpenTargetSheet: View {
    let model: ButtonsPageModel
    let request: OpenTargetRequest
    @Environment(\.dismiss) private var dismiss
    @State private var target: OpenTarget?
    @State private var arguments = ""
    @State private var stale = false
    @State private var dropTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("Ouvrir…", "Open…")).font(.headline)
            if stale {
                Label(tr("Cette app n'est plus sur le Mac",
                         "This app is no longer on your Mac"),
                      systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .font(.callout)
            }
            slot
            if let target, target.takesArguments {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("Arguments", "Arguments") + " " + tr("(facultatif)", "(optional)"))
                        .font(.callout)
                    TextField(tr("Un espace entre chacun, des guillemets autour de « Mon fichier »",
                                 "One space between each, quotes around “My file”"),
                              text: $arguments)
                }
            }
            HStack {
                Spacer()
                Button(tr("Annuler", "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(tr("OK", "Done")) {
                    guard var target else { return }
                    target.arguments = target.takesArguments ? arguments : ""
                    model.setOpenTarget(target, for: request.id)
                    request.refresh()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(target == nil)
            }
        }
        .padding(20)
        .frame(width: 420)
        .onAppear {
            // Une cible introuvable affiche l'avertissement et repart d'un choix vide.
            if let existing = model.store.binding(request.id)?.openTarget {
                if OpenTargetInfo.exists(existing) {
                    target = existing
                    arguments = existing.arguments
                } else {
                    stale = true
                }
            }
        }
    }

    /// La case de choix: vide (cliquer ou déposer un fichier) ou remplie (icône, nom, chemin).
    private var slot: some View {
        Button(action: choose) {
            HStack(spacing: 10) {
                if let target {
                    Image(nsImage: OpenTargetInfo.icon(target)).resizable().frame(width: 32, height: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(OpenTargetInfo.title(target)).lineLimit(1)
                        Text(target.path).font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    Button {
                        self.target = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .help(tr("Effacer", "Clear"))
                } else {
                    Image(systemName: "plus.square.dashed").font(.title2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("App, script ou fichier", "App, script or file"))
                        Text(tr("À déposer ici, ou cliquer", "Drop it here, or click"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 56)
            .contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: 8)
                .strokeBorder(dropTargeted ? Color.accentColor : Color.secondary.opacity(0.4),
                              style: StrokeStyle(lineWidth: 1, dash: target == nil ? [4] : [])))
        }
        .buttonStyle(.plain)
        .help(target == nil
              ? tr("Déposez-y ce que le bouton doit ouvrir, ou cliquez",
                   "Drop what the button should open, or click")
              : tr("Cliquer pour changer", "Click to change it"))
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            guard let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in pick(url) }
            }
            return true
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = tr("Choisir", "Choose")
        panel.message = tr("Que doit ouvrir ce bouton?",
                           "What should this button open?")
        if panel.runModal() == .OK, let url = panel.url {
            pick(url)
        }
    }

    private func pick(_ url: URL) {
        let picked = OpenTarget(pickedURL: url, arguments: arguments)
        target = picked
        stale = false
    }
}

// MARK: - « Raccourci… »

/// Enregistre le raccourci qu'une liaison envoie: une combinaison de touches ou un bouton de souris.
private struct ShortcutSheet: View {
    let model: ButtonsPageModel
    let request: OpenTargetRequest
    @Environment(\.dismiss) private var dismiss
    @State private var shortcut: ButtonShortcut?
    @State private var held: UInt64 = 0
    @State private var monitor: Any?

    var body: some View {
        VStack(spacing: 14) {
            Text(tr("Raccourci…", "Shortcut…")).font(.headline)
            if let shortcut {
                TriggerKeys(components: ButtonKeyNames.components(of: shortcut))
            } else {
                let mods = ButtonKeyNames.modifierSymbols(held)
                TriggerKeys(components: mods.isEmpty ? ["…"] : [mods, "…"])
            }
            Text(tr("Appuyez sur une touche ou un bouton de souris…", "Press a key or a mouse button…"))
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button(tr("Annuler", "Cancel")) { dismiss() }
                Button(tr("OK", "Done")) {
                    if let shortcut { model.setAction(shortcut.storedName, for: request.id) }
                    request.refresh()
                    dismiss()
                }
                .disabled(shortcut == nil)
            }
        }
        .padding(20)
        .frame(width: 360)
        .onAppear(perform: start)
        .onDisappear(perform: stop)
    }

    private func start() {
        model.beginCapture { shortcut = $0 }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
            held = UInt64(event.modifierFlags.rawValue) & UInt64(ButtonTrigger.modifierMask)
            return event
        }
    }

    private func stop() {
        model.endCapture()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
