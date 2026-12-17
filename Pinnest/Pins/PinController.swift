//
//  PinController.swift
//  Pinnest
//

import AppKit
import SwiftUI

/// Owns one pin: the image window, its toolbar child window, and the state both render
/// from. Every mutation lands here so the window geometry and the SwiftUI view can
/// never disagree about how big, how transparent, or how rotated a pin is.
@MainActor
final class PinController {
    let state: PinState
    static let hiddenIndicatorSize = CGSize(width: 44, height: 44)
    static var transformDuration: TimeInterval {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.22
    }

    let panel = PinPanel(
        contentRect: .zero,
        styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered,
        defer: false
    )
    var chrome: ToolbarPresenter?

    weak var manager: PinManager?
    var shadowRefreshWork: DispatchWorkItem?
    var isEditingNumber: Bool { state.editingMetric != nil }
    var moveObserver: (any NSObjectProtocol)?
    var isTransforming = false
    private(set) var isAdjustingNumber = false
    var isShowingOptions = false
    var holdsToolbar: Bool { isEditingNumber || isAdjustingNumber || isShowingOptions }

    struct PendingTurn {
        let layout: PinTurn
        let clockwise: Bool
        let quarterTurns: Int
    }

    var isDraggingImage = false
    var cropEditor: CropEditor?
    var isCropping = false
    var feedbackTimer: Timer?
    var pendingTurns: [PendingTurn] = []
    var isManipulating: Bool { isDraggingImage || feedbackTimer != nil }
    var hintWork: DispatchWorkItem?
    private var hintsReady = false

    /// The authoritative geometry, in exact coordinates.
    ///
    /// `NSWindow.frame` comes back snapped to the backing grid. Feeding that rounded
    /// value into the next zoom step would compound the rounding error, and a
    /// cursor-anchored zoom would visibly crawl off the pointer after a second of
    /// scrolling. So the controller keeps its own float-exact frame and only ever
    /// writes it to the window.
    var exactFrame: CGRect = .zero
    var isApplyingGeometry = false

    var isHidden: Bool {
        state.isHidden
    }

    var isOnActiveSpace: Bool {
        panel.isOnActiveSpace
    }

