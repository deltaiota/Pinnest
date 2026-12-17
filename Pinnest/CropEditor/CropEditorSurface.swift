//
//  CropEditorSurface.swift
//  Pinnest
//

import AppKit
import SwiftUI

@MainActor
final class CropEditorRootView: NSView {
    let surface: CropEditorSurface
    private let toolbar: CropToolbarHost

    init(image: NSImage, editor: CropEditor) {
        surface = CropEditorSurface(image: image, editor: editor)
        toolbar = CropToolbarHost(rootView: CropEditorToolbar(model: editor.model, editor: editor))
        super.init(frame: .zero)
        addSubview(surface)
        addSubview(toolbar)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        surface.frame = bounds
        let fittingSize = toolbar.fittingSize
        toolbar.frame = CGRect(
            x: ((bounds.width - fittingSize.width) / 2).rounded(),
            y: 18 - CropEditorToolbar.glassRoom,
            width: fittingSize.width,
            height: fittingSize.height
        )
    }
}

private final class CropToolbarHost: NSHostingView<CropEditorToolbar> {
    override func hitTest(_ point: NSPoint) -> NSView? {
        let room = CropEditorToolbar.glassRoom
        guard frame.insetBy(dx: room, dy: room).contains(point) else { return nil }
        return super.hitTest(point)
    }
}

@MainActor
final class CropEditorSurface: NSView {
    private enum Drag {
        case move(original: CropEditorGeometry, start: CGPoint)
        case resize(original: CropEditorGeometry, handle: CropHandle, start: CGPoint)
        case rotate(previousAngle: CGFloat, rawAngle: CGFloat)
    }

    private let image: NSImage
    private weak var editor: CropEditor?
    private var drag: Drag?
    private var lastDragPoint: CGPoint?
    private let handleHitExtent: CGFloat = 18
    private let rotationHandleOffset: CGFloat = 34

