import CoreGraphics
import Foundation
import Testing
@testable import CanifKit

/// Le moteur des boutons, sans écoute du système: les appuis sont donnés à la main et les
/// événements envoyés sont gardés.
@MainActor
struct ButtonEngineTests {
    struct Sent: Equatable {
        var type: CGEventType
        var code: Int64
        var flags: UInt64
        var at: CGPoint
    }

    private let cmd = UInt64(CGEventFlags.maskCommand.rawValue)
    private let shift = UInt64(CGEventFlags.maskShift.rawValue)

    private func engine(_ bindings: [ButtonBinding], pointer: @escaping () -> CGPoint = { .zero })
        -> (ButtonEngine, () -> [Sent]) {
        var sent: [Sent] = []
        var result: (ButtonEngine, () -> [Sent])!
        withScratchDefaults { d in
            let store = ButtonStore(defaults: d)
            store.replaceAll(bindings)
            let runner = ButtonActionRunner()
            runner.send = { e in
                let code = [.keyDown, .keyUp].contains(e.type) ? e.getIntegerValueField(.keyboardEventKeycode)
                    : e.getIntegerValueField(.mouseEventButtonNumber)
                let isKey = [.keyDown, .keyUp].contains(e.type)
                sent.append(Sent(type: e.type, code: code, flags: e.flags.rawValue & 0x00FF_0000, at: isKey ? .zero : e.location))
                #expect(e.getIntegerValueField(.eventSourceUserData) == ButtonActionRunner.marker)
            }
            runner.pointer = pointer
            let engine = ButtonEngine(store: store, runner: runner)
            engine.usesBindings = true
            engine.reload()
            result = (engine, { sent })
        }
        return result
    }

    private func mouse(_ code: UInt16, _ action: String, mods: UInt64 = 0) -> ButtonBinding {
        ButtonBinding(trigger: ButtonTrigger(kind: .mouse, code: code, modifiers: UInt(mods)), actionName: action)
    }

    @Test func customShortcutIsHeldUntilRelease() {
        let (engine, sent) = engine([mouse(3, "custom::40:\(cmd)")])
        #expect(engine.handle(ButtonPress(kind: .mouse, code: 3), down: true))
        #expect(sent() == [Sent(type: .keyDown, code: 40, flags: cmd, at: .zero)])
        #expect(engine.handle(ButtonPress(kind: .mouse, code: 3, modifiers: shift), down: false))
        #expect(sent().last == Sent(type: .keyUp, code: 40, flags: cmd, at: .zero))
        #expect(sent().count == 2)
    }

    @Test func unboundButtonPasses() {
        let (engine, sent) = engine([mouse(3, ""), mouse(4, "copy").disabled])
        #expect(!engine.handle(ButtonPress(kind: .mouse, code: 3), down: true))
        #expect(!engine.handle(ButtonPress(kind: .mouse, code: 3), down: false))
        #expect(!engine.handle(ButtonPress(kind: .mouse, code: 4), down: true))
        #expect(!engine.handle(ButtonPress(kind: .mouse, code: 5), down: true))
        #expect(sent().isEmpty)
    }

    @Test func repeatReleasesThenPressesAgain() {
        let (engine, sent) = engine([ButtonBinding(trigger: ButtonTrigger(kind: .keyboard, code: 96), actionName: "custom::40:\(cmd)")])
        engine.handle(ButtonPress(kind: .keyboard, code: 96), down: true)
        engine.handle(ButtonPress(kind: .keyboard, code: 96), down: true, isRepeat: true)
        engine.handle(ButtonPress(kind: .keyboard, code: 96), down: false)
        #expect(sent().map(\.type) == [.keyDown, .keyUp, .keyDown, .keyUp])
    }

