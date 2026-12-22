import Foundation
import IOKit.ps
import notify

/// La batterie du Mac à un instant.
public struct MacBattery: Equatable, Sendable {
    /// En pour cent.
    public var level: Int
    public var isPluggedIn: Bool
    public var isLowPower: Bool

    public init(level: Int, isPluggedIn: Bool, isLowPower: Bool) {
        self.level = level
        self.isPluggedIn = isPluggedIn
        self.isLowPower = isLowPower
    }

    /// Nil sur un Mac sans batterie.
    static func read() -> MacBattery? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return nil }
        for source in IOPSCopyPowerSourcesList(blob).takeRetainedValue() as [CFTypeRef] {
            guard let info = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  info[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let capacity = info[kIOPSCurrentCapacityKey] as? Int
            else { continue }
            let maximum = max(1, info[kIOPSMaxCapacityKey] as? Int ?? 100)
            return MacBattery(
                level: capacity * 100 / maximum,
                isPluggedIn: info[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue,
                isLowPower: ProcessInfo.processInfo.isLowPowerModeEnabled)
        }
        return nil
    }
}

/// Un accessoire sans fil qui annonce sa batterie: écouteurs, clavier, souris.
public struct Accessory: Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var symbol: String
    public var level: Int
    public var isCharging: Bool

    public init(id: String, name: String, symbol: String, level: Int, isCharging: Bool = false) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.level = level
        self.isCharging = isCharging
    }

    /// La description que macOS publie. Le boîtier des écouteurs n'est pas un appareil connecté.
    public init?(_ info: [String: Any]) {
        guard let name = info["Name"] as? String, let level = info["Current Capacity"] as? Int,
              info["Part Identifier"] as? String != "Case"
        else { return nil }
        let category = info["Accessory Category"] as? String ?? ""
        let product = info["Vendor ID"] as? Int == 0x4C ? info["Product ID"] as? Int : nil
        self.init(
            id: info["Accessory Identifier"] as? String ?? name, name: name,
            symbol: Self.symbol(category: category, productID: product, name: name),
            level: level * 100 / max(1, info["Max Capacity"] as? Int ?? 100),
            isCharging: info["Is Charging"] as? Bool ?? false)
    }

    /// Des écouteurs ou une enceinte: leur connexion s'annonce par Bluetooth, pas par leur batterie.
    public var isAudio: Bool {
        symbol.hasPrefix("airpods") || symbol.hasPrefix("beats") || symbol == "headphones" || symbol == "hifispeaker.fill"
    }

    static func symbol(category: String, productID: Int?, name: String) -> String {
        if let symbol = AppleHeadphones.symbol(productID: productID, name: name) { return symbol }
        switch category {
        case "Headset", "Headphone": return "headphones"
        case "Speaker": return "hifispeaker.fill"
        case "Keyboard": return "keyboard.fill"
        case "Mouse": return "computermouse.fill"
        case "Trackpad": return "rectangle.and.hand.point.up.left.fill"
        case "Game Controller", "Gamepad": return "gamecontroller.fill"
        default: return "wave.3.right"
        }
    }

    /// Les accessoires connectés. `IOPSCopyPowerSourcesByType` n'est pas publique; `pmset -g accps`
    /// passe par elle.
    public static func readAll() -> [Accessory] {
        typealias Copy = @convention(c) (Int32) -> Unmanaged<CFTypeRef>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "IOPSCopyPowerSourcesByType"),
              let blob = unsafeBitCast(symbol, to: Copy.self)(4)?.takeRetainedValue()
        else { return [] }
        return (IOPSCopyPowerSourcesList(blob).takeRetainedValue() as [CFTypeRef]).compactMap {
            (IOPSGetPowerSourceDescription(blob, $0)?.takeUnretainedValue() as? [String: Any]).flatMap(Accessory.init)
        }
    }
}

/// Décide quand un changement de la batterie du Mac mérite une alerte.
public struct MacBatteryAlerts {
    public enum Alert: Equatable, Sendable { case charging, lowPower(Bool), low }

    private var last: MacBattery?
    private var warned = false

    public init() {}

    /// Le premier relevé ne donne aucune alerte, sauf une batterie déjà faible.
    public mutating func update(_ new: MacBattery, threshold: Int) -> [Alert] {
        defer { last = new }
        var alerts: [Alert] = []
        if let last, new.isPluggedIn, !last.isPluggedIn { alerts.append(.charging) }
        if let last, new.isLowPower != last.isLowPower { alerts.append(.lowPower(new.isLowPower)) }
        if new.isPluggedIn || new.level > threshold {
            warned = false
        } else if !warned {
            warned = true
            alerts.append(.low)
        }
        return alerts
    }
}

/// Décide quand un accessoire mérite une alerte.
public struct AccessoryAlerts {
    public enum Alert: Equatable, Sendable { case connected(Accessory), low(Accessory) }

    private var known: Set<String>?
    private var warned: Set<String> = []

    public init() {}

    public mutating func update(_ all: [Accessory], threshold: Int) -> [Alert] {
        let ids = Set(all.map(\.id))
        defer { known = ids }
        warned.formIntersection(ids)
        var alerts: [Alert] = []
        for accessory in all {
            let isLow = accessory.level <= threshold && !accessory.isCharging
            if let known, !known.contains(accessory.id) {
                // L'anneau de connexion dit déjà que la batterie est faible.
                if isLow { warned.insert(accessory.id) }
                // La batterie d'écouteurs apparaît aussi quand on ouvre le boîtier ou qu'on sort un
                // écouteur, sans connexion au Mac: c'est la connexion Bluetooth qui les annonce.
                if !accessory.isAudio { alerts.append(.connected(accessory)) }
            } else if !isLow {
                // Deux points de marge: un niveau qui oscille ne relance pas l'alerte.
                if accessory.isCharging || accessory.level > threshold + 2 { warned.remove(accessory.id) }
            } else if warned.insert(accessory.id).inserted {
                alerts.append(.low(accessory))
            }
        }
        return alerts
    }
}

/// Suit la batterie du Mac et celles des accessoires, sans interroger en boucle.
@MainActor
public final class PowerSourceMonitor {
    public var onMacBattery: ((MacBattery) -> Void)?
    public var onAccessories: (([Accessory]) -> Void)?

    private var source: CFRunLoopSource?
    private var tokens: [Int32] = []
    private var observer: NSObjectProtocol?

    public init() {}

    public func start() {
        guard source == nil else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<PowerSourceMonitor>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { monitor.readMac() }
        }, context)?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
        observer = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.readMac() } }
        for name in ["com.apple.system.accpowersources.attach", "com.apple.system.accpowersources.source"] {
            var token: Int32 = 0
            let status = notify_register_dispatch(name, &token, .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.readAccessories() }
            }
            if status == NOTIFY_STATUS_OK { tokens.append(token) }
        }
        readMac()
        readAccessories()
    }

    public func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let observer { NotificationCenter.default.removeObserver(observer) }
        tokens.forEach { notify_cancel($0) }
        source = nil
        observer = nil
        tokens = []
    }

    private func readMac() {
        if let battery = MacBattery.read() { onMacBattery?(battery) }
    }

    private func readAccessories() { onAccessories?(Accessory.readAll()) }
}
