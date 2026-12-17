//
//  PinToolbarView.swift
//  Pinnest
//

import AppKit
import SFSafeSymbols
import SwiftUI

struct PinToolbarView: View {
    let controller: PinController

    var body: some View {
        HStack(spacing: 3) {
            NativeWindowButtons(controller: controller)

            CopyDragButton(controller: controller)
            DirectionButton(tool: .rotate, controller: controller)
            DirectionButton(tool: .mirror, controller: controller)
            ToolbarButton(symbol: .crop, hint: .crop, controller: controller) {
                controller.beginCrop()
            }
            ToolbarButton(symbol: .arrowCounterclockwise, hint: .reset, controller: controller) {
                controller.reset()
            }

            separator
            ToolbarMetricButton(metric: .scale, controller: controller)
            ToolbarMetricButton(metric: .opacity, controller: controller)
            PinOptionsButton(controller: controller)

            DragHandle(controller: controller)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .fixedSize()
        .coordinateSpace(name: "pinToolbar")
    }

    private var separator: some View {
        Divider().frame(height: 14)
    }
}

/// AppKit supplies the artwork, inactive-window treatment, hover animation, and
/// accessibility role. The actions remain PinController actions rather than the
/// standard buttons' default window actions.
private struct NativeWindowButtons: NSViewRepresentable {
    let controller: PinController

    func makeNSView(context _: Context) -> NativeWindowButtonsView {
        NativeWindowButtonsView()
    }

    func updateNSView(_ view: NativeWindowButtonsView, context _: Context) {
        view.controller = controller
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        nsView: NativeWindowButtonsView,
        context: Context
    ) -> CGSize? {
        NativeWindowButtonsView.preferredSize
    }
}

private final class NativeWindowButtonsView: NSView {
    static let preferredSize = CGSize(width: 40, height: 24)
    weak var controller: PinController?

    @objc private func closePin() { controller?.close() }
    @objc private func hidePin() { controller?.hide() }

    let closeButton: NSButton
    let miniaturizeButton: NSButton

    init() {
        let style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable]
        guard
            let closeButton = NSWindow.standardWindowButton(.closeButton, for: style),
            let miniaturizeButton = NSWindow.standardWindowButton(.miniaturizeButton, for: style)
        else {
            preconditionFailure("AppKit did not provide standard window buttons")
        }

        self.closeButton = closeButton
        self.miniaturizeButton = miniaturizeButton
        super.init(frame: NSRect(origin: .zero, size: Self.preferredSize))

        closeButton.target = self
        closeButton.action = #selector(closePin)
        closeButton.setAccessibilityLabel(String(localized: "Close pin"))
        miniaturizeButton.target = self
        miniaturizeButton.action = #selector(hidePin)
        miniaturizeButton.setAccessibilityLabel(String(localized: "Hide pin"))
        addSubview(closeButton)
        addSubview(miniaturizeButton)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited], owner: self
        ))
    }

    /// Standalone standard buttons have no title bar to highlight them as a pair.
    override func mouseEntered(with event: NSEvent) {
        closeButton.highlight(true)
        miniaturizeButton.highlight(true)
    }

    override func mouseExited(with event: NSEvent) {
        closeButton.highlight(false)
        miniaturizeButton.highlight(false)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()

        let spacing: CGFloat = 6
        let groupWidth = closeButton.frame.width + spacing + miniaturizeButton.frame.width
        closeButton.setFrameOrigin(NSPoint(
            x: ((bounds.width - groupWidth) / 2).rounded(.down),
            y: ((bounds.height - closeButton.frame.height) / 2).rounded(.down)
        ))
        miniaturizeButton.setFrameOrigin(NSPoint(
            x: closeButton.frame.maxX + spacing,
            y: ((bounds.height - miniaturizeButton.frame.height) / 2).rounded(.down)
        ))
    }
}

/// Rectangular by design: six-dot grips on both sides distinguish this from a normal
/// click-only button. A click copies; crossing the drag threshold promises a PNG file.
private struct CopyDragButton: View {
    unowned let controller: PinController

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false
    @State private var animationTrigger = 0