    /// Un clic envoyé part de là où est le pointeur au moment de l'envoi, jamais d'une position
    /// gardée de l'appui (le pointeur y serait ramené).
    @Test func mouseOutputFollowsThePointer() {
        var where_ = CGPoint(x: 10, y: 10)
        let (engine, sent) = engine([mouse(3, "custom::mouse:4:0")], pointer: { where_ })
        engine.handle(ButtonPress(kind: .mouse, code: 3), down: true)
        where_ = CGPoint(x: 130, y: 70)
        engine.handle(ButtonPress(kind: .mouse, code: 3), down: false)
        #expect(sent() == [Sent(type: .otherMouseDown, code: 4, flags: 0, at: CGPoint(x: 10, y: 10)),
                           Sent(type: .otherMouseUp, code: 4, flags: 0, at: CGPoint(x: 130, y: 70))])
    }

    @Test func releaseAllEndsHeldActions() {
        let (engine, sent) = engine([mouse(3, "custom::40:\(cmd)")])
        engine.handle(ButtonPress(kind: .mouse, code: 3), down: true)
        engine.releaseAll()
        #expect(sent().map(\.type) == [.keyDown, .keyUp])
        #expect(!engine.handle(ButtonPress(kind: .mouse, code: 3), down: false))
    }

    @Test func splitsArgumentsLikeMeasured() {
        #expect(ButtonOpener.splitArguments(#"un "deux trois" 'quatre'"#) == ["un", "deux trois", "'quatre'"])
        #expect(ButtonOpener.splitArguments("  a   b ") == ["a", "b"])
        #expect(ButtonOpener.splitArguments(#"x "" y"#) == ["x", "y"])
        #expect(ButtonOpener.splitArguments(#"a\ b "c\"d" e'f g' "" x  y"#) == ["a b", #"c"d"#, "e'f", "g'", "x", "y"])
    }
}

private extension ButtonBinding {
    var disabled: ButtonBinding { var b = self; b.isEnabled = false; return b }
}

@MainActor
struct ButtonKeyActionsTests {
    @Test func listShortcutsGoOutAtPress() {
        var sent: [(CGEventType, Int64, UInt64)] = []
        let runner = ButtonActionRunner()
        runner.send = { e in sent.append((e.type, e.getIntegerValueField(.keyboardEventKeycode), e.flags.rawValue & 0x00FF_0000)) }
        let run = runner.begin(.named(.copy), press: ButtonPress(kind: .mouse, code: 3))
        #expect(sent.count == 2)
        #expect(sent[0].0 == .keyDown && sent[0].1 == 8 && sent[0].2 == UInt64(CGEventFlags.maskCommand.rawValue))
        #expect(sent[1].0 == .keyUp && sent[1].1 == 8)
        runner.end(run)
        #expect(sent.count == 2)
    }

    @Test func followsTheChosenSystemShortcut() {
        let hotKeys: [String: Any] = ["79": ["enabled": true, "value": ["parameters": [65535, 0, 1179648], "type": "standard"]]]
        let key = ButtonKeyActions.key(for: .moveSpaceLeft, symbolicHotKeys: hotKeys)
        #expect(key?.code == 0)
        #expect(key?.flags == UInt64(CGEventFlags.maskCommand.rawValue | CGEventFlags.maskShift.rawValue))
        let off: [String: Any] = ["79": ["enabled": false, "value": ["parameters": [65535, 0, 1179648]]]]
        #expect(ButtonKeyActions.key(for: .moveSpaceLeft, symbolicHotKeys: off)?.code == 123)
        #expect(ButtonKeyActions.key(for: .copy, symbolicHotKeys: nil)?.code == 8)
    }

    @Test func everyKeyboardActionHasAShortcut() {
        let keyGroups: Set<ButtonActionGroup> = [.functionKeys, .appsAndWindows, .editing, .finder, .system,
                                                 .screenshot, .navigation, .accessibility]
        for id in ButtonActionID.allCases where keyGroups.contains(id.group) && id != .shutdownDialog {
            #expect(ButtonKeyActions.key(for: id, symbolicHotKeys: nil) != nil, "\(id)")
        }
    }
}

@MainActor
struct ButtonMouseActionsTests {
    @Test func mouseActionIsHeldAtThePointer() {
        var sent: [(CGEventType, Int64, Int64, CGPoint)] = []
        var at = CGPoint(x: 5, y: 5)
        let runner = ButtonActionRunner()
        runner.pointer = { at }
        runner.send = { e in
            sent.append((e.type, e.getIntegerValueField(.mouseEventButtonNumber),
                         e.getIntegerValueField(.mouseEventClickState), e.location))
        }
        let run = runner.begin(.named(.mouseLeftClick), press: ButtonPress(kind: .mouse, code: 3))
        at = CGPoint(x: 125, y: 65)
        runner.end(run)
        #expect(sent.map(\.0) == [.leftMouseDown, .leftMouseUp])
        #expect(sent.map(\.1) == [0, 0])
        #expect(sent.map(\.2) == [1, 0])
        #expect(sent.map(\.3) == [CGPoint(x: 5, y: 5), CGPoint(x: 125, y: 65)])
    }
}

