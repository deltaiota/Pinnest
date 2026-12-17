import AppKit
@testable import Pinnest
import Testing

extension PinWindowSuite {
    @Suite(.serialized)
    @MainActor
    struct Rotation {
        @Test func everyAnimationFrameClearsTheToolbar() {
            let screen = CGRect(x: -1400, y: -100, width: 1400, height: 900)
            for top in [CGFloat(780), 460] {
                let pin = CGRect(x: -870, y: top - 290, width: 130, height: 290)
                let toolbar = PinGeometry.toolbarFrame(
                    pin: pin,
                    size: CGSize(width: 410, height: 34),
                    screen: screen
                )
                let layout = PinTurn(pin: pin, toolbar: toolbar, screen: screen)
                for degree in 0 ... 90 {
                    let centre = layout.centre(at: CGFloat(degree) / 90)
                    let angle = CGFloat(degree) * .pi / 180
                    for dx in [-pin.width / 2, pin.width / 2] {
                        for dy in [-pin.height / 2, pin.height / 2] {
                            let y = centre.y + dx * sin(angle) + dy * cos(angle)
                            if toolbar.maxY <= pin.minY {
                                #expect(y >= pin.minY - 0.001)
                            } else {
                                #expect(y <= pin.maxY + 0.001)
                            }
                        }
                    }
                }
            }
        }

        @Test func landingKeepsToolbarAnchorWhenItsAutomaticSideWouldFlip() async throws {
            for framed in [false, true] {
                let manager = PinManager(hoverMonitoring: false)
                defer { manager.closeAll() }
                manager.pin(PinTest.image(width: 120, height: 260))
                let pin = manager.pins[0]
                if framed { pin.toggleFrame() }
                pin.move(by: CGSize(width: 0, height: pin.screenFrame.maxY - pin.exactFrame.maxY - 2))
                pin.setToolbar(visible: true)
                let original = pin.exactFrame
                let toolbar = try #require(pin.chrome?.frame)
                try #require(toolbar.maxY < original.minY)
                let target = pin.rotationLayout.target
                #expect(target.width == original.height)
                #expect(target.height == original.width)
                #expect(target.minY == original.minY)

                pin.rotate()
                #expect(pin.isTransforming)
                #expect(pin.chrome?.frame == toolbar)
                let finished = try await PinTest.wait { !pin.isTransforming }
                try #require(finished)
                #expect(pin.chrome?.frame == toolbar)
                #expect(pin.exactFrame == target)
                #expect(abs(pin.panel.frame.minY - target.minY) < 1)

                pin.rotate(clockwise: false)
                let returned = try await PinTest.wait { !pin.isTransforming }
                try #require(returned)
                #expect(pin.exactFrame == original)
                #expect(pin.chrome?.frame == toolbar)
            }
        }

        @Test func dragTurnsQueueAndReverseBeforeRelease() async throws {
            let manager = PinManager(hoverMonitoring: false)
            defer { manager.closeAll() }
            manager.pin(PinTest.image(width: 240, height: 120))
            let pin = manager.pins[0]
            let original = pin.exactFrame

            pin.beginImageDrag()
            pin.rotateDuringDrag(clockwise: true)
            #expect(pin.state.quarterTurns == 1)
            pin.rotateDuringDrag(clockwise: true)
            #expect(pin.state.quarterTurns == 2)
            pin.rotateDuringDrag(clockwise: false)
            #expect(pin.state.quarterTurns == 1)
            pin.rotateDuringDrag(clockwise: false)
            #expect(pin.state.quarterTurns == 0)
            #expect(pin.exactFrame == original)
            pin.endImageDrag()

            let finished = try await PinTest.wait { !pin.isTransforming }
            try #require(finished)
            #expect(pin.state.quarterTurns == 0)
            #expect(pin.exactFrame == original)
            #expect(pin.pendingTurns.isEmpty)
        }

        @Test func resetAnimatesWithoutLosingAnyOrientationOrToolbarAnchor() async throws {
            for sourceTurns in 0 ... 3 {
                let manager = PinManager(hoverMonitoring: false)
                defer { manager.closeAll() }
                manager.pin(PinTest.image(width: 240, height: 120))
                let pin = try #require(manager.pins.first)

                for _ in 0 ..< sourceTurns {
                    pin.rotate()
                    let turned = try await PinTest.wait { !pin.isTransforming }
                    try #require(turned)
                }
                pin.setScale(1.7)
                pin.setOpacity(0.35)
                let toolbar = try #require(pin.chrome?.frame)
                let expected = PinTurn(
                    pin: pin.exactFrame,
                    targetSize: pin.state.panelSize(scale: 1, quarterTurns: 0),
                    toolbar: toolbar,
                    screen: pin.screenFrame
                ).target

                pin.reset()
                #expect(pin.isTransforming)

                let finished = try await PinTest.wait { !pin.isTransforming }
                try #require(finished)
                #expect(pin.state.quarterTurns == 0)
                #expect(pin.state.scale == 1)
                #expect(pin.state.opacity == 1)
                #expect(pin.exactFrame == expected)
                #expect(pin.chrome?.frame == toolbar)

                pin.reset()
                #expect(!pin.isTransforming)
                pin.close()
            }
        }

        @Test func nativeLightsCollapseRestoreAndCloseOnlyTheirOwnPin() async throws {
            let manager = PinManager(hoverMonitoring: false)
            defer { manager.closeAll() }
            manager.pin(PinTest.image(width: 180, height: 120))
            manager.pin(PinTest.image(width: 160, height: 80))
            let pin = manager.pins[1]
            let panel = try #require(pin.panel.childWindows?.first { $0 is ToolbarPanel })
            func buttons(_ view: NSView) -> [NSButton] {
                if let button = view as? NSButton { return [button] }
                return view.subviews.flatMap { buttons($0) }
            }
            pin.setToolbar(visible: true)
            try await PinTest.settle(0.2)
            let content = try #require(panel.contentView)
            let lights = buttons(content).sorted { $0.frame.minX < $1.frame.minX }
            try #require(lights.count == 2)
            lights[1].performClick(nil)
            let collapsed = try await PinTest.wait { pin.state.isHiddenIndicatorVisible }
            try #require(collapsed)
            #expect(!pin.panel.isMiniaturized)
            #expect(!manager.pins[0].isHidden)
            pin.restore()
            let restored = try await PinTest.wait { !pin.isHidden }
            try #require(restored)
            pin.setToolbar(visible: true)
            try await PinTest.settle(0.2)
            lights[0].performClick(nil)
            #expect(manager.pins.count == 1)
            #expect(!pin.panel.isVisible)
        }
    }
}
