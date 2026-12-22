import CoreAudio
import Foundation

/// Une sortie audio Bluetooth connectée au Mac.
public struct BluetoothOutput: Equatable, Sendable {
    public let name: String
    /// Le symbole des écouteurs d'Apple; nil pour un autre appareil.
    public let symbol: String?
}

/// Ce qui vient de se connecter, d'une lecture de la liste à la suivante.
struct BluetoothArrivals {
    /// macOS retire et remet parfois un appareil en changeant de mode (micro, écoute).
    static let grace = 5.0
    private var lastSeen: [String: Date]?

    /// La première lecture ne signale rien: ces appareils étaient déjà là.
    mutating func update(_ outputs: [BluetoothOutput], at now: Date = Date()) -> [BluetoothOutput] {
        let known = lastSeen
        var seen = (known ?? [:]).filter { now.timeIntervalSince($0.value) < Self.grace }
        let present = Set(previous)
        let new = outputs.filter { !present.contains($0.name) && seen[$0.name] == nil }
        // Un appareil qui part à l'instant était encore là: son absence compte à partir de maintenant.
        for name in previous { seen[name] = now }
        for output in outputs { seen[output.name] = now }
        previous = outputs.map(\.name)
        lastSeen = seen
        return known == nil ? [] : new
    }

    private var previous: [String] = []
}

/// Annonce les écouteurs et enceintes Bluetooth qui se connectent au Mac. Un boîtier ouvert ou un
/// écouteur sorti sans connexion n'entrent pas dans cette liste; aucune permission n'est demandée.
@MainActor
public final class BluetoothAudio {
    public var onConnection: ((BluetoothOutput) -> Void)?
    private var arrivals = BluetoothArrivals()
    private var listener: AudioObjectPropertyListenerBlock?
    private var address = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)

    public init() {}

    public func start() {
        guard listener == nil else { return }
        arrivals = BluetoothArrivals()
        check()
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in MainActor.assumeIsolated { self?.check() } }
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, block)
        listener = block
    }

    public func stop() {
        guard let listener else { return }
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listener)
        self.listener = nil
    }

    private func check() {
        for output in arrivals.update(AudioOutput.bluetoothOutputs) { onConnection?(output) }
    }
}
