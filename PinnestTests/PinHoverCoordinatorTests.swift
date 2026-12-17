//
//  PinHoverCoordinatorTests.swift
//  PinnestTests
//

import AppKit
@testable import Pinnest
import Testing

extension PinWindowSuite {
    @Suite(.serialized)
    @MainActor
    struct HoverCoordinator {
        @Test func dwellRejectsFastPassesAndExternalDrags() async throws {
            let manager = PinManager(hoverMonitoring: false)
            defer { manager.closeAll() }
            manager.pin(PinTest.image(width: 260, height: 180))
            let pin = manager.pins[0]
            let imagePoint = CGPoint(x: pin.exactFrame.midX, y: pin.exactFrame.midY)
            let outside = CGPoint(x: pin.screenFrame.minX, y: pin.screenFrame.minY)

            manager.updateHover(at: imagePoint)
            try await PinTest.settle(0.08)
            manager.updateHover(at: outside)
            try await PinTest.settle(0.1)
            #expect(!pin.state.isToolbarVisible)

            manager.updateHover(at: imagePoint, dragging: true)
            try await PinTest.settle(0.18)
            #expect(!pin.state.isToolbarVisible)

            manager.updateHover(at: imagePoint)
            try await PinTest.settle(0.18)
            #expect(pin.state.isToolbarVisible)
        }

        @Test func traversingALargePinWaitsForAPause() async throws {
            let manager = PinManager(hoverMonitoring: false)
            defer { manager.closeAll() }
            manager.pin(PinTest.image(width: 500, height: 200))
            let pin = manager.pins[0]
            let frame = pin.exactFrame
            for offset in [-90, -30, 30, 90] {
                manager.updateHover(at: CGPoint(x: frame.midX + CGFloat(offset), y: frame.midY))
                try await PinTest.settle(0.06)
                #expect(!pin.state.isToolbarVisible)
            }
            let appeared = try await PinTest.wait { pin.state.isToolbarVisible }
            #expect(appeared)
        }

        @Test func repeatedOutsideEventsDoNotRestartHideDelay() async throws {
            let manager = PinManager(hoverMonitoring: false)
            defer { manager.closeAll() }
            manager.pin(PinTest.image(width: 260, height: 180))
            let pin = manager.pins[0]
            let imagePoint = CGPoint(x: pin.exactFrame.midX, y: pin.exactFrame.midY)
            let outside = CGPoint(x: pin.screenFrame.minX, y: pin.screenFrame.minY)

            manager.updateHover(at: imagePoint)
            try await PinTest.settle(0.18)
            #expect(pin.state.isToolbarVisible)

            manager.updateHover(at: outside)
            try await PinTest.settle(0.12)
            manager.updateHover(at: CGPoint(x: outside.x + 1, y: outside.y + 1))
            try await PinTest.settle(0.1)
            #expect(!pin.state.isToolbarVisible)
        }

        @Test func overlappingPinsChooseActualFrontmostWindow() async throws {
            let manager = PinManager(hoverMonitoring: false)
            defer { manager.closeAll() }
            manager.pin(PinTest.image(width: 240, height: 160))
            manager.pin(PinTest.image(width: 240, height: 160))
            let back = manager.pins[1]
            let front = manager.pins[0]
            back.move(by: CGSize(
                width: front.exactFrame.midX - back.exactFrame.midX,
                height: front.exactFrame.midY - back.exactFrame.midY
            ))
            front.panel.orderFrontRegardless()
            try await PinTest.settle(0.05)

            manager.updateHover(at: CGPoint(x: front.exactFrame.midX, y: front.exactFrame.midY))
            try await PinTest.settle(0.18)

            #expect(front.state.isToolbarVisible)
            #expect(!back.state.isToolbarVisible)
        }

        @Test func piercingUsesTopOfClippedVisibleImage() async throws {
            let manager = PinManager(hoverMonitoring: false)
            defer { manager.closeAll() }
            manager.pin(PinTest.image(width: 300, height: 200))
            let pin = manager.pins[0]
            pin.togglePiercing()
            pin.move(by: CGSize(width: 0, height: pin.screenFrame.height * 2))
            let visible = pin.exactFrame.intersection(pin.screenFrame)
            let x = min(max(pin.exactFrame.midX, visible.minX + 2), visible.maxX - 2)

            manager.updateHover(at: CGPoint(x: x, y: visible.midY))
            try await PinTest.settle(0.18)
            #expect(!pin.state.isToolbarVisible)

            manager.updateHover(at: CGPoint(x: x, y: visible.maxY - 2))
            try await PinTest.settle(0.18)
            #expect(pin.state.isToolbarVisible)
            manager.updateHover(at: CGPoint(x: x, y: visible.midY))
            try await PinTest.settle(0.24)
            #expect(pin.state.isToolbarVisible)
        }

