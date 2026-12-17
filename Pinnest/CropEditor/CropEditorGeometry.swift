//
//  CropEditorGeometry.swift
//  Pinnest
//

import CoreGraphics
import Foundation

enum CropHandle: CaseIterable, Equatable {
    case topLeft
    case top
    case topRight
    case right
    case bottomRight
    case bottom
    case bottomLeft
    case left

    var movesLeft: Bool { self == .topLeft || self == .left || self == .bottomLeft }
    var movesRight: Bool { self == .topRight || self == .right || self == .bottomRight }
    var movesTop: Bool { self == .topLeft || self == .top || self == .topRight }
    var movesBottom: Bool { self == .bottomLeft || self == .bottom || self == .bottomRight }
}

/// Screen-space crop arithmetic. The source image remains untouched; this value only
/// describes how it is presented beneath an axis-aligned crop rectangle.
struct CropEditorGeometry: Equatable {
    static let maximumScale: CGFloat = 32
    static let preferredMinimumCropExtent: CGFloat = 40

    let imageSize: CGSize
    var imageCenter: CGPoint
    var imageScale: CGFloat
    // A rotated crop sometimes needs extra coverage. Don't turn that temporary
    // enlargement into the user's chosen zoom on each successive dial event.
    private var preferredScale: CGFloat = 1
    var rotation: CGFloat
    var cropRect: CGRect
    var reflection = ImageReflection()
    var bounds: CGRect
    var renderDensity: CGSize
    private(set) var minimumCropSize: CGSize

    init(imageSize: CGSize, pixelSize: CGSize, selection: CGRect, bounds: CGRect) {
        let selection = selection.standardized
        let width = selection.width > 0 ? selection.width : max(imageSize.width, 1)
        let height = selection.height > 0 ? selection.height : max(imageSize.height, 1)
        self.imageSize = CGSize(width: width, height: height)
        imageCenter = CGPoint(x: selection.midX, y: selection.midY)
        imageScale = 1
        rotation = 0
        self.bounds = bounds.standardized

        let intersection = selection.intersection(bounds).standardized
        if !intersection.isNull, intersection.width > 0, intersection.height > 0 {
            cropRect = intersection
        } else {
            // Pins normally retain a visible sliver. If a caller supplies a wholly
            // detached rectangle, recover with the closest useful crop rather than
            // presenting an editor with no controls at all.
            let fallbackSize = CGSize(
                width: min(width, max(bounds.width, 1)),
                height: min(height, max(bounds.height, 1))
            )
            let center = CGPoint(
                x: min(
                    max(selection.midX, bounds.minX + fallbackSize.width / 2),
                    bounds.maxX - fallbackSize.width / 2
                ),
                y: min(
                    max(selection.midY, bounds.minY + fallbackSize.height / 2),
                    bounds.maxY - fallbackSize.height / 2
                )
            )
            cropRect = CGRect(
                x: center.x - fallbackSize.width / 2,
                y: center.y - fallbackSize.height / 2,
                width: fallbackSize.width,
                height: fallbackSize.height
            )
            imageCenter = center
        }

        let safePixelSize = CGSize(
            width: pixelSize.width > 0 ? pixelSize.width : width,
            height: pixelSize.height > 0 ? pixelSize.height : height
        )
        renderDensity = CGSize(width: safePixelSize.width / width, height: safePixelSize.height / height)
        minimumCropSize = CGSize(
            width: min(Self.preferredMinimumCropExtent, cropRect.width),
            height: min(Self.preferredMinimumCropExtent, cropRect.height)
        )
        constrainImage()
    }

    var minimumCoveringScale: CGFloat {
        let cosine = abs(cos(rotation))
        let sine = abs(sin(rotation))
        let widthAlongImageX = cropRect.width * cosine + cropRect.height * sine
        let heightAlongImageY = cropRect.width * sine + cropRect.height * cosine
        return max(widthAlongImageX / imageSize.width, heightAlongImageY / imageSize.height)
    }

