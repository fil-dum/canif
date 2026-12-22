import Foundation
import Testing
@testable import CanifKit

/// Une souris Logitech simulée qui répond en HID++ 2.0, comme une POP Mouse en Bluetooth:
/// clic gauche et droit (non détournables), clic du milieu, Emoji et geste virtuel.
@MainActor
final class FakeLogiMouse: LogiLink {
    var onReport: (([UInt8]) -> Void)?
    var isBluetooth = true
    let vendorID: UInt16 = 0x046D
    var productID: UInt16 = 0xB030
    let productName = "Logi POP Mouse"
    /// Index de chaque fonction sur la souris.
    var features: [HIDPP.Feature: UInt8] = [
        .featureSet: 1, .deviceName: 2, .reprogControls: 3, .wirelessStatus: 4,
        .adjustableDPI: 5, .smartShift: 6, .hiResWheel: 7, .changeHost: 8, .pointerSpeed: 9,
    ]
    var controls: [(cid: UInt16, flags: UInt8)] = [(0x50, 0x01), (0x51, 0x01), (0x52, 0x31), (0x108, 0x30), (0xD7, 0xB0)]
    /// Drapeaux de détournement par contrôle (bit 0: détourné, bit 2: permanent).
    var reporting: [UInt16: UInt8] = [:]
    var dpiList: [UInt16] = [400, 800, 1000, 1600]
    var dpi: UInt16 = 1000
    var wheelMode: UInt8 = 0
    var ratchet: UInt8 = 2
    var hostCount: UInt8 = 3
    var host: UInt8 = 0
    var speed: UInt16 = 256
    var answers = true
    var sent: [[UInt8]] = []
    var deviceIndex: UInt8 = 0xFF

    @discardableResult
    func send(_ bytes: [UInt8]) -> Bool {
        sent.append(bytes)
        guard answers, let message = HIDPP.Message(bytes: bytes), let reply = answer(message) else { return true }
        Task { @MainActor in self.onReport?(reply) }
        return true
    }

    private func reply(_ m: HIDPP.Message, _ params: [UInt8]) -> [UInt8] {
        var r = m
        r.params = params
        r.report = HIDPP.longReport
        return r.bytes
    }

    func answer(_ m: HIDPP.Message) -> [UInt8]? {
        guard m.device == deviceIndex else { return nil }
        if m.featureIndex == 0 {
            if m.function == 0 {
                let id = UInt16(m.param(0)) << 8 | UInt16(m.param(1))
                let index = HIDPP.Feature(rawValue: id).flatMap { features[$0] } ?? 0
                return reply(m, [index, 0, 0])
            }
            return reply(m, [4, 2, m.param(2)])
        }
        guard let feature = features.first(where: { $0.value == m.featureIndex })?.key else {
            return [HIDPP.longReport, m.device, 0xFF, m.featureIndex, m.functionByte, 0x02, 0]
        }
        switch (feature, m.function) {
        case (.deviceName, 0): return reply(m, [UInt8(productName.utf8.count)])
        case (.deviceName, 1): return reply(m, Array(productName.utf8.dropFirst(Int(m.param(0))).prefix(16)))
        case (.reprogControls, 0): return reply(m, [UInt8(controls.count)])
        case (.reprogControls, 1):
            let c = controls[Int(m.param(0))]
            return reply(m, [c.cid.hiByte, c.cid.loByte, 0, 0, c.flags])
        case (.reprogControls, 2):
            let cid = m.word(0)
            return reply(m, [cid.hiByte, cid.loByte, reporting[cid] ?? 0, 0, 0])
        case (.reprogControls, 3):
            let cid = m.word(0)
            let flags = m.param(2)
            if flags & 0x02 != 0 { reporting[cid] = ((reporting[cid] ?? 0) & ~0x01) | (flags & 0x01) }
            return reply(m, Array(m.params.prefix(5)))
        case (.adjustableDPI, 1):
            return reply(m, [0] + dpiList.flatMap { [$0.hiByte, $0.loByte] } + [0, 0])
        case (.adjustableDPI, 2): return reply(m, [0, dpi.hiByte, dpi.loByte, 0x03, 0xE8])
        case (.adjustableDPI, 3):
            dpi = m.word(1)
            return reply(m, Array(m.params.prefix(3)))
        case (.smartShift, 0): return reply(m, [ratchet, 0, 0])
        case (.smartShift, 1):
            ratchet = m.param(0)
            return reply(m, [ratchet, 0, 0])
        case (.hiResWheel, 1): return reply(m, [wheelMode])
        case (.hiResWheel, 2):
            wheelMode = m.param(0)
            return reply(m, [wheelMode])
        case (.changeHost, 0): return reply(m, [hostCount, host])
        case (.changeHost, 1):
            host = m.param(0)
            return nil
        case (.pointerSpeed, 0): return reply(m, [speed.hiByte, speed.loByte])
        case (.pointerSpeed, 1):
            speed = m.word(0)
            return reply(m, [speed.hiByte, speed.loByte])
        default:
            return [HIDPP.longReport, m.device, 0xFF, m.featureIndex, m.functionByte, 0x03, 0]
        }
    }

