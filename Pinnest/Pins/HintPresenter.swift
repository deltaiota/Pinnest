//
//  HintPresenter.swift
//  Pinnest
//

import AppKit
import SFSafeSymbols
import SwiftUI

/// Owns the floating hint bar for one pin.
///
/// The hint only takes focus and pointer input while editing a percentage.
@MainActor
final class HintPresenter {
    private let panel = HintPanel(
        contentRect: .zero,
        styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered,
        defer: false
    )

    init(attachedTo parent: NSWindow) {
        panel.configureAsPinSurface()
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
        parent.addChildWindow(panel, ordered: .above)
    }

    private var outsideClick: Any?

    func show(_ hint: ToolbarHint, state: PinState, near toolbar: CGRect, on screen: CGRect) {
        let size: CGSize
        if let hosting = panel.contentView as? NSHostingView<PinHintView>, hosting.rootView.hint == hint {
            size = panel.frame.size
        } else {
            let hosting = NSHostingView(rootView: PinHintView(hint: hint, state: state))
            size = hosting.fittingSize
            hosting.sizingOptions = []
            panel.contentView = hosting
        }
        let frame = PinGeometry.hintFrame(toolbar: toolbar, size: size, screen: screen)
        if frame != panel.frame { panel.setFrame(frame, display: true) }
        panel.alphaValue = 1
    }

    func edit(_ metric: PinMetric, controller: PinController, near toolbar: CGRect) {
        let screen = controller.screenFrame
        show(.metric(metric), state: controller.state, near: toolbar, on: screen)
        let editor = NSHostingView(rootView: ToolbarNumberField(metric: metric, controller: controller))
        let target = PinGeometry.hintFrame(toolbar: toolbar, size: editor.fittingSize, screen: screen)
        editor.sizingOptions = []
        panel.ignoresMouseEvents = false
        panel.makeKeyAndOrderFront(nil)
        panel.onResign = { [weak controller] in controller?.endEditingNumber() }
        panel.contentView = editor
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.setFrame(target, display: true)
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.16
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(target, display: true)
            }
        }
        // A click on another nonactivating panel doesn't necessarily resign key.
        outsideClick = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
            [weak panel] event in
            if event.window !== panel { panel?.onResign?() }
            return event
        }
    }

    func endEditing() {
        if let outsideClick { NSEvent.removeMonitor(outsideClick) }
        outsideClick = nil
        panel.onResign = nil
        let wasKey = panel.isKeyWindow
        if wasKey { panel.orderOut(nil) }
        panel.ignoresMouseEvents = true
        panel.alphaValue = 0
        panel.contentView = nil
        if wasKey { panel.orderFrontRegardless() }
    }

    func showHUD(_ metric: PinMetric, value: CGFloat, pin: CGRect, screen: CGRect) {
        let hud = PinHUD(metric: metric, percent: Int((value * 100).rounded()))
        if let hosting = panel.contentView as? NSHostingView<PinHUD> {
            if hosting.rootView != hud { hosting.rootView = hud }
        } else {
            let hosting = NSHostingView(rootView: hud)
            hosting.sizingOptions = []
            panel.contentView = hosting
        }
        let target = PinHUD.frame(pin: pin, screen: screen)
        if panel.frame != target { panel.setFrame(target, display: true) }
        if panel.alphaValue != 1 { panel.alphaValue = 1 }
    }

    func move(by delta: CGSize) {
        guard panel.alphaValue > 0 else { return }
        panel.setFrameOrigin(panel.frame.offsetBy(dx: delta.width, dy: delta.height).origin)
    }

    func hide() {
        if panel.contentView is NSHostingView<PinHUD>,
           !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.1
                panel.animator().alphaValue = 0
            }
        } else {
            panel.alphaValue = 0
        }
    }

    func rehome(attachedTo parent: NSWindow, shared: Bool) {
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        panel.applySpacePolicy(shared: shared)
        panel.orderFrontRegardless()
        parent.addChildWindow(panel, ordered: .above)
    }

    func close() {
        if panel.onResign != nil { endEditing() }
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        panel.close()
    }
}

struct PinHUD: View, Equatable {
    let metric: PinMetric
    let percent: Int
    static let size = CGSize(width: 94, height: 32)

    var body: some View {
        HStack(spacing: 7) {
            Image(systemSymbol: metric.symbol)
            Text(verbatim: "\(percent)%").monospacedDigit()
        }
        .font(.system(size: 13, weight: .medium))
        .frame(width: Self.size.width, height: Self.size.height)
        .pinGlass(in: Capsule())
    }

    static func frame(pin: CGRect, screen: CGRect) -> CGRect {
        let visible = pin.intersection(screen)
        let area = visible.isEmpty ? screen : visible
        let gap: CGFloat = 12
        var y = area.minY + gap
        if area.width < size.width + 2 * gap || area.height < size.height * 2 + gap {
            y = area.minY - gap - size.height
            if y < screen.minY { y = area.maxY + gap }
        }
        let centre = CGPoint(x: area.midX.rounded(), y: (y + size.height / 2).rounded())
        return PinGeometry.openingFrame(centeredOn: centre, size: size, in: screen)
    }
}
