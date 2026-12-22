import Foundation
import Testing
@testable import CanifKit

@Suite struct AlertsTests {
    private func mac(_ level: Int, plugged: Bool = false, lowPower: Bool = false) -> MacBattery {
        MacBattery(level: level, isPluggedIn: plugged, isLowPower: lowPower)
    }

    @Test func firstReadingIsSilent() {
        var alerts = MacBatteryAlerts()
        #expect(alerts.update(mac(80, plugged: true, lowPower: true), threshold: 10).isEmpty)
    }

    @Test func pluggingInAndLowPowerMode() {
        var alerts = MacBatteryAlerts()
        _ = alerts.update(mac(80), threshold: 10)
        #expect(alerts.update(mac(80, plugged: true), threshold: 10) == [.charging])
        #expect(alerts.update(mac(81, plugged: true), threshold: 10).isEmpty)
        #expect(alerts.update(mac(81, plugged: true, lowPower: true), threshold: 10) == [.lowPower(true)])
        #expect(alerts.update(mac(81, plugged: true), threshold: 10) == [.lowPower(false)])
    }

    @Test func lowBatteryWarnsOncePerDischarge() {
        var alerts = MacBatteryAlerts()
        _ = alerts.update(mac(11), threshold: 10)
        #expect(alerts.update(mac(10), threshold: 10) == [.low])
        #expect(alerts.update(mac(9), threshold: 10).isEmpty)
        #expect(alerts.update(mac(9, plugged: true), threshold: 10) == [.charging])
        #expect(alerts.update(mac(9), threshold: 10) == [.low])
    }

    private func pods(_ level: Int, charging: Bool = false) -> Accessory {
        Accessory(id: "a", name: "AirPods", symbol: "airpods.pro", level: level, isCharging: charging)
    }

    private func keyboard(_ level: Int) -> Accessory {
        Accessory(id: "k", name: "Air75", symbol: "keyboard.fill", level: level)
    }

    @Test func accessoriesAlreadyThereAreSilent() {
        var alerts = AccessoryAlerts()
        #expect(alerts.update([keyboard(80)], threshold: 20).isEmpty)
        #expect(alerts.update([], threshold: 20).isEmpty)
        #expect(alerts.update([keyboard(80)], threshold: 20) == [.connected(keyboard(80))])
    }

    /// Ouvrir le boîtier ou sortir un écouteur fait réapparaître leur batterie sans connexion au Mac.
    @Test func headphonesThatReappearAreSilent() {
        var alerts = AccessoryAlerts()
        _ = alerts.update([pods(80)], threshold: 20)
        #expect(alerts.update([], threshold: 20).isEmpty)
        #expect(alerts.update([pods(80)], threshold: 20).isEmpty)
        #expect(alerts.update([], threshold: 20).isEmpty)
        #expect(alerts.update([pods(15)], threshold: 20).isEmpty)
        #expect(alerts.update([pods(14)], threshold: 20).isEmpty)
    }

    @Test func lowAccessoryWarnsOnceWithAMargin() {
        var alerts = AccessoryAlerts()
        _ = alerts.update([pods(25)], threshold: 20)
        #expect(alerts.update([pods(20)], threshold: 20) == [.low(pods(20))])
        #expect(alerts.update([pods(21)], threshold: 20).isEmpty)
        #expect(alerts.update([pods(20)], threshold: 20).isEmpty)
        #expect(alerts.update([pods(60)], threshold: 20).isEmpty)
        #expect(alerts.update([pods(19)], threshold: 20) == [.low(pods(19))])
    }

    @Test func aLowAccessoryThatConnectsWarnsOnce() {
        var alerts = AccessoryAlerts()
        _ = alerts.update([], threshold: 20)
        #expect(alerts.update([keyboard(15)], threshold: 20) == [.connected(keyboard(15))])
        #expect(alerts.update([keyboard(14)], threshold: 20).isEmpty)
    }

    @Test func systemDescriptionsAreRead() {
        let headset: [String: Any] = ["Name": "Écouteurs", "Current Capacity": 78, "Max Capacity": 100,
                                      "Accessory Category": "Headset", "Vendor ID": 76, "Product ID": 0x2027, "Part Identifier": "Combined"]
        #expect(Accessory(headset)?.symbol == "airpods.pro")
        #expect(Accessory(headset)?.level == 78)
        #expect(Accessory(["Name": "Boîtier", "Current Capacity": 52, "Part Identifier": "Case"]) == nil)
        #expect(Accessory(["Name": "Air75", "Current Capacity": 100, "Accessory Category": "Keyboard"])?.symbol == "keyboard.fill")
    }

