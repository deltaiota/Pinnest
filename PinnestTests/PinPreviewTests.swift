import AppKit
@testable import Pinnest
import Testing

extension PinWindowSuite {
    @Suite(.serialized)
    @MainActor
    struct Preview {
        @Test func framePreservesBitmapAndZoomAnchor() throws {
            let manager = PinManager(hoverMonitoring: false)
            defer { manager.closeAll() }
            let image = PinTest.image(width: 260, height: 150)
            manager.pin(image)
            let pin = try #require(manager.pins.first)
            let original = pin.exactFrame
            pin.setOpacity(0.4)
            pin.toggleFrame()
            let inset = pin.state.frameInset
            #expect(inset > 0)
            #expect(pin.exactFrame.insetBy(dx: inset, dy: inset) == original)
            #expect(pin.panel.hasShadow)
            #expect(pin.renderedImage().size == image.size)
            let anchor = CGPoint(x: original.minX + original.width / 4, y: original.midY)
            pin.setScale(2, anchor: .screenPoint(anchor))
            let scaled = pin.exactFrame.insetBy(dx: inset, dy: inset)
            #expect(scaled.width == original.width * 2)
            #expect(anchor.x - scaled.minX == scaled.width / 4)
            pin.setScale(1, anchor: .screenPoint(anchor))
            pin.toggleFrame()
            #expect(pin.exactFrame == original)
            #expect(!pin.panel.hasShadow)
        }

        @Test func framedTurnsSettleOnTheToolbarAnchorInBothDirections() async throws {
            let manager = PinManager(hoverMonitoring: false)
            defer { manager.closeAll() }
            manager.pin(PinTest.image(width: 240, height: 120))
            let pin = try #require(manager.pins.first)
            pin.toggleFrame()
            let before = pin.panel.frame
            for clockwise in [true, false] {
                pin.rotate(clockwise: clockwise)
                let finished = try await PinTest.wait { !pin.isTransforming }
                try #require(finished)
                #expect(pin.panel.frame.maxY == before.maxY)
                #expect(pin.panel.frame.midX == before.midX)
                #expect(pin.panel.frame.width == (clockwise ? before.height : before.width))
                #expect(pin.state.quarterTurns == (clockwise ? 1 : 0))
            }
            #expect(pin.panel.frame == before)
        }

