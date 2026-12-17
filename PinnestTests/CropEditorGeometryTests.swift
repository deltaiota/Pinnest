import CoreGraphics
@testable import Pinnest
import Testing

struct CropEditorGeometryTests {
    @Test func initialCropIsTheVisibleSelectionIntersection() {
        let geometry = CropEditorGeometry(
            imageSize: CGSize(width: 500, height: 300),
            pixelSize: CGSize(width: 1000, height: 600),
            selection: CGRect(x: -120, y: 40, width: 500, height: 300),
            bounds: CGRect(x: 0, y: 0, width: 320, height: 240)
        )

        #expect(geometry.cropRect == CGRect(x: 0, y: 40, width: 320, height: 200))
        #expect(geometry.renderDensity == CGSize(width: 2, height: 2))
        #expect(geometry.imageContains(geometry.cropRect))
    }

    @Test func rotationRaisesScaleEnoughToCoverEveryCropCorner() {
        var geometry = CropEditorGeometry(
            imageSize: CGSize(width: 100, height: 100),
            pixelSize: CGSize(width: 200, height: 200),
            selection: CGRect(x: 0, y: 0, width: 100, height: 100),
            bounds: CGRect(x: 0, y: 0, width: 400, height: 400)
        )

        geometry.setRotation(.pi / 4)

        #expect(abs(geometry.imageScale - sqrt(2)) < 0.0001)
        #expect(geometry.imageContains(geometry.cropRect))
    }

    @Test func movingImageStopsBeforeExposingEmptyPixels() {
        var geometry = CropEditorGeometry(
            imageSize: CGSize(width: 200, height: 120),
            pixelSize: CGSize(width: 400, height: 240),
            selection: CGRect(x: 10, y: 10, width: 200, height: 120),
            bounds: CGRect(x: 0, y: 0, width: 300, height: 200)
        )
        geometry.cropRect = CGRect(x: 60, y: 40, width: 100, height: 60)

        geometry.moveImage(by: CGSize(width: 10_000, height: -10_000))

        #expect(geometry.imageContains(geometry.cropRect))
        #expect(abs(geometry.imageCenter.x - 160) < 0.001)
        #expect(abs(geometry.imageCenter.y - 40) < 0.001)
    }

    @Test func outwardResizeStopsAtTheRotatedImageBoundary() {
        var geometry = CropEditorGeometry(
            imageSize: CGSize(width: 180, height: 140),
            pixelSize: CGSize(width: 360, height: 280),
            selection: CGRect(x: 20, y: 20, width: 180, height: 140),
            bounds: CGRect(x: 0, y: 0, width: 300, height: 220)
        )
        geometry.cropRect = CGRect(x: 60, y: 50, width: 80, height: 60)
        geometry.setRotation(.pi / 6)
        let original = geometry

        geometry.resizeCrop(
            from: original,
            handle: .topRight,
            translation: CGSize(width: 500, height: 500)
        )

        #expect(geometry.cropRect.maxX <= geometry.bounds.maxX)
        #expect(geometry.cropRect.maxY <= geometry.bounds.maxY)
        #expect(geometry.imageContains(geometry.cropRect))
        #expect(geometry.cropRect.width > original.cropRect.width)
    }

    @Test func rebasingPreservesPixelCountAcrossPinScaleAndSwapsQuarterTurnAxes() {
        var geometry = CropEditorGeometry(
            imageSize: CGSize(width: 200, height: 100),
            pixelSize: CGSize(width: 800, height: 400),
            selection: CGRect(x: 0, y: 0, width: 200, height: 100),
            bounds: CGRect(x: 0, y: 0, width: 500, height: 500)
        )

        geometry.rebase(
            to: CGRect(x: 50, y: 60, width: 200, height: 400),
            in: CGRect(x: 0, y: 0, width: 700, height: 700),
            quarterTurnDelta: 1
        )

        #expect(geometry.cropRect == CGRect(x: 50, y: 60, width: 200, height: 400))
        #expect(abs(geometry.renderDensity.width - 4) < 0.001)
        #expect(abs(geometry.renderDensity.height - 4) < 0.001)
        #expect(abs(geometry.imageScale - 2) < 0.001)
        #expect(geometry.imageContains(geometry.cropRect))

    }
    @Test func positivePinQuarterTurnRebasesClockwiseInAppKitCoordinates() {
        var geometry = CropEditorGeometry(
            imageSize: CGSize(width: 200, height: 100),
            pixelSize: CGSize(width: 800, height: 400),
            selection: CGRect(x: 0, y: 0, width: 200, height: 100),
            bounds: CGRect(x: 0, y: 0, width: 400, height: 400)
        )
        geometry.cropRect = CGRect(x: 50, y: 30, width: 100, height: 40)
        geometry.imageCenter = CGPoint(x: 120, y: 50)

        geometry.rebase(
            to: CGRect(x: 0, y: 0, width: 40, height: 100),
            in: CGRect(x: 0, y: 0, width: 400, height: 400),
            quarterTurnDelta: 1
        )

        #expect(abs(geometry.rotation + .pi / 2) < 0.001)
        #expect(abs(geometry.imageCenter.x - 20) < 0.001)
        #expect(abs(geometry.imageCenter.y - 30) < 0.001)
    }

    @Test func rebaseClipsCropAfterMappingImageAgainstFullOffscreenFrame() {
        var geometry = CropEditorGeometry(
            imageSize: CGSize(width: 200, height: 100),
            pixelSize: CGSize(width: 800, height: 400),
            selection: CGRect(x: 0, y: 0, width: 200, height: 100),
            bounds: CGRect(x: 0, y: 0, width: 300, height: 200)
        )
        geometry.cropRect = CGRect(x: 50, y: 30, width: 100, height: 40)
        geometry.imageCenter = CGPoint(x: 120, y: 50)

        geometry.rebase(
            to: CGRect(x: -20, y: 30, width: 100, height: 40),
            in: CGRect(x: 0, y: 0, width: 300, height: 200),
            quarterTurnDelta: 0
        )

        #expect(geometry.cropRect == CGRect(x: 0, y: 30, width: 80, height: 40))
        #expect(abs(geometry.imageCenter.x - 50) < 0.001)
        #expect(abs(geometry.imageCenter.y - 50) < 0.001)
    }
}
