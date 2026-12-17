import AppKit
@testable import Pinnest
import Testing

@MainActor
struct CropEditorRendererTests {
    @Test func rendererUsesSourcePixelDensityInsteadOfScreenBackingResolution() throws {
        let image = try #require(Self.image(width: 120, height: 80))
        var geometry = CropEditorGeometry(
            imageSize: CGSize(width: 60, height: 40),
            pixelSize: CGSize(width: 120, height: 80),
            selection: CGRect(x: 0, y: 0, width: 60, height: 40),
            bounds: CGRect(x: 0, y: 0, width: 200, height: 200)
        )
        geometry.cropRect = CGRect(x: 15, y: 10, width: 30, height: 20)

        let result = try #require(CropEditorRenderer.render(image, geometry: geometry))
        let pixels = CropEditorRenderer.pixelSize(of: result)

        #expect(pixels == CGSize(width: 60, height: 40))
    }

    @Test func rendererCropsFromOriginalBitmapRatherThanAWindowSnapshot() throws {
        let image = try #require(Self.splitImage())
        var geometry = CropEditorGeometry(
            imageSize: CGSize(width: 40, height: 40),
            pixelSize: CGSize(width: 4, height: 4),
            selection: CGRect(x: 0, y: 0, width: 40, height: 40),
            bounds: CGRect(x: 0, y: 0, width: 40, height: 40)
        )
        geometry.cropRect = CGRect(x: 0, y: 0, width: 20, height: 40)

        let result = try #require(CropEditorRenderer.render(image, geometry: geometry))
        let cgImage = try #require(result.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let bitmap = NSBitmapImageRep(cgImage: cgImage)
        let color = try #require(bitmap.colorAt(x: 0, y: 2)?.usingColorSpace(.deviceRGB))

        #expect(cgImage.width == 2)
        #expect(cgImage.height == 4)
        #expect(color.redComponent > 0.9)
        #expect(color.blueComponent < 0.1)
    }

    @Test func rendererConvertsGrayscaleSourcesIntoRGBOutput() throws {
        let image = try #require(Self.grayscaleImage())
        let geometry = CropEditorGeometry(
            imageSize: CGSize(width: 8, height: 6),
            pixelSize: CGSize(width: 8, height: 6),
            selection: CGRect(x: 0, y: 0, width: 8, height: 6),
            bounds: CGRect(x: 0, y: 0, width: 8, height: 6)
        )

        let result = try #require(CropEditorRenderer.render(image, geometry: geometry))
        let cgImage = try #require(result.cgImage(forProposedRect: nil, context: nil, hints: nil))

        #expect(cgImage.colorSpace?.model == .rgb)
    }

    @Test func rendererNeverAllocatesBeyondRotatedSourceBounds() throws {
        let image = try #require(Self.image(width: 12, height: 8))
        var geometry = CropEditorGeometry(
            imageSize: CGSize(width: 12, height: 8),
            pixelSize: CGSize(width: 12, height: 8),
            selection: CGRect(x: 0, y: 0, width: 12, height: 8),
            bounds: CGRect(x: 0, y: 0, width: 12, height: 8)
        )
        geometry.renderDensity = CGSize(width: 1_000_000, height: 1_000_000)

        let result = try #require(CropEditorRenderer.render(image, geometry: geometry))
        let pixels = CropEditorRenderer.pixelSize(of: result)

        #expect(pixels == CGSize(width: 12, height: 8))
    }

    private static func image(width: Int, height: Int) -> NSImage? {
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.setFillColor(NSColor.systemOrange.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let cgImage = context.makeImage() else { return nil }
        return NSImage(cgImage: cgImage, size: CGSize(width: width, height: height))
    }

    private static func splitImage() -> NSImage? {
        guard let context = CGContext(
            data: nil,
            width: 4,
            height: 4,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.setFillColor(NSColor.red.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 2, height: 4))
        context.setFillColor(NSColor.blue.cgColor)
        context.fill(CGRect(x: 2, y: 0, width: 2, height: 4))
        guard let cgImage = context.makeImage() else { return nil }
        return NSImage(cgImage: cgImage, size: CGSize(width: 4, height: 4))
    }

    private static func grayscaleImage() -> NSImage? {
        guard let context = CGContext(
            data: nil,
            width: 8,
            height: 6,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }
        context.setFillColor(gray: 0.6, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 6))
        guard let cgImage = context.makeImage() else { return nil }
        return NSImage(cgImage: cgImage, size: CGSize(width: 8, height: 6))
    }
}
