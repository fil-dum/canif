import CoreAudio
import Foundation

/// La sortie audio du Mac: volume, sourdine, et l'appareil (pour son symbole).
@MainActor
public enum AudioOutput {
    public struct State: Equatable {
        public var volume: Float
        public var isMuted: Bool
        public var symbol: String?
    }

    public static var device: AudioObjectID? {
        let id: AudioObjectID? = read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        return id == kAudioObjectUnknown ? nil : id
    }

    /// Nil quand la sortie n'a pas de volume réglable par macOS (écran HDMI, par exemple).
    public static var volume: Float? {
        get {
            guard let device, isSettable(device, volumeSelector) else { return nil }
            return read(device, volumeSelector, kAudioObjectPropertyScopeOutput)
        }
        set {
            guard let device, let newValue else { return }
            write(device, volumeSelector, min(1, max(0, newValue)))
        }
    }

    public static var isMuted: Bool {
        get {
            guard let device else { return false }
            return (read(device, kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput) as UInt32?) == 1
        }
        set {
            guard let device else { return }
            write(device, kAudioDevicePropertyMute, UInt32(newValue ? 1 : 0))
        }
    }

    /// Le symbole propre à l'appareil de sortie (AirPods et autres écouteurs d'Apple); nil pour
    /// une sortie ordinaire, qui prend le haut-parleur.
    public static var deviceSymbol: String? {
        guard let device else { return nil }
        let transport: UInt32? = read(device, kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal)
        guard transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE else { return nil }
        return AppleHeadphones.symbol(
            productID: string(device, kAudioDevicePropertyModelUID).flatMap(AppleHeadphones.productID(modelUID:)),
            name: string(device, kAudioObjectPropertyName) ?? "")
    }

    /// Le symbole de la sortie, toujours présent: pour le bouton du panneau Musique.
    public static var outputSymbol: String {
        if let deviceSymbol { return deviceSymbol }
        guard let device else { return "speaker.wave.2" }
        switch read(device, kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal) as UInt32? {
        case kAudioDeviceTransportTypeBuiltIn: return "laptopcomputer"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort, kAudioDeviceTransportTypeThunderbolt: return "display"
        case kAudioDeviceTransportTypeAirPlay: return "airplay.audio"
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "headphones"
        default: return "hifispeaker"
        }
    }

    /// Les sorties Bluetooth présentes: un appareil n'y est que pendant qu'il est connecté au Mac.
    static var bluetoothOutputs: [BluetoothOutput] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var devices = address(kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &devices, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &devices, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            let transport: UInt32? = read(id, kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal)
            guard transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE,
                  let name = string(id, kAudioObjectPropertyName) else { return nil }
            // Les écouteurs ont aussi un micro, annoncé à part.
            var streams = address(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput)
            var bytes: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &bytes) == noErr, bytes > 0 else { return nil }
            return BluetoothOutput(name: name, symbol: AppleHeadphones.symbol(
                productID: string(id, kAudioDevicePropertyModelUID).flatMap(AppleHeadphones.productID(modelUID:)), name: name))
        }
    }

    // MARK: CoreAudio

    private static let volumeSelector = AudioObjectPropertySelector(0x766D_7663)  // 'vmvc', volume principal virtuel

    private static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func read<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> T? {
        var address = address(selector, scope)
        guard AudioObjectHasProperty(object, &address) else { return nil }
        var size = UInt32(MemoryLayout<T>.size)
        return withUnsafeTemporaryAllocation(of: T.self, capacity: 1) { buffer in
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, buffer.baseAddress!) == noErr ? buffer[0] : nil
        }
    }

    private static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        let value: Unmanaged<CFString>? = read(object, selector, kAudioObjectPropertyScopeGlobal)
        return value?.takeRetainedValue() as String?
    }

    private static func write<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ value: T) {
        var address = address(selector, kAudioObjectPropertyScopeOutput), value = value
        AudioObjectSetPropertyData(object, &address, 0, nil, UInt32(MemoryLayout<T>.size), &value)
    }

    private static func isSettable(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> Bool {
        var address = address(selector, kAudioObjectPropertyScopeOutput), settable: DarwinBoolean = false
        return AudioObjectHasProperty(object, &address)
            && AudioObjectIsPropertySettable(object, &address, &settable) == noErr && settable.boolValue
    }
}

/// Les symboles du système pour les écouteurs d'Apple et de Beats.
public enum AppleHeadphones {
    /// CoreAudio décrit un appareil Bluetooth par « 2014 4c »: produit, puis fabricant (4c: Apple).
    public static func productID(modelUID: String) -> Int? {
        let parts = modelUID.split(separator: " ")
        guard parts.count == 2, parts[1].lowercased() == "4c" else { return nil }
        return Int(parts[0], radix: 16)
    }

    /// Le modèle décide; le nom sert quand le modèle est inconnu (appareil plus récent).
    public static func symbol(productID: Int?, name: String) -> String? {
        switch productID {
        case 0x2002, 0x200F: return "airpods"
        case 0x2013: return "airpods.gen3"
        case 0x2019, 0x201B: return "airpods.gen4"
        case 0x200E, 0x2014, 0x2024, 0x2027: return "airpods.pro"
        case 0x200A, 0x201F: return "airpods.max"
        default: break
        }
        let name = name.lowercased()
        if name.contains("airpods max") { return "airpods.max" }
        if name.contains("airpods pro") { return "airpods.pro" }
        if name.contains("airpods") { return "airpods" }
        if name.contains("beats") { return "beats.headphones" }
        return nil
    }
}
