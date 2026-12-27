import AppKit
import SwiftUI

/// The panel shown when the menu bar icon is clicked. Each feature is its own section.
struct PanelView: View {
    let dock: DockModel
    let awake: AwakeModel
    let bluetooth: BluetoothModel
    let sound: SoundModel
    let micMeter: MicMeterModel
    let storage: StorageModel
    let stats: StatsModel
    let login: LoginItemModel
    let scratchpad: ScratchpadModel
    @State private var isPanelVisible = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(AppInfo.name)
                .font(.headline)

            DockSection(model: dock)
            AwakeSection(model: awake)
            Divider()
            BluetoothSection(model: bluetooth)
            Divider()
            SoundSection(model: sound, micMeter: micMeter)
            Divider()
            StorageSection(model: storage)
            Divider()
            StatsSection(model: stats)
            Divider()
            LoginSection(model: login)
            Divider()
            ScratchpadSection(model: scratchpad)

            HStack {
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
                    .keyboardShortcut("q")
            }
        }
        .padding(14)
        .frame(width: 320)
        .background(WindowVisibilityReader { visible in
            isPanelVisible = visible
            bluetooth.setUpdating(visible)
            stats.setMeasuring(visible)
            micMeter.setInput(visible ? sound.input.selectedID : nil)
        })
        .onChange(of: sound.input.selectedID) { _, input in
            if isPanelVisible { micMeter.setInput(input) }
        }
        .onAppear(perform: refresh)
        // The panel's window is reused, so also refresh each time it reopens.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            refresh()
        }
    }

    private func refresh() {
        dock.refresh()
        sound.refresh()
        storage.refresh()
        login.refresh()
    }
}

private struct DockSection: View {
    let model: DockModel

    var body: some View {
        SwitchRow(
            title: "Auto-hide Dock",
            symbol: "dock.rectangle",
            isOn: Binding(get: { model.isAutoHideEnabled }, set: { model.setAutoHide($0) })
        )
        .disabled(!model.isAvailable)

        if !model.isAvailable {
            ErrorText("Dock control isn't available on this version of macOS.")
        }
    }
}

private struct AwakeSection: View {
    let model: AwakeModel

    var body: some View {
        SwitchRow(
            title: "Keep screen awake",
            symbol: "sun.max",
            isOn: Binding(get: { model.isEnabled }, set: { model.setEnabled($0) })
        )
        if model.isEnabled {
            VStack(alignment: .leading, spacing: 4) {
                Picker(selection: Binding(get: { model.limit }, set: { model.setLimit($0) })) {
                    ForEach(AwakeLimit.allCases) { limit in
                        Text(limit.title).tag(limit)
                    }
                } label: {
                    IconLabel("Keep awake for", symbol: "timer")
                }
                .foregroundStyle(.secondary)
                if let endDate = model.endDate {
                    Text("Until \(endDate, format: .dateTime.hour().minute())")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.leading, IconLabel.textInset)
                }
            }
        }
        if let message = model.errorMessage {
            ErrorText(message)
        }
    }
}

private struct BluetoothSection: View {
    let model: BluetoothModel

    var body: some View {
        switch model.access {
        case .notAsked:
            Button("Enable Bluetooth devices") { model.requestAccess() }
        case .denied:
            Text("To connect your devices, allow Bluetooth access in System Settings → Privacy & Security → Bluetooth.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        case .allowed:
            VStack(spacing: 6) {
                ForEach(BluetoothKind.allCases) { kind in
                    BluetoothRow(kind: kind, model: model)
                }
            }
            if let message = model.errorMessage {
                ErrorText(message)
            }
        }
    }
}

/// An icon, a device menu and a connect or disconnect button on one line.
private struct BluetoothRow: View {
    let kind: BluetoothKind
    let model: BluetoothModel
    @Environment(\.openURL) private var openURL
    @State private var pickerID = 0

    /// The menu item that opens System Settings. It can't clash with an address.
    private static let pairNew = "pair-new"

