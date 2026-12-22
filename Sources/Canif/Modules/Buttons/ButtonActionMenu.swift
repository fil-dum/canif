import AppKit
import CanifKit

/// Le menu d'actions d'une liaison: l'action choisie en tête, « Aucune action », les groupes
/// d'actions en sous-menus, puis « Ouvrir… » et « Raccourci… ».
@MainActor
final class ButtonActionMenu: NSObject {
    private let model: ButtonsPageModel
    private let id: UUID
    private let onOpen: () -> Void
    private let onCustom: () -> Void
    /// Vrai si les actions Logitech s'appliquent à ce déclencheur.
    private let showsLogitech: Bool
    let button = NSPopUpButton(frame: .zero, pullsDown: false)

    static let openTag = -1
    static let customTag = -2

    init(model: ButtonsPageModel, id: UUID, showsLogitech: Bool, onOpen: @escaping () -> Void, onCustom: @escaping () -> Void) {
        self.model = model
        self.id = id
        self.showsLogitech = showsLogitech
        self.onOpen = onOpen
        self.onCustom = onCustom
        super.init()
        button.bezelStyle = .push
        button.font = .systemFont(ofSize: NSFont.systemFontSize)
        refresh()
    }

    /// Refait le menu d'après la liaison enregistrée.
    func refresh() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        guard let binding = model.store.binding(id) else { button.menu = menu; return }

        let current = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        ButtonActionLabel.apply(binding, to: current)
        menu.addItem(current)
        menu.addItem(.separator())
        menu.addItem(item(tr("Aucune action", "No Action"), symbol: nil, name: ""))
        menu.addItem(.separator())

        for group in ButtonActionGroup.allCases where group != .accessibility && (group != .logitech || showsLogitech) {
            let parent = NSMenuItem(title: group.title, action: nil, keyEquivalent: "")
            parent.image = Self.symbol(group.symbol)
            let sub = NSMenu()
            sub.autoenablesItems = false
            for action in group.actions {
                let entry = item(action.title, symbol: action.symbol, name: action.rawValue)
                entry.toolTip = action.detail ?? action.title
                if action == .mouseLeftClick { entry.isEnabled = false }
                sub.addItem(entry)
            }
            parent.submenu = sub
            menu.addItem(parent)
        }
        menu.addItem(.separator())
        let open = item(tr("Ouvrir…", "Open…"), symbol: "arrow.up.forward.square", name: nil)
        open.tag = Self.openTag
        menu.addItem(open)
        let custom = item(tr("Raccourci…", "Shortcut…"), symbol: "keyboard", name: nil)
        custom.tag = Self.customTag
        menu.addItem(custom)

        button.menu = menu
        button.select(current)
    }

    private func item(_ title: String, symbol: String?, name: String?) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(chosen(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = name
        if let symbol { item.image = Self.symbol(symbol) }
        return item
    }

    @objc private func chosen(_ sender: NSMenuItem) {
        switch sender.tag {
        case Self.openTag: onOpen()
        case Self.customTag: onCustom()
        default:
            if let name = sender.representedObject as? String { model.setAction(name, for: id) }
        }
        refresh()
    }

    static func symbol(_ name: String) -> NSImage? {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .regular))
        image?.isTemplate = true
        return image
    }
}

/// Le titre et l'image de l'action choisie: nom et symbole, ou les touches d'un raccourci, ou
/// l'app à ouvrir avec son icône.
@MainActor
enum ButtonActionLabel {
    static func apply(_ binding: ButtonBinding, to item: NSMenuItem) {
        switch binding.action {
        case .none:
            item.title = tr("Aucune action", "No Action")
            item.image = nil
        case .named(let id):
            item.title = id.title
            item.image = ButtonActionMenu.symbol(id.symbol)
        case .shortcut(let shortcut):
            item.title = ""
            item.image = KeyBadges.image(ButtonKeyNames.components(of: shortcut), leading: "keyboard")
        case .open(let target):
            item.title = OpenTargetInfo.title(target)
            let icon = OpenTargetInfo.icon(target)
            icon.size = NSSize(width: 18, height: 18)
            item.image = icon
        }
    }
}