    init(image: NSImage, editor: CropEditor) {
        self.image = image
        self.editor = editor
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(NSLocalizedString("Move image", comment: "Crop image interaction area"))
        setAccessibilityHelp([
            NSLocalizedString("Resize crop area", comment: "Crop resize accessibility hint"),
            NSLocalizedString("Rotate image", comment: "Crop rotate accessibility hint")
        ].joined(separator: ". "))
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { false }

    func geometryDidChange() {
        needsDisplay = true
        window?.invalidateCursorRects(for: self)
        setAccessibilityValue(editor.map { Int(($0.geometry.rotation * 180 / .pi).rounded()) })
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let editor, let context = NSGraphicsContext.current?.cgContext else { return }
        let geometry = editor.geometry
        context.clear(dirtyRect)

        NSColor.black.withAlphaComponent(0.72).setFill()
        dirtyRect.fill()

        context.saveGState()
        let outsideCrop = CGMutablePath()
        outsideCrop.addRect(bounds)
        outsideCrop.addRect(geometry.cropRect)
        context.addPath(outsideCrop)
        context.clip(using: .evenOdd)
        drawImage(geometry, fraction: 0.25, context: context)
        context.restoreGState()

        context.saveGState()
        context.clip(to: geometry.cropRect)
        drawImage(geometry, fraction: 1, context: context)
        context.restoreGState()

        drawCropFrame(geometry, context: context)
    }

    override func mouseDown(with event: NSEvent) {
        guard let editor else { return }
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        let geometry = editor.geometry

        if distance(point, rotationHandlePoint(for: geometry)) <= handleHitExtent {
            let center = CGPoint(x: geometry.cropRect.midX, y: geometry.cropRect.midY)
            drag = .rotate(
                previousAngle: atan2(point.y - center.y, point.x - center.x),
                rawAngle: geometry.rotation
            )
        } else if let handle = cropHandle(at: point, geometry: geometry) {
            drag = .resize(original: geometry, handle: handle, start: point)
        } else if geometry.cropRect.contains(point) {
            drag = .move(original: geometry, start: point)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        lastDragPoint = point
        updateDrag(at: point, flags: event.modifierFlags)
    }

    override func flagsChanged(with event: NSEvent) {
        // Re-evaluate from the original selection even when the pointer is still.
        if let lastDragPoint { updateDrag(at: lastDragPoint, flags: event.modifierFlags) }
        super.flagsChanged(with: event)
    }

    private func updateDrag(at point: CGPoint, flags: NSEvent.ModifierFlags) {
        guard let editor, let drag else { return }
        let shift = flags.contains(.shift)
        switch drag {
        case let .move(original, start):
            var updated = original
            updated.moveImage(
                by: CGSize(width: point.x - start.x, height: point.y - start.y),
                axisLocked: shift
            )
            editor.applyGeometry(updated)
        case let .resize(original, handle, start):
            var updated = original
            updated.resizeCrop(
                from: original,
                handle: handle,
                translation: CGSize(width: point.x - start.x, height: point.y - start.y),
                lockAspect: shift,
                fromCenter: flags.contains(.option)
            )
            editor.applyGeometry(updated)
        case let .rotate(previousAngle, rawAngle):
            var updated = editor.geometry
            let current = atan2(point.y - updated.cropRect.midY, point.x - updated.cropRect.midX)
            let angle = rawAngle + CropEditorGeometry.normalizedAngle(current - previousAngle)
            updated.setRotation(shift ? CropEditorGeometry.snappedRotation(angle) : angle)
            self.drag = .rotate(previousAngle: current, rawAngle: angle)
            editor.applyGeometry(updated)
        }
    }

    override func mouseUp(with _: NSEvent) {
        drag = nil
        lastDragPoint = nil
        window?.invalidateCursorRects(for: self)
    }

    override func scrollWheel(with event: NSEvent) {
        guard let editor else { return }
        let rawDelta = event.scrollingDeltaY
        let physicalDelta = event.isDirectionInvertedFromDevice ? -rawDelta : rawDelta
        let coefficient: CGFloat = event.hasPreciseScrollingDeltas ? 0.006 : 0.08
        var updated = editor.geometry
        updated.zoom(
            by: exp(physicalDelta * coefficient),
            around: convert(event.locationInWindow, from: nil)
        )
        editor.applyGeometry(updated)
    }

    override func magnify(with event: NSEvent) {
        guard let editor else { return }
        var updated = editor.geometry
        updated.zoom(
            by: max(1 + event.magnification, 0.05),
            around: convert(event.locationInWindow, from: nil)
        )
        editor.applyGeometry(updated)
    }

    override func rotate(with event: NSEvent) {
        guard let editor else { return }
        var updated = editor.geometry
        updated.setRotation(updated.rotation - CGFloat(event.rotation) * .pi / 180)
        editor.applyGeometry(updated)
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76:
            editor?.confirm()
        case 53:
            editor?.cancel()
        default:
            super.keyDown(with: event)
        }
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        guard let editor else { return }
        let geometry = editor.geometry
        addCursorRect(geometry.cropRect, cursor: drag == nil ? .openHand : .closedHand)
        addCursorRect(hitRect(around: rotationHandlePoint(for: geometry)), cursor: .crosshair)
        for handle in CropHandle.allCases {
            let cursor: NSCursor = switch handle {
            case .left, .right:
                .resizeLeftRight
            case .top, .bottom:
                .resizeUpDown
            default:
                .crosshair
            }
            addCursorRect(hitRect(around: point(for: handle, in: geometry.cropRect)), cursor: cursor)
        }
    }

    private func drawImage(_ geometry: CropEditorGeometry, fraction: CGFloat, context: CGContext) {
        context.saveGState()
        geometry.applyImageTransform(to: context)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(
            in: CGRect(
                x: -geometry.imageSize.width / 2,
                y: -geometry.imageSize.height / 2,
                width: geometry.imageSize.width,
                height: geometry.imageSize.height
            ),
            from: .zero,
            operation: .sourceOver,
            fraction: fraction,
            respectFlipped: false,
            hints: [.interpolation: NSImageInterpolation.high]
        )
        context.restoreGState()
    }

    private func drawCropFrame(_ geometry: CropEditorGeometry, context: CGContext) {
        context.saveGState()
        context.setStrokeColor(NSColor.black.withAlphaComponent(0.7).cgColor)
        context.setLineWidth(3)
        context.stroke(geometry.cropRect.insetBy(dx: 0.5, dy: 0.5))
        context.setStrokeColor(NSColor.white.withAlphaComponent(0.95).cgColor)
        context.setLineWidth(1)
        context.stroke(geometry.cropRect.insetBy(dx: 0.5, dy: 0.5))

        context.setStrokeColor(NSColor.white.withAlphaComponent(0.34).cgColor)
        context.setLineWidth(0.5)
        for fraction in [CGFloat(1) / 3, CGFloat(2) / 3] {
            let x = geometry.cropRect.minX + geometry.cropRect.width * fraction
            let y = geometry.cropRect.minY + geometry.cropRect.height * fraction
            context.move(to: CGPoint(x: x, y: geometry.cropRect.minY))
            context.addLine(to: CGPoint(x: x, y: geometry.cropRect.maxY))
            context.move(to: CGPoint(x: geometry.cropRect.minX, y: y))
            context.addLine(to: CGPoint(x: geometry.cropRect.maxX, y: y))
        }
        context.strokePath()

        let rotationPoint = rotationHandlePoint(for: geometry)
        let attachmentY = rotationPoint.y > geometry.cropRect.midY
            ? geometry.cropRect.maxY
            : geometry.cropRect.minY
        context.setStrokeColor(NSColor.white.withAlphaComponent(0.85).cgColor)
        context.setLineWidth(1)
        context.move(to: CGPoint(x: geometry.cropRect.midX, y: attachmentY))
        context.addLine(to: rotationPoint)
        context.strokePath()

        context.setShadow(
            offset: CGSize(width: 0, height: -1),
            blur: 3,
            color: NSColor.black.withAlphaComponent(0.55).cgColor
        )
        for handle in CropHandle.allCases {
            let center = point(for: handle, in: geometry.cropRect)
            let size: CGFloat = handle.movesLeft || handle.movesRight ? 9 : 8
            let rect = CGRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size)
            context.setFillColor(NSColor.white.cgColor)
            context.fillEllipse(in: rect)
        }
        context.setFillColor(NSColor.white.cgColor)
        context.fillEllipse(in: CGRect(x: rotationPoint.x - 6, y: rotationPoint.y - 6, width: 12, height: 12))
        context.restoreGState()
    }

