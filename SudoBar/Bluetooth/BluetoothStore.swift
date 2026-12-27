import Foundation

/// The device chosen for a row. The name is kept to show it even if it is no longer paired.
struct SavedBluetoothDevice: Equatable {
    let id: BluetoothDevice.ID
    let name: String
}

@MainActor
protocol BluetoothStore {
    func load(_ kind: BluetoothKind) -> SavedBluetoothDevice?
    func save(_ device: SavedBluetoothDevice, for kind: BluetoothKind)
}

/// Keeps the choices in the app's preferences on this Mac.
struct SystemBluetoothStore: BluetoothStore {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func load(_ kind: BluetoothKind) -> SavedBluetoothDevice? {
        guard let saved = defaults.dictionary(forKey: key(kind)) as? [String: String],
              let id = saved["id"], let name = saved["name"] else { return nil }
        return SavedBluetoothDevice(id: id, name: name)
    }

    func save(_ device: SavedBluetoothDevice, for kind: BluetoothKind) {
        defaults.set(["id": device.id, "name": device.name], forKey: key(kind))
    }

    private func key(_ kind: BluetoothKind) -> String { "bluetoothDevice.\(kind.rawValue)" }
}