    var imageCorners: [CGPoint] {
        let halfWidth = imageSize.width * imageScale / 2
        let halfHeight = imageSize.height * imageScale / 2
        let xAxis = CGPoint(x: cos(rotation), y: sin(rotation))
        let yAxis = CGPoint(x: -sin(rotation), y: cos(rotation))
        return [
            point(x: -halfWidth, y: -halfHeight, xAxis: xAxis, yAxis: yAxis),
            point(x: halfWidth, y: -halfHeight, xAxis: xAxis, yAxis: yAxis),
            point(x: halfWidth, y: halfHeight, xAxis: xAxis, yAxis: yAxis),
            point(x: -halfWidth, y: halfHeight, xAxis: xAxis, yAxis: yAxis)
        ]
    }

    func imageContains(_ rect: CGRect, tolerance: CGFloat = 0.001) -> Bool {
        let halfWidth = imageSize.width * imageScale / 2 + tolerance
        let halfHeight = imageSize.height * imageScale / 2 + tolerance
        let xAxis = CGPoint(x: cos(rotation), y: sin(rotation))
        let yAxis = CGPoint(x: -sin(rotation), y: cos(rotation))
        return Self.corners(of: rect).allSatisfy { corner in
            let relative = CGPoint(x: corner.x - imageCenter.x, y: corner.y - imageCenter.y)
            return abs(Self.dot(relative, xAxis)) <= halfWidth
                && abs(Self.dot(relative, yAxis)) <= halfHeight
        }
    }

    mutating func moveImage(by translation: CGSize, axisLocked: Bool = false) {
        if axisLocked {
            let horizontal = abs(translation.width) >= abs(translation.height)
            // Test the inverse translation of the crop to keep the drag axis
            // fixed even when the rotated image hits a corner of the selection.
            let proposed = cropRect.offsetBy(
                dx: horizontal ? -translation.width : 0,
                dy: horizontal ? 0 : -translation.height
            )
            let limited = coveredRect(toward: proposed)
            imageCenter.x += cropRect.minX - limited.minX
            imageCenter.y += cropRect.minY - limited.minY
            return
        }
        imageCenter.x += translation.width
        imageCenter.y += translation.height
        constrainImage()
    }

    mutating func zoom(by factor: CGFloat, around anchor: CGPoint) {
        guard factor.isFinite, factor > 0 else { return }
        let oldScale = imageScale
        preferredScale = min(max(oldScale * factor, minimumCoveringScale), Self.maximumScale)
        imageScale = max(preferredScale, minimumCoveringScale)
        let applied = imageScale / oldScale
        imageCenter = CGPoint(
            x: anchor.x + (imageCenter.x - anchor.x) * applied,
            y: anchor.y + (imageCenter.y - anchor.y) * applied
        )
        constrainImage()
    }

    mutating func setRotation(_ angle: CGFloat) {
        guard angle.isFinite else { return }
        let delta = Self.normalizedAngle(angle - rotation)
        let anchor = CGPoint(x: cropRect.midX, y: cropRect.midY)
        let centre = Self.rotate(imageCenter, around: anchor, by: delta)
        rotation = angle
        let oldScale = imageScale
        imageScale = max(preferredScale, minimumCoveringScale)
        imageCenter = CGPoint(
            x: anchor.x + (centre.x - anchor.x) * imageScale / oldScale,
            y: anchor.y + (centre.y - anchor.y) * imageScale / oldScale
        )
        constrainImage()
    }