@MainActor
struct ButtonScrollRoleTests {
    private func setup() -> (ButtonEngine, () -> [CGEventType], () -> [Bool]) {
        var sent: [CGEventType] = []
        var roles: [Bool] = []
        var result: (ButtonEngine, () -> [CGEventType], () -> [Bool])!
        withScratchDefaults { d in
            let store = ButtonStore(defaults: d)
            store.replaceAll([ButtonBinding(trigger: ButtonTrigger(kind: .mouse, code: 3), actionName: "mosScrollDash")])
            let runner = ButtonActionRunner()
            runner.send = { sent.append($0.type) }
            runner.scrollRole = { _, down in roles.append(down) }
            let engine = ButtonEngine(store: store, runner: runner)
            engine.usesBindings = true
            engine.buttonIsDown = { _ in true }
            engine.reload()
            result = (engine, { sent }, { roles })
        }
        return result
    }

    @Test func plainClickIsReplayedAtRelease() {
        let (engine, sent, roles) = setup()
        #expect(engine.handle(ButtonPress(kind: .mouse, code: 3), down: true))
        #expect(sent().isEmpty)
        #expect(engine.handle(ButtonPress(kind: .mouse, code: 3), down: false))
        #expect(sent() == [.otherMouseDown, .otherMouseUp])
        #expect(roles() == [true, false])
    }

    @Test func wheelLetsTheReleasePass() {
        let (engine, sent, roles) = setup()
        engine.handle(ButtonPress(kind: .mouse, code: 3), down: true)
        engine.wheelMoved()
        #expect(!engine.handle(ButtonPress(kind: .mouse, code: 3), down: false))
        #expect(sent().isEmpty)
        #expect(roles() == [true, false])
    }

    @Test func wheelEndsARoleWhoseButtonIsUp() {
        let (engine, sent, roles) = setup()
        engine.handle(ButtonPress(kind: .mouse, code: 3), down: true)
        engine.buttonIsDown = { _ in false }
        engine.wheelMoved()
        #expect(roles() == [true, false])
        #expect(sent().isEmpty)
        #expect(!engine.handle(ButtonPress(kind: .mouse, code: 3), down: false))
    }

    @Test func modifierActionIsHeld() {
        var sent: [(CGEventType, Int64)] = []
        let runner = ButtonActionRunner()
        runner.send = { sent.append(($0.type, $0.getIntegerValueField(.keyboardEventKeycode))) }
        let run = runner.begin(.named(.modifierShift), press: ButtonPress(kind: .mouse, code: 3))
        #expect(sent.count == 1)
        runner.end(run)
        #expect(sent.map(\.0) == [.flagsChanged, .flagsChanged])
        #expect(sent.map(\.1) == [56, 56])
    }
}

@MainActor
struct ButtonEngineEdgeTests {
    private func engine(_ bindings: [ButtonBinding]) -> (ButtonEngine, () -> [CGEventType]) {
        var sent: [CGEventType] = []
        var result: (ButtonEngine, () -> [CGEventType])!
        withScratchDefaults { d in
            let store = ButtonStore(defaults: d)
            store.replaceAll(bindings)
            let runner = ButtonActionRunner()
            runner.send = { sent.append($0.type) }
            runner.pointer = { .zero }
            let engine = ButtonEngine(store: store, runner: runner)
            engine.usesBindings = true
            engine.buttonIsDown = { _ in true }
            engine.reload()
            result = (engine, { sent })
        }
        return result
    }

    @Test func listShortcutFiresAgainOnEachRepeatAndKeyUpPasses() {
        let (engine, sent) = engine([ButtonBinding(trigger: ButtonTrigger(kind: .keyboard, code: 96), actionName: "copy")])
        engine.handle(ButtonPress(kind: .keyboard, code: 96), down: true)
        engine.handle(ButtonPress(kind: .keyboard, code: 96), down: true, isRepeat: true)
        #expect(!engine.handle(ButtonPress(kind: .keyboard, code: 96), down: false))
        #expect(sent() == [.keyDown, .keyUp, .keyDown, .keyUp])
    }