    var body: some View {
        let choices = model.choices(for: kind)
        let status = model.status(of: kind)
        HStack(spacing: IconLabel.spacing) {
            Image(systemName: kind.symbol)
                .foregroundStyle(.secondary)
                .frame(width: IconLabel.iconWidth)
                .help(kind.title)
                .accessibilityHidden(true)
            Picker(kind.title, selection: Binding(get: { model.saved[kind]?.id }, set: choose)) {
                if status == .notChosen {
                    Text("Choose \(kind.title.lowercased())").tag(BluetoothDevice.ID?.none)
                }
                options(choices.matching)
                if !choices.other.isEmpty {
                    Section("Other devices") { options(choices.other) }
                }
                Divider()
                Text("Pair new device…").tag(Optional(Self.pairNew))
            }
            .id(pickerID)
            .labelsHidden()
            .fullWidthButton()
            .help(model.saved[kind]?.name ?? kind.title)
            Button {
                Task {
                    if status == .connected { await model.disconnect(kind) } else { await model.connect(kind) }
                }
            } label: {
                // The hidden text, the longest title, keeps the button the same size.
                Text("Disconnect")
                    .hidden()
                    .overlay {
                        switch status {
                        case .notChosen, .disconnected: Text("Connect")
                        case .connected: Text("Disconnect")
                        case .connecting, .disconnecting: ProgressView().controlSize(.small)
                        }
                    }
            }
            .fixedSize()
            .disabled(status != .disconnected && status != .connected)
            .accessibilityLabel("\(actionTitle(status)), \(kind.title)")
        }
    }

    private func options(_ choices: [BluetoothModel.Choice]) -> some View {
        ForEach(choices) { Text($0.title).tag(Optional($0.id)) }
    }

    private func choose(_ id: BluetoothDevice.ID?) {
        guard let id else { return }
        guard id == Self.pairNew else { return model.choose(id, for: kind) }
        // Not a device, so make a new menu that shows the saved choice again.
        pickerID += 1
        if let settings = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") { openURL(settings) }
    }

    private func actionTitle(_ status: BluetoothModel.Status) -> String {
        switch status {
        case .notChosen, .disconnected: "Connect"
        case .connecting: "Connecting"
        case .connected: "Disconnect"
        case .disconnecting: "Disconnecting"
        }
    }
}

private struct SoundSection: View {
    let model: SoundModel
    let micMeter: MicMeterModel

    var body: some View {
        DevicePicker(title: "Sound output", symbol: "speaker.wave.2", direction: .output, model: model)
        DevicePicker(title: "Sound input", symbol: "mic", direction: .input, model: model)
        MicMeterRow(model: micMeter)
        if let message = model.errorMessage {
            ErrorText(message)
        }
    }
}

private struct MicMeterRow: View {
    let model: MicMeterModel