    private func cropHandle(at point: CGPoint, geometry: CropEditorGeometry) -> CropHandle? {
        CropHandle.allCases.first {
            hitRect(around: self.point(for: $0, in: geometry.cropRect)).contains(point)
        }
    }

    private func point(for handle: CropHandle, in rect: CGRect) -> CGPoint {
        switch handle {
        case .topLeft: CGPoint(x: rect.minX, y: rect.maxY)
        case .top: CGPoint(x: rect.midX, y: rect.maxY)
        case .topRight: CGPoint(x: rect.maxX, y: rect.maxY)
        case .right: CGPoint(x: rect.maxX, y: rect.midY)
        case .bottomRight: CGPoint(x: rect.maxX, y: rect.minY)
        case .bottom: CGPoint(x: rect.midX, y: rect.minY)
        case .bottomLeft: CGPoint(x: rect.minX, y: rect.minY)
        case .left: CGPoint(x: rect.minX, y: rect.midY)
        }
    }

    private func rotationHandlePoint(for geometry: CropEditorGeometry) -> CGPoint {
        let crop = geometry.cropRect
        let y: CGFloat = if crop.maxY + rotationHandleOffset <= bounds.maxY - 8 {
            crop.maxY + rotationHandleOffset
        } else if crop.minY - rotationHandleOffset >= bounds.minY + 8 {
            crop.minY - rotationHandleOffset
        } else {
            // A screen-filling crop has no exterior margin. Keep the handle just
            // inside its top edge instead of making rotation unreachable.
            crop.maxY - 24
        }
        return CGPoint(x: crop.midX, y: y)
    }

    private func hitRect(around point: CGPoint) -> CGRect {
        CGRect(
            x: point.x - handleHitExtent,
            y: point.y - handleHitExtent,
            width: handleHitExtent * 2,
            height: handleHitExtent * 2
        )
    }

    private func distance(_ lhs: CGPoint, _ rhs: CGPoint) -> CGFloat {
        hypot(lhs.x - rhs.x, lhs.y - rhs.y)
    }
}