    @Test func mouseTriggeredListShortcutSwallowsTheRelease() {
        let (engine, _) = engine([ButtonBinding(trigger: ButtonTrigger(kind: .mouse, code: 3), actionName: "copy")])
        engine.handle(ButtonPress(kind: .mouse, code: 3), down: true)
        #expect(engine.handle(ButtonPress(kind: .mouse, code: 3), down: false))
    }

    @Test func lostReleaseDoesNotEatTheNextClick() {
        let (engine, sent) = engine([ButtonBinding(trigger: ButtonTrigger(kind: .mouse, code: 3), actionName: "mouseMiddleClick")])
        engine.handle(ButtonPress(kind: .mouse, code: 3), down: true)
        engine.handle(ButtonPress(kind: .mouse, code: 3), down: true)
        engine.handle(ButtonPress(kind: .mouse, code: 3), down: false)
        #expect(sent() == [.otherMouseDown, .otherMouseUp, .otherMouseDown, .otherMouseUp])
    }

    @Test func releaseDuringRecordingEndsTheHeldAction() {
        let (engine, sent) = engine([ButtonBinding(trigger: ButtonTrigger(kind: .mouse, code: 3), actionName: "modifierShift")])
        engine.handle(ButtonPress(kind: .mouse, code: 3), down: true)
        engine.recorder = { _, _ in true }
        #expect(engine.handle(ButtonPress(kind: .mouse, code: 3), down: false))
        #expect(sent() == [.flagsChanged, .flagsChanged])
    }

    @Test func abandonedScrollRoleDoesNotReplayAClick() {
        let (engine, sent) = engine([ButtonBinding(trigger: ButtonTrigger(kind: .mouse, code: 3), actionName: "scrollBlock")])
        engine.handle(ButtonPress(kind: .mouse, code: 3), down: true)
        engine.releaseAll()
        #expect(sent().isEmpty)
    }

    @Test func logitechScrollRoleNeitherEndsOnWheelNorReplays() {
        let (engine, sent) = engine([ButtonBinding(trigger: ButtonTrigger(kind: .mouse, code: 1004), actionName: "mosScrollDash")])
        engine.buttonIsDown = { _ in false }
        engine.handle(ButtonPress(kind: .mouse, code: 1004), down: true)
        engine.wheelMoved()
        // Toujours tenu après la molette: le relâchement le trouve.
        #expect(engine.handle(ButtonPress(kind: .mouse, code: 1004), down: false))
        engine.handle(ButtonPress(kind: .mouse, code: 1004), down: true)
        #expect(engine.handle(ButtonPress(kind: .mouse, code: 1004), down: false))
        #expect(sent().isEmpty)
    }

    @Test func logitechActionOnAStandardButtonPasses() {
        let (engine, _) = engine([ButtonBinding(trigger: ButtonTrigger(kind: .mouse, code: 3), actionName: "logiDPICycleUp")])
        #expect(!engine.handle(ButtonPress(kind: .mouse, code: 3), down: true))
    }
}

struct ButtonStoreKeepTests {
    @Test @MainActor func unknownFieldsSurviveAWrite() throws {
        try withScratchDefaults { d in
            let id = UUID()
            let raw: [[String: Any]] = [["id": id.uuidString, "triggerEvent": ["type": "mouse", "code": 3, "modifiers": 0],
                                         "systemShortcutName": "copy", "isEnabled": true, "createdAt": 0, "futur": 7]]
            d.set(try JSONSerialization.data(withJSONObject: raw), forKey: "buttonBindings")
            let store = ButtonStore(defaults: d)
            var b = try #require(store.binding(id))
            b.isEnabled = false
            store.update(b)
            let back = try JSONSerialization.jsonObject(with: try #require(d.data(forKey: "buttonBindings"))) as? [[String: Any]]
            #expect(back?.first?["futur"] as? Int == 7)
            #expect(back?.first?["isEnabled"] as? Bool == false)
        }
    }

    @Test @MainActor func foreignValueIsNotOverwritten() {
        withScratchDefaults { d in
            d.set("autre chose", forKey: "buttonBindings")
            let store = ButtonStore(defaults: d)
            store.add(ButtonBinding(trigger: ButtonTrigger(kind: .mouse, code: 3), actionName: "copy"))
            #expect(d.string(forKey: "buttonBindings") == "autre chose")
        }
    }
}
