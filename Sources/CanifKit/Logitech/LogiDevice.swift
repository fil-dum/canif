import Foundation

/// Un lien vers une interface HID++: une souris en Bluetooth, ou un récepteur USB (Bolt, Unifying).
@MainActor
public protocol LogiLink: AnyObject {
    /// Envoie un rapport complet (identifiant compris). Faux si le système le refuse.
    @discardableResult func send(_ bytes: [UInt8]) -> Bool
    /// Appelé pour chaque rapport reçu, identifiant compris.
    var onReport: (([UInt8]) -> Void)? { get set }
    var isBluetooth: Bool { get }
    var vendorID: UInt16 { get }
    var productID: UInt16 { get }
    var productName: String { get }
}

public enum LogiError: Error, Equatable {
    case timeout
    case unsupported(HIDPP.Feature)
    case device(UInt8)
    case notHIDPP2
    case sendFailed
}

/// Un contrôle d'une souris ou d'un clavier Logitech (fonction REPROG_CONTROLS_V4).
public struct LogiControl: Equatable, Sendable {
    public var cid: UInt16
    public var taskID: UInt16
    public var flags: UInt8
    /// Peut être détourné vers canif (détournement temporaire).
    public var isDivertable: Bool { flags & 0x20 != 0 }
    public var isMouseButton: Bool { flags & 0x01 != 0 }
    public var code: UInt16 { LogiCodes.code(forCID: cid) }
}

/// Se souvient des contrôles que canif a détournés, pour reconnaître au lancement suivant un
/// détournement laissé par canif (plantage) et ne pas prendre celui d'une autre app.
@MainActor
enum LogiDivertMemory {
    static var defaults = UserDefaults.standard
    private static let key = "logitech.diverted"

    static func key(_ productID: UInt16, _ cid: UInt16) -> String { "\(productID):\(cid)" }

    static func contains(_ productID: UInt16, _ cid: UInt16) -> Bool {
        (defaults.stringArray(forKey: key) ?? []).contains(key(productID, cid))
    }

    static func set(_ productID: UInt16, _ cids: Set<UInt16>) {
        let prefix = "\(productID):"
        var all = (defaults.stringArray(forKey: key) ?? []).filter { !$0.hasPrefix(prefix) }
        all += cids.sorted().map { key(productID, $0) }
        defaults.set(all, forKey: key)
    }
}

/// Une souris ou un clavier Logitech qui parle HID++ 2.0, joint directement ou par un récepteur.
/// canif lui demande la liste de ses contrôles, détourne ceux qui ont une liaison, et reçoit leurs
/// appuis. Une seule demande à la fois.
@MainActor
public final class LogiDevice {
    public let link: LogiLink
    public let index: UInt8
    public private(set) var name: String
    public private(set) var productID: UInt16
    public private(set) var controls: [LogiControl] = []
    public private(set) var isReady = false
    public private(set) var isOnline = true
    /// Contrôles détournés par canif en ce moment.
    public private(set) var diverted: Set<UInt16> = [] {
        didSet { if diverted != oldValue { LogiDivertMemory.set(productID, diverted.union(attempted)) } }
    }
    /// Contrôles réglés par une autre app (détournement permanent ou nouvelle fonction).
    public private(set) var foreign: Set<UInt16> = []
    /// Contrôles qu'une autre app nous reprend sans cesse: canif cesse de les reprendre.
    public private(set) var contended: Set<UInt16> = []

    /// Un contrôle détourné est appuyé ou relâché.
    var onButton: ((LogiDevice, UInt16, Bool) -> Void)?
    /// La liste des contrôles ou leur état a changé (pour la page Boutons).
    var onChange: (() -> Void)?
    /// Une autre app reprend sans cesse un contrôle: il passe « disputé ».
    var onContention: ((LogiDevice, UInt16) -> Void)?

