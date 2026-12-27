import Foundation
import Observation

@MainActor
@Observable
final class BluetoothModel {
    struct Choice: Identifiable, Equatable {
        let id: BluetoothDevice.ID
        let title: String
    }

    enum Status {
        case notChosen, disconnected, connecting, connected, disconnecting
    }

    private(set) var access: BluetoothAccess
    private(set) var devices: [BluetoothDevice] = []
    private(set) var saved: [BluetoothKind: SavedBluetoothDevice] = [:]
    private(set) var errorMessage: String?
    /// Devices that are connecting or disconnecting.
    private var inProgress: [BluetoothDevice.ID: Status] = [:]

    private let service: any BluetoothService
    private let store: any BluetoothStore
    private let sleep: @Sendable (Duration) async throws -> Void
    @ObservationIgnored private var updates: Task<Void, Never>?

    init(
        service: any BluetoothService,
        store: any BluetoothStore,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.service = service
        self.store = store
        self.sleep = sleep
        access = service.access
        for kind in BluetoothKind.allCases { saved[kind] = store.load(kind) }
        refresh()
    }

    /// Checks every 2 seconds while the panel is open, as devices come and go on their own.
    func setUpdating(_ updating: Bool) {
        guard updating != (updates != nil) else { return }
        updates?.cancel()
        updates = nil
        guard updating else { return }
        updates = Task { [weak self, sleep] in
            while !Task.isCancelled {
                self?.refresh()
                do { try await sleep(.seconds(2)) } catch { return }
            }
        }
    }

    func refresh() {
        access = service.access
        let current = access == .allowed ? service.pairedDevices() : []
        if current != devices { devices = current }
    }

    func requestAccess() {
        service.requestAccess()
    }

    func status(of kind: BluetoothKind) -> Status {
        guard let id = saved[kind]?.id else { return .notChosen }
        if let status = inProgress[id] { return status }
        return devices.contains { $0.id == id && $0.isConnected } ? .connected : .disconnected
    }

    /// Devices known to be of this kind, then those that could be: low-energy devices don't say
    /// what they are. Connected devices come first.
    func choices(for kind: BluetoothKind) -> (matching: [Choice], other: [Choice]) {
        let sorted = devices.sorted {
            if $0.isConnected != $1.isConnected { return $0.isConnected }
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
        var matching = sorted.filter { $0.kinds.contains(kind) }.map(choice)
        let other = sorted.filter(\.kinds.isEmpty).map(choice)
        // A saved device stays visible after it is unpaired.
        if let device = saved[kind], !(matching + other).contains(where: { $0.id == device.id }) {
            matching.insert(Choice(id: device.id, title: device.name), at: 0)
        }
        return (matching, other)
    }

    func choose(_ id: BluetoothDevice.ID, for kind: BluetoothKind) {
        guard let device = devices.first(where: { $0.id == id }) else { return }
        let choice = SavedBluetoothDevice(id: id, name: device.name)
        saved[kind] = choice
        store.save(choice, for: kind)
        errorMessage = nil
    }

    func connect(_ kind: BluetoothKind) async {
        await change(kind, to: .connecting, failure: "Couldn't connect to", service.connect)
    }

    func disconnect(_ kind: BluetoothKind) async {
        await change(kind, to: .disconnecting, failure: "Couldn't disconnect", service.disconnect)
    }

    private func change(
        _ kind: BluetoothKind, to status: Status, failure: String,
        _ action: (BluetoothDevice.ID) async throws -> Void
    ) async {
        guard let device = saved[kind], inProgress[device.id] == nil else { return }
        inProgress[device.id] = status
        errorMessage = nil
        do {
            try await action(device.id)
        } catch {
            errorMessage = "\(failure) \(device.name). \(error.localizedDescription)"
        }
        inProgress[device.id] = nil
        refresh()
    }

    /// Adds the end of the address when two devices have the same name. A mouse that switches
    /// between computers can be paired once for each of its channels.
    private func choice(_ device: BluetoothDevice) -> Choice {
        let isUnique = devices.count { $0.name == device.name } == 1
        return Choice(id: device.id, title: isUnique ? device.name : "\(device.name) (\(device.id.suffix(5)))")
    }
}
