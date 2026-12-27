/// The three devices that each get a row in the panel.
/// The raw value is part of the key their choice is saved under.
enum BluetoothKind: String, CaseIterable, Identifiable, Sendable {
    case keyboard, mouse, headphones

    var id: Self { self }

    var title: String {
        switch self {
        case .keyboard: "Keyboard"
        case .mouse: "Mouse"
        case .headphones: "Headphones"
        }
    }

    var symbol: String {
        switch self {
        case .keyboard: "keyboard"
        case .mouse: "computermouse"
        case .headphones: "headphones"
        }
    }

    /// Reads the standard Bluetooth class of a device. Low-energy devices don't report one,
    /// so an empty result means "not known", not "none of these".
    static func kinds(majorClass: UInt32, minorClass: UInt32) -> Set<BluetoothKind> {
        switch majorClass {
        case 4: return [.headphones] // audio
        case 5: // peripheral, with one bit each for keyboard and pointing device
            var kinds: Set<BluetoothKind> = []
            if minorClass & 0x10 != 0 { kinds.insert(.keyboard) }
            if minorClass & 0x20 != 0 { kinds.insert(.mouse) }
            return kinds
        default: return []
        }
    }
}

/// A device paired with this Mac.
struct BluetoothDevice: Identifiable, Equatable, Sendable {
    /// Its Bluetooth address, like `a1-b2-c3-d4-e5-f6`.
    let id: String
    let name: String
    var kinds: Set<BluetoothKind> = []
    var isConnected = false
}
