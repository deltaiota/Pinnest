//
//  PinInteractionGeometry.swift
//  Pinnest
//

import CoreGraphics
import Foundation

enum PinInteractionEdge: CaseIterable, Equatable {
    case left
    case right
    case top
    case bottom
}

enum PinInteractionCorner: CaseIterable, Equatable {
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight
}

enum PinInteractionRegion: Equatable {
    case move
    case edge(PinInteractionEdge)
    case cornerResize(PinInteractionCorner)
    case cornerRotation(PinInteractionCorner)
}

/// Geometry for the native interaction surface. Keeping this independent of AppKit
/// makes each gesture derive from its mouse-down snapshot rather than from a window
/// that is changing underneath it.
enum PinInteractionGeometry {
    static let minimumInteractiveExtent: CGFloat = 44
    static let edgeHitWidth: CGFloat = 8
    static let cornerHitExtent: CGFloat = 22
    static let cornerRotationRimWidth: CGFloat = 8
    static let rotationHalfwayThreshold: CGFloat = .pi / 4
    static let rotationHysteresis: CGFloat = .pi / 36

    static func region(at point: CGPoint, in bounds: CGRect) -> PinInteractionRegion {
        guard bounds.width > minimumInteractiveExtent,
              bounds.height > minimumInteractiveExtent
        else {
            return .move
        }

        let leftDistance = point.x - bounds.minX
        let rightDistance = bounds.maxX - point.x
        let bottomDistance = point.y - bounds.minY
        let topDistance = bounds.maxY - point.y

        if let (corner, horizontalDistance, verticalDistance) = corner(
            leftDistance: leftDistance,
            rightDistance: rightDistance,
            bottomDistance: bottomDistance,
            topDistance: topDistance
        ) {
            if min(horizontalDistance, verticalDistance) <= cornerRotationRimWidth {
                return .cornerRotation(corner)
            }
            return .cornerResize(corner)
        }

        if leftDistance <= edgeHitWidth { return .edge(.left) }
        if rightDistance <= edgeHitWidth { return .edge(.right) }
        if topDistance <= edgeHitWidth { return .edge(.top) }
        if bottomDistance <= edgeHitWidth { return .edge(.bottom) }
        return .move
    }

    private static func corner(
        leftDistance: CGFloat,
        rightDistance: CGFloat,
        bottomDistance: CGFloat,
        topDistance: CGFloat
    ) -> (PinInteractionCorner, CGFloat, CGFloat)? {
        if leftDistance <= cornerHitExtent, topDistance <= cornerHitExtent {
            return (.topLeft, leftDistance, topDistance)
        }
        if rightDistance <= cornerHitExtent, topDistance <= cornerHitExtent {
            return (.topRight, rightDistance, topDistance)
        }
        if leftDistance <= cornerHitExtent, bottomDistance <= cornerHitExtent {
            return (.bottomLeft, leftDistance, bottomDistance)
        }
        if rightDistance <= cornerHitExtent, bottomDistance <= cornerHitExtent {
            return (.bottomRight, rightDistance, bottomDistance)
        }
        return nil
    }

    /// Scale implied by an edge drag. `frameInset` is excluded because the frame is a
    /// fixed-width decoration, not part of the image that scales. Holding Option doubles
    /// the change because the opposite edge moves by the same amount around the centre.
    static func scale(
        dragging edge: PinInteractionEdge,
        from start: CGPoint,
        to current: CGPoint,
        originalFrame: CGRect,
        originalScale: CGFloat,
        frameInset: CGFloat,
        symmetric: Bool
    ) -> CGFloat {
        let outerExtent: CGFloat
        let outwardDelta: CGFloat

        switch edge {
        case .left:
            outerExtent = originalFrame.width
            outwardDelta = start.x - current.x
        case .right:
            outerExtent = originalFrame.width
            outwardDelta = current.x - start.x
        case .top:
            outerExtent = originalFrame.height
            outwardDelta = current.y - start.y
        case .bottom:
            outerExtent = originalFrame.height
            outwardDelta = start.y - current.y
        }

        let imageExtent = outerExtent - 2 * frameInset
        guard imageExtent > 0 else { return originalScale }
        let multiplier: CGFloat = symmetric ? 2 : 1
        return originalScale * (imageExtent + outwardDelta * multiplier) / imageExtent
    }

