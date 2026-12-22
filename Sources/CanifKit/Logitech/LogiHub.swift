import AppKit
import Foundation
import Observation

/// Ce que la page Boutons dit d'un bouton Logitech lié.
public struct LogiButtonStatus: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// Une autre app a déjà réglé ce bouton.
        case conflict
        /// Une autre app reprend sans cesse ce bouton à canif.
        case contended
        /// Le bouton a un équivalent standard, plus sûr que HID++.
        case standardMouseAlias
        /// Bluetooth sans équivalent standard: HID++ peut être interrompu.
        case bleHIDPPUnstable
    }

    public let kind: Kind
    public var title: String {
        switch kind {
        case .conflict: tr("Une autre app gère peut-être ce bouton", "Another app may manage this button")
        case .contended: tr("Une autre app reprend ce bouton", "Another app keeps taking this button")
        case .standardMouseAlias: tr("Bouton de souris standard disponible", "Standard mouse button available")
        case .bleHIDPPUnstable: tr("Ce bouton peut manquer des appuis", "This button may miss presses")
        }
    }
    public var detail: String {
        switch kind {
        case .conflict:
            tr("Ce bouton semble réglé par une autre app. Le régler dans deux apps à la fois peut donner des effets bizarres: libérez-le dans l'autre app, ou quittez-la. Un récepteur Bolt ou Unifying est plus stable.",
               "This button seems set up by another app. Setting it up in two apps at once can cause odd behavior: release it in the other app, or quit it. A Bolt or Unifying receiver is more stable.")
        case .contended:
            tr("Une autre app (souvent Logi Options+ en Bluetooth) retire sans cesse ce bouton à canif, et il n'a pas d'équivalent standard. Quittez l'autre app, ou branchez la souris par un récepteur Bolt ou Unifying.",
               "Another app (often Logi Options+ over Bluetooth) keeps taking this button from canif, and it has no standard equivalent. Quit the other app, or connect the mouse through a Bolt or Unifying receiver.")
        case .standardMouseAlias:
            tr("Ce bouton Logitech a le même sens qu'un bouton de souris standard de macOS. Passez la liaison au bouton standard: elle ne dépendra plus de HID++ en Bluetooth. Un récepteur Bolt ou Unifying est aussi plus stable.",
               "This Logitech button means the same as a standard macOS mouse button. Switch the binding to the standard button: it will no longer depend on HID++ over Bluetooth. A Bolt or Unifying receiver is also more stable.")
        case .bleHIDPPUnstable:
            tr("Ce bouton n'a pas d'équivalent standard. En Bluetooth, Logitech Options peut prendre ou couper ses messages. Pour des appuis fiables, branchez la souris par un récepteur Bolt ou Unifying.",
               "This button has no standard equivalent. Over Bluetooth, Logitech Options may take or cut its messages. For reliable presses, connect the mouse through a Bolt or Unifying receiver.")
        }
    }
    /// Le libellé du bouton qui passe la liaison au bouton standard.
    public var nativeMouseActionTitle: String? {
        kind == .standardMouseAlias ? tr("Utiliser le bouton standard", "Use standard button") : nil
    }
    /// Antenne pour le Bluetooth, embranchement sinon.
    public var symbol: String {
        kind == .bleHIDPPUnstable ? "antenna.radiowaves.left.and.right" : "arrow.triangle.branch"
    }
    /// Bleu pour l'équivalent standard (une simple info), orange sinon.
    public var isInformational: Bool { kind == .standardMouseAlias }
    /// La bulle reste ouverte à la sortie de la souris quand elle a un bouton.
    public var keepsOpenOnExit: Bool { kind == .standardMouseAlias }
}

/// Ce que canif fait d'un appui sur un bouton Logitech détourné.
public enum LogiOutcome: Sendable, Equatable {
    case consumed, unhandled
    /// Une action Logitech (« logi… »), exécutée sur la souris elle-même.
    case logiAction(String)
}

/// Les souris Logitech qui parlent HID++: canif détourne les boutons qui ont une liaison (ou qui
/// servent de touche de défilement), reçoit leurs appuis et les passe au moteur des boutons.
/// Un bouton détourné qui n'a rien à faire redevient un clic standard quand il en a un.
@MainActor
@Observable
public final class LogiHub {
    public static let shared = LogiHub()

    /// Reçoit chaque appui (vrai) et relâchement (faux) d'un bouton Logitech détourné.
    @ObservationIgnored public var handler: ((ButtonPress, Bool) -> LogiOutcome)?
    /// Bouton Logitech choisi comme touche de défilement: vrai s'il a servi.
    @ObservationIgnored public var scrollHotkey: ((UInt16, Bool) -> Bool)?
    /// Les boutons de souris des liaisons actives.
    @ObservationIgnored public var boundCodes: () -> Set<UInt16> = { [] }
    /// Les boutons de souris choisis comme touches de défilement (global et par app).
    @ObservationIgnored public var scrollCodes: () -> Set<UInt16> = { [] }
    /// Messages brefs (île).
    @ObservationIgnored public var notify: ((String) -> Void)?
    /// Les clics standard rejoués (remplacé dans les tests).
    @ObservationIgnored var postNative: (UInt16, Bool) -> Void = LogiHub.postNativeClick

