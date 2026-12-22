import Foundation

/// Les actions « Logitech » de la page Boutons, exécutées sur la souris qui a reçu l'appui.
/// Chacune lit l'état de la souris, le change, et rend un court message pour l'île.
extension LogiDevice {
    public enum ActionError: Error, Equatable {
        /// La souris n'a pas la fonction demandée.
        case unsupported
    }

    /// Exécute l'action (nom de la liste: « logiDPICycleUp »…). Rend le message à afficher, ou nil.
    func perform(_ action: String) async throws -> String? {
        do {
            switch action {
            case "logiSmartShiftToggle": return try await toggleSmartShift()
            case "logiDPICycleUp": return try await cycleDPI(up: true)
            case "logiDPICycleDown": return try await cycleDPI(up: false)
            case "logiHost1": return try await switchHost(0)
            case "logiHost2": return try await switchHost(1)
            case "logiHost3": return try await switchHost(2)
            case "logiHiResScrollToggle": return try await toggleWheelMode(bit: 0x02, on: tr("Molette fine", "Fine wheel"))
            case "logiScrollInvertToggle": return try await toggleWheelMode(bit: 0x04, on: tr("Molette inversée", "Wheel reversed"))
            case "logiThumbWheelToggle": return try await toggleThumbWheel()
            case "logiPointerSpeedCycle": return try await cyclePointerSpeed()
            default: return nil
            }
        } catch LogiError.unsupported {
            throw ActionError.unsupported
        }
    }

    /// Molette en roue libre ou à crans (SmartShift; la version enrichie d'abord).
    private func toggleSmartShift() async throws -> String {
        let enhanced = await supports(.smartShiftEnhanced)
        let feature: HIDPP.Feature = enhanced ? .smartShiftEnhanced : .smartShift
        let state = try await request(feature, enhanced ? 1 : 0)
        let freeSpin = state.param(0) == 1
        let next: UInt8 = freeSpin ? 2 : 1
        _ = try await request(feature, enhanced ? 2 : 1, [next, 0, 0])
        return next == 1 ? tr("Molette en roue libre", "Free-spin wheel") : tr("Molette à crans", "Ratchet wheel")
    }

    /// Sensibilité suivante ou précédente, parmi celles que la souris accepte (on revient au début).
    private func cycleDPI(up: Bool) async throws -> String {
        let list = Self.dpiSteps(try await readDPIList())
        guard !list.isEmpty else { throw LogiError.unsupported(.adjustableDPI) }
        let current = Int(try await request(.adjustableDPI, 2, [0]).word(1))
        let next: Int
        if up {
            next = list.first { $0 > current } ?? list[0]
        } else {
            next = list.last { $0 < current } ?? list[list.count - 1]
        }
        _ = try await request(.adjustableDPI, 3, [0, UInt16(next).hiByte, UInt16(next).loByte])
        return "\(next) DPI"
    }

    /// La liste de la souris: des valeurs, ou des plages « de, pas, à » (pas marqué 0xE000).
    private func readDPIList() async throws -> [UInt16] {
        let reply = try await request(.adjustableDPI, 1, [0])
        var values: [UInt16] = []
        var i = 1
        while i + 1 < reply.params.count {
            let value = reply.word(i)
            if value == 0 { break }
            values.append(value)
            i += 2
        }
        return values
    }

    /// Ramène une liste à des paliers: les valeurs telles quelles; une plage donne les paliers
    /// usuels qu'elle contient, avec ses deux bornes.
    static func dpiSteps(_ raw: [UInt16]) -> [Int] {
        var out: [Int] = []
        var i = 0
        while i < raw.count {
            let value = raw[i]
            if value >= 0xE000, let low = out.last, i + 1 < raw.count {
                let step = Int(value & 0x1FFF)
                let high = Int(raw[i + 1])
                let usual = [400, 800, 1000, 1200, 1600, 2000, 2400, 3200, 4000, 6400, 8000]
                out += usual.filter { $0 > low && $0 < high && step > 0 && ($0 - low) % step == 0 }
                out.append(high)
                i += 2
            } else {
                out.append(Int(value))
                i += 1
            }
        }
        return Array(Set(out)).sorted()
    }

    private func switchHost(_ host: UInt8) async throws -> String? {
        let info = try await request(.changeHost, 0)
        let count = info.param(0)
        let current = info.param(1)
        guard host < count else { throw LogiError.unsupported(.changeHost) }
        guard host != current else { return nil }
        try await post(.changeHost, 1, [host])
        return tr("Souris passée à l'appareil \(host + 1)", "Mouse moved to device \(host + 1)")
    }

    /// Molette haute résolution (bit 0x02) ou sens inversé (bit 0x04).
    private func toggleWheelMode(bit: UInt8, on: String) async throws -> String {
        let mode = try await request(.hiResWheel, 1).param(0)
        let next = mode ^ bit
        _ = try await request(.hiResWheel, 2, [next])
        if next & bit != 0 { return on }
        return bit == 0x02 ? tr("Molette normale", "Normal wheel") : tr("Sens normal de la molette", "Normal wheel direction")
    }

    /// Molette du pouce: détournée, elle ne fait plus rien; rendue, elle défile de nouveau.
    private func toggleThumbWheel() async throws -> String {
        let mode = try await request(.thumbWheel, 1)
        let divert = mode.param(0) & 0x01 != 0
        let invert = mode.param(1)
        _ = try await request(.thumbWheel, 2, [divert ? 0 : 1, invert])
        return divert ? tr("Molette du pouce active", "Thumb wheel on") : tr("Molette du pouce coupée", "Thumb wheel off")
    }

    /// Vitesse du pointeur suivante, parmi cinq paliers (on revient au début).
    private func cyclePointerSpeed() async throws -> String {
        let current = Int(try await request(.pointerSpeed, 0).word(0))
        let next = Self.pointerSpeeds.first { $0 > current } ?? Self.pointerSpeeds[0]
        _ = try await request(.pointerSpeed, 1, [UInt16(next).hiByte, UInt16(next).loByte])
        let percent = next * 100 / 256
        return tr("Vitesse du pointeur \(percent) %", "Pointer speed \(percent)%")
    }

    /// 50 %, 75 %, 100 %, 125 %, 150 % (256 = vitesse normale).
    static let pointerSpeeds = [128, 192, 256, 320, 384]
}