    /// Scale implied by projecting a corner drag onto the image diagonal. This keeps
    /// resizing stable when the pointer does not travel along a perfect diagonal.
    static func scale(
        dragging corner: PinInteractionCorner,
        from start: CGPoint,
        to current: CGPoint,
        originalFrame: CGRect,
        originalScale: CGFloat,
        frameInset: CGFloat,
        symmetric: Bool
    ) -> CGFloat {
        let imageSize = CGSize(
            width: originalFrame.width - 2 * frameInset,
            height: originalFrame.height - 2 * frameInset
        )
        let squaredDiagonal = imageSize.width * imageSize.width + imageSize.height * imageSize.height
        guard imageSize.width > 0, imageSize.height > 0, squaredDiagonal > 0 else {
            return originalScale
        }

        let delta = CGSize(width: current.x - start.x, height: current.y - start.y)
        let outwardDelta = switch corner {
        case .topLeft:
            CGSize(width: -delta.width, height: delta.height)
        case .topRight:
            CGSize(width: delta.width, height: delta.height)
        case .bottomLeft:
            CGSize(width: -delta.width, height: -delta.height)
        case .bottomRight:
            CGSize(width: delta.width, height: -delta.height)
        }
        let multiplier: CGFloat = symmetric ? 2 : 1
        let projectedGrowth = (
            outwardDelta.width * imageSize.width + outwardDelta.height * imageSize.height
        ) * multiplier / squaredDiagonal
        return originalScale * (1 + projectedGrowth)
    }

    static func anchor(
        for edge: PinInteractionEdge,
        in originalFrame: CGRect,
        symmetric: Bool
    ) -> CGPoint {
        if symmetric {
            return CGPoint(x: originalFrame.midX, y: originalFrame.midY)
        }

        switch edge {
        case .left:
            return CGPoint(x: originalFrame.maxX, y: originalFrame.midY)
        case .right:
            return CGPoint(x: originalFrame.minX, y: originalFrame.midY)
        case .top:
            return CGPoint(x: originalFrame.midX, y: originalFrame.minY)
        case .bottom:
            return CGPoint(x: originalFrame.midX, y: originalFrame.maxY)
        }
    }

    static func anchor(
        for corner: PinInteractionCorner,
        in originalFrame: CGRect,
        symmetric: Bool
    ) -> CGPoint {
        if symmetric {
            return CGPoint(x: originalFrame.midX, y: originalFrame.midY)
        }

        return switch corner {
        case .topLeft:
            CGPoint(x: originalFrame.maxX, y: originalFrame.minY)
        case .topRight:
            CGPoint(x: originalFrame.minX, y: originalFrame.minY)
        case .bottomLeft:
            CGPoint(x: originalFrame.maxX, y: originalFrame.maxY)
        case .bottomRight:
            CGPoint(x: originalFrame.minX, y: originalFrame.maxY)
        }
    }

    /// Clockwise angular travel between consecutive pointer locations. Sampling
    /// consecutive points lets a drag accumulate multiple turns without jumping at
    /// the ±π seam.
    static func clockwiseAngleDelta(
        from previous: CGPoint,
        to current: CGPoint,
        around centre: CGPoint
    ) -> CGFloat? {
        let previousVector = CGPoint(x: previous.x - centre.x, y: previous.y - centre.y)
        let currentVector = CGPoint(x: current.x - centre.x, y: current.y - centre.y)
        guard hypot(previousVector.x, previousVector.y) > 0,
              hypot(currentVector.x, currentVector.y) > 0
        else { return nil }

        var delta = atan2(previousVector.y, previousVector.x) - atan2(currentVector.y, currentVector.x)
        while delta > .pi { delta -= 2 * .pi }
        while delta < -.pi { delta += 2 * .pi }
        return delta
    }

    /// Returns one discrete quarter-turn after crossing the halfway point. A small
    /// dead band applies only when reversing the previous step, preventing pointer
    /// noise at 45° from repeatedly toggling the orientation.
    static func rotationStep(
        accumulatedAngle: CGFloat,
        completedSteps: Int,
        previousStep: Int?,
        hysteresis: CGFloat = rotationHysteresis
    ) -> Int? {
        let quarterTurn = CGFloat.pi / 2
        let upper = CGFloat(completedSteps) * quarterTurn + rotationHalfwayThreshold
            + (previousStep == -1 ? hysteresis : 0)
        if accumulatedAngle >= upper { return 1 }

        let lower = CGFloat(completedSteps) * quarterTurn - rotationHalfwayThreshold
            - (previousStep == 1 ? hysteresis : 0)
        if accumulatedAngle <= lower { return -1 }
        return nil
    }
}
