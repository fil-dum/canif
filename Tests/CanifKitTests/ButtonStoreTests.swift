import CoreGraphics
import Foundation
import Testing
@testable import CanifKit

@MainActor
struct ButtonStoreTests {
    /// Une liaison telle que les écrit la page Boutons (forme relevée dans les réglages).
    private let stored = #"""
    [{"id":"655A0DA4-0A79-4318-A734-ABF21178D49A","triggerEvent":{"type":"mouse","code":3,"modifiers":0},"systemShortcutName":"custom::mouse:4:0","isEnabled":true,"createdAt":787000000.0},
     {"id":"0E7A51F0-1111-4C1B-9C55-2F1D0B6A7C11","triggerEvent":{"type":"keyboard","code":96,"modifiers":131072,"deviceFilter":{"vendorId":1133}},"systemShortcutName":"missionControl","isEnabled":false,"createdAt":787000001.5},
     {"id":"7F1C2B3A-2222-4D5E-8F90-ABCDEF012345","triggerEvent":{"type":"mouse","code":4,"modifiers":0},"systemShortcutName":"openTarget","isEnabled":true,"createdAt":787000002.0,"openTarget":{"path":"/Applications/Notes.app","bundleID":"com.apple.Notes","arguments":"","kind":"application"}},
     {"id":"pas-un-uuid","triggerEvent":{}}]
    """#

    @Test func readsStoredBindings() {
        withScratchDefaults { d in
            d.set(Data(stored.utf8), forKey: ButtonStore.key)
            let store = ButtonStore(defaults: d)
            #expect(store.bindings.count == 3)
            let a = store.bindings[0]
            #expect(a.trigger == ButtonTrigger(kind: .mouse, code: 3))
            #expect(a.action == .shortcut(ButtonShortcut(kind: .mouse, code: 4, modifiers: 0)))
            #expect(a.createdAt == Date(timeIntervalSinceReferenceDate: 787000000))
            let b = store.bindings[1]
            #expect(!b.isEnabled)
            #expect(b.trigger.modifiers == UInt(CGEventFlags.maskShift.rawValue))
            #expect(b.trigger.deviceFilter == ButtonTrigger.DeviceFilter(vendorId: 1133, productId: nil))
            #expect(b.action == .named(.missionControl))
            #expect(store.bindings[2].action == .open(OpenTarget(path: "/Applications/Notes.app", bundleID: "com.apple.Notes", kind: .application)))
        }
    }

    @Test func writingKeepsUnreadableItemsAndSameKeys() throws {
        try withScratchDefaults { d in
            d.set(Data(stored.utf8), forKey: ButtonStore.key)
            let store = ButtonStore(defaults: d)
            var changed = 0
            store.didChange = { changed += 1 }
            store.remove(store.bindings[1].id)
            #expect(changed == 1)
            let data = try #require(d.data(forKey: ButtonStore.key))
            let items = try #require(try JSONSerialization.jsonObject(with: data) as? [[String: Any]])
            #expect(items.count == 3)
            #expect(items.last?["id"] as? String == "pas-un-uuid")
            let first = items[0]
            #expect(Set(first.keys) == ["id", "triggerEvent", "systemShortcutName", "isEnabled", "createdAt"])
            #expect((first["triggerEvent"] as? [String: Any])?["type"] as? String == "mouse")
            #expect(first["createdAt"] as? Double == 787000000)
            #expect(ButtonStore(defaults: d).bindings.count == 2)
        }
    }

    @Test func shortcutNames() {
        #expect(ButtonShortcut(storedName: "custom::40:1048576") == ButtonShortcut(kind: .keyboard, code: 40, modifiers: 1 << 20))
        #expect(ButtonShortcut(storedName: "custom::mouse:4:0") == ButtonShortcut(kind: .mouse, code: 4, modifiers: 0))
        #expect(ButtonShortcut(storedName: "custom::x:1") == nil)
        #expect(ButtonShortcut(storedName: "copy") == nil)
        #expect(ButtonShortcut(kind: .keyboard, code: 40, modifiers: 1 << 20).storedName == "custom::40:1048576")
        #expect(ButtonShortcut(kind: .mouse, code: 4, modifiers: 0).storedName == "custom::mouse:4:0")
    }

    @Test func oldOpenTargetWithoutKind() throws {
        let json = #"{"path":"/Applications/Notes.app","arguments":"","isApplication":true}"#
        let t = try JSONDecoder().decode(OpenTarget.self, from: Data(json.utf8))
        #expect(t.kind == .application)
    }
}

@MainActor
struct ButtonMatcherTests {
    private let shift = UInt64(CGEventFlags.maskShift.rawValue)
    private let cmd = UInt64(CGEventFlags.maskCommand.rawValue)

    private func binding(_ code: UInt16, _ mods: UInt64 = 0, _ action: String = "copy", enabled: Bool = true) -> ButtonBinding {
        ButtonBinding(trigger: ButtonTrigger(kind: .mouse, code: code, modifiers: UInt(mods)), actionName: action, isEnabled: enabled)
    }

    @Test func plainTriggerIgnoresHeldModifiers() {
        let list = [binding(3)]
        #expect(ButtonMatcher.binding(for: ButtonPress(kind: .mouse, code: 3), in: list) != nil)
        #expect(ButtonMatcher.binding(for: ButtonPress(kind: .mouse, code: 3, modifiers: shift), in: list) != nil)
        #expect(ButtonMatcher.binding(for: ButtonPress(kind: .mouse, code: 3, modifiers: cmd), in: list) != nil)
        #expect(ButtonMatcher.binding(for: ButtonPress(kind: .mouse, code: 4), in: list) == nil)
        #expect(ButtonMatcher.binding(for: ButtonPress(kind: .keyboard, code: 3), in: list) == nil)
    }

    @Test func modifiedTriggerNeedsItsModifiers() {
        let list = [binding(3, shift)]
        #expect(ButtonMatcher.binding(for: ButtonPress(kind: .mouse, code: 3), in: list) == nil)
        #expect(ButtonMatcher.binding(for: ButtonPress(kind: .mouse, code: 3, modifiers: shift), in: list) != nil)
        #expect(ButtonMatcher.binding(for: ButtonPress(kind: .mouse, code: 3, modifiers: cmd), in: list) == nil)
        #expect(ButtonMatcher.binding(for: ButtonPress(kind: .mouse, code: 3, modifiers: shift | cmd), in: list) != nil)
    }

    @Test func mostModifiersWins() {
        let list = [binding(3, 0, "paste"), binding(3, shift, "copy")]
        #expect(ButtonMatcher.binding(for: ButtonPress(kind: .mouse, code: 3, modifiers: shift), in: list)?.actionName == "copy")
        #expect(ButtonMatcher.binding(for: ButtonPress(kind: .mouse, code: 3, modifiers: shift | cmd), in: list)?.actionName == "copy")
        #expect(ButtonMatcher.binding(for: ButtonPress(kind: .mouse, code: 3, modifiers: cmd), in: list)?.actionName == "paste")
    }

    @Test func disabledAndEmptyBindingsDoNothing() {
        #expect(ButtonMatcher.binding(for: ButtonPress(kind: .mouse, code: 3), in: [binding(3, enabled: false)]) == nil)
        #expect(ButtonMatcher.binding(for: ButtonPress(kind: .mouse, code: 3), in: [binding(3, 0, "")]) == nil)
    }
}