    mutating func resizeCrop(
        from original: CropEditorGeometry,
        handle: CropHandle,
        translation: CGSize,
        lockAspect: Bool = false,
        fromCenter: Bool = false
    ) {
        let start = original.cropRect
        let horizontal: CGFloat = handle.movesLeft ? -1 : (handle.movesRight ? 1 : 0)
        let vertical: CGFloat = handle.movesBottom ? -1 : (handle.movesTop ? 1 : 0)
        let multiplier: CGFloat = fromCenter ? 2 : 1
        let widthDelta = horizontal * translation.width * multiplier
        let heightDelta = vertical * translation.height * multiplier
        let maxWidth = fromCenter || horizontal == 0
            ? 2 * min(start.midX - bounds.minX, bounds.maxX - start.midX)
            : (handle.movesLeft ? start.maxX - bounds.minX : bounds.maxX - start.minX)
        let maxHeight = fromCenter || vertical == 0
            ? 2 * min(start.midY - bounds.minY, bounds.maxY - start.midY)
            : (handle.movesBottom ? start.maxY - bounds.minY : bounds.maxY - start.minY)

        let size: CGSize
        if lockAspect {
            // Project corner drags onto the original diagonal. For edge drags,
            // only the dragged axis contributes and the other stays centred.
            let width = horizontal == 0 ? 0 : start.width
            let height = vertical == 0 ? 0 : start.height
            let ratio = 1 + (width * widthDelta + height * heightDelta) / (width * width + height * height)
            let scale = Self.clamp(
                ratio,
                min: max(minimumCropSize.width / start.width, minimumCropSize.height / start.height),
                max: min(maxWidth / start.width, maxHeight / start.height)
            )
            size = CGSize(width: start.width * scale, height: start.height * scale)
        } else {
            size = CGSize(
                width: Self.clamp(start.width + widthDelta, min: minimumCropSize.width, max: maxWidth),
                height: Self.clamp(start.height + heightDelta, min: minimumCropSize.height, max: maxHeight)
            )
        }
        let desired = CGRect(
            x: start.minX + (start.width - size.width) * (fromCenter ? 0.5 : (1 - horizontal) / 2),
            y: start.minY + (start.height - size.height) * (fromCenter ? 0.5 : (1 - vertical) / 2),
            width: size.width, height: size.height
        )
        cropRect = original.coveredRect(toward: desired)
    }

    private func coveredRect(toward desired: CGRect) -> CGRect {
        if imageContains(desired) { return desired }

        // Interpolating inside a convex image preserves the anchor and ratio.
        var lower: CGFloat = 0
        var upper: CGFloat = 1
        for _ in 0 ..< 28 {
            let amount = (lower + upper) / 2
            let candidate = Self.interpolate(cropRect, desired, amount: amount)
            if imageContains(candidate) {
                lower = amount
            } else {
                upper = amount
            }
        }
        return Self.interpolate(cropRect, desired, amount: lower)
    }

    /// Reflect the entire source about the visible crop, not the source centre.
    /// A reflection through one axis reverses the preceding rotation (F·R = R⁻¹·F).
    mutating func reflect(_ flip: ImageReflection) {
        if flip.x < 0 { imageCenter.x = 2 * cropRect.midX - imageCenter.x }
        if flip.y < 0 { imageCenter.y = 2 * cropRect.midY - imageCenter.y }
        if flip.x != flip.y { rotation = -rotation }
        reflection.compose(flip)
    }

    func applyImageTransform(to context: CGContext) {
        context.translateBy(x: imageCenter.x, y: imageCenter.y)
        context.rotate(by: rotation)
        context.scaleBy(x: reflection.x * imageScale, y: reflection.y * imageScale)
    }

    /// Rebases a committed edit when its pin has moved, scaled, or made quarter turns.
    /// `quarterTurnDelta` is relative to the orientation used for the previous rebase.
    mutating func rebase(to newCrop: CGRect, in newBounds: CGRect, quarterTurnDelta: Int) {
        let turns = ((quarterTurnDelta % 4) + 4) % 4
        let oldCrop = cropRect
        let anchor = CGPoint(x: oldCrop.midX, y: oldCrop.midY)
        if turns != 0 {
            // Pin quarter turns are clockwise in AppKit's Y-up screen space.
            let angle = -CGFloat(turns) * .pi / 2
            imageCenter = Self.rotate(imageCenter, around: anchor, by: angle)
            rotation += Self.normalizedAngle(angle)
            if !turns.isMultiple(of: 2) {
                minimumCropSize = CGSize(width: minimumCropSize.height, height: minimumCropSize.width)
            }
        }

        let orientedSize = turns.isMultiple(of: 2)
            ? oldCrop.size
            : CGSize(width: oldCrop.height, height: oldCrop.width)
        let fullNewCrop = newCrop.standardized
        let newBounds = newBounds.standardized
        let xFactor = fullNewCrop.width / max(orientedSize.width, 0.0001)
        let yFactor = fullNewCrop.height / max(orientedSize.height, 0.0001)
        let factor = max((xFactor + yFactor) / 2, 0.0001)
        let relative = CGPoint(x: imageCenter.x - anchor.x, y: imageCenter.y - anchor.y)

        // Map against the complete pin frame first. Only the crop UI is clipped to
        // the screen; using its visible intersection as the transform anchor would
        // make the source image jump when a partially off-screen pin is reopened.
        imageCenter = CGPoint(
            x: fullNewCrop.midX + relative.x * factor,
            y: fullNewCrop.midY + relative.y * factor
        )
        imageScale *= factor
        preferredScale *= factor
        bounds = newBounds
        let visibleCrop = fullNewCrop.intersection(newBounds).standardized
        cropRect = visibleCrop.isNull || visibleCrop.isEmpty ? fullNewCrop : visibleCrop
        minimumCropSize = CGSize(
            width: min(minimumCropSize.width * factor, cropRect.width),
            height: min(minimumCropSize.height * factor, cropRect.height)
        )
        constrainImage()
    }

