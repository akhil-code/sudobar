import CoreBluetooth
@preconcurrency import IOBluetooth

enum BluetoothAccess {
    case notAsked, denied, allowed
}

enum BluetoothError: LocalizedError {
    case off, notPaired, outOfReach, stillConnected

    var errorDescription: String? {
        switch self {
        case .off: "Bluetooth is off."
        case .notPaired: "It is no longer paired with this Mac."
        case .outOfReach: "Check that it is on, nearby and not in use by another device."
        case .stillConnected: "It is still connected. Try again, or turn it off."
        }
    }
}

@MainActor
protocol BluetoothService {
    var access: BluetoothAccess { get }
    /// Makes macOS ask for Bluetooth access.
    func requestAccess()
    /// Only call this with access: otherwise macOS asks for it.
    func pairedDevices() -> [BluetoothDevice]
    /// Returns once connected. Call it once at a time for each device.
    func connect(_ id: BluetoothDevice.ID) async throws
    /// Returns once disconnected. The device stays paired.
    func disconnect(_ id: BluetoothDevice.ID) async throws
}

/// Lists devices with IOBluetooth, which knows every device paired with this Mac.
///
/// Connecting takes two APIs. IOBluetooth connects classic devices, such as AirPods and Magic
/// Keyboard, but times out on low-energy ones, such as many mice. CoreBluetooth connects those.
@MainActor
final class SystemBluetoothService: NSObject, BluetoothService {
    private struct Attempt {
        let continuation: CheckedContinuation<Void, any Error>
        let timeout: Task<Void, Never>
        /// Kept so they stay alive while connecting.
        var device: IOBluetoothDevice?
        var peripheral: CBPeripheral?
    }

    private static let timeLimit = Duration.seconds(15)

    private var central: CBCentralManager?
    private var attempts: [BluetoothDevice.ID: Attempt] = [:]
    /// Low-energy devices this app connected. Letting go of one could drop its connection.
    private var connected: [UUID: CBPeripheral] = [:]

