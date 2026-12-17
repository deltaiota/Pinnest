//
//  PinInteractionArea.swift
//  Pinnest
//

import AppKit
import SwiftUI

/// Native interaction surface for an expanded pin. Pointer coordinates come from the
/// screen so moving or resizing the window cannot feed its own motion back into a drag.
struct PinInteractionArea: NSViewRepresentable {
    unowned let controller: PinController

    func makeNSView(context _: Context) -> PinInteractionView {
        PinInteractionView(controller: controller)
    }

    func updateNSView(_ view: PinInteractionView, context _: Context) {
        view.controller = controller
        view.refreshConfiguration()
    }
}

final class PinInteractionView: NSView {
    weak var controller: PinController?

    private struct DragState {
        let region: PinInteractionRegion
        let startLocation: CGPoint
        var lastLocation: CGPoint
        let originalFrame: CGRect
        let originalScale: CGFloat
        let frameInset: CGFloat
        var accumulatedRotation: CGFloat
        var completedRotationSteps: Int
        var previousRotationStep: Int?
        var didDrag: Bool
    }

    private var dragState: DragState?
    private var hoveredRegion: PinInteractionRegion?
    private var trackedBounds: CGRect = .null
    private let pointerHint = CALayer()

    init(controller: PinController) {
        self.controller = controller
        super.init(frame: .zero)
        wantsLayer = true
        pointerHint.isHidden = true
        pointerHint.contentsGravity = .resizeAspect
        pointerHint.bounds.size = CGSize(width: 19, height: 19)
        layer?.addSublayer(pointerHint)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    override var isOpaque: Bool {
        false
    }

    override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
        true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard isInteractionAvailable,
              bounds.contains(convert(point, from: superview))
        else { return nil }
        return self
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard trackedBounds != bounds else { return }
        trackedBounds = bounds
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        // Non-key panels don't reliably receive consecutive mouseMoved events.
        // Track each zone so crossing an internal boundary generates an enter.
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [
                .inVisibleRect,
                .activeAlways,
                .cursorUpdate,
                .mouseEnteredAndExited,
                .mouseMoved
            ], owner: self
        ))
        guard !bounds.isEmpty,
              bounds.width > PinInteractionGeometry.minimumInteractiveExtent,
              bounds.height > PinInteractionGeometry.minimumInteractiveExtent
        else { return }

        let cornerExtent = PinInteractionGeometry.cornerHitExtent
        let edgeWidth = PinInteractionGeometry.edgeHitWidth
        for x in [bounds.minX, bounds.maxX - edgeWidth] {
            let rect = CGRect(
                x: x,
                y: bounds.minY + cornerExtent,
                width: edgeWidth,
                height: bounds.height - 2 * cornerExtent
            )
            track(rect)
        }
        for y in [bounds.minY, bounds.maxY - edgeWidth] {
            let rect = CGRect(
                x: bounds.minX + cornerExtent,
                y: y,
                width: bounds.width - 2 * cornerExtent,
                height: edgeWidth
            )
            track(rect)
        }

        for corner in PinInteractionCorner.allCases {
            trackCorner(corner)
        }
    }

    private func track(_ rect: CGRect) {
        addTrackingArea(NSTrackingArea(
            rect: rect, options: [.activeAlways, .cursorUpdate, .mouseEnteredAndExited], owner: self
        ))
    }

    func refreshConfiguration() {
        guard !isInteractionAvailable else { return }
        cancelDrag()
        setHoveredRegion(nil)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            cancelDrag()
            setHoveredRegion(nil)
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func mouseEntered(with event: NSEvent) {
        updateHover(with: event)
    }

    override func mouseMoved(with event: NSEvent) {
        updateHover(with: event)
    }

    override func mouseExited(with event: NSEvent) {
        guard dragState == nil else { return }
        updateHover(with: event)
    }

    override func cursorUpdate(with event: NSEvent) {
        updateHover(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        guard let controller, isInteractionAvailable else {
            super.scrollWheel(with: event)
            return
        }
        controller.handleScroll(event)
    }

    override func mouseDown(with event: NSEvent) {
        guard let controller, isInteractionAvailable else { return }
        let location = NSEvent.mouseLocation
        let region = PinInteractionGeometry.region(
            at: convert(event.locationInWindow, from: nil),
            in: bounds
        )
        dragState = DragState(
            region: region,
            startLocation: location,
            lastLocation: location,
            originalFrame: controller.exactFrame,
            originalScale: controller.state.scale,
            frameInset: controller.state.frameInset,
            accumulatedRotation: 0,
            completedRotationSteps: 0,
            previousRotationStep: nil,
            didDrag: false
        )
        setHoveredRegion(region)
        controller.beginImageDrag()
        setCursor(for: region, dragging: true, modifiers: event.modifierFlags)
    }

    override func mouseDragged(with event: NSEvent) {
        guard var drag = dragState, let controller else { return }
        let location = NSEvent.mouseLocation

        drag.didDrag = drag.didDrag || hypot(
            location.x - drag.startLocation.x,
            location.y - drag.startLocation.y
        ) >= 3
        switch drag.region {
        case .move:
            controller.move(by: CGSize(
                width: location.x - drag.lastLocation.x,
                height: location.y - drag.lastLocation.y
            ))
            drag.lastLocation = location

        case let .edge(edge):
            let symmetric = event.modifierFlags.contains(.option)
            let scale = PinInteractionGeometry.scale(
                dragging: edge,
                from: drag.startLocation,
                to: location,
                originalFrame: drag.originalFrame,
                originalScale: drag.originalScale,
                frameInset: drag.frameInset,
                symmetric: symmetric
            )
            let anchor = PinInteractionGeometry.anchor(
                for: edge,
                in: drag.originalFrame,
                symmetric: symmetric
            )
            controller.resize(to: scale, fixing: anchor, from: drag.originalFrame)

        case let .cornerResize(corner):
            guard drag.didDrag else { return }
            let symmetric = event.modifierFlags.contains(.option)
            let scale = PinInteractionGeometry.scale(
                dragging: corner,
                from: drag.startLocation,
                to: location,
                originalFrame: drag.originalFrame,
                originalScale: drag.originalScale,
                frameInset: drag.frameInset,
                symmetric: symmetric
            )
            let anchor = PinInteractionGeometry.anchor(
                for: corner,
                in: drag.originalFrame,
                symmetric: symmetric
            )
            controller.resize(to: scale, fixing: anchor, from: drag.originalFrame)

        case .cornerRotation:
            let centre = CGPoint(x: drag.originalFrame.midX, y: drag.originalFrame.midY)
            if let delta = PinInteractionGeometry.clockwiseAngleDelta(
                from: drag.lastLocation,
                to: location,
                around: centre
            ) {
                drag.accumulatedRotation += delta
                drag.lastLocation = location
                while let step = PinInteractionGeometry.rotationStep(
                    accumulatedAngle: drag.accumulatedRotation,
                    completedSteps: drag.completedRotationSteps,
                    previousStep: drag.previousRotationStep
                ) {
                    drag.completedRotationSteps += step
                    drag.previousRotationStep = step
                    controller.rotateDuringDrag(clockwise: step > 0)
                }
            }
        }
        dragState = drag
        setCursor(for: drag.region, dragging: true, modifiers: event.modifierFlags)
    }

    override func mouseUp(with event: NSEvent) {
        guard let drag = dragState else { return }
        dragState = nil

        switch drag.region {
        case .cornerResize:
            if !drag.didDrag {
                controller?.rotate(clockwise: !event.modifierFlags.contains(.shift))
            }
        case .cornerRotation:
            // Threshold crossings rotate immediately; release must not repeat the
            // final step. A stationary click remains the toolbar-style shortcut.
            if drag.completedRotationSteps == 0, !drag.didDrag {
                controller?.rotate(clockwise: !event.modifierFlags.contains(.shift))
            }
        case .move, .edge:
            break
        }
        controller?.endImageDrag()

        let point = convert(event.locationInWindow, from: nil)
        if bounds.contains(point), isInteractionAvailable {
            let region = PinInteractionGeometry.region(at: point, in: bounds)
            setHoveredRegion(region)
            setCursor(for: region, dragging: false, modifiers: event.modifierFlags)
        } else {
            setHoveredRegion(nil)
            NSCursor.arrow.set()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let region = hoveredRegion else { return }

        switch region {
        case .move:
            break
        case let .edge(edge):
            drawEdgeAffordance(edge)
        case let .cornerResize(corner):
            drawCornerResizeAffordance(corner)
        case let .cornerRotation(corner):
            drawCornerRotationAffordance(corner)
        }
    }

    private var isInteractionAvailable: Bool {
        guard let controller else { return false }
        return !controller.state.isHidden
            && !controller.state.isPiercing
            && (!controller.isCropping || dragState != nil)
            && (!controller.isTransforming || dragState != nil)
    }

    private func cancelDrag() {
        guard dragState != nil else { return }
        dragState = nil
        controller?.endImageDrag()
    }

    private func updateHover(with event: NSEvent) {
        guard dragState == nil, isInteractionAvailable else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else {
            setHoveredRegion(nil)
            NSCursor.arrow.set()
            return
        }
        let region = PinInteractionGeometry.region(at: point, in: bounds)
        setHoveredRegion(region)
        setCursor(for: region, dragging: false, modifiers: event.modifierFlags)
    }

    private func setHoveredRegion(_ region: PinInteractionRegion?) {
        guard hoveredRegion != region else { return }
        hoveredRegion = region
        if region == nil || region == .move { pointerHint.isHidden = true }
        needsDisplay = true
    }

    private func trackCorner(_ corner: PinInteractionCorner) {
        let extent = PinInteractionGeometry.cornerHitExtent
        let rim = PinInteractionGeometry.cornerRotationRimWidth
        let innerExtent = extent - rim
        let left = corner == .topLeft || corner == .bottomLeft
        let top = corner == .topLeft || corner == .topRight
        let x = left ? bounds.minX : bounds.maxX - extent
        let y = top ? bounds.maxY - extent : bounds.minY
        let innerRect = CGRect(
            x: left ? x + rim : x, y: top ? y : y + rim,
            width: innerExtent, height: innerExtent
        )
        let horizontalRim = CGRect(x: x, y: top ? y + innerExtent : y, width: extent, height: rim)
        let verticalRim = CGRect(
            x: left ? x : x + innerExtent,
            y: innerRect.minY,
            width: rim,
            height: innerExtent
        )

        track(innerRect)
        track(horizontalRim)
        track(verticalRim)
    }

    private func setCursor(
        for region: PinInteractionRegion,
        dragging: Bool,
        modifiers: NSEvent.ModifierFlags
    ) {
        let pointer = cursor(for: region, dragging: dragging, modifiers: modifiers)
        pointer.set()
        // While another app owns the system pointer, keep the same directional
        // feedback just inside the pin without activating it or hiding the cursor.
        guard !NSApp.isActive, region != .move, let window else {
            pointerHint.isHidden = true
            return
        }
        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        let inset = min(24, min(bounds.width, bounds.height) / 2)
        let position = CGPoint(
            x: min(max(point.x, inset), bounds.width - inset),
            y: min(max(point.y, inset), bounds.height - inset)
        )
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pointerHint.isHidden = false
        pointerHint.position = position
        pointerHint.contents = pointer.image
        CATransaction.commit()
    }

    private func cursor(
        for region: PinInteractionRegion,
        dragging: Bool,
        modifiers: NSEvent.ModifierFlags
    ) -> NSCursor {
        switch region {
        case .move:
            dragging ? .closedHand : .openHand
        case .edge(.left), .edge(.right):
            .resizeLeftRight
        case .edge(.top), .edge(.bottom):
            .resizeUpDown
        case let .cornerResize(corner):
            Self.resizeCursor(for: corner)
        case .cornerRotation:
            Self
                .rotationCursor(
                    clockwise: dragState?.previousRotationStep.map { $0 > 0 } ?? !modifiers
                        .contains(.shift)
                )
        }
    }

    private static let clockwiseRotationCursor = makeRotationCursor(clockwise: true)
    private static let counterclockwiseRotationCursor = makeRotationCursor(clockwise: false)

    private static func resizeCursor(for corner: PinInteractionCorner) -> NSCursor {
        switch corner {
        case .topLeft:
            .frameResize(position: .topLeft, directions: .all)
        case .topRight:
            .frameResize(position: .topRight, directions: .all)
        case .bottomLeft:
            .frameResize(position: .bottomLeft, directions: .all)
        case .bottomRight:
            .frameResize(position: .bottomRight, directions: .all)
        }
    }

    private static func rotationCursor(clockwise: Bool) -> NSCursor {
        clockwise ? clockwiseRotationCursor : counterclockwiseRotationCursor
    }

    private static func makeRotationCursor(clockwise: Bool) -> NSCursor {
        let size = CGSize(width: 30, height: 30)
        let image = NSImage(size: size, flipped: false) { _ in
            let path = NSBezierPath()
            path.move(to: CGPoint(x: 5, y: 14))
            path.curve(
                to: CGPoint(x: 24, y: 13),
                controlPoint1: CGPoint(x: 5, y: 25),
                controlPoint2: CGPoint(x: 23, y: 27)
            )
            path.move(to: CGPoint(x: 19, y: 18))
            path.line(to: CGPoint(x: 24, y: 13))
            path.line(to: CGPoint(x: 27, y: 19))
            if !clockwise {
                var mirror = AffineTransform(translationByX: size.width, byY: 0)
                mirror.scale(x: -1, y: 1)
                path.transform(using: mirror)
            }
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            NSColor.black.setStroke()
            path.lineWidth = 5
            path.stroke()
            NSColor.white.setStroke()
            path.lineWidth = 2.25
            path.stroke()
            return true
        }
        return NSCursor(image: image, hotSpot: CGPoint(x: size.width / 2, y: size.height / 2))
    }

    private func drawEdgeAffordance(_ edge: PinInteractionEdge) {
        let halfLength = min(14, (edge == .left || edge == .right ? bounds.height : bounds.width) / 4)
        let path = NSBezierPath()
        switch edge {
        case .left:
            path.move(to: CGPoint(x: 1, y: bounds.midY - halfLength))
            path.line(to: CGPoint(x: 1, y: bounds.midY + halfLength))
        case .right:
            path.move(to: CGPoint(x: bounds.maxX - 1, y: bounds.midY - halfLength))
            path.line(to: CGPoint(x: bounds.maxX - 1, y: bounds.midY + halfLength))
        case .top:
            path.move(to: CGPoint(x: bounds.midX - halfLength, y: bounds.maxY - 1))
            path.line(to: CGPoint(x: bounds.midX + halfLength, y: bounds.maxY - 1))
        case .bottom:
            path.move(to: CGPoint(x: bounds.midX - halfLength, y: 1))
            path.line(to: CGPoint(x: bounds.midX + halfLength, y: 1))
        }
        strokeAffordance(path)
    }

    private func drawCornerResizeAffordance(_ corner: PinInteractionCorner) {
        let near: CGFloat = 10
        let far: CGFloat = 20
        let path = NSBezierPath()
        switch corner {
        case .topLeft:
            path.move(to: CGPoint(x: near, y: bounds.maxY - far))
            path.line(to: CGPoint(x: near, y: bounds.maxY - near))
            path.line(to: CGPoint(x: far, y: bounds.maxY - near))
        case .topRight:
            path.move(to: CGPoint(x: bounds.maxX - far, y: bounds.maxY - near))
            path.line(to: CGPoint(x: bounds.maxX - near, y: bounds.maxY - near))
            path.line(to: CGPoint(x: bounds.maxX - near, y: bounds.maxY - far))
        case .bottomLeft:
            path.move(to: CGPoint(x: near, y: far))
            path.line(to: CGPoint(x: near, y: near))
            path.line(to: CGPoint(x: far, y: near))
        case .bottomRight:
            path.move(to: CGPoint(x: bounds.maxX - far, y: near))
            path.line(to: CGPoint(x: bounds.maxX - near, y: near))
            path.line(to: CGPoint(x: bounds.maxX - near, y: far))
        }
        strokeAffordance(path)
    }

    private func drawCornerRotationAffordance(_ corner: PinInteractionCorner) {
        let inset: CGFloat = 12
        let radius: CGFloat = 8
        let centre: CGPoint
        let angles: (CGFloat, CGFloat)
        switch corner {
        case .topLeft:
            centre = CGPoint(x: bounds.minX + inset, y: bounds.maxY - inset)
            angles = (90, 180)
        case .topRight:
            centre = CGPoint(x: bounds.maxX - inset, y: bounds.maxY - inset)
            angles = (0, 90)
        case .bottomLeft:
            centre = CGPoint(x: bounds.minX + inset, y: bounds.minY + inset)
            angles = (180, 270)
        case .bottomRight:
            centre = CGPoint(x: bounds.maxX - inset, y: bounds.minY + inset)
            angles = (270, 360)
        }
        let path = NSBezierPath()
        path.appendArc(
            withCenter: centre,
            radius: radius,
            startAngle: angles.0,
            endAngle: angles.1
        )
        strokeAffordance(path)
    }

    private func strokeAffordance(_ path: NSBezierPath) {
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        NSColor.black.withAlphaComponent(0.55).setStroke()
        path.lineWidth = 3
        path.stroke()
        NSColor.white.withAlphaComponent(
            NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ? 1 : 0.9
        ).setStroke()
        path.lineWidth = 1
        path.stroke()
    }
}