        @Test func piercingReopensFromTheImageAndKeepsTheToolbarClickable() async throws {
            let manager = PinManager(hoverMonitoring: false)
            defer { manager.closeAll() }
            manager.pin(PinTest.image(width: 260, height: 180))
            let pin = manager.pins[0]
            let centre = CGPoint(x: pin.exactFrame.midX, y: pin.exactFrame.midY)
            let outside = CGPoint(x: pin.screenFrame.minX, y: pin.screenFrame.minY)
            let toolbar = try #require(pin.panel.childWindows?.first { $0 is ToolbarPanel })
            manager.updateHover(at: centre)
            try #require(try await PinTest.wait { pin.state.isToolbarVisible })
            let menu = PinOptionsMenu(controller: pin).makeMenu()
            menu.performActionForItem(at: 1)
            try #require(try await PinTest.wait { pin.state.isPiercing })
            manager.updateHover(at: outside)
            manager.optionsClosed(for: pin, selected: true)
            try await PinTest.settle(0.35)
            #expect(pin.state.isToolbarVisible)
            try #require(try await PinTest.wait { !pin.state.isToolbarVisible })

            manager.updateHover(at: centre, dragging: true)
            try await PinTest.settle(PinHoverCoordinator.piercingDwellDelay + 0.05)
            #expect(!pin.state.isToolbarVisible)
            manager.updateHover(at: centre)
            try #require(try await PinTest.wait { pin.state.isToolbarVisible && toolbar.alphaValue == 1 })
            #expect(pin.panel.ignoresMouseEvents && !toolbar.ignoresMouseEvents)
            #expect(PinTest.hitWindow(at: centre) != pin.panel.windowNumber)
            let button = CGPoint(x: toolbar.frame.midX, y: toolbar.frame.midY)
            manager.updateHover(at: button)
            #expect(PinTest.hitWindow(at: button) == toolbar.windowNumber)
            PinOptionsMenu(controller: pin).makeMenu().performActionForItem(at: 1)
            try #require(try await PinTest.wait { !pin.state.isPiercing })
            #expect(!pin.panel.ignoresMouseEvents)
        }

        @Test func consecutiveMenuSelectionsProtectTheToolbarUntilThePointerReturns() async throws {
            let manager = PinManager(hoverMonitoring: false)
            defer { manager.closeAll() }
            manager.pin(PinTest.image(width: 220, height: 160))
            manager.pin(PinTest.image(width: 220, height: 160))
            let pin = manager.pins[0], other = manager.pins[1]
            other.move(by: CGSize(width: 330, height: 0))
            let otherPoint = CGPoint(x: other.exactFrame.midX, y: other.exactFrame.midY)
            manager.updateHover(at: CGPoint(x: pin.exactFrame.midX, y: pin.exactFrame.midY))
            try #require(try await PinTest.wait { pin.state.isToolbarVisible })
            pin.toggleFrame()
            manager.optionsClosed(for: pin, selected: true)
            manager.updateHover(at: otherPoint)
            try await PinTest.settle(0.48)
            #expect(pin.state.isToolbarVisible && !other.state.isToolbarVisible)
            pin.toggleStubborn()
            manager.optionsClosed(for: pin, selected: true)
            try await PinTest.settle(0.6)
            #expect(pin.state.isToolbarVisible && !other.state.isToolbarVisible)
            let toolbar = try #require(pin.chrome?.frame)
            manager.updateHover(at: CGPoint(x: toolbar.midX, y: toolbar.midY))
            try await PinTest.settle(0.52)
            #expect(pin.state.isToolbarVisible && !other.state.isToolbarVisible)
            manager.optionsClosed(for: pin, selected: false)
            manager.updateHover(at: otherPoint)
            try await PinTest.settle(0.32)
            #expect(!pin.state.isToolbarVisible && other.state.isToolbarVisible)
        }

