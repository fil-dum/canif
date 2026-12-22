import Foundation
import IOKit.hid

/// Le lien HID++ vers un appareil du système: l'interface fournisseur d'une souris Logitech en
/// Bluetooth (page 0xFF43), ou celle d'un récepteur USB (page 0xFF00). Ouverte sans exclusivité:
/// la souris continue de fonctionner normalement, et d'autres apps peuvent lui parler aussi.
@MainActor
final class LogiHIDLink: LogiLink {
    let device: IOHIDDevice
    var onReport: (([UInt8]) -> Void)?
    let isBluetooth: Bool
    let vendorID: UInt16
    let productID: UInt16
    let productName: String
    private let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)
    private var isOpen = false

    init(device: IOHIDDevice) {
        self.device = device
        func property(_ key: String) -> Any? { IOHIDDeviceGetProperty(device, key as CFString) }
        vendorID = UInt16(truncatingIfNeeded: (property(kIOHIDVendorIDKey) as? Int) ?? 0)
        productID = UInt16(truncatingIfNeeded: (property(kIOHIDProductIDKey) as? Int) ?? 0)
        productName = (property(kIOHIDProductKey) as? String) ?? "Logitech"
        isBluetooth = ((property(kIOHIDTransportKey) as? String) ?? "").localizedCaseInsensitiveContains("bluetooth")
    }

    deinit { buffer.deallocate() }

    func open() -> Bool {
        guard !isOpen else { return true }
        guard IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else { return false }
        isOpen = true
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceRegisterInputReportCallback(device, buffer, 64, { context, _, _, _, reportID, report, length in
            guard let context else { return }
            let link = Unmanaged<LogiHIDLink>.fromOpaque(context).takeUnretainedValue()
            var bytes = Array(UnsafeBufferPointer(start: report, count: length))
            if bytes.first != UInt8(truncatingIfNeeded: reportID) { bytes.insert(UInt8(truncatingIfNeeded: reportID), at: 0) }
            MainActor.assumeIsolated { link.onReport?(bytes) }
        }, context)
        return true
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        IOHIDDeviceRegisterInputReportCallback(device, buffer, 64, nil, nil)
        IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    @discardableResult
    func send(_ bytes: [UInt8]) -> Bool {
        guard isOpen, let id = bytes.first else { return false }
        return bytes.withUnsafeBufferPointer { pointer in
            IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(id), pointer.baseAddress!, pointer.count)
        } == kIOReturnSuccess
    }
}

/// Trouve les interfaces HID++ Logitech du système et suit leurs arrivées et départs.
@MainActor
final class LogiHIDWatcher {
    private var manager: IOHIDManager?
    private var links: [IOHIDDevice: LogiHIDLink] = [:]
    var onAttach: ((LogiHIDLink) -> Void)?
    var onDetach: ((LogiHIDLink) -> Void)?

    /// Faux sans la permission Surveillance des entrées.
    func start() -> Bool {
        if manager != nil { return true }
        guard IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted else { return false }
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        // HID++ des récepteurs et souris filaires: page 0xFF00, usages 1 (court) et 2 (long). Les
        // autres interfaces 0xFF00 de Logitech (casques…) ne parlent pas HID++.
        let matching: [[String: Int]] = [
            [kIOHIDVendorIDKey: 0x046D, kIOHIDDeviceUsagePageKey: 0xFF00, kIOHIDDeviceUsageKey: 0x01],
            [kIOHIDVendorIDKey: 0x046D, kIOHIDDeviceUsagePageKey: 0xFF00, kIOHIDDeviceUsageKey: 0x02],
            [kIOHIDVendorIDKey: 0x046D, kIOHIDDeviceUsagePageKey: 0xFF43],
        ]
        IOHIDManagerSetDeviceMatchingMultiple(manager, matching as CFArray)
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, _, _, device in
            guard let context else { return }
            let watcher = Unmanaged<LogiHIDWatcher>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { watcher.attach(device) }
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, device in
            guard let context else { return }
            let watcher = Unmanaged<LogiHIDWatcher>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { watcher.detach(device) }
        }, context)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        guard IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            return false
        }
        self.manager = manager
        return true
    }

    func stop() {
        guard let manager else { return }
        for link in links.values {
            onDetach?(link)
            link.close()
        }
        links = [:]
        IOHIDManagerRegisterDeviceMatchingCallback(manager, nil, nil)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, nil, nil)
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        self.manager = nil
    }

    private func attach(_ device: IOHIDDevice) {
        guard links[device] == nil else { return }
        let link = LogiHIDLink(device: device)
        guard link.open() else { return }
        links[device] = link
        onAttach?(link)
    }

    private func detach(_ device: IOHIDDevice) {
        guard let link = links.removeValue(forKey: device) else { return }
        onDetach?(link)
        link.close()
    }
}
