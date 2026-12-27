import AppKit
import SwiftUI

/// Off and every time limit, side by side. SwiftUI's segmented picker makes all options as wide
/// as the longest, which doesn't fit next to the title, so this sets each width.
struct AwakePicker: NSViewRepresentable {
    static let options: [AwakeLimit?] = [nil] + AwakeLimit.allCases

    let model: AwakeModel

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> NSSegmentedControl {
        let control = NSSegmentedControl(
            labels: Self.options.map { $0?.shortTitle ?? "Off" },
            trackingMode: .selectOne,
            target: context.coordinator,
            action: #selector(Coordinator.choose)
        )
        control.controlSize = .small
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize(for: .small))
        control.font = font
        for index in Self.options.indices {
            let text = (control.label(forSegment: index) ?? "") as NSString
            control.setWidth(ceil(text.size(withAttributes: [.font: font]).width) + 11, forSegment: index)
            control.setToolTip(Self.options[index]?.title ?? "Off", forSegment: index)
        }
        control.setAccessibilityLabel("Keep screen awake")
        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        Self.showSelection(of: model, in: control)
    }

    fileprivate static func showSelection(of model: AwakeModel, in control: NSSegmentedControl) {
        control.selectedSegment = options.firstIndex(of: model.selection) ?? 0
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSSegmentedControl, context: Context) -> CGSize? {
        nsView.intrinsicContentSize
    }

    @MainActor
    final class Coordinator: NSObject {
        private let model: AwakeModel

        init(model: AwakeModel) { self.model = model }

        @objc func choose(_ control: NSSegmentedControl) {
            guard AwakePicker.options.indices.contains(control.selectedSegment) else { return }
            model.select(AwakePicker.options[control.selectedSegment])
            // Turning on can fail. The selection is then still off, so SwiftUI sees no change to show.
            AwakePicker.showSelection(of: model, in: control)
        }
    }
}
