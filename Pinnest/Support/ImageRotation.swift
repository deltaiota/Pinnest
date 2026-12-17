//
//  ImageRotation.swift
//  Pinnest
//

import AppKit

enum MirrorAxis {
    case horizontal, vertical
}

/// Reflections live in the image's own axes, below any rotation of the pin.
struct ImageReflection: Equatable {
    private(set) var x: CGFloat = 1
    private(set) var y: CGFloat = 1

    mutating func flip(_ axis: MirrorAxis, quarterTurns: Int) {
        if (axis == .horizontal) == quarterTurns.isMultiple(of: 2) {
            x.negate()
        } else {
            y.negate()
        }
    }

    mutating func compose(_ other: Self) {
        x *= other.x
        y *= other.y
    }
}

enum ImageRotation {
    /// Bake a pin's orientation at source resolution for export or crop editing.
    static func rotated(
        _ image: NSImage,
        quarterTurns: Int,
        reflection: ImageReflection = .init()
    ) -> NSImage {
        let turns = ((quarterTurns % 4) + 4) % 4
        guard turns != 0 || reflection != ImageReflection(),
              let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else { return image }

        let width = source.width
        let height = source.height
        let swapped = !turns.isMultiple(of: 2)
        let outputWidth = swapped ? height : width
        let outputHeight = swapped ? width : height

        guard let context = CGContext(
            data: nil,
            width: outputWidth,
            height: outputHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return image }

        context.translateBy(x: CGFloat(outputWidth) / 2, y: CGFloat(outputHeight) / 2)
        context.rotate(by: -CGFloat(turns) * .pi / 2)
        context.scaleBy(x: reflection.x, y: reflection.y)
        context.translateBy(x: -CGFloat(width) / 2, y: -CGFloat(height) / 2)
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))

        guard let output = context.makeImage() else { return image }
        let bitmap = NSBitmapImageRep(cgImage: output)
        let result = NSImage(size: bitmap.size)
        result.addRepresentation(bitmap)
        return result
    }
}