    var timeout: Duration = .seconds(2)
    var retryDelay: Duration = .seconds(1)
    private var features: [HIDPP.Feature: UInt8] = [:]
    private var missing: Set<HIDPP.Feature> = []
    private var wanted: Set<UInt16> = []
    private var pressed: [UInt16] = []
    private var takeBacks: [UInt16: [Date]] = [:]
    /// Contrôles pour lesquels un détournement est parti (même sans réponse): à rendre à l'arrêt.
    private var attempted: Set<UInt16> = []
    private var waiting: (id: Int, match: (UInt8, UInt8), continuation: CheckedContinuation<HIDPP.Message, Error>)?
    private var nextID = 0
    private var tail: Task<Void, Never>?
    /// Change quand l'état de la souris repart de zéro (reconnexion, arrêt): une réponse d'avant
    /// ne compte plus.
    private var generation = 0
    private var applying = false
    private var dirty = false
    private var failures = 0

    public init(link: LogiLink, index: UInt8, productID: UInt16? = nil) {
        self.link = link
        self.index = index
        self.productID = productID ?? link.productID
        self.name = link.productName
    }

    public var isBluetooth: Bool { link.isBluetooth && index == HIDPP.directDevice }
    public var divertable: [LogiControl] { controls.filter(\.isDivertable) }
    public func has(code: UInt16) -> Bool { controls.contains { $0.code == code } }

    /// Nos identifiants logiciels: ils tournent, pour qu'une réponse en retard ne soit jamais prise
    /// pour celle de la demande suivante.
    static let softwareIDs: ClosedRange<UInt8> = 0x09...0x0E

    // MARK: Demandes

    /// Envoie une demande à une fonction et attend sa réponse.
    func request(_ feature: HIDPP.Feature, _ function: UInt8, _ params: [UInt8] = []) async throws -> HIDPP.Message {
        let index = try await featureIndex(feature)
        return try await raw(featureIndex: index, function: function, params: params)
    }

    /// Envoie sans attendre de réponse (changement d'appareil: la souris s'en va aussitôt).
    func post(_ feature: HIDPP.Feature, _ function: UInt8, _ params: [UInt8] = []) async throws {
        let index = try await featureIndex(feature)
        let message = HIDPP.Message(device: self.index, featureIndex: index, function: function, params: params)
        guard link.send(message.bytes) else { throw LogiError.sendFailed }
    }

    func supports(_ feature: HIDPP.Feature) async -> Bool {
        (try? await featureIndex(feature)) != nil
    }

    func featureIndex(_ feature: HIDPP.Feature) async throws -> UInt8 {
        if feature == .root { return 0 }
        if let index = features[feature] { return index }
        if missing.contains(feature) { throw LogiError.unsupported(feature) }
        let reply = try await raw(featureIndex: 0, function: 0, params: [feature.rawValue.hiByte, feature.rawValue.loByte])
        let index = reply.param(0)
        guard index != 0 else {
            missing.insert(feature)
            throw LogiError.unsupported(feature)
        }
        features[feature] = index
        return index
    }

    func raw(featureIndex: UInt8, function: UInt8, params: [UInt8]) async throws -> HIDPP.Message {
        let previous = tail
        let task = Task { @MainActor () throws -> HIDPP.Message in
            _ = await previous?.value
            return try await self.exchange(featureIndex: featureIndex, function: function, params: params)
        }
        tail = Task { _ = try? await task.value }
        return try await task.value
    }