    /// La souris signale les contrôles détournés appuyés en ce moment.
    func press(_ cids: [UInt16]) {
        var params: [UInt8] = []
        for cid in cids { params += [cid.hiByte, cid.loByte] }
        onReport?(HIDPP.Message(device: deviceIndex, featureIndex: features[.reprogControls]!, function: 0,
                                softwareID: 0, params: params).bytes)
    }

    /// Une autre app (identifiant logiciel 3) règle un contrôle; sa réponse nous parvient aussi.
    func otherApp(divert cid: UInt16, _ on: Bool) {
        reporting[cid] = on ? 0x01 : 0
        onReport?(HIDPP.Message(device: deviceIndex, featureIndex: features[.reprogControls]!, function: 3,
                                softwareID: 3, params: [cid.hiByte, cid.loByte, on ? 0x03 : 0x02, 0, 0]).bytes)
    }
}

/// Une mémoire des détournements à part, vide au départ de chaque test.
@MainActor
func freshMemory() {
    let suite = "canif.tests.logi"
    UserDefaults().removePersistentDomain(forName: suite)
    LogiDivertMemory.defaults = UserDefaults(suiteName: suite)!
}

/// Attend que les tâches lancées par le module (réponses simulées) aient tourné.
@MainActor
func settle(_ rounds: Int = 60) async {
    for _ in 0..<rounds { await Task.yield() }
    try? await Task.sleep(for: .milliseconds(20))
    for _ in 0..<rounds { await Task.yield() }
}

@MainActor
struct LogiCodesTests {
    @Test func codesKeepTheStoredFormat() {
        #expect(LogiCodes.code(forCID: 0x00C3) == 1000)
        #expect(LogiCodes.code(forCID: 0x0052) == 1005)
        #expect(LogiCodes.code(forCID: 0x0056) == 1007)
        #expect(LogiCodes.code(forCID: 0x0108) == 2264)
        #expect(LogiCodes.cid(forCode: 1001) == 0x00C4)
        #expect(LogiCodes.cid(forCode: 2264) == 0x0108)
        #expect(LogiCodes.cid(forCode: 3) == nil)
        #expect(LogiCodes.isLogitech(1000) && !LogiCodes.isLogitech(4))
    }

    @Test func nativeButtonsForMiddleBackForward() {
        #expect(LogiCodes.nativeButton(forCode: 1005) == 2)
        #expect(LogiCodes.nativeButton(forCode: 1006) == 3)
        #expect(LogiCodes.nativeButton(forCode: 1007) == 4)
        #expect(LogiCodes.nativeButton(forCode: 1003) == nil)
        #expect(LogiCodes.nativeButton(forCode: 2264) == nil)
    }

    @Test func messageRoundTrip() {
        let m = HIDPP.Message(device: 0xFF, featureIndex: 3, function: 1, params: [2])
        #expect(m.bytes.count == 20)
        #expect(m.bytes.prefix(5) == [0x11, 0xFF, 0x03, 0x1A, 0x02])
        let back = HIDPP.Message(bytes: m.bytes)
        #expect(back?.function == 1 && back?.softwareID == HIDPP.softwareID && back?.param(0) == 2)
        #expect(HIDPP.Message(bytes: [0x02, 1, 2, 3]) == nil)
    }

