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
    private var screenBounds: CGRect = .zero
    private var displayLink: CADisplayLink?
    private var start = ToolbarExpansion()
    private var target = ToolbarExpansion()
    private var began: CFTimeInterval = 0
    private var editor: ToolbarNumberPanel?
    private var previousApplication: NSRunningApplication?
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

    /// Keep the collapsed centre even when one edge must temporarily clamp to the screen.
    func layout(pin: CGRect, screen: CGRect) {
        let image = pin.insetBy(dx: state.frameInset, dy: state.frameInset)
        let base = PinGeometry.toolbarFrame(pin: image, size: baseSize, screen: screen, gap: 14)
        anchorX = base.minX.rounded() + baseSize.width / 2
        screenBounds = screen.insetBy(dx: 4, dy: 0)
        place(at: base.minY.rounded())
    }

    private func place(at y: CGFloat) {
        // Add whole points on both sides so AppKit's frame rounding can't shift the centre.
        let width = baseSize.width + 2 * (state.toolbarExpansion.width / 2).rounded()
        let left = max(screenBounds.minX, min(anchorX - width / 2, screenBounds.maxX - width))
        let rect = CGRect(x: left, y: y, width: width, height: baseSize.height)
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
        // A second edit may have interrupted the collapse. Don't give the previous
        // app focus while a new field is taking over the same keyboard session.
        if state.editingMetric == nil { restoreApplication() }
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

    func showEditor(for metric: PinMetric, in slot: CGRect, controller: PinController) {
        guard state.editingMetric == metric else { return }
        if editor == nil, !NSApp.isActive {
            previousApplication = NSWorkspace.shared.frontmostApplication
        }
        let field = editor ?? ToolbarNumberPanel(controller: controller)
        editor = field
        field.present(metric, in: slot, toolbar: panel, bar: frame)
    }

    func endEditing() {
        let field = editor
        editor = nil
        field?.dismiss()
    }

    private func restoreApplication() {
        defer { previousApplication = nil }
        guard let previousApplication, previousApplication != .current,
              NSApp.isActive, NSApp.keyWindow == nil else { return }
        previousApplication.activate(options: [])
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
        endEditing()
        restoreApplication()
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
