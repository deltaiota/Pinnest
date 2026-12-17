//
//  PinInteractionGeometryTests.swift
//  PinnestTests
//

import CoreGraphics
import Foundation
@testable import Pinnest
import Testing

@MainActor
struct PinInteractionGeometryTests {
    @Test func hitTestingDistinguishesMovementEdgesAndCornerZones() {
        let bounds = CGRect(x: 0, y: 0, width: 200, height: 100)

        #expect(PinInteractionGeometry.region(at: CGPoint(x: 100, y: 50), in: bounds) == .move)
        #expect(PinInteractionGeometry.region(at: CGPoint(x: 2, y: 50), in: bounds) == .edge(.left))
        #expect(PinInteractionGeometry.region(at: CGPoint(x: 198, y: 50), in: bounds) == .edge(.right))
        #expect(PinInteractionGeometry.region(at: CGPoint(x: 100, y: 98), in: bounds) == .edge(.top))
        #expect(PinInteractionGeometry.region(at: CGPoint(x: 100, y: 2), in: bounds) == .edge(.bottom))
        #expect(
            PinInteractionGeometry.region(at: CGPoint(x: 2, y: 98), in: bounds)
                == .cornerRotation(.topLeft)
        )
        #expect(
            PinInteractionGeometry.region(at: CGPoint(x: 12, y: 88), in: bounds)
                == .cornerResize(.topLeft)
        )
        #expect(
            PinInteractionGeometry.region(at: CGPoint(x: 188, y: 12), in: bounds)
                == .cornerResize(.bottomRight)
        )
    }

    @Test func outerCornerRimRemainsUsableAroundRoundedFrames() {
        let bounds = CGRect(x: 0, y: 0, width: 200, height: 100)

        #expect(
            PinInteractionGeometry.region(at: CGPoint(x: 4, y: 80), in: bounds)
                == .cornerRotation(.topLeft)
        )
        #expect(
            PinInteractionGeometry.region(at: CGPoint(x: 20, y: 96), in: bounds)
                == .cornerRotation(.topLeft)
        )
        #expect(
            PinInteractionGeometry.region(at: CGPoint(x: 9, y: 79), in: bounds)
                == .cornerResize(.topLeft)
        )
    }

    @Test func tinyPinsRemainAnUnobstructedMoveSurface() {
        let narrow = CGRect(x: 0, y: 0, width: 30, height: 100)
        let short = CGRect(x: 0, y: 0, width: 100, height: 30)
        let threshold = CGRect(x: 0, y: 0, width: 44, height: 44)

        #expect(PinInteractionGeometry.region(at: CGPoint(x: 1, y: 99), in: narrow) == .move)
        #expect(PinInteractionGeometry.region(at: CGPoint(x: 99, y: 1), in: short) == .move)
        #expect(PinInteractionGeometry.region(at: CGPoint(x: 1, y: 43), in: threshold) == .move)
    }

    @Test func edgeScaleUsesTheMouseDownSnapshotAndExcludesTheFixedFrame() {
        let frame = CGRect(x: 100, y: 200, width: 220, height: 120)

        let scale = PinInteractionGeometry.scale(
            dragging: .right,
            from: CGPoint(x: 320, y: 260),
            to: CGPoint(x: 370, y: 260),
            originalFrame: frame,
            originalScale: 2,
            frameInset: 10,
            symmetric: false
        )

        #expect(scale == 2.5)
    }

    @Test func optionEdgeScaleMovesBothSidesAroundTheCentre() {
        let frame = CGRect(x: 100, y: 200, width: 220, height: 120)

        let scale = PinInteractionGeometry.scale(
            dragging: .left,
            from: CGPoint(x: 100, y: 260),
            to: CGPoint(x: 50, y: 260),
            originalFrame: frame,
            originalScale: 2,
            frameInset: 10,
            symmetric: true
        )

        #expect(scale == 3)
        #expect(
            PinInteractionGeometry.anchor(for: .left, in: frame, symmetric: true)
                == CGPoint(x: 210, y: 260)
        )
    }

    @Test func cornerScaleProjectsDiagonalMotionAndOptionDoublesIt() {
        let frame = CGRect(x: 100, y: 200, width: 220, height: 120)
        let start = CGPoint(x: frame.maxX, y: frame.maxY)
        let current = CGPoint(x: frame.maxX + 20, y: frame.maxY + 10)

        let ordinary = PinInteractionGeometry.scale(
            dragging: .topRight,
            from: start,
            to: current,
            originalFrame: frame,
            originalScale: 2,
            frameInset: 10,
            symmetric: false
        )
        let symmetric = PinInteractionGeometry.scale(
            dragging: .topRight,
            from: start,
            to: current,
            originalFrame: frame,
            originalScale: 2,
            frameInset: 10,
            symmetric: true
        )

        #expect(abs(ordinary - 2.2) < 0.000_001)
        #expect(abs(symmetric - 2.4) < 0.000_001)
    }

    @Test func ordinaryEdgeDragFixesTheOppositeEdgeMidpoint() {
        let frame = CGRect(x: 100, y: 200, width: 220, height: 120)

        #expect(
            PinInteractionGeometry.anchor(for: .left, in: frame, symmetric: false)
                == CGPoint(x: 320, y: 260)
        )
        #expect(
            PinInteractionGeometry.anchor(for: .top, in: frame, symmetric: false)
                == CGPoint(x: 210, y: 200)
        )
    }

    @Test func ordinaryCornerDragFixesTheOppositeCorner() {
        let frame = CGRect(x: 100, y: 200, width: 220, height: 120)

        #expect(
            PinInteractionGeometry.anchor(for: .topLeft, in: frame, symmetric: false)
                == CGPoint(x: frame.maxX, y: frame.minY)
        )
        #expect(
            PinInteractionGeometry.anchor(for: .bottomRight, in: frame, symmetric: false)
                == CGPoint(x: frame.minX, y: frame.maxY)
        )
        #expect(
            PinInteractionGeometry.anchor(for: .bottomRight, in: frame, symmetric: true)
                == CGPoint(x: frame.midX, y: frame.midY)
        )
    }

    @Test func consecutiveCornerMotionAccumulatesAcrossTheAngleSeam() throws {
        let centre = CGPoint.zero
        let degrees = { (value: CGFloat) -> CGFloat in value * .pi / 180 }
        let point = { (degreesValue: CGFloat) -> CGPoint in
            let angle = degrees(degreesValue)
            return CGPoint(x: cos(angle) * 10, y: sin(angle) * 10)
        }

        let clockwise = try #require(PinInteractionGeometry.clockwiseAngleDelta(
            from: point(0), to: point(-90), around: centre
        ))
        #expect(abs(clockwise - .pi / 2) < 0.001)

        let acrossSeam = try #require(PinInteractionGeometry.clockwiseAngleDelta(
            from: point(-170), to: point(170), around: centre
        ))
        #expect(abs(acrossSeam - degrees(20)) < 0.001)
    }

    @Test func rotationStepsAtEachHalfwayPoint() {
        let degrees = { (value: CGFloat) -> CGFloat in value * .pi / 180 }

        #expect(PinInteractionGeometry.rotationStep(
            accumulatedAngle: degrees(44), completedSteps: 0, previousStep: nil
        ) == nil)
        #expect(PinInteractionGeometry.rotationStep(
            accumulatedAngle: degrees(46), completedSteps: 0, previousStep: nil
        ) == 1)
        #expect(PinInteractionGeometry.rotationStep(
            accumulatedAngle: degrees(134), completedSteps: 1, previousStep: 1
        ) == nil)
        #expect(PinInteractionGeometry.rotationStep(
            accumulatedAngle: degrees(136), completedSteps: 1, previousStep: 1
        ) == 1)
        #expect(PinInteractionGeometry.rotationStep(
            accumulatedAngle: degrees(-46), completedSteps: 0, previousStep: nil
        ) == -1)
    }

    @Test func reversingAStepUsesHysteresis() {
        let degrees = { (value: CGFloat) -> CGFloat in value * .pi / 180 }

        #expect(PinInteractionGeometry.rotationStep(
            accumulatedAngle: degrees(43), completedSteps: 1, previousStep: 1
        ) == nil)
        #expect(PinInteractionGeometry.rotationStep(
            accumulatedAngle: degrees(39), completedSteps: 1, previousStep: 1
        ) == -1)
        #expect(PinInteractionGeometry.rotationStep(
            accumulatedAngle: degrees(49), completedSteps: 0, previousStep: -1
        ) == nil)
        #expect(PinInteractionGeometry.rotationStep(
            accumulatedAngle: degrees(51), completedSteps: 0, previousStep: -1
        ) == 1)
    }
}
