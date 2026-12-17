//
//  ToolbarPresenter.swift
//  Pinnest
//

import AppKit
import SwiftUI

/// The window, glass and controls use the same interpolated widths, including
/// when a second action reverses a transition before it finishes.
struct ToolbarExpansion: Equatable {
    static let optionWidth: CGFloat = 18
    static let fieldWidth: CGFloat = 56

    var frame: CGFloat = 0
    var piercing: CGFloat = 0
    var stubborn: CGFloat = 0
    var scale: CGFloat = 0
    var opacity: CGFloat = 0
    var width: CGFloat { frame + piercing + stubborn + scale + opacity }

    func interpolated(to target: Self, progress: CGFloat) -> Self {
        func width(_ start: CGFloat, _ end: CGFloat) -> CGFloat {
            start + (end - start) * progress
        }
        return Self(
            frame: width(frame, target.frame),
            piercing: width(piercing, target.piercing),
            stubborn: width(stubborn, target.stubborn),
            scale: width(scale, target.scale),
            opacity: width(opacity, target.opacity)
        )
    }
}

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
    private let state: PinState
    private let baseSize: CGSize
    private var anchorX: CGFloat = 0
    private var rightLimit: CGFloat = 0
    private var displayLink: CADisplayLink?
    private var start = ToolbarExpansion()
    private var target = ToolbarExpansion()
    private var began: CFTimeInterval = 0
    private var outsideClick: Any?
    private let room: CGFloat
    private(set) var isVisible = false

    init(attachedTo parent: NSWindow, state: PinState, content: some View) {
        self.state = state
        panel.configureAsPinSurface()
        panel.acceptsMouseMovedEvents = true
        let hosting = NSHostingView(rootView: content.modifier(ToolbarFinish()))
        let toolbarSize = hosting.fittingSize
        baseSize = toolbarSize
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

    /// Anchor the collapsed bar, not the changing width. Clamp only when the
    /// extended trailing edge runs out of screen; shrinking restores the anchor.
    func layout(pin: CGRect, screen: CGRect) {
        let image = pin.insetBy(dx: state.frameInset, dy: state.frameInset)
        let base = PinGeometry.toolbarFrame(pin: image, size: baseSize, screen: screen, gap: 14)
        anchorX = base.minX.rounded()
        rightLimit = screen.maxX - 4
        place(at: base.minY.rounded())
    }

    private func place(at y: CGFloat) {
        let width = baseSize.width + state.toolbarExpansion.width.rounded()
        let rect = CGRect(x: min(anchorX, rightLimit - width), y: y, width: width, height: baseSize.height)
        let windowFrame = rect.insetBy(dx: -room, dy: -room)
        if panel.frame != windowFrame { panel.setFrame(windowFrame, display: true) }
    }

    func setVisible(_ visible: Bool) {
        guard isVisible != visible else { return }
        isVisible = visible
        if !visible { finishExpansion() }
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

    func updateWidth() {
        let option = ToolbarExpansion.optionWidth
        let field = ToolbarExpansion.fieldWidth
        start = state.toolbarExpansion
        target = ToolbarExpansion(
            frame: state.isFramed ? option : 0,
            piercing: state.isPiercing ? option : 0,
            stubborn: state.isStubborn ? option : 0,
            scale: state.editingMetric == .scale ? field : 0,
            opacity: state.editingMetric == .opacity ? field : 0
        )
        guard isVisible, start != target, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let content = panel.contentView
        else {
            finishExpansion()
            return
        }
        began = CACurrentMediaTime()
        if displayLink == nil {
            let link = content.displayLink(target: self, selector: #selector(stepExpansion(_:)))
            displayLink = link
            link.add(to: .main, forMode: .common)
        }
    }

    @objc private func stepExpansion(_ link: CADisplayLink) {
        let time = max(0, (link.targetTimestamp - began) / 0.18)
        guard time < 1 else { return finishExpansion() }
        state.toolbarExpansion = start.interpolated(to: target, progress: time * time * (3 - 2 * time))
        place(at: frame.minY)
    }

    private func finishExpansion() {
        displayLink?.invalidate()
        displayLink = nil
        guard state.toolbarExpansion != target else { return }
        state.toolbarExpansion = target
        place(at: frame.minY)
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

    func beginEditing(controller: PinController) {
        hint.hide()
        panel.onResign = { [weak controller] in controller?.endEditingNumber() }
        panel.makeKeyAndOrderFront(nil)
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
        if panel.isKeyWindow {
            panel.makeFirstResponder(nil)
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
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
        displayLink?.invalidate()
        displayLink = nil
        if outsideClick != nil { endEditing() }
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
