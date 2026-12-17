//
//  PinState.swift
//  Pinnest
//

import AppKit
import Observation
import SwiftUI

/// Everything the views render. Mutations go through `PinController` so window
/// geometry and view state can never drift apart.
@MainActor
@Observable
final class PinState {
    private(set) var image: NSImage
    private(set) var baseSize: CGSize
    private(set) var scaleRange: ClosedRange<CGFloat>
    private(set) var hasCrop = false

    private(set) var scale: CGFloat
    private(set) var opacity: CGFloat = 1
    private(set) var quarterTurns = 0
    private(set) var reflection = ImageReflection()
    private(set) var isPiercing = false
    private(set) var isStubborn = false
    private(set) var isFramed = false
    var turn: FramedTurn?
    var editingMetric: PinMetric?
    var toolbarExpansion = ToolbarExpansion()

    var frameInset: CGFloat { isFramed ? 10 : 0 }
    private(set) var isHidden = false
    private(set) var isHiddenIndicatorVisible = false
    private(set) var isToolbarVisible = false
    private(set) var hoveredHint: ToolbarHint?

    init(image: NSImage, backingScale: CGFloat, availableSize: CGSize) {
        self.image = image
        let baseSize = PinGeometry.baseSize(pixelSize: Self.pixelSize(of: image), backingScale: backingScale)
        self.baseSize = baseSize
        let fit = PinGeometry.openingScale(base: baseSize, available: availableSize)
        scale = fit
        // A panorama may open below 10%. Its first scroll must not snap it back to 10%.
        scaleRange = min(fit, PinGeometry.scaleRange.lowerBound) ... PinGeometry.scaleRange.upperBound
    }

    var displaySize: CGSize {
        panelSize(scale: scale, quarterTurns: quarterTurns)
    }

    func panelSize(scale: CGFloat, quarterTurns: Int) -> CGSize {
        let size = PinGeometry.displaySize(base: baseSize, scale: scale, quarterTurns: quarterTurns)
        return CGSize(width: size.width + 2 * frameInset, height: size.height + 2 * frameInset)
    }

    var rotation: Angle {
        .degrees(Double(quarterTurns) * 90)
    }

    /// `NSImage.size` is in points and lies about Retina captures; the bitmap
    /// representation is the only honest source of pixel dimensions.
    private static func pixelSize(of image: NSImage) -> CGSize {
        let pixels = image.representations.reduce(into: CGSize.zero) { largest, rep in
            let size = CGSize(width: rep.pixelsWide, height: rep.pixelsHigh)
            if size.width * size.height > largest.width * largest.height {
                largest = size
            }
        }
        return pixels.width > 0 && pixels.height > 0 ? pixels : image.size
    }
}

/// The setters `PinController` funnels every mutation through. Views read this state
/// but never write it, so window geometry and rendered state cannot drift apart.
extension PinState {
    /// The edited bitmap is already oriented. Its native size still comes from
    /// pixels, not from the on-screen dimensions of the selection.
    func applyCrop(_ result: NSImage, selection: CGRect, backingScale: CGFloat) {
        image = result
        hasCrop = true
        quarterTurns = 0
        reflection = ImageReflection()
        baseSize = PinGeometry.baseSize(pixelSize: Self.pixelSize(of: result), backingScale: backingScale)
        let ratio = min(selection.width / baseSize.width, selection.height / baseSize.height)
        scale = min(ratio, PinGeometry.scaleRange.upperBound)
        scaleRange = min(scale, PinGeometry.scaleRange.lowerBound) ... PinGeometry.scaleRange.upperBound
    }

    func apply(isFramed: Bool) {
        self.isFramed = isFramed
    }

    func apply(scale: CGFloat) {
        self.scale = scale
    }

    func apply(hoveredHint: ToolbarHint?) {
        self.hoveredHint = hoveredHint
    }

    func apply(opacity: CGFloat) {
        self.opacity = opacity
    }

    func mirror(_ axis: MirrorAxis) {
        reflection.flip(axis, quarterTurns: quarterTurns)
    }

    func apply(quarterTurns: Int) {
        self.quarterTurns = quarterTurns
    }

    func apply(isPiercing: Bool) {
        self.isPiercing = isPiercing
    }

    func apply(isStubborn: Bool) {
        self.isStubborn = isStubborn
    }

    func apply(isHidden: Bool) {
        self.isHidden = isHidden
    }

    func apply(isHiddenIndicatorVisible: Bool) {
        self.isHiddenIndicatorVisible = isHiddenIndicatorVisible
    }

    func apply(isToolbarVisible: Bool) {
        self.isToolbarVisible = isToolbarVisible
    }
}