    private func exchange(featureIndex: UInt8, function: UInt8, params: [UInt8]) async throws -> HIDPP.Message {
        nextID += 1
        let id = nextID
        let ids = Self.softwareIDs
        let softwareID = ids.lowerBound + UInt8(id % ids.count)
        let message = HIDPP.Message(device: index, featureIndex: featureIndex, function: function,
                                    softwareID: softwareID, params: params)
        return try await withCheckedThrowingContinuation { continuation in
            waiting = (id, (featureIndex, message.functionByte), continuation)
            guard link.send(message.bytes) else {
                finish(id, .failure(LogiError.sendFailed))
                return
            }
            let timeout = self.timeout
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: timeout)
                self?.finish(id, .failure(LogiError.timeout))
            }
        }
    }

    private func finish(_ id: Int, _ result: Result<HIDPP.Message, Error>) {
        guard let waiting, waiting.id == id else { return }
        self.waiting = nil
        waiting.continuation.resume(with: result)
    }

    // MARK: Rapports reçus

    /// Un rapport pour cet appareil (le récepteur les trie par numéro d'appareil).
    func receive(_ message: HIDPP.Message) {
        if let waiting {
            if let error = message.error2, error.featureIndex == waiting.match.0, error.functionByte == waiting.match.1 {
                finish(waiting.id, .failure(error.code == 0 ? LogiError.notHIDPP2 : LogiError.device(error.code)))
                return
            }
            if let error = message.error1, waiting.match.0 == 0, error.subID == 0x00, error.address == waiting.match.1 {
                // Un appareil HID++ 1.0 (ou absent) répond à notre première demande par une erreur 1.0.
                finish(waiting.id, .failure(LogiError.notHIDPP2))
                return
            }
            if message.featureIndex == waiting.match.0, message.functionByte == waiting.match.1 {
                finish(waiting.id, .success(message))
                return
            }
        }
        guard message.featureIndex != 0xFF, message.featureIndex != 0x8F else { return }
        if let reprog = features[.reprogControls], message.featureIndex == reprog {
            if message.isNotification {
                if message.function == 0 { buttonsChanged(message) }
            } else if !Self.softwareIDs.contains(message.softwareID), message.function == 3 {
                otherAppSetReporting(message)
            }
        } else if let status = features[.wirelessStatus], message.featureIndex == status,
                  message.isNotification, message.function == 0 {
            // La souris se rallume ou se reconnecte: elle a oublié ses détournements.
            reconnected()
        }
    }

    private func buttonsChanged(_ message: HIDPP.Message) {
        var now: [UInt16] = []
        for i in stride(from: 0, to: 8, by: 2) {
            let cid = message.word(i)
            if cid != 0 { now.append(cid) }
        }
        let released = pressed.filter { !now.contains($0) }
        let added = now.filter { !pressed.contains($0) }
        pressed = now
        for cid in released { onButton?(self, cid, false) }
        for cid in added { onButton?(self, cid, true) }
    }

    /// Relâche tout contrôle tenu (la souris s'en va, ou le contrôle n'est plus détourné).
    private func releasePressed(_ only: Set<UInt16>? = nil) {
        let held = pressed.filter { only?.contains($0) ?? true }
        pressed.removeAll { held.contains($0) }
        for cid in held { onButton?(self, cid, false) }
    }

    /// Une autre app vient de régler un contrôle (sa réponse nous parvient aussi).
    private func otherAppSetReporting(_ message: HIDPP.Message) {
        let cid = message.word(0)
        let flags = message.param(2)
        guard flags & 0x02 != 0 else { return }
        let divertOn = flags & 0x01 != 0
        if !divertOn {
            if foreign.remove(cid) != nil { onChange?() }
            if diverted.contains(cid) {
                diverted.remove(cid)
                releasePressed([cid])
                takenBack(cid)
            }
        } else if !diverted.contains(cid), !attempted.contains(cid), !wanted.contains(cid) {
            foreign.insert(cid)
            onChange?()
        }
    }

    private func takenBack(_ cid: UInt16) {
        let now = Date()
        var times = (takeBacks[cid] ?? []).filter { now.timeIntervalSince($0) < 10 }
        times.append(now)
        takeBacks[cid] = times
        if times.count >= 3 {
            contended.insert(cid)
            attempted.remove(cid)
            onContention?(self, cid)
            onChange?()
        } else {
            Task { await self.apply() }
        }
    }

    // MARK: Démarrage et détournements

    /// Lit le nom et les contrôles, puis détourne ceux qui sont voulus.
    func start() async throws {
        let reply = try await raw(featureIndex: 0, function: 1, params: [0, 0, 0x5A])
        guard reply.param(0) >= 2 else { throw LogiError.notHIDPP2 }
        isOnline = true
        if let name = try? await readName(), !name.isEmpty { self.name = name }
        controls = try await readControls()
        for control in divertable {
            if let reporting = try? await request(.reprogControls, 2, [control.cid.hiByte, control.cid.loByte]) {
                let flags = reporting.param(2)
                let remap = reporting.word(3)
                if flags & 0x01 != 0 {
                    // Un détournement temporaire laissé par canif (plantage) se reprend; celui d'une
                    // autre app reste à elle.
                    if LogiDivertMemory.contains(productID, control.cid) {
                        diverted.insert(control.cid)
                    } else {
                        foreign.insert(control.cid)
                    }
                }
                // Détournement permanent ou nouvelle fonction: le réglage d'une autre app.
                if flags & 0x04 != 0 || (remap != 0 && remap != control.cid) { foreign.insert(control.cid) }
            }
        }
        _ = try? await featureIndex(.wirelessStatus)
        isReady = true
        await apply()
        onChange?()
    }

    private func readName() async throws -> String {
        let count = Int(try await request(.deviceName, 0).param(0))
        var bytes: [UInt8] = []
        while bytes.count < count {
            let part = try await request(.deviceName, 1, [UInt8(bytes.count)]).params
            let take = min(part.count, count - bytes.count)
            guard take > 0 else { break }
            bytes += part.prefix(take)
        }
        return String(decoding: bytes.filter { $0 != 0 }, as: UTF8.self)
    }

    private func readControls() async throws -> [LogiControl] {
        let count = Int(try await request(.reprogControls, 0).param(0))
        var list: [LogiControl] = []
        for i in 0..<count {
            let info = try await request(.reprogControls, 1, [UInt8(i)])
            list.append(LogiControl(cid: info.word(0), taskID: info.word(2), flags: info.param(4)))
        }
        return list
    }

    /// Les contrôles à détourner (liaisons, touches de défilement, enregistrement). Un changement
    /// réarme les contrôles disputés: canif réessaie de les prendre.
    func want(_ cids: Set<UInt16>) async {
        if cids != wanted {
            contended = []
            takeBacks = [:]
        }
        wanted = cids
        guard isReady else { return }
        await apply()
    }

    /// Ce qui reste à faire: un contrôle à détourner, sinon un contrôle à rendre.
    private func nextChange() -> (cid: UInt16, on: Bool)? {
        let possible = Set(divertable.map(\.cid))
        let target = wanted.intersection(possible).subtracting(contended).subtracting([0x0050, 0x0051])
        if let cid = target.subtracting(diverted).min() { return (cid, true) }
        if let cid = diverted.subtracting(target).min() { return (cid, false) }
        return nil
    }

    /// Met les détournements de l'appareil d'accord avec ce qui est voulu. Un seul passage à la
    /// fois: un appel pendant un passage le fait recommencer, ce qui est voulu étant relu après
    /// chaque réponse. Un échec est réessayé un peu plus tard (trois fois).
    func apply() async {
        dirty = true
        guard !applying else { return }
        applying = true
        var failed = false
        while dirty, !failed {
            dirty = false
            while isReady, isOnline, let change = nextChange() {
                let generation = self.generation
                if change.on { attempted.insert(change.cid) }
                do {
                    _ = try await request(.reprogControls, 3,
                                          [change.cid.hiByte, change.cid.loByte, change.on ? 0x03 : 0x02, 0, 0])
                } catch {
                    failed = true
                    break
                }
                guard generation == self.generation else { dirty = true; break }
                failures = 0
                if change.on {
                    diverted.insert(change.cid)
                } else {
                    diverted.remove(change.cid)
                    attempted.remove(change.cid)
                    releasePressed([change.cid])
                }
            }
        }
        applying = false
        onChange?()
        if failed, failures < 3 {
            failures += 1
            let delay = retryDelay
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: delay)
                await self?.apply()
            }
        }
    }

    /// Rend tous les contrôles sans attendre (canif s'arrête ou quitte), y compris ceux dont le
    /// détournement est parti sans réponse. Les contrôles tenus sont relâchés.
    func releaseAllNow() {
        generation += 1
        releasePressed()
        let toRelease = diverted.union(attempted)
        if isOnline, let reprog = features[.reprogControls] {
            for cid in toRelease.sorted() {
                let message = HIDPP.Message(device: index, featureIndex: reprog, function: 3,
                                            params: [cid.hiByte, cid.loByte, 0x02, 0, 0])
                link.send(message.bytes)
            }
        }
        attempted = []
        diverted = []
        wanted = []
        isReady = false
    }

    /// La souris revient (réveil, reconnexion): ses détournements sont à refaire.
    func reconnected() {
        generation += 1
        releasePressed()
        isOnline = true
        failures = 0
        diverted = []
        Task { await self.apply() }
    }

    /// La souris s'éteint ou s'éloigne du récepteur.
    func wentOffline() {
        generation += 1
        isOnline = false
        releasePressed()
        diverted = []
        onChange?()
    }
}