    mutating func constrainImage() {
        imageScale = max(min(imageScale, Self.maximumScale), minimumCoveringScale)

        let xAxis = CGPoint(x: cos(rotation), y: sin(rotation))
        let yAxis = CGPoint(x: -sin(rotation), y: cos(rotation))
        let projectionsX = Self.corners(of: cropRect).map { Self.dot($0, xAxis) }
        let projectionsY = Self.corners(of: cropRect).map { Self.dot($0, yAxis) }
        let halfWidth = imageSize.width * imageScale / 2
        let halfHeight = imageSize.height * imageScale / 2
        let centerX = Self.clamp(
            Self.dot(imageCenter, xAxis),
            min: projectionsX.max()! - halfWidth,
            max: projectionsX.min()! + halfWidth
        )
        let centerY = Self.clamp(
            Self.dot(imageCenter, yAxis),
            min: projectionsY.max()! - halfHeight,
            max: projectionsY.min()! + halfHeight
        )
        imageCenter = CGPoint(
            x: xAxis.x * centerX + yAxis.x * centerY,
            y: xAxis.y * centerX + yAxis.y * centerY
        )
    }

    private func point(x: CGFloat, y: CGFloat, xAxis: CGPoint, yAxis: CGPoint) -> CGPoint {
        CGPoint(
            x: imageCenter.x + xAxis.x * x + yAxis.x * y,
            y: imageCenter.y + xAxis.y * x + yAxis.y * y
        )
    }

    private static func corners(of rect: CGRect) -> [CGPoint] {
        [
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.maxY),
            CGPoint(x: rect.minX, y: rect.maxY)
        ]
    }

    private static func dot(_ lhs: CGPoint, _ rhs: CGPoint) -> CGFloat {
        lhs.x * rhs.x + lhs.y * rhs.y
    }

    private static func rotate(_ point: CGPoint, around anchor: CGPoint, by angle: CGFloat) -> CGPoint {
        let x = point.x - anchor.x
        let y = point.y - anchor.y
        let cosine = cos(angle)
        let sine = sin(angle)
        return CGPoint(
            x: anchor.x + x * cosine - y * sine,
            y: anchor.y + x * sine + y * cosine
        )
    }

    static func snappedRotation(_ radians: CGFloat) -> CGFloat {
        let step = CGFloat.pi / 12
        return (radians / step).rounded() * step
    }

    static func normalizedAngle(_ angle: CGFloat) -> CGFloat {
        atan2(sin(angle), cos(angle))
    }

    private static func clamp(_ value: CGFloat, min lower: CGFloat, max upper: CGFloat) -> CGFloat {
        Swift.min(Swift.max(value, lower), upper)
    }

    private static func interpolate(_ from: CGRect, _ to: CGRect, amount: CGFloat) -> CGRect {
        CGRect(
            x: from.origin.x + (to.origin.x - from.origin.x) * amount,
            y: from.origin.y + (to.origin.y - from.origin.y) * amount,
            width: from.width + (to.width - from.width) * amount,
            height: from.height + (to.height - from.height) * amount
        )
    }
}
