//
//  HintPresenter.swift
//  Pinnest
//

import AppKit
import SFSafeSymbols
import SwiftUI

/// Owns the floating hint bar for one pin.
@MainActor
final class HintPresenter {
    private let panel = PinPanel(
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
