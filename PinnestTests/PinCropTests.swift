import AppKit
@testable import Pinnest
import Testing

extension PinWindowSuite {
    @MainActor
    @Suite(.serialized)
    struct Crop {
        @Test func rotatedRetinaCropPreservesAspectRatio() throws {
            let source = PinTest.image(width: 480, height: 290)
            let rotated = ImageRotation.rotated(source, quarterTurns: 1)
            let selection = CGRect(x: 0, y: 0, width: 290, height: 480)
            var geometry = CropEditorGeometry(
                imageSize: selection.size,
                pixelSize: CropEditorRenderer.pixelSize(of: rotated),
                selection: selection,
                bounds: selection
            )
            geometry.cropRect.size.height = 250
            let result = try #require(CropEditorRenderer.render(rotated, geometry: geometry))
            let pixels = CropEditorRenderer.pixelSize(of: result)
            #expect(abs(pixels.width / pixels.height - 290.0 / 250) < 0.001)
        }

        @Test func continuousTurnsPreserveZoomAndSynchronizeTheFields() throws {
            let manager = PinManager(hoverMonitoring: false)
            defer { manager.closeAll() }
            manager.pin(PinTest.image(width: 300, height: 150))
            let pin = manager.pins[0]
            pin.beginCrop()
            let editor = try #require(pin.cropEditor)
            editor.setScale(percent: 125.5)
            let frame = editor.geometry.cropRect
            let centre = editor.geometry.imageCenter
            for degree in stride(from: 0, through: 720, by: 15) {
                editor.setRotation(degrees: Double(degree))
                #expect(editor.geometry.imageContains(frame))
                #expect(abs(editor.model.angleDegrees - Double(degree)) < 0.001)
                #expect(editor.model.scalePercent + 0.001 >= editor.model.minimumPercent)
            }
            #expect(abs(editor.model.scalePercent - 125.5) < 0.001)
            #expect(abs(editor.geometry.imageCenter.x - centre.x) < 0.001)
            #expect(abs(editor.geometry.imageCenter.y - centre.y) < 0.001)
            editor.setRotation(degrees: -810.25)
            #expect(abs(editor.model.angleDegrees + 810.25) < 0.001)
            editor.resetCrop()
            #expect(editor.model.angleDegrees == 0)
            #expect(editor.model.scalePercent == 100)
            editor.setScale(percent: 1)
            #expect(editor.model.scalePercent == 100)
            editor.setScale(percent: 9000)
            #expect(editor.model.scalePercent == 3200)
            editor.setScale(percent: .nan)
            editor.setRotation(degrees: .infinity)
            #expect(editor.model.scalePercent == 3200 && editor.model.angleDegrees == 0)
            var moved = editor.geometry
            moved.zoom(by: 0.5, around: centre)
            editor.applyGeometry(moved)
            #expect(editor.model.scalePercent == 1600)
            editor.cancel()
        }

        @Test func preciseInputsAcceptUnitsAndDoNotReplayOldEdits() {
            var angle: String? = " \((-810.25).formatted(.number.grouping(.never)))° "
            var percent: String? = "\(125.5.formatted(.number.grouping(.never)))%"
            var invalid: String? = "--"
            #expect(CropParameterField.consume(&angle, unit: "°") == -810.25)
            #expect(CropParameterField.consume(&percent, unit: "%") == 125.5)
            #expect(CropParameterField.consume(&angle, unit: "°") == nil)
            #expect(CropParameterField.consume(&invalid, unit: "%") == nil)
        }

        @Test func dialCrossesTheAngleSeamInBothDirections() throws {
            let upper = try #require(CropRotationDial.angle(at: CGPoint(x: 1, y: 17)))
            let lower = try #require(CropRotationDial.angle(at: CGPoint(x: 1, y: 19)))
            let forward = CropEditorGeometry.normalizedAngle(lower - upper)
            let reverse = CropEditorGeometry.normalizedAngle(upper - lower)
            #expect(forward > 0 && forward < 0.12)
            #expect(reverse == -forward)
            #expect(CropRotationDial.angle(at: CGPoint(x: 18, y: 18)) == nil)
        }

        @Test func resetRestoresFullSourceWithoutCommittingUntilConfirmed() throws {
            let manager = PinManager(hoverMonitoring: false)
            defer { manager.closeAll() }
            manager.pin(PinTest.image(width: 300, height: 200))
            let pin = manager.pins[0]
            let originalSize = pin.state.baseSize
            pin.beginCrop()
            let editor = try #require(pin.cropEditor)
            let original = editor.geometry
            var edit = original
            edit.resizeCrop(from: original, handle: .bottom, translation: CGSize(width: 0, height: 60))
            edit.zoom(by: 2, around: edit.imageCenter)
            edit.moveImage(by: CGSize(width: 35, height: 20))
            edit.setRotation(.pi / 6)
            editor.applyGeometry(edit)
            editor.confirm()
            let cropped = pin.state.image
            pin.beginCrop()
            editor.resetCrop()
            #expect(editor.geometry == original)
            #expect(pin.isCropping)
            editor.cancel()
            #expect(pin.state.image === cropped)
            pin.beginCrop()
            #expect(editor.geometry.rotation != 0)
            editor.resetCrop()
            editor.confirm()
            #expect(pin.state.baseSize == originalSize)
        }

        @Test func trimmingBottomPreservesTopAndReopeningRecoversOriginalPixels() throws {
            let manager = PinManager(hoverMonitoring: false)
            defer { manager.closeAll() }
            manager.pin(PinTest.image(width: 300, height: 200))
            let pin = manager.pins[0]
            pin.toggleFrame()
            pin.togglePiercing()
            let frame = pin.exactFrame
            let original = pin.state.baseSize
            pin.beginCrop()
            let editor = try #require(pin.cropEditor)
            let full = editor.geometry
            var trimmed = full
            trimmed.resizeCrop(
                from: full,
                handle: .bottom,
                translation: CGSize(width: 0, height: full.cropRect.height / 2)
            )
            editor.applyGeometry(trimmed)
            editor.confirm()
            #expect(pin.panel.isVisible && pin.panel.ignoresMouseEvents)
            #expect(pin.state.isFramed)
            #expect(abs(pin.exactFrame.maxY - frame.maxY) < 1)
            #expect(pin.state.baseSize.height == original.height / 2)
            pin.beginCrop()
            try #require(pin.cropEditor === editor)
            var restored = editor.geometry
            restored.resizeCrop(
                from: editor.geometry,
                handle: .bottom,
                translation: CGSize(width: 0, height: -full.cropRect.height / 2)
            )
            editor.applyGeometry(restored)
            editor.confirm()
            #expect(pin.state.baseSize == original)
            #expect(pin.exactFrame == frame)
        }

        @Test func cancellingAndClosingReleaseTheEditor() throws {
            let manager = PinManager(hoverMonitoring: false)
            defer { manager.closeAll() }
            manager.pin(PinTest.image(width: 220, height: 180))
            let pin = manager.pins[0]
            let source = pin.state.image
            let original = pin.exactFrame
            pin.beginCrop()
            let editor = try #require(pin.cropEditor)
            editor.setRotation(degrees: 27.5)
            editor.cancel()
            #expect(pin.state.image === source)
            #expect(pin.exactFrame == original)
            #expect(pin.panel.isVisible && manager.editingPin == nil)
            pin.beginCrop()
            pin.close()
            #expect(!pin.panel.isVisible && manager.editingPin == nil)
        }
    }
}