    @Test func dpiRangesBecomeUsualSteps() {
        #expect(LogiDevice.dpiSteps([400, 800, 1600]) == [400, 800, 1600])
        // 200 à 4000 par pas de 50.
        #expect(LogiDevice.dpiSteps([200, 0xE000 | 50, 4000]) == [200, 400, 800, 1000, 1200, 1600, 2000, 2400, 3200, 4000])
    }
}

@MainActor
struct LogiDeviceTests {
    func started(_ mouse: FakeLogiMouse, wanting cids: Set<UInt16> = []) async throws -> LogiDevice {
        freshMemory()
        let device = LogiDevice(link: mouse, index: mouse.deviceIndex)
        mouse.onReport = { bytes in if let m = HIDPP.Message(bytes: bytes) { device.receive(m) } }
        await device.want(cids)
        try await device.start()
        return device
    }

    @Test func startReadsNameAndControlsAndDiverts() async throws {
        let mouse = FakeLogiMouse()
        let device = try await started(mouse, wanting: [0x108])
        #expect(device.name == "Logi POP Mouse")
        #expect(device.controls.map(\.cid) == [0x50, 0x51, 0x52, 0x108, 0xD7])
        #expect(device.divertable.map(\.cid) == [0x52, 0x108, 0xD7])
        #expect(device.diverted == [0x108])
        #expect(mouse.reporting[0x108] == 0x01)
    }

    @Test func onlyDivertableControlsAreDiverted() async throws {
        let mouse = FakeLogiMouse()
        let device = try await started(mouse, wanting: [0x50, 0x52])
        #expect(device.diverted == [0x52])
        await device.want([])
        #expect(device.diverted.isEmpty)
        #expect(mouse.reporting[0x52] == 0)
    }

    @Test func pressesArriveAsDownsAndUps() async throws {
        let mouse = FakeLogiMouse()
        let device = try await started(mouse, wanting: [0x52, 0x108])
        var log: [String] = []
        device.onButton = { _, cid, down in log.append("\(String(cid, radix: 16))\(down ? "↓" : "↑")") }
        mouse.press([0x108])
        mouse.press([0x108, 0x52])
        mouse.press([0x52])
        mouse.press([])
        #expect(log == ["108↓", "52↓", "108↑", "52↑"])
    }

    @Test func aDivertLeftByCanifIsReturnedAndOneByAnotherAppIsLeftAlone() async throws {
        freshMemory()
        LogiDivertMemory.set(0xB030, [0x52])
        let mouse = FakeLogiMouse()
        mouse.reporting[0x52] = 0x01
        mouse.reporting[0x108] = 0x01
        let device = LogiDevice(link: mouse, index: 0xFF)
        mouse.onReport = { bytes in if let m = HIDPP.Message(bytes: bytes) { device.receive(m) } }
        try await device.start()
        #expect(device.diverted.isEmpty)
        #expect(mouse.reporting[0x52] == 0)
        #expect(mouse.reporting[0x108] == 0x01)
        #expect(device.foreign == [0x108])
    }

    @Test func primaryButtonsAreNeverDiverted() async throws {
        let mouse = FakeLogiMouse()
        mouse.controls = [(0x50, 0x21), (0x52, 0x31)]
        let device = try await started(mouse, wanting: [0x50, 0x52])
        #expect(device.diverted == [0x52])
    }

    @Test func wantsChangingDuringAPassEndInTheLastState() async throws {
        let mouse = FakeLogiMouse()
        let device = try await started(mouse)
        let first = Task { await device.want([0x52, 0x108, 0xD7]) }
        await Task.yield()
        await device.want([])
        await first.value
        await settle()
        #expect(device.diverted.isEmpty)
        #expect(mouse.reporting.values.allSatisfy { $0 & 1 == 0 })
    }

    @Test func aFailedDivertIsRetried() async throws {
        let mouse = FakeLogiMouse()
        let device = try await started(mouse)
        device.timeout = .milliseconds(30)
        device.retryDelay = .milliseconds(10)
        mouse.answers = false
        await device.want([0x108])
        #expect(device.diverted.isEmpty)
        mouse.answers = true
        try? await Task.sleep(for: .milliseconds(80))
        await settle()
        #expect(device.diverted == [0x108])
    }

