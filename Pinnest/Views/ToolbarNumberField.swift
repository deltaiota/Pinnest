import AppKit
import SFSafeSymbols
import SwiftUI

enum PinMetric {
    case scale, opacity

    var symbol: SFSymbol { self == .scale ? .arrowUpLeftAndArrowDownRight : .circleLefthalfFilled }
    var title: LocalizedStringResource { self == .scale ? "Scale" : "Opacity" }
    var digitLimit: Int { self == .scale ? 4 : 3 }

    func accepts(_ input: String) -> Bool {
        input.count <= digitLimit && input.utf8.allSatisfy { (48 ... 57).contains($0) }
    }

    @MainActor func value(in state: PinState) -> CGFloat {
        self == .scale ? state.scale : state.opacity
    }

    @MainActor func percent(in state: PinState) -> String {
        String(Int((value(in: state) * 100).rounded()))
    }

    @MainActor func apply(_ value: CGFloat, to pin: PinController) {
        switch self {
        case .scale: pin.setScale(value)
        case .opacity: pin.setOpacity(value)
        }
    }
}

struct ToolbarMetricButton: View {
    let metric: PinMetric
    unowned let controller: PinController
    @State private var hovering = false
    @State private var dragOrigin: (value: CGFloat, screenY: CGFloat)?
    @GestureState private var dragging = false

    var body: some View {
        let state = controller.state
        let editing = state.editingMetric == metric
        let expansion = state.toolbarExpansion
        let width = metric == .scale ? expansion.scale : expansion.opacity
        HStack(spacing: 0) {
            icon
            if editing || width > 0 {
                ToolbarNumberField(metric: metric, controller: controller)
                    .frame(width: ToolbarExpansion.fieldWidth, height: 24)
                    .frame(width: width, alignment: .leading)
                    .clipped()
                    .opacity(width / ToolbarExpansion.fieldWidth)
                    .allowsHitTesting(editing)
            }
        }
        .background(.quaternary.opacity(width / ToolbarExpansion.fieldWidth), in: Capsule())
    }

    private var icon: some View {
        Image(systemSymbol: metric.symbol)
            .font(.system(size: 11, weight: .medium))
            .frame(width: 24, height: 24)
            .background(
                (hovering || dragging) && controller.state
                    .editingMetric != metric ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear),
                in: Capsule()
            )
            .contentShape(Capsule())
            .accessibilityLabel(String(localized: metric.title))
            .accessibilityValue(Text(verbatim: metric.percent(in: controller.state) + "%"))
            .accessibilityHint(Text("drag, or click to type"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { edit() }
            .onTapGesture(perform: edit)
            .gesture(dragGesture)
            .onChange(of: dragging) { _, active in
                if !active { finishDrag() }
            }
            .onHover { inside in
                hovering = inside
                controller.setHint(inside ? .metric(metric) : nil)
            }
            .onDisappear { finishDrag() }
    }

    private func edit() {
        if controller.state.editingMetric == metric { controller.endEditingNumber() }
        else { controller.beginEditingNumber(metric) }
    }

    /// Scaling can move the toolbar itself. Measure the drag in screen coordinates.
    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 2)
            .updating($dragging) { _, active, _ in active = true }
            .onChanged { gesture in
                let screenY = NSEvent.mouseLocation.y
                if dragOrigin == nil {
                    if controller.isEditingNumber { controller.endEditingNumber() }
                    dragOrigin = (metric.value(in: controller.state), screenY + gesture.translation.height)
                    controller.beginAdjustingNumber(metric)
                }
                if let origin = dragOrigin {
                    metric.apply(origin.value + (screenY - origin.screenY) / 200, to: controller)
                }
            }
    }

    private func finishDrag() {
        guard dragOrigin != nil else { return }
        dragOrigin = nil
        controller.endAdjustingNumber(hovering: hovering)
    }
}

struct ToolbarNumberField: View {
    let metric: PinMetric
    let controller: PinController
    @State private var text: String
    @FocusState private var focused: Bool

    init(metric: PinMetric, controller: PinController) {
        self.metric = metric
        self.controller = controller
        _text = State(initialValue: metric.percent(in: controller.state))
    }

    var body: some View {
        HStack(spacing: 2) {
            TextField("", text: $text)
                .accessibilityLabel(String(localized: metric.title))
                .textFieldStyle(.plain)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: 36)
                .onChange(of: text) { old, new in
                    let value = new.trimmingCharacters(in: .whitespacesAndNewlines)
                        .trimmingCharacters(in: CharacterSet(charactersIn: "%"))
                    text = metric.accepts(value) ? value : old
                }
                .focused($focused)
                .onSubmit(commit)
                .onExitCommand { controller.endEditingNumber() }
            Text(verbatim: "%").foregroundStyle(.secondary)
        }
        .font(.system(size: 11))
        .padding(.trailing, 6)
        .onChange(of: controller.state.editingMetric, initial: true) { _, active in
            if active == metric {
                text = metric.percent(in: controller.state)
                focused = true
            } else {
                focused = false
            }
        }
    }

    private func commit() {
        guard controller.state.editingMetric == metric else { return }
        guard metric.accepts(text), let percent = Double(text) else {
            NSSound.beep()
            return
        }
        controller.endEditingNumber()
        metric.apply(percent / 100, to: controller)
    }
}