        @Test func toolbarAndTaperedGapMaintainButCannotAcquire() async throws {
            let manager = PinManager(hoverMonitoring: false)
            defer { manager.closeAll() }
            manager.pin(PinTest.image(width: 260, height: 180))
            let pin = manager.pins[0]
            let toolbar = try #require(pin.chrome?.frame)
            let image = pin.exactFrame.intersection(pin.screenFrame)
            let toolbarPoint = CGPoint(x: toolbar.midX, y: toolbar.midY)
            let corridorPoint = try #require(corridorCentre(image: image, toolbar: toolbar))

            manager.updateHover(at: toolbarPoint)
            try await PinTest.settle(0.18)
            #expect(!pin.state.isToolbarVisible)
            manager.updateHover(at: corridorPoint)
            try await PinTest.settle(0.18)
            #expect(!pin.state.isToolbarVisible)

            manager.updateHover(at: CGPoint(x: image.midX, y: image.midY))
            try await PinTest.settle(0.18)
            #expect(pin.state.isToolbarVisible)
            manager.updateHover(at: corridorPoint)
            try await PinTest.settle(0.24)
            #expect(pin.state.isToolbarVisible)
        }

        @Test func editingAndToolbarDragLockTheActiveToolbar() async throws {
            let manager = PinManager(hoverMonitoring: false)
            defer { manager.closeAll() }
            manager.pin(PinTest.image(width: 260, height: 180))
            let pin = manager.pins[0]
            let imagePoint = CGPoint(x: pin.exactFrame.midX, y: pin.exactFrame.midY)
            let outside = CGPoint(x: pin.screenFrame.minX, y: pin.screenFrame.minY)

            manager.updateHover(at: imagePoint)
            try await PinTest.settle(0.18)
            pin.beginEditingNumber(.scale)
            manager.updateHover(at: outside)
            try await PinTest.settle(0.24)
            #expect(pin.state.isToolbarVisible)
            pin.endEditingNumber()
            manager.updateHover(at: outside)
            try await PinTest.settle(0.22)
            #expect(!pin.state.isToolbarVisible)

            manager.updateHover(at: imagePoint)
            try await PinTest.settle(0.18)
            let toolbar = try #require(pin.chrome?.frame)
            let toolbarPoint = CGPoint(x: toolbar.midX, y: toolbar.midY)
            manager.updateHover(at: toolbarPoint)
            pin.setHint(.copy)
            manager.updateHover(at: outside, dragging: true)
            try await PinTest.settle(0.24)
            #expect(pin.state.isToolbarVisible)
            #expect(pin.state.hoveredHint == nil)
            manager.updateHover(at: outside)
            try await PinTest.settle(0.22)
            #expect(!pin.state.isToolbarVisible)
        }

        @Test func hintWarmupEndsAfterLeavingToolbar() async throws {
            let manager = PinManager(hoverMonitoring: false)
            defer { manager.closeAll() }
            manager.pin(PinTest.image(width: 260, height: 180))
            let pin = manager.pins[0]
            let imagePoint = CGPoint(x: pin.exactFrame.midX, y: pin.exactFrame.midY)

            manager.updateHover(at: imagePoint)
            try await PinTest.settle(0.18)
            let toolbar = try #require(pin.chrome?.frame)
            let toolbarPoint = CGPoint(x: toolbar.midX, y: toolbar.midY)
            let corridorPoint = try #require(corridorCentre(
                image: pin.exactFrame.intersection(pin.screenFrame),
                toolbar: toolbar
            ))

            manager.updateHover(at: toolbarPoint)
            manager.updateHover(at: toolbarPoint, dragging: true)
            manager.updateHover(at: toolbarPoint)
            pin.setHint(.copy)
            manager.updateHover(at: toolbarPoint)
            #expect(pin.state.hoveredHint == nil)

            manager.updateHover(at: corridorPoint)
            pin.setHint(.copy)
            manager.updateHover(at: toolbarPoint)
            #expect(pin.state.hoveredHint == .copy)
        }

        private func corridorCentre(image: CGRect, toolbar: CGRect) -> CGPoint? {
            if toolbar.minY >= image.maxY {
                return CGPoint(x: toolbar.midX, y: (image.maxY + toolbar.minY) / 2)
            }
            if toolbar.maxY <= image.minY {
                return CGPoint(x: toolbar.midX, y: (toolbar.maxY + image.minY) / 2)
            }
            return nil
        }
    }
}