    @Test func releaseAllAlsoReturnsAnUnansweredDivertAndReleasesHeldButtons() async throws {
        let mouse = FakeLogiMouse()
        let device = try await started(mouse, wanting: [0x52])
        var log: [Bool] = []
        device.onButton = { _, _, down in log.append(down) }
        mouse.press([0x52])
        device.timeout = .milliseconds(30)
        mouse.answers = false
        await device.want([0x52, 0x108])
        mouse.sent = []
        device.releaseAllNow()
        let undiverts = mouse.sent.compactMap(HIDPP.Message.init(bytes:)).filter { $0.function == 3 }.map { $0.word(0) }
        #expect(undiverts == [0x52, 0x108])
        #expect(log == [true, false])
    }

    @Test func aPersistentDivertIsAnotherAppsSetting() async throws {
        let mouse = FakeLogiMouse()
        mouse.reporting[0x108] = 0x04
        let device = try await started(mouse)
        #expect(device.foreign == [0x108])
    }

    @Test func anotherAppTakingAButtonIsTakenBackThenLeftAlone() async throws {
        let mouse = FakeLogiMouse()
        let device = try await started(mouse, wanting: [0x108])
        var contentions = 0
        device.onContention = { _, _ in contentions += 1 }
        mouse.otherApp(divert: 0x108, false)
        await settle()
        #expect(device.diverted == [0x108])
        mouse.otherApp(divert: 0x108, false)
        await settle()
        mouse.otherApp(divert: 0x108, false)
        await settle()
        #expect(device.contended == [0x108])
        #expect(!device.diverted.contains(0x108))
        #expect(contentions == 1)
        // De nouvelles liaisons: canif réessaie.
        await device.want([0x52])
        #expect(device.contended.isEmpty)
    }

    @Test func anotherAppDivertingAFreeButtonIsAConflict() async throws {
        let mouse = FakeLogiMouse()
        let device = try await started(mouse)
        mouse.otherApp(divert: 0xD7, true)
        #expect(device.foreign == [0xD7])
    }

    @Test func reconnectionRedoesTheDiverts() async throws {
        let mouse = FakeLogiMouse()
        let device = try await started(mouse, wanting: [0x108])
        mouse.reporting = [:]
        mouse.onReport?(HIDPP.Message(device: 0xFF, featureIndex: 4, function: 0, softwareID: 0, params: [1, 1, 1]).bytes)
        await settle()
        #expect(mouse.reporting[0x108] == 0x01)
        #expect(device.diverted == [0x108])
    }

    @Test func goingOfflineReleasesHeldButtons() async throws {
        let mouse = FakeLogiMouse()
        let device = try await started(mouse, wanting: [0x108])
        var log: [Bool] = []
        device.onButton = { _, _, down in log.append(down) }
        mouse.press([0x108])
        device.wentOffline()
        #expect(log == [true, false])
        #expect(device.diverted.isEmpty)
    }

    @Test func releaseAllSendsUndivertsAtOnce() async throws {
        let mouse = FakeLogiMouse()
        let device = try await started(mouse, wanting: [0x108, 0x52])
        mouse.sent = []
        device.releaseAllNow()
        let undiverts = mouse.sent.compactMap(HIDPP.Message.init(bytes:)).filter { $0.featureIndex == 3 && $0.function == 3 }
        #expect(undiverts.map { $0.word(0) } == [0x52, 0x108])
        #expect(undiverts.allSatisfy { $0.param(2) == 0x02 })
    }

    @Test func aSilentDeviceTimesOut() async throws {
        let mouse = FakeLogiMouse()
        mouse.answers = false
        let device = LogiDevice(link: mouse, index: 0xFF)
        device.timeout = .milliseconds(30)
        await #expect(throws: LogiError.timeout) { try await device.start() }
    }

    @Test func aLateReplyIsNotTakenForTheNextRequest() async throws {
        let mouse = FakeLogiMouse()
        let device = try await started(mouse)
        // Réponse en retard d'une demande précédente (même fonction, autre identifiant).
        let late = HIDPP.Message(device: 0xFF, featureIndex: 5, function: 2, softwareID: 0x09, params: [0, 0x99, 0x99])
        mouse.onReport?(late.bytes)
        #expect(try await device.perform("logiDPICycleUp") == "1600 DPI")
    }