    /// Une ligne du journal de macOS, réduite à ce que canif lit.
    private func line(_ mode: String?, before: String?) -> Data {
        func state(_ mode: String?) -> String {
            guard let mode else { return "<DNDState: 0x1; activeModeConfiguration: (null); activeModeIdentifier: (null)>" }
            return "<DNDState: 0x1; activeModeConfiguration: <DNDModeConfiguration: 0x2; mode: <DNDMode: 0x3; name: \(mode); "
                + "modeIdentifier: \(mode); symbolImageName: person.fill; tintColorName: systemTealColor; "
                + "symbolDescriptor: (null)>>; activeModeIdentifier: \(mode)>"
        }
        let message = "Did receive state update, will handle; stateUpdate=<DNDStateUpdate: 0x4; reason: user; source: local; "
            + "options: <none>; state: \(state(mode)); previousState: \(state(before))>"
        return try! JSONSerialization.data(withJSONObject: ["eventMessage": message])
    }

    /// La même ligne, coupée par macOS juste après le début de l'ancien état.
    private func cut(_ mode: String) -> Data {
        let entry = try! JSONSerialization.jsonObject(with: line(mode, before: "ancien")) as! [String: Any]
        let message = entry["eventMessage"] as! String
        let end = message.range(of: "previousState: <DNDState: 0x1; activeModeConfiguration: <DND")!.upperBound
        return try! JSONSerialization.data(withJSONObject: ["eventMessage": String(message[..<end])])
    }

    @Test func focusModesAreReadFromTheLog() {
        let mode = FocusMode(id: "travail", symbol: "person.fill", color: "systemTealColor")
        #expect(FocusLog.change(line("travail", before: nil)) == .init(after: mode, before: .nothing))
        #expect(FocusLog.change(line(nil, before: "travail")) == .init(after: nil, before: .mode(mode)))
        #expect(FocusLog.change(cut("travail")) == .init(after: mode, before: .unknown))
        #expect(FocusLog.change(Data(#"{"count":2,"finished":1}"#.utf8)) == nil)
        #expect(FocusLog.change(Data("Filtering the log data".utf8)) == nil)
    }

    @MainActor
    private func announced(_ lines: [Data]) -> [String] {
        var seen: [String] = []
        let monitor = FocusMonitor()
        monitor.onChange = { seen.append("\($0.id) \($1)") }
        lines.forEach { monitor.read($0) }
        return seen
    }

    @MainActor
    @Test func focusChangesAreAnnouncedOnce() {
        #expect(announced([line("travail", before: nil), line("travail", before: "travail"), cut("travail"), cut("sommeil"), line(nil, before: "sommeil")])
            == ["travail true", "sommeil true", "sommeil false"])
        // canif démarre pendant un mode: son rappel est muet, sa fin s'annonce.
        #expect(announced([cut("sommeil"), line(nil, before: "sommeil")]) == ["sommeil false"])
        #expect(announced([line(nil, before: "sommeil")]) == ["sommeil false"])
    }
}

@Suite struct BluetoothArrivalsTests {
    private let pods = BluetoothOutput(name: "AirPods", symbol: "airpods.pro")
    private let start = Date(timeIntervalSince1970: 1000)

    @Test func devicesAlreadyThereAreSilent() {
        var arrivals = BluetoothArrivals()
        #expect(arrivals.update([pods], at: start) == [])
        #expect(arrivals.update([pods], at: start + 60) == [])
    }

    @Test func aConnectionIsAnnouncedOnceAndADisconnectionNever() {
        var arrivals = BluetoothArrivals()
        #expect(arrivals.update([], at: start) == [])
        #expect(arrivals.update([pods], at: start + 10) == [pods])
        #expect(arrivals.update([pods], at: start + 11) == [])
        #expect(arrivals.update([], at: start + 100) == [])
        #expect(arrivals.update([pods], at: start + 200) == [pods])
    }

    @Test func aDeviceThatBlinksWhileChangingModeIsSilent() {
        var arrivals = BluetoothArrivals()
        _ = arrivals.update([pods], at: start)
        #expect(arrivals.update([], at: start + 100) == [])
        #expect(arrivals.update([pods], at: start + 101) == [])
    }
}
