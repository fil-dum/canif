import Foundation

/// Les actions qu'une liaison peut lancer. La valeur brute est le nom stocké dans les liaisons.
public enum ButtonActionID: String, CaseIterable, Sendable {
    // Touches de fonction
    case missionControl, appExpose, spotlightSys, dictation, doNotDisturb, showDesktop, escapeKey
    case moveSpaceLeft, moveSpaceRight
    // Apps et fenêtres
    case switchApp, switchAppReverse, minimizeWindow, hideApplication, hideOthers, nextWindow
    case closeWindow, closeAllWindows, quitApp
    // Édition
    case copy, paste, cut, undo, redo, selectAll, find, bold, italic, underline
    // Finder
    case newFinderWindow, moveToTrash, emptyTrash, duplicateFile, getInfo, newFolder, goToFolder
    case viewAsIcons, viewAsList, viewAsColumns, viewAsGallery
    // Système
    case spotlight, characterViewer, forceQuit, lockScreen, logout, shutdownDialog
    // Captures d'écran
    case screenshot, screenshotSelection, screenshotAndRecording
    // Navigation
    case navigateBack, navigateForward, previousTab, nextTab, switchTabLeft, switchTabRight
    // Accessibilité (stockables, absentes du menu)
    case invertColors, zoomIn, zoomOut
    // Boutons de souris
    case mouseLeftClick, mouseRightClick, mouseMiddleClick, mouseBackClick, mouseForwardClick
    // Touches de modification tenues
    case modifierShift, modifierOption, modifierControl, modifierCommand, modifierFn
    // Défilement de canif
    case scrollDash, scrollToggle, scrollBlock
    // Souris Logitech
    case logiSmartShiftToggle, logiDPICycleUp, logiDPICycleDown, logiHost1, logiHost2, logiHost3
    case logiHiResScrollToggle, logiScrollInvertToggle, logiThumbWheelToggle, logiPointerSpeedCycle

    public var group: ButtonActionGroup {
        switch self {
        case .missionControl, .appExpose, .spotlightSys, .dictation, .doNotDisturb, .showDesktop, .escapeKey,
             .moveSpaceLeft, .moveSpaceRight: .functionKeys
        case .switchApp, .switchAppReverse, .minimizeWindow, .hideApplication, .hideOthers, .nextWindow,
             .closeWindow, .closeAllWindows, .quitApp: .appsAndWindows
        case .copy, .paste, .cut, .undo, .redo, .selectAll, .find, .bold, .italic, .underline: .editing
        case .newFinderWindow, .moveToTrash, .emptyTrash, .duplicateFile, .getInfo, .newFolder, .goToFolder,
             .viewAsIcons, .viewAsList, .viewAsColumns, .viewAsGallery: .finder
        case .spotlight, .characterViewer, .forceQuit, .lockScreen, .logout, .shutdownDialog: .system
        case .screenshot, .screenshotSelection, .screenshotAndRecording: .screenshot
        case .navigateBack, .navigateForward, .previousTab, .nextTab, .switchTabLeft, .switchTabRight: .navigation
        case .invertColors, .zoomIn, .zoomOut: .accessibility
        case .mouseLeftClick, .mouseRightClick, .mouseMiddleClick, .mouseBackClick, .mouseForwardClick: .mouseButtons
        case .modifierShift, .modifierOption, .modifierControl, .modifierCommand, .modifierFn: .modifierKeys
        case .scrollDash, .scrollToggle, .scrollBlock: .scroll
        case .logiSmartShiftToggle, .logiDPICycleUp, .logiDPICycleDown, .logiHost1, .logiHost2, .logiHost3,
             .logiHiResScrollToggle, .logiScrollInvertToggle, .logiThumbWheelToggle, .logiPointerSpeedCycle: .logitech
        }
    }

    public var isLogitech: Bool { group == .logitech }