    @Test func dpiCyclesThroughTheListAndWraps() async throws {
        let mouse = FakeLogiMouse()
        let device = try await started(mouse)
        #expect(try await device.perform("logiDPICycleUp") == "1600 DPI")
        #expect(try await device.perform("logiDPICycleUp") == "400 DPI")
        #expect(try await device.perform("logiDPICycleDown") == "1600 DPI")
        #expect(mouse.dpi == 1600)
    }

    @Test func wheelAndHostActions() async throws {
        let mouse = FakeLogiMouse()
        let device = try await started(mouse)
        _ = try await device.perform("logiSmartShiftToggle")
        #expect(mouse.ratchet == 1)
        _ = try await device.perform("logiHiResScrollToggle")
        #expect(mouse.wheelMode == 0x02)
        _ = try await device.perform("logiScrollInvertToggle")
        #expect(mouse.wheelMode == 0x06)
        #expect(try await device.perform("logiHost1") == nil)
        _ = try await device.perform("logiHost3")
        #expect(mouse.host == 2)
        _ = try await device.perform("logiPointerSpeedCycle")
        #expect(mouse.speed == 320)
    }

    @Test func missingFeatureIsReported() async throws {
        let mouse = FakeLogiMouse()
        let device = try await started(mouse)
        await #expect(throws: LogiDevice.ActionError.unsupported) { try await device.perform("logiThumbWheelToggle") }
    }
}

@MainActor
struct LogiHubTests {
    final class Recorder {
        var presses: [String] = []
        var natives: [String] = []
        var scroll: [String] = []
        var notes: [String] = []
    }

    func hub(bound: Set<UInt16>, outcome: @escaping (ButtonPress) -> LogiOutcome = { _ in .consumed }) -> (LogiHub, Recorder) {
        freshMemory()
        let hub = LogiHub()
        hub.isRunning = true
        let rec = Recorder()
        hub.boundCodes = { bound }
        hub.handler = { press, down in
            rec.presses.append("\(press.code)\(down ? "↓" : "↑")")
            return outcome(press)
        }
        hub.postNative = { button, down in rec.natives.append("\(button)\(down ? "↓" : "↑")") }
        hub.scrollHotkey = { code, down in rec.scroll.append("\(code)\(down ? "↓" : "↑")"); return code == 2264 }
        hub.notify = { rec.notes.append($0) }
        return (hub, rec)
    }

    @Test func boundButtonsAreDivertedAndPressesGoToTheEngine() async {
        let (hub, rec) = hub(bound: [2264, 4])
        let mouse = FakeLogiMouse()
        hub.attach(mouse)
        await settle()
        #expect(mouse.reporting[0x108] == 0x01)
        #expect(mouse.reporting[0x52] == nil)
        mouse.press([0x108])
        mouse.press([])
        #expect(rec.presses == ["2264↓", "2264↑"])
        #expect(rec.natives.isEmpty)
    }

    @Test func anUnhandledMiddleBecomesAStandardClick() async {
        let (hub, rec) = hub(bound: [1005], outcome: { _ in .unhandled })
        let mouse = FakeLogiMouse()
        hub.attach(mouse)
        await settle()
        mouse.press([0x52])
        mouse.press([])
        #expect(rec.natives == ["2↓", "2↑"])
        #expect(rec.presses == ["1005↓"])
    }

    @Test func anUnhandledScrollKeyGoesToScrolling() async {
        let (hub, rec) = hub(bound: [], outcome: { _ in .unhandled })
        hub.scrollCodes = { [2264] }
        let mouse = FakeLogiMouse()
        hub.attach(mouse)
        await settle()
        #expect(mouse.reporting[0x108] == 0x01)
        mouse.press([0x108])
        mouse.press([])
        #expect(rec.scroll == ["2264↓", "2264↑"])
    }

    @Test func aLogiActionRunsOnTheMouse() async {
        let (hub, rec) = hub(bound: [2264], outcome: { _ in .logiAction("logiDPICycleUp") })
        let mouse = FakeLogiMouse()
        hub.attach(mouse)
        await settle()
        mouse.press([0x108])
        mouse.press([])
        await settle()
        #expect(mouse.dpi == 1600)
        #expect(rec.notes == ["1600 DPI"])
        #expect(rec.presses == ["2264↓"])
    }

