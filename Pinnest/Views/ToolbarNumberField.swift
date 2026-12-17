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
            if editing {
                Color.clear
                    .frame(width: width, height: 24)
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .named("pinToolbar"))
                    } action: { slot in
                        controller.chrome?.showEditor(for: metric, in: slot, controller: controller)
                    }
            } else if width > 0 {
                Color.clear.frame(width: width, height: 24)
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

/// A transparent child carries only the native field. Making the glass toolbar key
/// would change its material and light up both standard window buttons.
final class ToolbarNumberPanel: NSPanel, NSTextFieldDelegate {
    private weak var controller: PinController?
    private var metric: PinMetric?
    private var outsideClick: Any?
    private let field = NSTextField()
    private var lastValid = ""

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(controller: PinController) {
        self.controller = controller
        let bounds = CGRect(x: 0, y: 0, width: ToolbarExpansion.fieldWidth, height: 24)
        super.init(contentRect: bounds, styleMask: [.borderless], backing: .buffered, defer: false)
        configureAsPinSurface()
        applySpacePolicy(shared: !controller.state.isStubborn)
        let content = NSView(frame: bounds)
        content.clipsToBounds = true
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.alignment = .right
        field.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        field.usesSingleLineMode = true
        field.delegate = self
        let unit = NSTextField(labelWithString: "%")
        unit.font = .systemFont(ofSize: 11)
        unit.textColor = .secondaryLabelColor
        field.frame = CGRect(x: 0, y: 5, width: 36, height: 15)
        unit.frame = CGRect(x: 36, y: 5, width: 16, height: 15)
        content.addSubview(field)
        content.addSubview(unit)
        contentView = content
        initialFirstResponder = field
    }

    func present(_ metric: PinMetric, in slot: CGRect, toolbar: NSWindow, bar: CGRect) {
        guard let controller else { return }
        let rect = CGRect(
            x: bar.minX + slot.minX,
            y: bar.midY - slot.height / 2,
            width: max(1, slot.width),
            height: slot.height
        )
        setFrame(rect, display: true)
        alphaValue = min(1, slot.width / ToolbarExpansion.fieldWidth)
        guard self.metric != metric else { return }
        self.metric = metric
        lastValid = metric.percent(in: controller.state)
        field.stringValue = lastValid
        field.setAccessibilityLabel(String(localized: metric.title))
        if parent == nil {
            toolbar.addChildWindow(self, ordered: .above)
            outsideClick = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
                [weak self, weak toolbar] event in
                if event.window !== self, event.window !== toolbar { self?.controller?.endEditingNumber() }
                return event
            }
            makeKeyAndOrderFront(nil)
            // The click arrived in a nonactivating panel, not in the field's window.
            if !NSApp.isActive { NSApp.activate(ignoringOtherApps: true) }
        }
        if let editor = field.currentEditor() {
            editor.string = lastValid
            editor.selectAll(nil)
        } else {
            makeFirstResponder(field)
            field.selectText(nil)
        }
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let metric, let text = field.currentEditor() else { return }
        let value = text.string.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "%"))
        if metric.accepts(value) { lastValid = value }
        if text.string != lastValid { text.string = lastValid }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        guard let controller, let metric else { return false }
        switch command {
        case #selector(NSResponder.insertNewline(_:)):
            guard let percent = Double(lastValid) else { NSSound.beep(); return true }
            controller.endEditingNumber()
            metric.apply(percent / 100, to: controller)
        case #selector(NSResponder.cancelOperation(_:)):
            controller.endEditingNumber()
        default: return false
        }
        return true
    }

    override func resignKey() {
        super.resignKey()
        controller?.endEditingNumber()
    }

    func dismiss() {
        controller = nil
        if let outsideClick { NSEvent.removeMonitor(outsideClick) }
        parent?.removeChildWindow(self)
        orderOut(nil)
    }
}