    /// Symbole du système affiché devant le nom.
    public var symbol: String {
        switch self {
        case .missionControl: "square.grid.3x2"
        case .appExpose: "square.grid.3x3"
        case .spotlightSys: "magnifyingglass.circle"
        case .dictation: "mic"
        case .doNotDisturb: "moon"
        case .showDesktop: "rectangle.on.rectangle"
        case .escapeKey: "escape"
        case .moveSpaceLeft: "arrow.left.to.line"
        case .moveSpaceRight: "arrow.right.to.line"
        case .switchApp: "arrow.right.circle"
        case .switchAppReverse: "arrow.left.circle"
        case .minimizeWindow: "minus.square"
        case .hideApplication: "eye.slash"
        case .hideOthers: "eye.slash.circle"
        case .nextWindow: "arrow.right.square"
        case .closeWindow: "xmark.square"
        case .closeAllWindows: "xmark.circle.fill"
        case .quitApp: "power.circle"
        case .copy: "doc.on.doc"
        case .paste: "doc.on.clipboard"
        case .cut: "scissors"
        case .undo: "arrow.uturn.backward"
        case .redo: "arrow.uturn.forward"
        case .selectAll: "selection.pin.in.out"
        case .find: "magnifyingglass"
        case .bold: "bold"
        case .italic: "italic"
        case .underline: "underline"
        case .newFinderWindow: "macwindow.badge.plus"
        case .moveToTrash: "trash"
        case .emptyTrash: "trash.slash"
        case .duplicateFile: "plus.square.on.square"
        case .getInfo: "info.circle"
        case .newFolder: "folder.badge.plus"
        case .goToFolder: "folder.badge.gearshape"
        case .viewAsIcons: "square.grid.2x2"
        case .viewAsList: "list.bullet"
        case .viewAsColumns: "rectangle.split.3x1"
        case .viewAsGallery: "squareshape.split.3x3"
        case .spotlight: "magnifyingglass"
        case .characterViewer: "face.smiling"
        case .forceQuit: "exclamationmark.triangle"
        case .lockScreen: "lock.shield"
        case .logout: "rectangle.portrait.and.arrow.right"
        case .shutdownDialog: "power"
        case .screenshot: "camera.viewfinder"
        case .screenshotSelection: "viewfinder"
        case .screenshotAndRecording: "record.circle"
        case .navigateBack: "chevron.left"
        case .navigateForward: "chevron.right"
        case .previousTab: "rectangle.stack.fill"
        case .nextTab: "rectangle.on.rectangle"
        case .switchTabLeft: "arrow.left.circle"
        case .switchTabRight: "arrow.right.circle"
        case .invertColors: "circle.lefthalf.filled"
        case .zoomIn: "plus.magnifyingglass"
        case .zoomOut: "minus.magnifyingglass"
        case .mouseLeftClick: "cursorarrow.click"
        case .mouseRightClick: "cursorarrow.click.2"
        case .mouseMiddleClick: "computermouse"
        case .mouseBackClick: "chevron.left"
        case .mouseForwardClick: "chevron.right"
        case .modifierShift: "shift"
        case .modifierOption: "option"
        case .modifierControl: "control"
        case .modifierCommand: "command"
        case .modifierFn: "fn"
        case .scrollDash: "gauge.with.dots.needle.67percent"
        case .scrollToggle: "arrow.left.arrow.right"
        case .scrollBlock: "hand.raised"
        case .logiSmartShiftToggle: "gearshape.2"
        case .logiDPICycleUp: "plus.circle"
        case .logiDPICycleDown: "minus.circle"
        case .logiHost1: "1.circle"
        case .logiHost2: "2.circle"
        case .logiHost3: "3.circle"
        case .logiHiResScrollToggle: "dial.low"
        case .logiScrollInvertToggle: "arrow.up.arrow.down"
        case .logiThumbWheelToggle: "circle.circle"
        case .logiPointerSpeedCycle: "speedometer"
        }
    }
}

/// Les groupes du menu d'actions, avec leur symbole.
public enum ButtonActionGroup: String, CaseIterable, Sendable {
    case functionKeys, appsAndWindows, editing, finder, system, screenshot, navigation, accessibility
    case mouseButtons, modifierKeys, scroll, logitech

    public var symbol: String {
        switch self {
        case .functionKeys: "keyboard"
        case .appsAndWindows: "macwindow.on.rectangle"
        case .editing: "doc.text"
        case .finder: "folder"
        case .system: "gearshape"
        case .screenshot: "camera.viewfinder"
        case .navigation: "arrow.left.and.right"
        case .accessibility: "eye"
        case .mouseButtons: "computermouse"
        case .modifierKeys: "command"
        case .scroll: "scroll"
        case .logitech: "gear.badge"
        }
    }

    /// Les actions du groupe, dans l'ordre du menu.
    public var actions: [ButtonActionID] { ButtonActionID.allCases.filter { $0.group == self } }
}

extension ButtonActionID {
    /// Le numéro du bouton de souris d'une action « Boutons de souris ».
    var mouseButton: UInt16 {
        switch self {
        case .mouseLeftClick: 0
        case .mouseRightClick: 1
        case .mouseMiddleClick: 2
        case .mouseBackClick: 3
        default: 4
        }
    }
}

extension ButtonActionID {
    /// Le nom enregistré dans une liaison. Les touches de défilement portaient un autre préfixe:
    /// les liaisons déjà enregistrées restent valides.
    init?(storedName: String) {
        self.init(rawValue: storedName.replacingOccurrences(of: "mosScroll", with: "scroll", options: .anchored))
    }
}
