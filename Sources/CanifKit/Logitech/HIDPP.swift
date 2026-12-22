import Foundation

/// Le protocole HID++ de Logitech (versions 1.0 et 2.0), tel que Logitech le décrit publiquement.
/// Un message: identifiant de rapport, numéro d'appareil, index de fonction (« feature »),
/// fonction et identifiant logiciel, puis les paramètres.
public enum HIDPP {
    /// Rapports courts (7 octets), longs (20) et très longs (64).
    public static let shortReport: UInt8 = 0x10
    public static let longReport: UInt8 = 0x11
    public static let veryLongReport: UInt8 = 0x12

    public static func length(ofReport id: UInt8) -> Int? {
        switch id {
        case shortReport: 7
        case longReport: 20
        case veryLongReport: 64
        default: nil
        }
    }

    /// Appareil branché directement (Bluetooth, câble): numéro 0xFF. Derrière un récepteur: 1 à 6.
    public static let directDevice: UInt8 = 0xFF

    /// Notre identifiant logiciel, dans les 4 bits bas de l'octet de fonction. Une notification de
    /// l'appareil porte 0; une réponse porte celui de la demande.
    public static let softwareID: UInt8 = 0x0A

    /// Fonctions (« features ») de HID++ 2.0 dont canif se sert.
    public enum Feature: UInt16, CaseIterable, Sendable {
        case root = 0x0000
        case featureSet = 0x0001
        case deviceName = 0x0005
        case changeHost = 0x1814
        case wirelessStatus = 0x1D4B
        case reprogControls = 0x1B04
        case smartShift = 0x2110
        case smartShiftEnhanced = 0x2111
        case hiResWheel = 0x2121
        case thumbWheel = 0x2150
        case adjustableDPI = 0x2201
        case pointerSpeed = 0x2205
    }

    /// Un message HID++ reçu ou à envoyer.
    public struct Message: Equatable, Sendable {
        public var report: UInt8
        public var device: UInt8
        /// Index de la fonction sur l'appareil (HID++ 2.0), ou sous-identifiant (HID++ 1.0).
        public var featureIndex: UInt8
        /// Octet de fonction: numéro de fonction (4 bits hauts) et identifiant logiciel (4 bits bas).
        public var functionByte: UInt8
        public var params: [UInt8]

        public init(report: UInt8 = HIDPP.longReport, device: UInt8, featureIndex: UInt8,
                    function: UInt8, softwareID: UInt8 = HIDPP.softwareID, params: [UInt8] = []) {
            self.report = report
            self.device = device
            self.featureIndex = featureIndex
            self.functionByte = (function << 4) | (softwareID & 0x0F)
            self.params = params
        }

        public init?(bytes: [UInt8]) {
            guard bytes.count >= 4, let length = HIDPP.length(ofReport: bytes[0]) else { return nil }
            report = bytes[0]
            device = bytes[1]
            featureIndex = bytes[2]
            functionByte = bytes[3]
            params = Array(bytes.dropFirst(4).prefix(length - 4))
        }

        public var function: UInt8 { functionByte >> 4 }
        public var softwareID: UInt8 { functionByte & 0x0F }
        public var isNotification: Bool { softwareID == 0 }

        /// Les octets à envoyer, complétés de zéros à la taille du rapport.
        public var bytes: [UInt8] {
            let length = HIDPP.length(ofReport: report) ?? 20
            var out = [report, device, featureIndex, functionByte] + params
            if out.count < length { out += Array(repeating: 0, count: length - out.count) }
            return Array(out.prefix(length))
        }

        public func param(_ i: Int) -> UInt8 { i < params.count ? params[i] : 0 }
        public func word(_ i: Int) -> UInt16 { UInt16(param(i)) << 8 | UInt16(param(i + 1)) }

        /// Erreur HID++ 2.0: index 0xFF, puis l'index et la fonction de la demande, puis le code.
        public var error2: (featureIndex: UInt8, functionByte: UInt8, code: UInt8)? {
            guard featureIndex == 0xFF else { return nil }
            return (functionByte, param(0), param(1))
        }

        /// Erreur HID++ 1.0: sous-identifiant 0x8F, puis le sous-identifiant et l'adresse de la demande.
        public var error1: (subID: UInt8, address: UInt8, code: UInt8)? {
            guard featureIndex == 0x8F else { return nil }
            return (functionByte, param(0), param(1))
        }
    }
}

extension UInt16 {
    var hiByte: UInt8 { UInt8(self >> 8) }
    var loByte: UInt8 { UInt8(self & 0xFF) }
}
