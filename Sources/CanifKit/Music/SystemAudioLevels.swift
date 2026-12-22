import Accelerate
import CoreAudio
import Foundation

/// Écoute ce que le Mac joue pour que l'onde suive le son. Rien n'est enregistré: chaque tranche
/// donne six niveaux, puis disparaît. Exige la permission « enregistrement du son du système ».
public final class SystemAudioLevels: @unchecked Sendable {
    /// Six niveaux de 0 à 1, des graves aux aigus, environ vingt fois par seconde.
    private let onLevels: @MainActor ([CGFloat]) -> Void
    private let queue = DispatchQueue(label: "com.dumelix.canif.levels")
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var procedure: AudioDeviceIOProcID?
    private var samples: [Float] = []
    private var analyzer = LevelAnalyzer()

    public init(onLevels: @escaping @MainActor ([CGFloat]) -> Void) { self.onLevels = onLevels }

    /// Faux si macOS refuse.
    public func start() -> Bool {
        guard procedure == nil else { return true }
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        description.isPrivate = true
        description.muteBehavior = .unmuted
        guard AudioHardwareCreateProcessTap(description, &tap) == noErr else { return false }
        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "canif",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]],
            kAudioAggregateDeviceTapAutoStartKey: true,
        ]
        guard AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device) == noErr,
              AudioDeviceCreateIOProcIDWithBlock(&procedure, device, queue, { [weak self] _, input, _, _, _ in self?.read(input) }) == noErr,
              AudioDeviceStart(device, procedure) == noErr
        else {
            stop()
            return false
        }
        return true
    }

    public func stop() {
        if let procedure {
            AudioDeviceStop(device, procedure)
            AudioDeviceDestroyIOProcID(device, procedure)
        }
        if device != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(device) }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        procedure = nil
        device = AudioObjectID(kAudioObjectUnknown)
        tap = AudioObjectID(kAudioObjectUnknown)
    }

    private func read(_ input: UnsafePointer<AudioBufferList>) {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        guard let buffer = buffers.first, let data = buffer.mData else { return }
        let channels = max(1, Int(buffer.mNumberChannels))
        let values = UnsafeBufferPointer(start: data.assumingMemoryBound(to: Float.self), count: Int(buffer.mDataByteSize) / 4)
        for index in stride(from: 0, to: values.count, by: channels) { samples.append(values[index]) }
        while samples.count >= LevelAnalyzer.size {
            let levels = analyzer.levels(Array(samples.prefix(LevelAnalyzer.size)))
            samples.removeFirst(LevelAnalyzer.size)
            DispatchQueue.main.async { [onLevels] in MainActor.assumeIsolated { onLevels(levels) } }
        }
    }
}

/// Le calcul des six niveaux.
struct LevelAnalyzer {
    static let size = 2048
    /// Bornes des six bandes, en cases de la transformée (environ 23 Hz chacune à 48 kHz).
    private static let edges = [2, 6, 12, 24, 52, 120, 340]

    private let transform = try? vDSP.DiscreteFourierTransform(count: size, direction: .forward, transformType: .complexComplex, ofType: Float.self)
    private let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: size, isHalfWindow: false)
    /// Le plus fort récemment entendu: l'onde garde son ampleur à bas volume.
    private var peak: Float = 0.02
    private var last = [Float](repeating: 0, count: 6)

    mutating func levels(_ samples: [Float]) -> [CGFloat] {
        guard let transform else { return [] }
        let zeros = [Float](repeating: 0, count: Self.size)
        let (real, imaginary) = transform.transform(real: vDSP.multiply(samples, window), imaginary: zeros)
        var bands: [Float] = []
        for band in 0..<6 {
            var energy: Float = 0
            for bin in Self.edges[band]..<Self.edges[band + 1] { energy += real[bin] * real[bin] + imaginary[bin] * imaginary[bin] }
            // Les aigus portent moins d'énergie: on compense, bande par bande.
            bands.append(sqrt(energy) / Float(Self.size) * (1 + Float(band) * 0.9))
        }
        peak = max(peak * 0.995, bands.max() ?? 0, 0.0005)
        for band in 0..<6 {
            let level = pow(min(1, bands[band] / peak), 0.6)
            // Monte d'un coup, redescend doucement.
            last[band] = level > last[band] ? level : last[band] * 0.65 + level * 0.35
        }
        return last.map { CGFloat($0) }
    }
}
