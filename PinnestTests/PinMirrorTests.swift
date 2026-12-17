import AppKit
@testable import Pinnest
import Testing

extension PinWindowSuite {
    @MainActor
    @Suite(.serialized)
    struct Mirror {
        /// Distinct quadrants expose wrong axis order even on an already-rotated pin.
        private func fixture() throws -> NSImage {
            let context = try #require(CGContext(
                data: nil, width: 240, height: 160, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            for (index, color) in [NSColor.red, .green, .blue].enumerated() {
                context.setFillColor(color.cgColor)
                context.fill(CGRect(x: index % 2 * 120, y: (1 - index / 2) * 80, width: 120, height: 80))
            }
            let bitmap = try NSBitmapImageRep(cgImage: #require(context.makeImage()))
            let image = NSImage(size: bitmap.size)
            image.addRepresentation(bitmap)
            return image
        }

        private func corners(_ pin: PinController) throws -> String {
            let source = try #require(pin.renderedImage().cgImage(
                forProposedRect: nil,
                context: nil,
                hints: nil
            ))
            let bitmap = NSBitmapImageRep(cgImage: source)
            var result = ""
            for row in [5, source.height - 6] {
                for column in [5, source.width - 6] {
                    let color = try #require(bitmap.colorAt(x: column, y: row)?.usingColorSpace(.deviceRGB))
                    if color.alphaComponent < 0.1 { result += "-" }
                    else if color.redComponent > 0.8 { result += "R" }
                    else if color.greenComponent > 0.8 { result += "G" }
                    else if color.blueComponent > 0.8 { result += "B" }
                    else { result += "?" }
                }
            }
            return result
        }

        private func settle(_ pin: PinController) async throws {
            let done = try await PinTest.wait { !pin.isTransforming }
            try #require(done)
        }

        @Test func axesFollowScreenAndResetKeepsMirroredPixels() async throws {
            let manager = PinManager(hoverMonitoring: false)
            defer { manager.closeAll() }
            try manager.pin(fixture())
            let pin = manager.pins[0]
            #expect(try corners(pin) == "RGB-")
            for framed in [false, true] {
                if framed { pin.toggleFrame() }
                let frame = pin.panel.frame
                let toolbar = pin.chrome?.frame
                DirectionTool.mirror.perform(on: pin, shift: false)
                try await settle(pin)
                #expect(try corners(pin) == "GR-B")
                #expect(pin.panel.frame == frame && pin.chrome?.frame == toolbar)
                pin.mirror(.horizontal)
                try await settle(pin)
                #expect(try corners(pin) == "RGB-")
                DirectionTool.mirror.perform(on: pin, shift: true)
                try await settle(pin)
                #expect(try corners(pin) == "B-RG")
                pin.rotate()
                try await settle(pin)
                #expect(try corners(pin) == "RBG-")
                pin.mirror(.horizontal)
                try await settle(pin)
                #expect(try corners(pin) == "BR-G")
                pin.mirror(.vertical)
                try await settle(pin)
                #expect(try corners(pin) == "-GBR")
                pin.setScale(1.5)
                pin.setOpacity(0.45)
                pin.reset()
                try await settle(pin)
                #expect(try corners(pin) == "GR-B")
                #expect(pin.state.scale == 1 && pin.state.opacity == 1)
                pin.mirror(.horizontal)
                try await settle(pin)
                #expect(try corners(pin) == "RGB-")
                #expect(pin.state.isFramed == framed)
            }
        }

        @Test func reopeningACropMirrorsOnceAndPreservesOffCentreSelection() async throws {
            let manager = PinManager(hoverMonitoring: false)
            defer { manager.closeAll() }
            try manager.pin(fixture())
            let pin = manager.pins[0]
            let originalSize = pin.state.baseSize
            pin.beginCrop()
            let editor = try #require(pin.cropEditor)
            var cropped = editor.geometry
            cropped.cropRect.size.width *= 0.75
            editor.applyGeometry(cropped)
            editor.confirm()
            pin.mirror(.horizontal)
            try await settle(pin)
            pin.beginCrop()
            #expect(editor.geometry.imageCenter.x < editor.geometry.cropRect.midX)
            editor.cancel()
            pin.beginCrop()
            editor.confirm()
            #expect(try corners(pin) == "GR-B")
            pin.rotate()
            try await settle(pin)
            pin.beginCrop()
            editor.cancel()
            pin.mirror(.vertical)
            try await settle(pin)
            let expected = try corners(pin)
            pin.beginCrop()
            editor.confirm()
            #expect(try corners(pin) == expected)
            pin.beginCrop()
            editor.resetCrop()
            editor.confirm()
            #expect(pin.state.baseSize == originalSize)
            #expect(try corners(pin) == "RGB-")
        }

        @Test func flippedAngledCropMatchesFlattenedPixelsAndCanExpand() async throws {
            let manager = PinManager(hoverMonitoring: false)
            defer { manager.closeAll() }
            try manager.pin(fixture())
            let pin = manager.pins[0]
            let fullSize = pin.state.baseSize
            pin.beginCrop()
            let editor = try #require(pin.cropEditor)
            var edit = editor.geometry
            edit.cropRect.size.width *= 0.75
            edit.cropRect.size.height *= 0.75
            edit.setRotation(.pi / 12)
            editor.applyGeometry(edit)
            editor.confirm()
            let before = try pixels(pin)
            pin.mirror(.vertical)
            try await settle(pin)
            pin.setScale(1.5)
            let flipped = try pixels(pin)
            #expect(flipped == Array(before.reversed()))
            pin.beginCrop()
            editor.cancel()
            pin.beginCrop()
            editor.confirm()
            let reopened = try pixels(pin)
            #expect(reopened.count == flipped.count)
            #expect(zip(reopened, flipped).allSatisfy { row, expected in
                zip(row, expected).allSatisfy { abs(Int($0) - Int($1)) <= 2 }
            })
            pin.beginCrop()
            editor.resetCrop()
            editor.confirm()
            #expect(pin.state.baseSize == fullSize)
            #expect(try corners(pin) == "B-RG")
        }

        private func pixels(_ pin: PinController) throws -> [[UInt8]] {
            let source = try #require(pin.renderedImage().cgImage(
                forProposedRect: nil,
                context: nil,
                hints: nil
            ))
            let stride = source.width * 4
            let context = try #require(CGContext(
                data: nil, width: source.width, height: source.height, bitsPerComponent: 8,
                bytesPerRow: stride,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(source, in: CGRect(x: 0, y: 0, width: source.width, height: source.height))
            let data = try #require(context.data).assumingMemoryBound(to: UInt8.self)
            return (0 ..< source.height).map { row in
                Array(UnsafeBufferPointer(start: data + row * stride, count: stride))
            }
        }
    }
}