    var body: some View {
        CopyDragArea(
            image: { controller.renderedImage() },
            onClick: {
                if !reduceMotion { animationTrigger += 1 }
                controller.copyImage()
            }
        )
        .frame(width: 48, height: 24)
        .background(
            isHovering ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear),
            in: Capsule()
        )
        .overlay {
            HStack(spacing: 3) {
                SixDotGrip()
                Image(systemSymbol: .documentOnDocument)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.primary)
                    .symbolEffect(.bounce, value: animationTrigger)
                SixDotGrip()
            }
            .allowsHitTesting(false)
        }
        .contentShape(Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Copy to clipboard"))
        .accessibilityHint(String(localized: "Drag as image file"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { controller.copyImage() }
        .onHover { hovering in
            isHovering = hovering
            controller.setHint(hovering ? .copy : nil)
        }
    }
}

/// Two rotated `ellipsis` symbols: three dots each, six total, the SF Symbols version
/// of a compact `::` drag affordance.
private struct SixDotGrip: View {
    var body: some View {
        HStack(spacing: -2) {
            dotColumn
            dotColumn
        }
        .foregroundStyle(.secondary)
    }

    private var dotColumn: some View {
        Image(systemSymbol: .ellipsis)
            .font(.system(size: 7, weight: .semibold))
            .rotationEffect(.degrees(90))
            .frame(width: 5, height: 12)
    }
}

enum DirectionTool {
    case rotate, mirror

    func label(shift: Bool) -> LocalizedStringResource {
        switch self {
        case .rotate: shift ? "Rotate counterclockwise" : "Rotate clockwise"
        case .mirror: shift ? "Flip vertically" : "Flip horizontally"
        }
    }

    func symbol(shift: Bool) -> SFSymbol {
        switch self {
        case .rotate: shift ? .rotateLeft : .rotateRight
        case .mirror: shift ? .arrowTriangleheadUpAndDownRighttriangleUpRighttriangleDown
            : .arrowTriangleheadLeftAndRightRighttriangleLeftRighttriangleRight
        }
    }

    @MainActor
    func perform(on pin: PinController, shift: Bool) {
        switch self {
        case .rotate: pin.rotate(clockwise: !shift)
        case .mirror: pin.mirror(shift ? .vertical : .horizontal)
        }
    }
}

private struct DirectionButton: View {
    let tool: DirectionTool
    unowned let controller: PinController

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShiftDown = false
    @State private var isHovering = false
    @State private var shiftWatcher: Timer?
    @State private var primaryTrigger = 0
    @State private var reverseTrigger = 0

    var body: some View {
        Button {
            // The pointer can click before the hover preview has sampled Shift.
            let shift = NSEvent.modifierFlags.contains(.shift)
            if !reduceMotion {
                if shift, tool == .rotate { reverseTrigger += 1 }
                else { primaryTrigger += 1 }
            }
            tool.perform(on: controller, shift: shift)
        } label: {
            let icon = Image(systemSymbol: tool.symbol(shift: isShiftDown))
                .font(.system(size: 11, weight: .medium))
                .frame(width: 24, height: 24)
                .background(
                    isHovering ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear),
                    in: Capsule()
                )
                .contentShape(Capsule())
            if tool == .rotate {
                icon.symbolEffect(.wiggle.clockwise, value: primaryTrigger)
                    .symbolEffect(.wiggle.counterClockwise, value: reverseTrigger)
            } else {
                icon.symbolEffect(.bounce, value: primaryTrigger)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .accessibilityLabel(String(localized: tool.label(shift: isShiftDown)))
        .accessibilityHint(ToolbarHint.direction(tool).plainText)
        .onHover { hovering in
            isHovering = hovering
            controller.setHint(hovering ? .direction(tool) : nil)
            if hovering {
                startWatchingShift()
            } else {
                stopWatchingShift()
            }
        }
        .onDisappear(perform: stopWatchingShift)
    }

    /// Polled rather than monitored: a global monitor for `.flagsChanged` counts as a
    /// key event and would need Accessibility permission, whereas `NSEvent`'s static
    /// snapshot is free. It only ticks while the pointer is on this button.
    private func startWatchingShift() {
        guard shiftWatcher == nil else { return }
        isShiftDown = NSEvent.modifierFlags.contains(.shift)
        shiftWatcher = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { _ in
            MainActor.assumeIsolated {
                isShiftDown = NSEvent.modifierFlags.contains(.shift)
            }
        }
    }

    private func stopWatchingShift() {
        shiftWatcher?.invalidate()
        shiftWatcher = nil
        isShiftDown = false
    }
}

/// Ordinary action button: one click, one bounce, one action.
private struct ToolbarButton: View {
    let symbol: SFSymbol
    let hint: ToolbarHint
    unowned let controller: PinController
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false
    @State private var animationTrigger = 0

    var body: some View {
        Button {
            if !reduceMotion { animationTrigger += 1 }
            action()
        } label: {
            Image(systemSymbol: symbol)
                .font(.system(size: 11, weight: .medium))
                .frame(width: 24, height: 24)
                .background(
                    isHovering ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear),
                    in: Capsule()
                )
                .contentShape(Capsule())
                .symbolEffect(.bounce, value: animationTrigger)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .accessibilityLabel(hint.plainText)
        .onHover { hovering in
            isHovering = hovering
            controller.setHint(hovering ? hint : nil)
        }
    }
}

/// No hint: the grabbed-hand cursor and six dots already say "drag me".
private struct DragHandle: View {
    unowned let controller: PinController
    @State private var hovering = false
    @State private var pressed = false

    var body: some View {
        WindowDragArea(
            onDrag: { controller.move(by: $0) },
            onHover: { hovering = $0 },
            onPress: { pressed = $0 }
        )
        .frame(width: 24, height: 24)
        .background(.primary.opacity(pressed ? 0.18 : hovering ? 0.09 : 0), in: Capsule())
        .overlay {
            // The foreground app can own the system cursor over a non-key panel.
            Group {
                if hovering || pressed, !NSApp.isActive {
                    Image(nsImage: (pressed ? NSCursor.closedHand : NSCursor.openHand).image)
                        .resizable().scaledToFit().frame(width: 16, height: 16)
                } else {
                    SixDotGrip().scaleEffect(pressed ? 0.85 : 1)
                }
            }
            .allowsHitTesting(false)
        }
        .accessibilityElement()
        .accessibilityLabel(String(localized: "Move pin"))
    }
}