    init(image: NSImage, centredOn centre: CGPoint, manager: PinManager) {
        let screen = NSScreen.screens.first { $0.frame.contains(centre) } ?? NSScreen.main
        let availableFrame = screen?.visibleFrame ?? .zero
        state = PinState(
            image: image,
            backingScale: screen?.backingScaleFactor ?? 1,
            availableSize: availableFrame.size
        )
        self.manager = manager

        configurePanel(centredOn: centre, in: availableFrame)
        panel.orderFrontRegardless()
        chrome = ToolbarPresenter(
            attachedTo: panel,
            state: state,
            content: PinToolbarView(controller: self)
        )
        layoutToolbar()

        moveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.isApplyingGeometry, !self.state.isHidden else { return }
                // AppKit can reposition a window when a display is disconnected.
                self.exactFrame.origin = self.panel.frame.origin
                self.layoutToolbar()
            }
        }
    }

    // MARK: Setup

    private func configurePanel(centredOn centre: CGPoint, in availableFrame: CGRect) {
        panel.configureAsPinSurface()
        panel.acceptsMouseMovedEvents = true
        panel.hasShadow = true
        panel.isMovable = false
        exactFrame = PinGeometry.openingFrame(centeredOn: centre, size: state.displaySize, in: availableFrame)
        panel.setFrame(exactFrame, display: false)

        // A root NSHostingView negotiates the window's content size during layout.
        // The panel owns its size; only resize the hosted image to follow its bounds.
        let content = NSView(frame: CGRect(origin: .zero, size: exactFrame.size))
        let hosting = NSHostingView(rootView: PinImageView(state: state, controller: self))
        hosting.sizingOptions = []
        hosting.frame = content.bounds
        hosting.autoresizingMask = [.width, .height]
        content.addSubview(hosting)
        panel.contentView = content
    }

    // MARK: Interaction

    func handleScroll(_ event: NSEvent) {
        guard !isTransforming, !state.isHidden, !isDraggingImage else { return }
        let precise = event.hasPreciseScrollingDeltas
        let raw = precise ? event.scrollingDeltaY : event.deltaY
        let delta = PinGeometry.physicalScrollDelta(
            raw,
            invertedFromDevice: event.isDirectionInvertedFromDevice
        )
        guard delta != 0 else { return }

        if event.modifierFlags.contains(.command) {
            setOpacity(state.opacity + PinGeometry.opacityDelta(scrollDelta: delta, precise: precise))
            showFeedback(.opacity)
        } else {
            // Zooming stays under the pointer, so you can scroll your way into a
            // detail instead of chasing the image as it grows past the cursor.
            setScale(
                state.scale * PinGeometry.zoomFactor(scrollDelta: delta, precise: precise),
                anchor: .screenPoint(NSEvent.mouseLocation)
            )
            showFeedback(.scale)
        }
    }

    func setScale(_ scale: CGFloat, anchor: PinGeometry.Anchor = .topCentre) {
        guard !isTransforming else { return }
        let scale = PinGeometry.clamp(scale, to: state.scaleRange)
        guard scale != state.scale else { return }
        state.apply(scale: scale)
        applyGeometry(anchor: anchor)
    }

    func setOpacity(_ opacity: CGFloat) {
        state.apply(opacity: PinGeometry.clamp(opacity, to: PinGeometry.opacityRange))
        updateShadow()
    }

    func mirror(_ axis: MirrorAxis) {
        guard !isTransforming, !isHidden, !isCropping, !isDraggingImage else { return }
        state.mirror(axis)
        guard Self.transformDuration > 0, let chrome else {
            updateShadow()
            return
        }
        let turn = FramedTurn(mirror: axis, frame: exactFrame, toolbar: chrome.frame)
        isTransforming = true
        state.turn = turn
        finishTurn(turn)
    }

    func rotate(clockwise: Bool = true) {
        requestTurn(clockwise: clockwise, whileDragging: false)
    }

    func rotateDuringDrag(clockwise: Bool) {
        requestTurn(clockwise: clockwise, whileDragging: true)
    }

    private func requestTurn(clockwise: Bool, whileDragging: Bool) {
        if isTransforming {
            guard whileDragging, state.turn != nil else { return }
            let delta = clockwise ? 1 : -1
            let quarterTurns = ((state.quarterTurns + delta) % 4 + 4) % 4
            if let pending = pendingTurns.last, pending.clockwise != clockwise {
                pendingTurns.removeLast()
                state.apply(quarterTurns: quarterTurns)
                exactFrame = pending.layout.original
            } else {
                let layout = rotationLayout
                state.apply(quarterTurns: quarterTurns)
                exactFrame = layout.target
                pendingTurns.append(PendingTurn(
                    layout: layout,
                    clockwise: clockwise,
                    quarterTurns: quarterTurns
                ))
            }
            return
        }
        beginTurn(clockwise: clockwise)
    }

    func beginTurn(clockwise: Bool) {
        let layout = rotationLayout
        let delta = clockwise ? 1 : -1
        let quarterTurns = ((state.quarterTurns + delta) % 4 + 4) % 4
        state.apply(quarterTurns: quarterTurns)
        if !state.isHidden, Self.transformDuration > 0 {
            animateTurn(layout, clockwise: clockwise, quarterTurns: quarterTurns)
        } else {
            commitGeometry(layout.target, toolbar: layout.toolbar)
        }
    }

    /// Eases back to a 1:1, unrotated, fully opaque image while keeping the
    /// toolbar-side edge fixed. The image is resized in its own coordinate space on
    /// a turn canvas, so changing both orientation and scale never stretches it.
    func reset() {
        guard !isTransforming else { return }
        let sourceScale = state.scale
        let sourceQuarterTurns = state.quarterTurns
        let sourceOpacity = state.opacity
        guard sourceScale != 1 || sourceQuarterTurns != 0 || sourceOpacity != 1 else { return }
        let targetSize = state.panelSize(scale: 1, quarterTurns: 0)
        let layout = PinTurn(
            pin: exactFrame,
            targetSize: targetSize,
            toolbar: chrome?.frame ?? .zero,
            screen: screenFrame
        )

        if state.isHidden || Self.transformDuration == 0 {
            exactFrame = layout.target
            state.apply(scale: 1)
            state.apply(quarterTurns: 0)
            state.apply(opacity: 1)
            isApplyingGeometry = true
            panel.setFrame(state.isHidden ? hiddenFrame(for: layout.target) : layout.target, display: true)
            isApplyingGeometry = false
            updateShadow()
            layoutToolbar()
            return
        }

        let turn = FramedTurn(
            reset: layout,
            sourceQuarterTurns: sourceQuarterTurns,
            sourceOpacity: sourceOpacity,
            sourceUnrotatedSize: state.panelSize(scale: sourceScale, quarterTurns: 0),
            displays: NSScreen.screens
        )
        exactFrame = layout.target
        isTransforming = true
        isApplyingGeometry = true
        state.apply(scale: 1)
        state.apply(quarterTurns: 0)
        state.apply(opacity: 1)
        state.turn = turn
        panel.setFrame(turn.canvas, display: true)
        chrome?.hold(at: layout.toolbar)
        finishTurn(turn)
    }

    // MARK: Number editing

    func beginAdjustingNumber(_ metric: PinMetric) {
        setHint(.metric(metric))
        isAdjustingNumber = true
    }

    func endAdjustingNumber(hovering: Bool) {
        isAdjustingNumber = false
        if !hovering { setHint(nil) }
        manager?.resumeHover()
    }

    func beginEditingNumber(_ metric: PinMetric) {
        guard state.editingMetric != metric, !isAdjustingNumber, state.isToolbarVisible else { return }
        hintWork?.cancel()
        hintWork = nil
        state.apply(hoveredHint: nil)
        if !isEditingNumber { chrome?.beginEditing(controller: self) }
        state.editingMetric = metric
        chrome?.updateWidth()
    }

    func endEditingNumber() {
        guard isEditingNumber else { return }
        state.editingMetric = nil
        chrome?.endEditing()
        chrome?.updateWidth()
        manager?.resumeHover()
    }

    // MARK: Hover

    func setToolbar(visible: Bool) {
        guard state.isToolbarVisible != visible else { return }
        state.apply(isToolbarVisible: visible)
        if !visible {
            if isEditingNumber { endEditingNumber() }
            leaveToolbar()
        }
        chrome?.setVisible(visible)
    }

    // MARK: Hints

    func leaveToolbar() {
        hintsReady = false
        if state.hoveredHint != nil { setHint(nil) }
    }

    func setHint(_ hint: ToolbarHint?) {
        guard !holdsToolbar else { return }
        let hint = state.isToolbarVisible ? hint : nil
        guard state.hoveredHint != hint else { return }
        hintWork?.cancel()
        hintWork = nil
        state.apply(hoveredHint: hint)
        guard hint != nil else {
            chrome?.hideHint()
            return
        }
        if case .metric = hint { hintsReady = true }
        if hintsReady {
            layoutHint()
            return
        }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.hintsReady = true
                self.hintWork = nil
                self.layoutHint()
            }
        }
        hintWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
    }

    func layoutHint() {
        guard hintsReady, let hint = state.hoveredHint, state.isToolbarVisible else { return }
        chrome?.showHint(hint, state: state, on: screenFrame)
    }

    // MARK: Geometry

    var screenFrame: CGRect {
        let centre = CGPoint(x: exactFrame.midX, y: exactFrame.midY)
        let screen = panel.screen ?? NSScreen.screens.first { $0.frame.contains(centre) } ?? NSScreen.main
        return screen?.visibleFrame ?? .zero
    }

    private func applyGeometry(anchor: PinGeometry.Anchor) {
        if case let .screenPoint(pointer) = anchor {
            // Glass padding is constant in points, not a part of the scaled bitmap.
            let inset = state.frameInset
            let image = exactFrame.insetBy(dx: inset, dy: inset)
            let size = PinGeometry.displaySize(
                base: state.baseSize,
                scale: state.scale,
                quarterTurns: state.quarterTurns
            )
            let scaled = PinGeometry.frame(size: size, anchoredAt: .screenPoint(pointer), in: image)
            commitGeometry(scaled.insetBy(dx: -inset, dy: -inset))
        } else {
            let frame = PinGeometry.frame(size: state.displaySize, anchoredAt: anchor, in: exactFrame)
            commitGeometry(PinGeometry.constrain(frame, to: screenFrame))
        }
    }

    func commitGeometry(_ frame: CGRect, toolbar: CGRect? = nil) {
        exactFrame = frame

        isApplyingGeometry = true
        panel.setFrame(state.isHidden ? hiddenFrame(for: frame) : frame, display: true)
        isApplyingGeometry = false
        scheduleShadowRefresh()
        if let toolbar {
            chrome?.hold(at: toolbar)
        } else {
            layoutToolbar()
        }
    }

    /// A window shadow is derived from the alpha of what the window drew, so a
    /// translucent pin gets a soft box of shadow behind the whole image — exactly the
    /// haze the user is trying to see through. Framed previews have an opaque backing.
    func updateShadow() {
        let wantsShadow = state.isHidden || state.isFramed || state.opacity >= 1
        if panel.hasShadow != wantsShadow {
            panel.hasShadow = wantsShadow
        }
        scheduleShadowRefresh()
    }

    /// Recomputation samples what the window has *already drawn*, and SwiftUI renders
    /// a rotation on a later pass — so invalidating in the same turn merely recaptures
    /// the old silhouette, which is why a rotated pin kept its previous shadow.
    ///
    /// Debounced rather than merely deferred: a zoom delivers scroll events by the
    /// hundred, and forcing a shadow recompute on each one flickers.
    func scheduleShadowRefresh() {
        shadowRefreshWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.panel.isVisible else { return }
                // A plain invalidate can be ignored when the window's size is
                // unchanged; toggling forces the silhouette to be sampled again.
                if self.panel.hasShadow {
                    self.panel.hasShadow = false
                    self.panel.hasShadow = true
                }
                self.panel.invalidateShadow()
            }
        }
        shadowRefreshWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: work)
    }

    func layoutToolbar() {
        chrome?.layout(pin: exactFrame, screen: screenFrame)
        layoutHint()
    }
}

extension PinController: Equatable, Identifiable {
    nonisolated static func == (lhs: PinController, rhs: PinController) -> Bool {
        lhs === rhs
    }
}