    var body: some View {
        Group {
            switch model.state {
            case .idle:
                Text("Input level unavailable")
            case .needsPermission:
                Button("Enable microphone meter") { Task { await model.requestPermission() } }
            case .requestingPermission:
                Text("Waiting for microphone access…")
            case .denied:
                Text("Allow microphone access in System Settings → Privacy & Security → Microphone.")
            case .starting:
                Text("Checking input level…")
            case .unavailable:
                Text("Couldn't read the input level.")
            case .level(let decibels):
                let value = decibels.isFinite
                    ? Text("\(decibels, format: .number.precision(.fractionLength(0))) dBFS")
                    : Text("−∞ dBFS")
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        IconLabel("Input level", symbol: "waveform")
                        Spacer()
                        value.monospacedDigit()
                    }
                    ProgressView(value: max(0, (decibels + 60) / 60))
                        .accessibilityHidden(true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

private struct DevicePicker: View {
    let title: String
    let symbol: String
    let direction: AudioDirection
    let model: SoundModel

    var body: some View {
        let state = model.state(for: direction)
        VStack(alignment: .leading, spacing: 4) {
            IconLabel(title, symbol: symbol)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Picker(title, selection: Binding(
                get: { state.selectedID },
                set: { id in
                    if let id { model.select(id, for: direction) }
                }
            )) {
                if state.selectedID == nil {
                    Text(state.devices.isEmpty ? "No devices" : "None selected")
                        .tag(AudioDevice.ID?.none)
                }
                ForEach(state.devices) { device in
                    Text(device.name).tag(Optional(device.id))
                }
            }
            .labelsHidden()
            .fullWidthButton()
            .disabled(state.devices.isEmpty)
        }
    }
}

private struct StorageSection: View {
    let model: StorageModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            StatRow(title: "Storage", symbol: "internaldrive", value: model.disk.map { "\(Format.percent($0.usedFraction)) used" })
            if let disk = model.disk {
                ProgressView(value: disk.usedFraction)
                    .accessibilityHidden(true)
                Text("\(Format.size(disk.free)) free of \(Format.size(disk.total))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct StatsSection: View {
    let model: StatsModel

    var body: some View {
        let stats = model.stats
        VStack(alignment: .leading, spacing: 6) {
            IconLabel("System", symbol: "gauge.with.dots.needle.50percent")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            UsageRow(title: "CPU", symbol: "cpu", fraction: stats.cpu)
            UsageRow(title: "Memory", symbol: "memorychip", fraction: stats.memory)
            UsageRow(title: "GPU", symbol: "square.3.layers.3d", fraction: stats.gpu)
            StatRow(title: "Download / Upload", symbol: "arrow.up.arrow.down", value: speeds(stats))
        }
    }

    private func speeds(_ stats: Stats) -> String? {
        guard let download = stats.download, let upload = stats.upload else { return nil }
        return "\(Format.speed(download)) / \(Format.speed(upload))"
    }
}

/// A title, a bar and a percentage on one line. The fixed widths line the bars up.
private struct UsageRow: View {
    let title: String
    let symbol: String
    let fraction: Double?

    var body: some View {
        HStack(spacing: 8) {
            IconLabel(title, symbol: symbol)
                .frame(width: IconLabel.textInset + 56, alignment: .leading)
            ProgressView(value: fraction ?? 0)
                .accessibilityHidden(true)
            Text(fraction.map { Format.percent($0) } ?? "–")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A title and its value. A dash stands for a value that isn't known.
private struct StatRow: View {
    let title: String
    let symbol: String
    let value: String?

    var body: some View {
        HStack(spacing: 0) {
            IconLabel(title, symbol: symbol)
                .fixedSize()
            Spacer(minLength: 8)
            // Two very high speeds only fit on the line in smaller text.
            ViewThatFits(in: .horizontal) {
                Text(value ?? "–")
                Text(value ?? "–").font(.caption)
            }
            .lineLimit(1)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .layoutPriority(1)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct LoginSection: View {
    let model: LoginItemModel

    var body: some View {
        SwitchRow(
            title: "Launch at login",
            symbol: "power",
            isOn: Binding(get: { model.isEnabled }, set: { model.setEnabled($0) })
        )
        if let message = model.errorMessage {
            ErrorText(message)
        }
    }
}

private struct ScratchpadSection: View {
    let model: ScratchpadModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            IconLabel("Scratch pad", symbol: "note.text")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            PlainTextEditor(
                text: Binding(get: { model.text }, set: { model.setText($0) }),
                label: "Scratch pad"
            )
            .frame(height: 96)
            .background(alignment: .topLeading) {
                if model.text.isEmpty {
                    Text("Write text or code…")
                        .font(Font(PlainTextEditor.font))
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, PlainTextEditor.inset.width)
                        .padding(.vertical, PlainTextEditor.inset.height)
                        .accessibilityHidden(true)
                }
            }
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 6))
            .clipShape(.rect(cornerRadius: 6))
        }
    }
}

/// An icon and a title. The icons share one width, which lines the titles up.
private struct IconLabel: View {
    static let iconWidth: CGFloat = 20
    static let spacing: CGFloat = 8
    /// Where the title starts.
    static let textInset = iconWidth + spacing

    let title: String
    let symbol: String

    init(_ title: String, symbol: String) {
        self.title = title
        self.symbol = symbol
    }

    var body: some View {
        HStack(spacing: Self.spacing) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .frame(width: Self.iconWidth)
                .accessibilityHidden(true)
            Text(title)
        }
    }
}

private struct SwitchRow: View {
    let title: String
    let symbol: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            IconLabel(title, symbol: symbol).frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
    }
}

private struct ErrorText: View {
    let message: String
    init(_ message: String) { self.message = message }

    var body: some View {
        Text(message)
            .font(.caption)
            .foregroundStyle(.red)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private extension View {
    /// macOS 26 and later size menu buttons to their text unless told otherwise.
    @ViewBuilder
    func fullWidthButton() -> some View {
        if #available(macOS 26, *) {
            buttonSizing(.flexible)
        } else {
            frame(maxWidth: .infinity)
        }
    }
}