    /// Change à chaque nouvel état des souris, pour redessiner la page Boutons.
    public private(set) var revision = 0
    public private(set) var devices: [LogiDevice] = []

    @ObservationIgnored private let watcher = LogiHIDWatcher()
    @ObservationIgnored private var receivers: [ObjectIdentifier: LogiLink] = [:]
    @ObservationIgnored private var routes: [String: Route] = [:]
    @ObservationIgnored private var recording = false
    @ObservationIgnored var isRunning = false
    @ObservationIgnored var retryDelay: Duration = .seconds(1)
    @ObservationIgnored private var lastWanted: Set<UInt16>?
    @ObservationIgnored private var warned: Set<UInt16> = []
    @ObservationIgnored private var bluetoothCodes: Set<UInt16> = []
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var signalSources: [DispatchSourceSignal] = []

    private enum Route { case buttons(ButtonPress), scroll(UInt16), native(UInt16), none }

    public init() {}

    // MARK: Marche et arrêt

    /// Démarre la recherche des souris. Faux sans la permission Surveillance des entrées.
    @discardableResult
    public func start() -> Bool {
        if isRunning { return true }
        watcher.onAttach = { [weak self] in self?.attach($0) }
        watcher.onDetach = { [weak self] in self?.detach($0) }
        guard watcher.start() else { return false }
        isRunning = true
        let workspace = NSWorkspace.shared.notificationCenter
        observers.append(workspace.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(3))
                    for device in LogiHub.shared.devices where device.isReady { device.reconnected() }
                }
            }
        })
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { LogiHub.shared.stop() }
        })
        catchSignals()
        return true
    }

    /// canif arrêté par un signal (kill, Ctrl-C): les boutons sont rendus avant de quitter, sinon
    /// un bouton détourné resterait mort jusqu'à ce que la souris s'éteigne.
    private func catchSignals() {
        guard signalSources.isEmpty else { return }
        for number in [SIGTERM, SIGINT, SIGHUP] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler {
                MainActor.assumeIsolated { LogiHub.shared.stop() }
                exit(0)
            }
            source.resume()
            signalSources.append(source)
        }
    }

    /// Rend tous les boutons aux souris et ferme les liens. Un bouton tenu est relâché.
    public func stop() {
        guard isRunning else { return }
        isRunning = false
        for device in devices { device.releaseAllNow() }
        for (key, route) in routes {
            switch route {
            case .native(let button): postNative(button, false)
            case .scroll(let code): _ = scrollHotkey?(code, false)
            case .buttons(let press): _ = handler?(press, false)
            case .none: break
            }
            routes[key] = nil
        }
        for token in observers {
            NotificationCenter.default.removeObserver(token)
            NSWorkspace.shared.notificationCenter.removeObserver(token)
        }
        observers = []
        watcher.stop()
        devices = []
        receivers = [:]
        routes = [:]
        lastWanted = nil
        changed()
    }

    /// Les liaisons ou les touches de défilement ont changé.
    public func refresh() {
        let wanted = wantedCodes()
        if let lastWanted, !recording {
            for code in wanted.subtracting(lastWanted) { warnIfFragile(code) }
        }
        if !recording { lastWanted = wanted }
        for device in devices { Task { await device.want(self.cids(for: device)) } }
    }

    /// Pendant un enregistrement, tous les boutons détournables (sauf les deux principaux) le sont.
    public func setRecording(_ on: Bool) {
        recording = on
        refresh()
    }

    // MARK: Appareils

    /// Un nouveau lien: une souris directe, ou un récepteur et ses souris.
    func attach(_ link: LogiLink) {
        link.onReport = { [weak self, weak link] bytes in
            guard let self, let link, let message = HIDPP.Message(bytes: bytes) else { return }
            self.route(message, from: link)
        }
        let device = add(LogiDevice(link: link, index: HIDPP.directDevice))
        Task {
            do {
                try await launch(device)
            } catch LogiError.notHIDPP2 {
                remove(device)
                // Réponse HID++ 1.0 en direct: c'est un récepteur, ses souris sont derrière.
                if isRunning, !link.isBluetooth { openReceiver(link) }
            } catch {
                remove(device)
            }
        }
    }

    func detach(_ link: LogiLink) {
        for device in devices where device.link === link { device.wentOffline() }
        devices.removeAll { $0.link === link }
        receivers[ObjectIdentifier(link)] = nil
        changed()
    }

    /// Démarre une souris; une souris qui ne répond pas encore (elle se réveille) est réessayée
    /// deux fois, à une seconde d'écart. Une réponse HID++ 1.0 ne se réessaie pas.
    private func launch(_ device: LogiDevice) async throws {
        var attempt = 0
        while true {
            do {
                await device.want(cids(for: device))
                try await device.start()
                await device.want(cids(for: device))
                return
            } catch LogiError.notHIDPP2 {
                throw LogiError.notHIDPP2
            } catch {
                attempt += 1
                guard attempt < 3, isRunning, devices.contains(where: { $0 === device }) else { throw error }
                try? await Task.sleep(for: retryDelay)
            }
        }
    }

    private func add(_ device: LogiDevice) -> LogiDevice {
        device.onButton = { [weak self] device, cid, down in self?.button(device, cid, down) }
        device.onChange = { [weak self, weak device] in
            guard let self, let device else { return }
            self.deviceChanged(device)
        }
        device.onContention = { [weak self] device, cid in self?.contention(device, cid) }
        devices.append(device)
        return device
    }

    private func remove(_ device: LogiDevice) {
        devices.removeAll { $0 === device }
        changed()
    }

    private func deviceChanged(_ device: LogiDevice) {
        if device.isBluetooth { bluetoothCodes.formUnion(device.controls.map(\.code)) }
        changed()
    }

    private func changed() { revision &+= 1 }

    /// Récepteur (HID++ 1.0): on active ses avis de connexion, on lui demande de signaler les
    /// souris déjà là, et on sonde chaque emplacement.
    private func openReceiver(_ link: LogiLink) {
        receivers[ObjectIdentifier(link)] = link
        // Lecture du registre 0x00 d'abord: les avis de connexion s'ajoutent à ceux des autres apps.
        link.send([HIDPP.shortReport, 0xFF, 0x81, 0x00, 0x00, 0x00, 0x00])
        link.send([HIDPP.shortReport, 0xFF, 0x80, 0x02, 0x02, 0x00, 0x00])
        for index in UInt8(1)...6 { connect(link, index: index, productID: nil) }
    }

    private func connect(_ link: LogiLink, index: UInt8, productID: UInt16?) {
        if let device = devices.first(where: { $0.link === link && $0.index == index }) {
            if device.isReady { device.reconnected() }
            return
        }
        guard isRunning else { return }
        let device = add(LogiDevice(link: link, index: index, productID: productID))
        Task {
            do {
                try await launch(device)
            } catch {
                remove(device)
            }
        }
    }

    private func route(_ message: HIDPP.Message, from link: LogiLink) {
        // Réponse du récepteur à la lecture du registre 0x00: on y ajoute les avis de connexion.
        if receivers[ObjectIdentifier(link)] != nil, message.report == HIDPP.shortReport, message.device == 0xFF,
           message.featureIndex == 0x81, message.functionByte == 0x00 {
            if message.param(1) & 0x01 == 0 {
                link.send([HIDPP.shortReport, 0xFF, 0x80, 0x00, message.param(0), message.param(1) | 0x01, message.param(2)])
            }
            return
        }
        // Avis de connexion d'un récepteur: 0x41, bit 0x40 = lien perdu.
        if receivers[ObjectIdentifier(link)] != nil, message.report == HIDPP.shortReport, message.featureIndex == 0x41,
           (1...6).contains(message.device) {
            let lost = message.param(0) & 0x40 != 0
            if lost {
                devices.first { $0.link === link && $0.index == message.device }?.wentOffline()
            } else {
                let wpid = UInt16(message.param(2)) << 8 | UInt16(message.param(1))
                connect(link, index: message.device, productID: wpid == 0 ? nil : wpid)
            }
            return
        }
        devices.first { $0.link === link && $0.index == message.device }?.receive(message)
    }

    // MARK: Boutons voulus

    private func wantedCodes() -> Set<UInt16> {
        boundCodes().union(scrollCodes()).filter(LogiCodes.isLogitech)
    }

    func cids(for device: LogiDevice) -> Set<UInt16> {
        let primary: Set<UInt16> = [0x0050, 0x0051]
        if recording {
            return Set(device.divertable.map(\.cid)).subtracting(primary)
        }
        return Set(wantedCodes().compactMap(LogiCodes.cid(forCode:))).subtracting(primary)
    }

    /// Avis à la création d'une liaison sur un bouton Bluetooth sans équivalent standard.
    private func warnIfFragile(_ code: UInt16) {
        guard !warned.contains(code), LogiCodes.nativeButton(forCode: code) == nil,
              let device = devices.first(where: { $0.isBluetooth && $0.has(code: code) }) else { return }
        warned.insert(code)
        _ = device.name
        notify?(tr("\(LogiCodes.name(forCode: code)) passe par HID++ en Bluetooth, que Logi Options+ peut couper. Un récepteur Bolt ou Unifying est plus fiable.",
                   "\(LogiCodes.name(forCode: code)) uses HID++ over Bluetooth, which Logi Options+ can cut. A Bolt or Unifying receiver is more reliable."))
    }

    private func contention(_ device: LogiDevice, _ cid: UInt16) {
        let code = LogiCodes.code(forCID: cid)
        let name = LogiCodes.name(forCode: code)
        if LogiCodes.nativeButton(forCode: code) != nil, device.isBluetooth {
            notify?(tr("Une autre app reprend \(name) en Bluetooth. canif peut passer cette liaison au bouton de souris standard (page Boutons).",
                       "Another app keeps taking \(name) over Bluetooth. canif can switch this binding to the standard mouse button (Buttons page)."))
        } else {
            notify?(tr("Une autre app reprend \(name). Libérez-le dans cette app, ou passez par un récepteur Bolt ou Unifying.",
                       "Another app keeps taking \(name). Release it in that app, or use a Bolt or Unifying receiver."))
        }
    }

    // MARK: Appuis

    private func button(_ device: LogiDevice, _ cid: UInt16, _ down: Bool) {
        let code = LogiCodes.code(forCID: cid)
        let key = "\(ObjectIdentifier(device).hashValue)-\(cid)"
        let flags = CGEventSource.flagsState(.combinedSessionState).rawValue
        let press = ButtonPress(kind: .mouse, code: code, modifiers: flags, vendorId: device.link.vendorID, productId: device.productID)
        if down {
            var route = Route.none
            switch handler?(press, true) ?? .unhandled {
            case .consumed:
                route = .buttons(press)
            case .logiAction(let name):
                perform(name, on: device)
            case .unhandled:
                if scrollHotkey?(code, true) == true {
                    route = .scroll(code)
                } else if let native = LogiCodes.nativeButton(forCode: code) {
                    postNative(native, true)
                    route = .native(native)
                }
            }
            routes[key] = route
        } else {
            switch routes.removeValue(forKey: key) ?? .none {
            case .buttons: _ = handler?(press, false)
            case .scroll: _ = scrollHotkey?(code, false)
            case .native(let native): postNative(native, false)
            case .none: break
            }
        }
    }

    private func perform(_ name: String, on device: LogiDevice) {
        Task {
            do {
                if let message = try await device.perform(name) { notify?(message) }
            } catch LogiDevice.ActionError.unsupported {
                let title = ButtonActionID(rawValue: name)?.title ?? name
                notify?(tr("\(device.name) n'a pas « \(title) »", "\(device.name) has no “\(title)”"))
            } catch {}
        }
    }

    /// Un clic standard à la position actuelle du pointeur (jamais une position gardée).
    static func postNativeClick(_ button: UInt16, _ down: Bool) {
        guard let location = CGEvent(source: nil)?.location,
              let mouseButton = CGMouseButton(rawValue: UInt32(button)),
              let event = CGEvent(mouseEventSource: nil, mouseType: down ? .otherMouseDown : .otherMouseUp,
                                  mouseCursorPosition: location, mouseButton: mouseButton) else { return }
        event.setIntegerValueField(.mouseEventButtonNumber, value: Int64(button))
        event.setIntegerValueField(.mouseEventClickState, value: 1)
        event.post(tap: .cghidEventTap)
    }

    // MARK: Pour la page Boutons

    public func isLogitech(code: UInt16) -> Bool { code > 0 && LogiCodes.isLogitech(code) }

    public func name(code: UInt16) -> String? {
        isLogitech(code: code) ? LogiCodes.name(forCode: code) : nil
    }

    public func nativeButton(code: UInt16) -> UInt16? { LogiCodes.nativeButton(forCode: code) }

    /// L'état d'un bouton Logitech lié, ou nil quand tout va bien.
    public func status(code: UInt16) -> LogiButtonStatus? {
        _ = revision
        guard isLogitech(code: code), let cid = LogiCodes.cid(forCode: code) else { return nil }
        let holders = devices.filter { $0.has(code: code) }
        if holders.contains(where: { $0.foreign.contains(cid) }) { return LogiButtonStatus(kind: .conflict) }
        if holders.contains(where: { $0.contended.contains(cid) }) { return LogiButtonStatus(kind: .contended) }
        if LogiCodes.nativeButton(forCode: code) != nil { return LogiButtonStatus(kind: .standardMouseAlias) }
        let bluetooth = holders.isEmpty ? bluetoothCodes.contains(code) : holders.contains { $0.isBluetooth }
        return bluetooth ? LogiButtonStatus(kind: .bleHIDPPUnstable) : nil
    }
}
