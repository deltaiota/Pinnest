//
//  CropEditorRenderer.swift
//  Pinnest
//

import AppKit

/// Bakes the editor's screen-space transform directly from the source bitmap. It never
/// samples the on-screen preview, so a Retina source keeps its original pixel density.
enum CropEditorRenderer {
    static func pixelSize(of image: NSImage) -> CGSize {
        let largest = image.representations.reduce(into: CGSize.zero) { result, representation in
            let size = CGSize(width: representation.pixelsWide, height: representation.pixelsHigh)
            if size.width * size.height > result.width * result.height {
                result = size
            }
        }
        if largest.width > 0, largest.height > 0 { return largest }
        if let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            return CGSize(width: source.width, height: source.height)
        }
        return image.size
    }

    static func render(_ image: NSImage, geometry: CropEditorGeometry) -> NSImage? {
        guard let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }

        // A display-dependent NSImage representation can report twice the real
        // pixel count. Use one density for both axes so a crop never stretches.
        let density = min(
            geometry.renderDensity.width, geometry.renderDensity.height,
            CGFloat(source.width) / geometry.imageSize.width,
            CGFloat(source.height) / geometry.imageSize.height
        ) / geometry.imageScale
        let requestedWidth = geometry.cropRect.width * density
        let requestedHeight = geometry.cropRect.height * density
        guard requestedWidth.isFinite, requestedHeight.isFinite, requestedWidth > 0,
              requestedHeight > 0
        else {
            return nil
        }
        let width = max(Int(requestedWidth.rounded()), 1)
        let height = max(Int(requestedHeight.rounded()), 1)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }

        context.interpolationQuality = .high
        context.scaleBy(
            x: CGFloat(width) / geometry.cropRect.width,
            y: CGFloat(height) / geometry.cropRect.height
        )
        context.translateBy(x: -geometry.cropRect.minX, y: -geometry.cropRect.minY)
        geometry.applyImageTransform(to: context)
        context.scaleBy(
            x: geometry.imageSize.width / CGFloat(source.width),
            y: geometry.imageSize.height / CGFloat(source.height)
        )
        context.draw(
            source,
            in: CGRect(
                x: -CGFloat(source.width) / 2,
                y: -CGFloat(source.height) / 2,
                width: CGFloat(source.width),
                height: CGFloat(source.height)
            )
        )

        guard let output = context.makeImage() else { return nil }
        let bitmap = NSBitmapImageRep(cgImage: output)
        let result = NSImage(size: bitmap.size)
        result.addRepresentation(bitmap)
        return result
    }
}
