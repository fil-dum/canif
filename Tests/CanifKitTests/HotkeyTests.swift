import CoreGraphics
import Foundation
import Testing
@testable import CanifKit

/// Fabrique l'événement clavier que la tape recevrait.
private func keyEvent(_ type: CGEventType, code: UInt16, flags: CGEventFlags = [], isRepeat: Bool = false) -> CGEvent {
    let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: type != .keyUp)!
    event.type = type
    event.flags = flags
    event.setIntegerValueField(.keyboardEventAutorepeat, value: isRepeat ? 1 : 0)
    return event
}

private let cmdOptK = KeyCombo(
    keyCode: 40, modifiers: CGEventFlags.maskCommand.rawValue | CGEventFlags.maskAlternate.rawValue, keyLabel: "K")

@Test func comboFiresAndIsSwallowed() {
    let monitor = HotkeyMonitor()
    var count = 0
    monitor.combos = [cmdOptK: { count += 1 }]
    #expect(monitor.handle(type: .keyDown, event: keyEvent(.keyDown, code: 40, flags: [.maskCommand, .maskAlternate])) == nil)
    #expect(count == 1)
}

@Test func comboNeedsExactModifiers() {
    let monitor = HotkeyMonitor()
    var count = 0
    monitor.combos = [cmdOptK: { count += 1 }]
    // Cmd seul, ou Cmd+Opt+Maj: pas le même raccourci; la frappe passe.
    #expect(monitor.handle(type: .keyDown, event: keyEvent(.keyDown, code: 40, flags: .maskCommand)) != nil)
    #expect(monitor.handle(type: .keyDown, event: keyEvent(.keyDown, code: 40, flags: [.maskCommand, .maskAlternate, .maskShift])) != nil)
    // Verr. maj ne compte pas comme modificateur.
    #expect(monitor.handle(type: .keyDown, event: keyEvent(.keyDown, code: 40, flags: [.maskCommand, .maskAlternate, .maskAlphaShift])) == nil)
    #expect(count == 1)
}

@Test func repeatsAndSuspensionAreIgnored() {
    let monitor = HotkeyMonitor()
    var count = 0
    monitor.combos = [cmdOptK: { count += 1 }]
    #expect(monitor.handle(type: .keyDown, event: keyEvent(.keyDown, code: 40, flags: [.maskCommand, .maskAlternate], isRepeat: true)) != nil)
    monitor.isSuspended = true
    #expect(monitor.handle(type: .keyDown, event: keyEvent(.keyDown, code: 40, flags: [.maskCommand, .maskAlternate])) != nil)
    #expect(count == 0)
}

@Test func comboDisplayAndStorage() {
    #expect(cmdOptK.display == "⌥⌘K")
    withScratchDefaults { defaults in
        #expect(KeyCombo.load("k", from: defaults) == nil)
        KeyCombo.save(cmdOptK, "k", to: defaults)
        #expect(KeyCombo.load("k", from: defaults) == cmdOptK)
        KeyCombo.save(nil, "k", to: defaults)
        #expect(KeyCombo.load("k", from: defaults) == nil)
    }
}