    var access: BluetoothAccess {
        switch CBManager.authorization {
        case .allowedAlways: .allowed
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    func requestAccess() {
        if central == nil { central = CBCentralManager(delegate: self, queue: .main) }
    }

    func pairedDevices() -> [BluetoothDevice] {
        systemDevices().compactMap { device in
            guard let id = device.addressString else { return nil }
            return BluetoothDevice(
                id: id,
                name: device.name ?? id,
                kinds: BluetoothKind.kinds(majorClass: device.deviceClassMajor, minorClass: device.deviceClassMinor),
                isConnected: device.isConnected()
            )
        }
    }

    func connect(_ id: BluetoothDevice.ID) async throws {
        requestAccess()
        try await withCheckedThrowingContinuation { continuation in
            let timeout = Task { [weak self] in
                try? await Task.sleep(for: Self.timeLimit)
                if !Task.isCancelled { self?.finish(id, .failure(BluetoothError.outOfReach)) }
            }
            attempts[id] = Attempt(continuation: continuation, timeout: timeout)
            // A new manager reports its state a moment later, which then starts the attempt.
            if let central, central.state != .unknown { start(id) }
        }
    }

    func disconnect(_ id: BluetoothDevice.ID) async throws {
        guard let device = systemDevices().first(where: { $0.addressString == id }) else {
            throw BluetoothError.notPaired
        }
        guard device.isConnected() else { return }
        if let uuid = lowEnergyID(of: device) {
            try await disconnectLowEnergy(id, uuid)
        } else {
            _ = device.closeConnection()
        }
        // Neither call says when it is done, so check the connection itself for up to 5 seconds.
        for _ in 0..<50 {
            if !device.isConnected() { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw BluetoothError.stillConnected
    }

    /// macOS itself keeps keyboards and mice connected, so ending only this app's use of the
    /// device isn't enough. The forced call isn't documented, so check that it exists. It is
    /// ignored unless this app is connected to the device too.
    private func disconnectLowEnergy(_ id: BluetoothDevice.ID, _ uuid: UUID) async throws {
        if connected[uuid] == nil { try await connect(id) }
        guard let central, let peripheral = connected.removeValue(forKey: uuid) else { return }
        let selector = NSSelectorFromString("cancelPeripheralConnection:force:")
        guard central.responds(to: selector) else { return central.cancelPeripheralConnection(peripheral) }
        typealias Cancel = @convention(c) (CBCentralManager, Selector, CBPeripheral, Bool) -> Void
        unsafeBitCast(central.method(for: selector), to: Cancel.self)(central, selector, peripheral, true)
    }

    private func start(_ id: BluetoothDevice.ID) {
        guard let central, central.state == .poweredOn else { return finish(id, .failure(BluetoothError.off)) }
        guard let device = systemDevices().first(where: { $0.addressString == id }) else {
            return finish(id, .failure(BluetoothError.notPaired))
        }
        if let uuid = lowEnergyID(of: device) {
            guard let peripheral = central.retrievePeripherals(withIdentifiers: [uuid]).first else {
                return finish(id, .failure(BluetoothError.notPaired))
            }
            attempts[id]?.peripheral = peripheral
            // Succeeds at once if macOS is already connected to it.
            central.connect(peripheral)
        } else if device.isConnected() {
            finish(id, .success(()))
        } else {
            attempts[id]?.device = device
            // Calls `connectionComplete` when done.
            if device.openConnection(self) != kIOReturnSuccess {
                finish(id, .failure(BluetoothError.outOfReach))
            }
        }
    }

    private func finish(_ id: BluetoothDevice.ID, _ result: Result<Void, any Error>) {
        guard let attempt = attempts.removeValue(forKey: id) else { return }
        attempt.timeout.cancel()
        if let peripheral = attempt.peripheral {
            switch result {
            case .success: connected[peripheral.identifier] = peripheral
            // Without this, macOS keeps trying for as long as the app runs.
            case .failure: central?.cancelPeripheralConnection(peripheral)
            }
        }
        attempt.continuation.resume(with: result)
    }

    private func finish(_ peripheral: CBPeripheral, _ result: Result<Void, any Error>) {
        guard let id = attempts.first(where: { $0.value.peripheral?.identifier == peripheral.identifier })?.key
        else { return }
        finish(id, result)
    }

    private func systemDevices() -> [IOBluetoothDevice] {
        IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
    }

    /// CoreBluetooth's name for a low-energy device, or `nil` for a classic one. IOBluetooth
    /// knows it but doesn't document it, so check that it exists.
    private func lowEnergyID(of device: IOBluetoothDevice) -> UUID? {
        guard device.responds(to: NSSelectorFromString("peripheral")) else { return nil }
        return (device.value(forKey: "peripheral") as? CBPeripheral)?.identifier
    }
}

extension SystemBluetoothService: @preconcurrency CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central.state != .unknown, central.state != .resetting else { return }
        for id in Array(attempts.keys) { start(id) }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        finish(peripheral, .success(()))
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: (any Error)?) {
        finish(peripheral, .failure(BluetoothError.outOfReach))
    }

    func centralManager(
        _ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: (any Error)?
    ) {
        connected[peripheral.identifier] = nil
    }
}

extension SystemBluetoothService: @preconcurrency IOBluetoothDeviceAsyncCallbacks {
    func connectionComplete(_ device: IOBluetoothDevice!, status: IOReturn) {
        guard let id = device?.addressString else { return }
        finish(id, status == kIOReturnSuccess ? .success(()) : .failure(BluetoothError.outOfReach))
    }

    func remoteNameRequestComplete(_ device: IOBluetoothDevice!, status: IOReturn) {}
    func sdpQueryComplete(_ device: IOBluetoothDevice!, status: IOReturn) {}
}
