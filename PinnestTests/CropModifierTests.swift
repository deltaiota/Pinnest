import AppKit
@testable import Pinnest
import Testing

@MainActor
struct CropModifierTests {
    private let frame = CGRect(x: 100, y: 100, width: 240, height: 120)
    private let bounds = CGRect(x: 0, y: 0, width: 640, height: 480)

    private var original: CropEditorGeometry {
        CropEditorGeometry(imageSize: frame.size, pixelSize: frame.size, selection: frame, bounds: bounds)
    }

    @Test func symmetricAspectLockWorksForAllEightHandles() {
        for handle in CropHandle.allCases {
            var crop = original
            let translation = CGSize(
                width: handle.movesLeft ? 24 : -24,
                height: handle.movesBottom ? 12 : -12
            )
            crop.resizeCrop(
                from: original,
                handle: handle,
                translation: translation,
                lockAspect: true,
                fromCenter: true
            )
            #expect(crop.cropRect == CGRect(x: 124, y: 112, width: 192, height: 96))
            #expect(crop.imageCenter == original.imageCenter)
        }
    }

    @Test func lockedResizeStopsAtRotatedImageOrScreenAndKeepsAnchor() {
        var start = original
        start.zoom(by: 2, around: start.imageCenter)
        start.setRotation(.pi / 4)
        for centered in [false, true] {
            var crop = start
            crop.resizeCrop(
                from: start,
                handle: .topRight,
                translation: CGSize(width: 500, height: 400),
                lockAspect: true,
                fromCenter: centered
            )
            let rect = crop.cropRect
            #expect(rect.width > frame.width)
            #expect(abs(rect.width / rect.height - 2) < 0.001)
            #expect(bounds.contains(rect))
            #expect(crop.imageContains(rect))
            if centered {
                #expect(abs(rect.midX - frame.midX) < 0.001)
                #expect(abs(rect.midY - frame.midY) < 0.001)
            } else {
                #expect(rect.origin == frame.origin)
            }
        }
        var smallest = start
        smallest.resizeCrop(
            from: start,
            handle: .bottom,
            translation: CGSize(width: 0, height: 999),
            lockAspect: true
        )
        #expect(smallest.cropRect == CGRect(x: 180, y: 180, width: 80, height: 40))
    }

    @Test func axisLockDoesNotDriftAtAnAngledBoundary() {
        var start = original
        start.zoom(by: 3, around: start.imageCenter)
        start.setRotation(.pi / 6)
        for horizontal in [true, false] {
            var crop = start
            crop.moveImage(
                by: horizontal ? CGSize(width: 900, height: 80) : CGSize(width: 80, height: 900),
                axisLocked: true
            )
            #expect(crop.imageContains(frame))
            #expect(crop.imageCenter != start.imageCenter)
            if horizontal {
                #expect(crop.imageCenter.y == start.imageCenter.y)
            } else {
                #expect(crop.imageCenter.x == start.imageCenter.x)
            }
        }
    }

    @Test func modifiersCanChangeWhilePointerIsStationary() throws {
        let screen = try #require(NSScreen.main)
        let editor = CropEditor(
            image: PinTest.image(width: 240, height: 120),
            selection: frame.offsetBy(dx: screen.frame.minX, dy: screen.frame.minY),
            screen: screen
        ) { _, _ in }
        let surface = CropEditorSurface(image: PinTest.image(width: 240, height: 120), editor: editor)
        surface.frame = bounds
        func mouse(
            _ type: NSEvent.EventType,
            _ point: CGPoint,
            _ flags: NSEvent.ModifierFlags = []
        ) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(
                with: type,
                location: point,
                modifierFlags: flags,
                timestamp: 1,
                windowNumber: 0,
                context: nil,
                eventNumber: 1,
                clickCount: 1,
                pressure: 1
            ))
        }
        func change(_ flags: NSEvent.ModifierFlags) throws {
            let event = try #require(NSEvent.keyEvent(
                with: .flagsChanged,
                location: .zero,
                modifierFlags: flags,
                timestamp: 1,
                windowNumber: 0,
                context: nil,
                characters: "",
                charactersIgnoringModifiers: "",
                isARepeat: false,
                keyCode: 56
            ))
            surface.flagsChanged(with: event)
        }
        let end = CGPoint(x: frame.maxX - 24, y: frame.midY)
        try surface.mouseDown(with: mouse(.leftMouseDown, CGPoint(x: frame.maxX, y: frame.midY)))
        try surface.mouseDragged(with: mouse(.leftMouseDragged, end))
        #expect(editor.geometry.cropRect.size == CGSize(width: 216, height: 120))
        try change(.shift)
        #expect(editor.geometry.cropRect == CGRect(x: 100, y: 106, width: 216, height: 108))
        try change([.shift, .option])
        #expect(editor.geometry.cropRect == CGRect(x: 124, y: 112, width: 192, height: 96))
        try change(.option)
        #expect(editor.geometry.cropRect == CGRect(x: 124, y: 100, width: 192, height: 120))
        try change([])
        #expect(editor.geometry.cropRect.size == CGSize(width: 216, height: 120))
        try surface.mouseUp(with: mouse(.leftMouseUp, end))
        try change(.option)
        #expect(editor.geometry.cropRect.width == 216)

        let rect = editor.geometry.cropRect
        let start = CGPoint(x: rect.midX, y: rect.maxY + 34)
        try surface.mouseDown(with: mouse(.leftMouseDown, start))
        for degree in 1 ... 19 {
            let angle = CGFloat(degree) * .pi / 180
            let point = CGPoint(x: rect.midX - 94 * sin(angle), y: rect.midY + 94 * cos(angle))
            try surface.mouseDragged(with: mouse(.leftMouseDragged, point, .shift))
        }
        #expect(abs(editor.model.angleDegrees - 15) < 0.001)
        try change([])
        #expect(abs(editor.model.angleDegrees - 19) < 0.001)
    }
}