        @Test func pointerChangesAcrossEdgesAndCornersWithoutTakingFocus() async throws {
            let manager = PinManager(hoverMonitoring: false)
            defer { manager.closeAll() }
            manager.pin(PinTest.image(width: 240, height: 160))
            let panel = manager.pins[0].panel
            try await PinTest.settle(0.1)
            let original = NSCursor.current
            defer { original.set() }
            func cursor(at point: CGPoint) throws -> NSCursor {
                let view = try #require(panel.contentView?.hitTest(point) as? PinInteractionView)
                let event = try #require(NSEvent.mouseEvent(
                    with: .mouseMoved, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 0, pressure: 0
                ))
                view.mouseMoved(with: event)
                return NSCursor.current
            }
            let horizontal = try cursor(at: CGPoint(x: 4, y: 60))
            let vertical = try cursor(at: CGPoint(x: 80, y: 3))
            let diagonal = try cursor(at: CGPoint(x: 14, y: 14))
            let curve = try cursor(at: CGPoint(x: 4, y: 14))
            #expect(horizontal == NSCursor.resizeLeftRight)
            #expect(vertical == NSCursor.resizeUpDown)
            #expect(diagonal != curve && curve != NSCursor.arrow)
            #expect(!panel.isKeyWindow)
        }

        @Test func clickingFramedCornerRotatesWithoutMovingTheToolbarAnchor() async throws {
            let manager = PinManager(hoverMonitoring: false)
            defer { manager.closeAll() }
            manager.pin(PinTest.image(width: 240, height: 120))
            let pin = try #require(manager.pins.first)
            pin.toggleFrame()
            try await PinTest.settle(0.1)
            let panel = pin.panel
            let original = panel.frame
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try #require(NSEvent.mouseEvent(
                    with: type, location: CGPoint(x: 10, y: 10), modifierFlags: .shift,
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: 0
                ))
                panel.sendEvent(event)
            }
            let finished = try await PinTest.wait { !pin.isTransforming }
            #expect(finished)
            #expect(!pin.isManipulating)
            #expect(pin.state.quarterTurns == 3)
            #expect(panel.frame.width == original.height)
            #expect(panel.frame.maxY == original.maxY)
        }

        @Test func closingDuringTurnReleasesThePinAndItsHostedViews() async throws {
            let manager = PinManager(hoverMonitoring: false)
            manager.pin(PinTest.image(width: 240, height: 120))
            let isReleased = { [weak pin = manager.pins[0]] in pin == nil }
            manager.pins[0].toggleFrame()
            manager.pins[0].rotate()
            manager.closeAll()
            let released = try await PinTest.wait { isReleased() }
            #expect(released)
        }

        @Test func feedbackDoesNotInterceptInputOrRemainAfterScrolling() async throws {
            let manager = PinManager(hoverMonitoring: false)
            defer { manager.closeAll() }
            manager.pin(PinTest.image(width: 240, height: 160))
            let pin = try #require(manager.pins.first)
            pin.handleScroll(PinTest.scrollEvent(deltaY: 10))
            let hud = try #require(pin.panel.childWindows?.first { $0 is PinPanel && $0.alphaValue > 0 })
            #expect(hud.ignoresMouseEvents)
            #expect(pin.panel.frame.contains(hud.frame))
            try await PinTest.settle(0.15)
            pin.handleScroll(PinTest.scrollEvent(deltaY: -30, command: true))
            #expect(hud.alphaValue == 1)
            #expect(pin.state.opacity < 1)
            let expired = try await PinTest.wait { hud.alphaValue == 0 && !pin.isManipulating }
            #expect(expired)
        }

        @Test func hudAvoidsTinyPinsAndUsesVisiblePortionOfLargeOnes() {
            let screen = CGRect(x: -1280, y: 100, width: 1280, height: 800)
            let small = CGRect(x: -30, y: 103, width: 10, height: 10)
            let above = PinHUD.frame(pin: small, screen: screen)
            #expect(screen.contains(above))
            #expect(above.minY > small.maxY)
            let tall = CGRect(x: -2000, y: -900, width: 3000, height: 1800)
            let inside = PinHUD.frame(pin: tall, screen: screen)
            #expect(screen.contains(inside))
            #expect(inside.midX == screen.midX)
        }

        @Test func hintsWaitForIntentThenFollowTheActiveButton() async throws {
            let manager = PinManager(hoverMonitoring: false)
            defer { manager.closeAll() }
            manager.pin(PinTest.image(width: 240, height: 160))
            let pin = try #require(manager.pins.first)
            pin.setToolbar(visible: true)
            let hint = try #require(pin.panel.childWindows?.first { $0 is PinPanel })
            pin.setHint(.copy)
            try await PinTest.settle(0.1)
            #expect(hint.alphaValue == 0)
            pin.setHint(.more)
            let shown = try await PinTest.wait { hint.alphaValue == 1 }
            try #require(shown)
            pin.leaveToolbar()
            pin.setHint(.metric(.opacity))
            #expect(hint.alphaValue == 1 && hint.ignoresMouseEvents)
            let initial = try #require(pin.chrome?.frame)
            let toolbar = try #require(pin.panel.childWindows?.first { $0 is ToolbarPanel })
            pin.beginEditingNumber(.opacity)
            let expanded = try await PinTest.wait {
                pin.chrome?.frame.width == initial.width + ToolbarExpansion.fieldWidth
            }
            #expect(expanded)
            #expect(hint.ignoresMouseEvents && !hint.canBecomeKey && hint.alphaValue == 0)
            #expect(!toolbar.canBecomeKey && !toolbar.isKeyWindow)
            #expect(pin.chrome?.frame.midX == initial.midX)
            #expect(pin.chrome?.frame.minY == initial.minY)
            pin.endEditingNumber()
            let restored = try await PinTest.wait { pin.chrome?.frame == initial }
            #expect(restored && !toolbar.canBecomeKey && !toolbar.isKeyWindow)
        }

        @Test func returnAppliesAndEscapeCancelsOnTheNextEdit() async throws {
            let manager = PinManager(hoverMonitoring: false)
            defer { manager.closeAll() }
            manager.pin(PinTest.image(width: 240, height: 160))
            let pin = manager.pins[0]
            pin.setToolbar(visible: true)
            let toolbar = try #require(pin.panel.childWindows?.first { $0 is ToolbarPanel })
            var scaleWidths: (input: CGFloat, bar: CGFloat)?
            for metric in [PinMetric.scale, .opacity] {
                pin.beginEditingNumber(metric)
                let focused = try await PinTest.wait {
                    NSApp.keyWindow is ToolbarNumberPanel && NSApp.keyWindow?.firstResponder is NSTextView
                }
                try #require(focused)
                let editor = try #require(NSApp.keyWindow as? ToolbarNumberPanel)
                let field = try #require(editor.firstResponder as? NSTextView)
                try await PinTest.settle(0.25)
                #expect(editor.parent === toolbar && toolbar.frame.contains(editor.frame))
                #expect(!toolbar.isKeyWindow && !pin.panel.isKeyWindow)
                #expect(field.selectedRange() == NSRange(location: 0, length: field.string.utf16.count))
                if let scaleWidths {
                    #expect(field.visibleRect.width == scaleWidths.input)
                    #expect(toolbar.frame.width == scaleWidths.bar)
                } else {
                    scaleWidths = (field.visibleRect.width, toolbar.frame.width)
                }
                let maximum = metric == .scale ? "1000" : "100"
                // The first input must replace the entire value without a second click.
                field.insertText(maximum, replacementRange: field.selectedRange())
                try await PinTest.settle(0.04)
                #expect(field.string == maximum)
                field.insertText("9", replacementRange: NSRange(location: maximum.count, length: 0))
                try await PinTest.settle(0.04)
                #expect(field.string == maximum)

                field.selectAll(nil)
                field.insertText("63", replacementRange: field.selectedRange())
                let submit = metric == .scale
                let key = submit ? "\r" : "\u{1B}"
                let event = try #require(NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: editor.windowNumber,
                    context: nil, characters: key, charactersIgnoringModifiers: key,
                    isARepeat: false, keyCode: submit ? 36 : 53
                ))
                NSApp.sendEvent(event)
                let ended = try await PinTest.wait { !pin.isEditingNumber }
                #expect(ended)
                #expect(!editor.isVisible && !editor.isKeyWindow)

                #expect(metric.value(in: pin.state) == (submit ? 0.63 : 1))
            }
        }

        @Test func scrubbingOutsideTheToolbarKeepsTheValueVisible() throws {
            let manager = PinManager(hoverMonitoring: false)
            defer { manager.closeAll() }
            manager.pin(PinTest.image(width: 240, height: 160))
            let pin = manager.pins[0]
            pin.setToolbar(visible: true)
            let hint = try #require(pin.panel.childWindows?.first { $0 is PinPanel })
            for metric in [PinMetric.scale, .opacity] {
                pin.beginAdjustingNumber(metric)
                pin.leaveToolbar()
                metric.apply(0.72, to: pin)
                #expect(metric.percent(in: pin.state) == "72")
                #expect(hint.alphaValue == 1 && hint.ignoresMouseEvents)
                #expect(pin.state.hoveredHint == .metric(metric))
                pin.endAdjustingNumber(hovering: false)
                #expect(hint.alphaValue == 0)
            }
        }
    }
}
