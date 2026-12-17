import AppKit

/// A rotation is anchored to the side that actually holds the toolbar, not
/// the side the automatic layout algorithm would pick for the new dimensions.
struct PinTurn {
    let original: CGRect
    let target: CGRect
    let toolbar: CGRect
    let fromBottom: Bool

    init(stationary frame: CGRect, toolbar: CGRect) {
        original = frame
        target = frame
        self.toolbar = toolbar
        fromBottom = toolbar.maxY <= frame.minY
    }

    init(pin: CGRect, toolbar: CGRect, screen: CGRect) {
        self.init(
            pin: pin,
            targetSize: CGSize(width: pin.height, height: pin.width),
            toolbar: toolbar,
            screen: screen
        )
    }

    init(pin: CGRect, targetSize: CGSize, toolbar: CGRect, screen: CGRect) {
        original = pin
        self.toolbar = toolbar
        fromBottom = toolbar.maxY <= pin.minY
        // An inset toolbar on a clipped pin belongs to its visible top edge.
        let top = toolbar.intersects(pin) ? min(pin.maxY, screen.maxY) : pin.maxY
        let proposed = CGRect(
            x: pin.midX - targetSize.width / 2,
            y: fromBottom ? pin.minY : top - targetSize.height,
            width: targetSize.width,
            height: targetSize.height
        )
        target = PinGeometry.constrain(proposed, to: screen)
    }

    /// The vertical projection of a rectangle changes throughout a turn. Moving
    /// its centre linearly would sweep the upper/lower corner through the controls.
    func centre(at progress: CGFloat) -> CGPoint {
        let angle = progress * .pi / 2
        let halfHeight = (original.height * cos(angle) + original.width * sin(angle)) / 2
        return centre(at: progress, projectedHalfHeight: halfHeight)
    }

    func centre(at progress: CGFloat, projectedHalfHeight: CGFloat) -> CGPoint {
        let startY = fromBottom ? original.minY : original.maxY
        let endY = fromBottom ? target.minY : target.maxY
        let edge = startY + (endY - startY) * progress
        return CGPoint(
            x: original.midX + (target.midX - original.midX) * progress,
            y: edge + (fromBottom ? projectedHalfHeight : -projectedHalfHeight)
        )
    }
}

/// AppKit windows stay axis-aligned. The surface sweeps up to a full diagonal
/// away from its fixed edge. Limit the backing store to the displays it crosses.
final class FramedTurn {
    enum Motion {
        case quarterTurn(clockwise: Bool, quarterTurns: Int)
        case mirror(MirrorAxis)
        case reset(quarterTurns: Int, opacity: CGFloat, unrotatedSize: CGSize)
    }

    static let duration: TimeInterval = 0.26
    let canvas: CGRect
    let layout: PinTurn
    let motion: Motion
    let began = CACurrentMediaTime()

    init(mirror axis: MirrorAxis, frame: CGRect, toolbar: CGRect) {
        layout = PinTurn(stationary: frame, toolbar: toolbar)
        motion = .mirror(axis)
        canvas = frame
    }

    init(layout: PinTurn, clockwise: Bool, quarterTurns: Int, displays: [NSScreen]) {
        self.layout = layout
        motion = .quarterTurn(clockwise: clockwise, quarterTurns: quarterTurns)
        canvas = Self.canvas(for: layout, displays: displays)
    }

    init(
        reset layout: PinTurn,
        sourceQuarterTurns: Int,
        sourceOpacity: CGFloat,
        sourceUnrotatedSize: CGSize,
        displays: [NSScreen]
    ) {
        self.layout = layout
        motion = .reset(
            quarterTurns: sourceQuarterTurns,
            opacity: sourceOpacity,
            unrotatedSize: sourceUnrotatedSize
        )
        canvas = Self.canvas(for: layout, displays: displays)
    }

    private static func canvas(for layout: PinTurn, displays: [NSScreen]) -> CGRect {
        let old = layout.original
        let target = layout.target
        let diagonal = max(hypot(old.width, old.height), hypot(target.width, target.height))
        let sweep = CGRect(
            x: min(old.midX, target.midX) - diagonal / 2,
            y: layout.fromBottom ? min(old.minY, target.minY) : min(old.maxY, target.maxY) - diagonal,
            width: diagonal + abs(old.midX - target.midX),
            height: diagonal + (layout.fromBottom ? abs(old.minY - target.minY) : abs(old.maxY - target.maxY))
        )
        let visible = displays.reduce(CGRect.null) { $0.union($1.frame.intersection(sweep)) }
        return (visible.isEmpty ? sweep : visible).integral
    }

    func position(at progress: CGFloat) -> CGPoint {
        let centre: CGPoint
        switch motion {
        case .quarterTurn:
            centre = layout.centre(at: progress)
        case .mirror:
            centre = CGPoint(x: layout.target.midX, y: layout.target.midY)
        case let .reset(quarterTurns, _, sourceSize):
            let size = CGSize(
                width: sourceSize.width + (layout.target.width - sourceSize.width) * progress,
                height: sourceSize.height + (layout.target.height - sourceSize.height) * progress
            )
            let angle = resetAngle(for: quarterTurns) * (1 - progress)
            let halfHeight = (size.width * abs(sin(angle)) + size.height * abs(cos(angle))) / 2
            centre = layout.centre(at: progress, projectedHalfHeight: halfHeight)
        }
        return CGPoint(x: centre.x - canvas.minX, y: canvas.maxY - centre.y)
    }

    func resetAngle(for quarterTurns: Int) -> CGFloat {
        let normalized = ((quarterTurns % 4) + 4) % 4
        return switch normalized {
        case 1: .pi / 2
        case 2: .pi
        case 3: -.pi / 2
        default: 0
        }
    }
}
