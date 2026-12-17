//
//  ToolbarPresenter.swift
//  Pinnest
//

import AppKit
import SwiftUI

/// Owns a pin's chrome: the toolbar window, whether it is showing, and the hint bar
/// that rides above it. Keeping this out of `PinController` leaves that type to do one
/// job — track the pin's geometry.
@MainActor
final class ToolbarPresenter {
    private let panel = ToolbarPanel(
        contentRect: .zero,
        styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered,
        defer: false
    )
    private let hint: HintPresenter
    private let baseWidth: CGFloat
    private var size: CGSize
    private let room: CGFloat
    private(set) var isVisible = false

    init(attachedTo parent: NSWindow, content: some View) {
        panel.configureAsPinSurface()
        panel.acceptsMouseMovedEvents = true
        let hosting = NSHostingView(rootView: content.modifier(ToolbarFinish()))
        // Only changes to the active status icons can resize the toolbar.
        let toolbarSize = hosting.fittingSize
        baseWidth = toolbarSize.width
        size = toolbarSize
        hosting.sizingOptions = []
        hosting.frame = CGRect(origin: .zero, size: toolbarSize)
        if #available(macOS 26.0, *) {
            // Interactive liquid glass grows beyond its resting capsule. Give that
            // animation transparent window space instead of clipping it at the panel.
            let glassRoom: CGFloat = 8
            room = glassRoom
            let panelSize = CGSize(
                width: toolbarSize.width + 2 * glassRoom,
                height: toolbarSize.height + 2 * glassRoom
            )
            let glassFrame = CGRect(
                origin: CGPoint(x: glassRoom, y: glassRoom),
                size: toolbarSize
            )
            let container = ToolbarGlassRoomView(frame: CGRect(origin: .zero, size: panelSize))
            let glass = NSGlassEffectView(frame: glassFrame)
            glass.style = .clear
            glass.cornerRadius = toolbarSize.height / 2
            #if compiler(>=6.4)
                if #available(macOS 27.0, *) { glass.effectIsInteractive = true }
            #endif
            glass.contentView = hosting
            container.addSubview(glass)
            panel.contentView = container
            panel.setContentSize(panelSize)
            glass.autoresizingMask = [.width, .height]
        } else {
            room = 0
            panel.contentView = hosting
            panel.setContentSize(toolbarSize)
        }
        panel.hasShadow = true
        panel.invalidateShadow()
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
        parent.addChildWindow(panel, ordered: .above)
        hint = HintPresenter(attachedTo: parent)
    }

    /// The visible capsule frame. The panel itself also includes transparent room for
    /// interactive glass, which must not alter placement, hover, or hint anchors.
    var frame: CGRect {
        panel.frame.insetBy(dx: room, dy: room)
    }

    /// Moving the parent also translates both child windows. Undo that incidental
    /// translation during the turn, without choosing a new side for the toolbar.
    func hold(at fixedFrame: CGRect) {
        let currentFrame = frame
        let delta = CGSize(
            width: fixedFrame.minX - currentFrame.minX,
            height: fixedFrame.minY - currentFrame.minY
        )
        panel.setFrameOrigin(fixedFrame.insetBy(dx: -room, dy: -room).origin)
        hint.move(by: delta)
    }

    /// Placement derives from the pin's *exact* frame, then snaps to whole points:
    /// reading the window's own rounded frame made the toolbar hop by a pixel as the
    /// pin's fractional height rounded up and down during a zoom.
    func layout(pin: CGRect, screen: CGRect) {
        var frame = PinGeometry.toolbarFrame(pin: pin, size: size, screen: screen)
        frame.origin.x = frame.origin.x.rounded()
        frame.origin.y = frame.origin.y.rounded()
        panel.setFrame(frame.insetBy(dx: -room, dy: -room), display: true)
    }

    func layout(pin: CGRect, screen: CGRect, animated: Bool) {
        guard animated else { return layout(pin: pin, screen: screen) }
        var frame = PinGeometry.toolbarFrame(pin: pin, size: size, screen: screen)
        frame.origin.x = frame.origin.x.rounded()
        frame.origin.y = frame.origin.y.rounded()
        panel.animator().setFrame(frame.insetBy(dx: -room, dy: -room), display: true)
    }

    func setVisible(_ visible: Bool) {
        guard isVisible != visible else { return }
        isVisible = visible
        panel.ignoresMouseEvents = !visible
        let alpha: CGFloat = visible ? 1 : 0
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.alphaValue = alpha
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                panel.animator().alphaValue = alpha
            }
        }
    }

    func updateOptions(_ state: PinState) {
        size.width = baseWidth + PinOptionsButton.extraWidth(for: state)
    }

    func showHint(_ value: ToolbarHint, state: PinState, on screen: CGRect) {
        hint.show(value, state: state, near: frame, on: screen)
    }

    func hideHint() {
        hint.hide()
    }

    func showHUD(_ metric: PinMetric, value: CGFloat, pin: CGRect, screen: CGRect) {
        hint.showHUD(metric, value: value, pin: pin, screen: screen)
    }

    func edit(_ metric: PinMetric, controller: PinController) {
        hint.edit(metric, controller: controller, near: frame)
    }

    func endEditing() {
        hint.endEditing()
    }

    /// Collection behavior does not migrate a window that is already ordered on all
    /// Spaces. Detach and re-order both chrome windows so `managed` really binds them
    /// to the active Space rather than merely changing their flags.
    func rehome(attachedTo parent: NSWindow, shared: Bool) {
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        panel.applySpacePolicy(shared: shared)
        panel.orderFrontRegardless()
        parent.addChildWindow(panel, ordered: .above)
        hint.rehome(attachedTo: parent, shared: shared)
    }

    func close() {
        hint.close()
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        panel.contentView = nil
        panel.close()
    }
}

/// The panel needs drawing room, not a larger control surface. Keep transparent points
/// outside the resting glass out of AppKit's view hit-testing.
private final class ToolbarGlassRoomView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let glass = subviews.first, glass.frame.contains(point) else { return nil }
        return super.hitTest(point)
    }
}

/// Clear glass needs contrast: these controls can sit over any other app.
private struct ToolbarFinish: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *), !opaque, contrast == .standard {
            let base: Color = scheme == .dark ? .black : .white
            content
                .background(
                    LinearGradient(
                        colors: [base.opacity(0.62), base.opacity(0.38), base.opacity(0.46)],
                        startPoint: .top, endPoint: .bottom
                    ), in: Capsule()
                )
                .overlay {
                    Capsule().strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.9), .white.opacity(0.08), .white.opacity(0.65)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.8
                    ).allowsHitTesting(false)
                }
        } else {
            content.pinGlass(in: Capsule())
        }
    }
}