    @Test func recordingDivertsEveryButtonButThePrimaryOnes() async {
        let (hub, _) = hub(bound: [])
        let mouse = FakeLogiMouse()
        hub.attach(mouse)
        await settle()
        hub.setRecording(true)
        await settle()
        #expect(mouse.reporting.filter { $0.value & 1 != 0 }.keys.sorted() == [0x52, 0xD7, 0x108])
        hub.setRecording(false)
        await settle()
        #expect(mouse.reporting.filter { $0.value & 1 != 0 }.isEmpty)
    }

    @Test func statusesOnTheButtonsPage() async {
        let (hub, _) = hub(bound: [2264, 1005])
        let mouse = FakeLogiMouse()
        hub.attach(mouse)
        await settle()
        #expect(hub.status(code: 1005)?.kind == .standardMouseAlias)
        #expect(hub.status(code: 2264)?.kind == .bleHIDPPUnstable)
        #expect(hub.status(code: 4) == nil)
        mouse.otherApp(divert: 0xD7, true)
        #expect(hub.status(code: 1002)?.kind == .conflict)
    }

    @Test func aNewBluetoothBindingWarnsOnce() async {
        var bound: Set<UInt16> = []
        let (hub, rec) = hub(bound: [])
        hub.boundCodes = { bound }
        let mouse = FakeLogiMouse()
        hub.attach(mouse)
        await settle()
        hub.refresh()
        bound = [2264, 1005]
        hub.refresh()
        hub.refresh()
        #expect(rec.notes.count == 1)
    }

    @Test func aReceiverOpensTheMiceBehindIt() async {
        let (hub, rec) = hub(bound: [2264])
        let mouse = FakeLogiMouse()
        mouse.isBluetooth = false
        mouse.deviceIndex = 1
        // Le récepteur répond en HID++ 1.0 aux demandes pour lui-même.
        let receiver = ReceiverLink(behind: mouse)
        hub.attach(receiver)
        await settle()
        #expect(hub.devices.map(\.index) == [1])
        #expect(mouse.reporting[0x108] == 0x01)
        #expect(hub.status(code: 2264) == nil)
        receiver.onReport?([0x10, 1, 0x41, 0x04, 0x40, 0, 0])
        #expect(hub.devices.first?.isOnline == false)
        mouse.reporting = [:]
        receiver.onReport?([0x10, 1, 0x41, 0x04, 0x02, 0x30, 0xB0])
        await settle()
        #expect(mouse.reporting[0x108] == 0x01)
        _ = rec
    }

    @Test func releasingAMouseReleasesAHeldStandardClick() async {
        let (hub, rec) = hub(bound: [1005], outcome: { _ in .unhandled })
        let mouse = FakeLogiMouse()
        hub.attach(mouse)
        await settle()
        mouse.press([0x52])
        mouse.sent = []
        for device in hub.devices { device.releaseAllNow() }
        #expect(rec.natives == ["2↓", "2↑"])
        #expect(mouse.sent.count == 1)
    }
}

/// Un récepteur: il transmet aux souris derrière lui et répond lui-même en HID++ 1.0.
@MainActor
final class ReceiverLink: LogiLink {
    var onReport: (([UInt8]) -> Void)? {
        didSet { mouse.onReport = onReport }
    }
    let isBluetooth = false
    let vendorID: UInt16 = 0x046D
    let productID: UInt16 = 0xC548
    let productName = "USB Receiver"
    let mouse: FakeLogiMouse

    init(behind mouse: FakeLogiMouse) { self.mouse = mouse }

    @discardableResult
    func send(_ bytes: [UInt8]) -> Bool {
        if bytes.count > 1, bytes[1] == 0xFF {
            if bytes[0] == HIDPP.longReport {
                let error: [UInt8] = [0x10, 0xFF, 0x8F, bytes[2], bytes[3], 0x01, 0]
                Task { @MainActor in self.onReport?(error) }
            }
            return true
        }
        if bytes.count > 3, bytes[1] != mouse.deviceIndex {
            // Emplacement vide: erreur HID++ 1.0 « appareil inconnu ».
            let error: [UInt8] = [0x10, bytes[1], 0x8F, bytes[2], bytes[3], 0x09, 0]
            Task { @MainActor in self.onReport?(error) }
            return true
        }
        return mouse.send(bytes)
    }
}
