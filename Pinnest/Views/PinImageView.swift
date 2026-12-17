//
//  PinImageView.swift
//  Pinnest
//

import AppKit
import SFSafeSymbols
import SwiftUI

struct PinImageView: View {
    let state: PinState
    let controller: PinController

    var body: some View {
        content
            // Keep one native overlay alive while the pin window temporarily expands
            // to its turn canvas. AppKit can then continue delivering the original
            // corner drag through every discrete step.
            .overlay { PinInteractionArea(controller: controller) }
    }

    @ViewBuilder
    private var content: some View {
        if state.isHiddenIndicatorVisible {
            HiddenPinIndicator(state: state, controller: controller)
        } else if state.isHidden {
            // Live bounds drive the same transition in both directions.
            GeometryReader { proxy in
                let distance = max(abs(proxy.size.width - 44), abs(proxy.size.height - 44))
                PinSurface(state: state)
                    .clipShape(RoundedRectangle(cornerRadius: max(0, 22 - distance / 2)))
            }
        } else if let turn = state.turn {
            GeometryReader { _ in
                TimelineView(.animation) { _ in
                    let elapsed = CACurrentMediaTime() - turn.began
                    let fraction = min(1, elapsed / FramedTurn.duration)
                    let progress = fraction * fraction * (3 - 2 * fraction)
                    turnSurface(turn, progress: progress)
                }
            }
        } else {
            PinSurface(state: state)
        }
    }

    @ViewBuilder
    private func turnSurface(_ turn: FramedTurn, progress: CGFloat) -> some View {
        switch turn.motion {
        case let .quarterTurn(clockwise, quarterTurns):
            PinSurface(state: state, quarterTurns: quarterTurns)
                .frame(width: turn.layout.target.width, height: turn.layout.target.height)
                .rotationEffect(.degrees((clockwise ? -90 : 90) * (1 - Double(progress))))
                .position(turn.position(at: progress))

        case let .mirror(axis):
            PinSurface(state: state)
                .modifier(FlipProjection(axis: axis, progress: progress))

        case let .reset(sourceQuarterTurns, sourceOpacity, sourceSize):
            let size = CGSize(
                width: sourceSize.width + (turn.layout.target.width - sourceSize.width) * progress,
                height: sourceSize.height + (turn.layout.target.height - sourceSize.height) * progress
            )
            let opacity = sourceOpacity + (1 - sourceOpacity) * progress
            PinSurface(state: state, quarterTurns: 0, imageOpacity: opacity)
                .frame(width: size.width, height: size.height)
                .rotationEffect(.radians(Double(turn.resetAngle(for: sourceQuarterTurns) * (1 - progress))))
                .position(turn.position(at: progress))
        }
    }
}

/// The destination is already mirrored. Start on its back face, then turn it
/// toward the viewer. Pull back slightly so the near edge clears the panel bounds.
private struct FlipProjection: ViewModifier {
    let axis: MirrorAxis
    let progress: CGFloat

    func body(content: Content) -> some View {
        content
            .compositingGroup()
            .rotation3DEffect(
                .degrees(180 * (1 - Double(progress))),
                axis: axis == .horizontal ? (0, 1, 0) : (1, 0, 0),
                perspective: 0.38
            )
            .scaleEffect(1 - 0.2 * sin(.pi * progress))
    }
}

private struct PinSurface: View {
    let state: PinState
    var quarterTurns: Int?
    var imageOpacity: CGFloat?

    init(state: PinState, quarterTurns: Int? = nil, imageOpacity: CGFloat? = nil) {
        self.state = state
        self.quarterTurns = quarterTurns
        self.imageOpacity = imageOpacity
    }

    var body: some View {
        if state.isFramed {
            let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
            let preview = image.background(Color(nsColor: .textBackgroundColor)).padding(state.frameInset)
            if state.turn != nil {
                // Live backdrop sampling remains axis-aligned in a transformed window.
                preview.background(Color(nsColor: .windowBackgroundColor).opacity(0.88), in: shape)
                    .overlay(shape.strokeBorder(.separator, lineWidth: 0.5))
            } else {
                preview.pinGlass(in: shape)
            }
        } else {
            image
        }
    }

    private var image: some View {
        GeometryReader { proxy in
            let box = proxy.size
            let turns = quarterTurns ?? state.quarterTurns
            let unrotated = turns.isMultiple(of: 2)
                ? box : CGSize(width: box.height, height: box.width)
            Image(nsImage: state.image)
                .resizable()
                .interpolation(.high)
                .frame(width: unrotated.width, height: unrotated.height)
                .scaleEffect(x: state.reflection.x, y: state.reflection.y)
                .rotationEffect(.degrees(Double(turns) * 90))
                .frame(width: box.width, height: box.height)
                .opacity(imageOpacity ?? state.opacity)
        }
        .clipped()
    }
}

private struct HiddenPinIndicator: View {
    let state: PinState
    let controller: PinController

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false
    @State private var previewing = false

    var body: some View {
        ZStack {
            if previewing {
                Image(nsImage: state.image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: 36, height: 36)
                    .scaleEffect(x: state.reflection.x, y: state.reflection.y)
                    .rotationEffect(state.rotation)
                    .clipShape(Circle())
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.75).combined(with: .opacity))
            } else {
                Image(systemSymbol: .pinFill)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.primary)
            }
        }
        .frame(width: 44, height: 44)
        .pinGlass(in: Circle(), interactive: true)
        .contentShape(Circle())
        .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: previewing)
        .overlay {
            WindowDragArea(
                onDrag: { controller.move(by: $0) },
                onClick: { controller.restore() },
                onHover: { hovering = $0 }
            )
            .clipShape(Circle())
        }
        .task(id: hovering) {
            if hovering {
                do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
                guard NSEvent.pressedMouseButtons == 0 else { return }
            }
            previewing = hovering
        }
    }
}
