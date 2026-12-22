import Foundation

/// Un mode Concentration de macOS.
public struct FocusMode: Equatable, Sendable {
    public var id: String
    public var symbol: String
    /// Nom d'une couleur du système (« systemTealColor »).
    public var color: String

    public init(id: String, symbol: String, color: String) {
        self.id = id
        self.symbol = symbol
        self.color = color
    }
}

/// Un changement de mode, tel que macOS l'écrit dans son journal. Aucune API publique ne le donne à
/// un programme ordinaire, et les fichiers de macOS exigeraient l'Accès complet au disque; le journal,
/// lui, se lit sans permission.
enum FocusLog {
    static let predicate = #"process == "donotdisturbd" AND eventMessage BEGINSWITH "Did receive state update""#

    /// Ce que dit une ligne du journal (JSON): le mode actif, nil s'il n'y en a plus, et celui
    /// d'avant. macOS coupe ses longs messages, et l'ancien mode, à la fin, y manque souvent.
    struct Change: Equatable {
        enum Before: Equatable { case nothing, mode(FocusMode), unknown }
        var after: FocusMode?
        var before: Before
    }

    /// Nil si la ligne parle d'autre chose.
    static func change(_ line: Data) -> Change? {
        guard let entry = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              let message = entry["eventMessage"] as? String, let state = message.range(of: "; state: ")
        else { return nil }
        let previous = message.range(of: "; previousState: ", range: state.upperBound..<message.endIndex)
        let now = message[state.upperBound..<(previous?.lowerBound ?? message.endIndex)], after = mode(now)
        // Ni un mode ni « aucun »: une forme que canif ne connaît pas.
        guard after != nil || now.contains(none) else { return nil }
        let past = previous.map { message[$0.upperBound...] } ?? ""
        return Change(after: after, before: mode(past).map { .mode($0) } ?? (past.contains(none) ? .nothing : .unknown))
    }

    private static let none = "activeModeConfiguration: (null)"

    private static func mode(_ state: Substring) -> FocusMode? {
        func field(_ name: String) -> String? {
            guard let start = state.range(of: " \(name): ")?.upperBound,
                  let end = state[start...].firstIndex(where: { $0 == ";" || $0 == ">" })
            else { return nil }
            let value = String(state[start..<end])
            return value == "(null)" ? nil : value
        }
        guard let id = field("modeIdentifier") ?? field("activeModeIdentifier") else { return nil }
        return FocusMode(id: id, symbol: field("symbolImageName") ?? "moon.fill", color: field("tintColorName") ?? "systemIndigoColor")
    }
}

/// Prévient quand un mode Concentration s'active ou se désactive.
@MainActor
public final class FocusMonitor {
    /// Le mode, et s'il est actif.
    public var onChange: ((FocusMode, Bool) -> Void)?

    private let predicate: String
    private var reader: Process?
    private var isWanted = false
    private var rest = Data()
    /// Le dernier mode vu; nil si aucun, ou si on n'en a pas encore vu.
    private var current: FocusMode?

    public convenience init() { self.init(predicate: FocusLog.predicate) }
    init(predicate: String) { self.predicate = predicate }

    public func start() {
        isWanted = true
        guard reader == nil else { return }
        let reader = Process(), pipe = Pipe()
        reader.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        reader.arguments = ["stream", "--style", "ndjson", "--predicate", predicate]
        reader.standardOutput = pipe
        reader.standardError = FileHandle.nullDevice
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            // Vide: le lecteur s'est arrêté.
            if data.isEmpty { handle.readabilityHandler = nil }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.receive(data, from: handle) } }
        }
        rest = Data()
        current = nil
        self.reader = reader
        do { try reader.run() } catch { self.reader = nil }
    }

    public func stop() {
        isWanted = false
        let reader = reader
        self.reader = nil
        reader?.terminate()
    }

    private func receive(_ data: Data, from handle: FileHandle) {
        guard let reader, (reader.standardOutput as? Pipe)?.fileHandleForReading === handle else { return }
        guard !data.isEmpty else {
            // Arrêté sans qu'on le demande: on le relance, sans insister s'il est refusé.
            self.reader = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
                MainActor.assumeIsolated { if self?.isWanted == true { self?.start() } }
            }
            return
        }
        rest.append(data)
        while let end = rest.firstIndex(of: 0x0A) {
            read(Data(rest[rest.startIndex..<end]))
            rest = Data(rest[(end + 1)...])
        }
    }

    func read(_ line: Data) {
        guard let change = FocusLog.change(line) else { return }
        let last = current
        current = change.after
        if let mode = change.after {
            // Un rappel du même mode ne s'annonce pas; dans le doute non plus.
            let isNew = switch change.before {
            case .nothing: last == nil
            case .mode(let before): before.id != mode.id && last?.id != mode.id
            case .unknown: last != nil && last?.id != mode.id
            }
            if isNew { onChange?(mode, true) }
        } else if let last {
            onChange?(last, false)
        } else if case .mode(let before) = change.before {
            onChange?(before, false)
        }
    }
}
