//
//  PinHintView.swift
//  Pinnest
//

import AppKit
import SwiftUI

/// The floating hint bar. It is a window of its own so the toolbar never changes size
/// under the pointer, and it never takes mouse events.
struct PinHintView: View {
    let hint: ToolbarHint
    let state: PinState

    var body: some View {
        label
            .font(.system(size: 11))
            .monospacedDigit()
            .foregroundStyle(.primary)
            .lineLimit(1)
            .fixedSize()
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(.thickMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.separator, lineWidth: 0.5))
    }

    /// Reserve the widest percentage so the capsule stays still while scrubbing.
    @ViewBuilder private var label: some View {
        if case let .metric(metric) = hint {
            hint.label().hidden().overlay {
                hint.label(percent: metric.percent(in: state))
            }
        } else {
            hint.label()
        }
    }
}

extension View {
    func pinGlass(in shape: some Shape, interactive: Bool = false) -> some View {
        modifier(PinGlassModifier(shape: shape, interactive: interactive))
    }
}

private struct PinGlassModifier<S: Shape>: ViewModifier {
    let shape: S
    let interactive: Bool

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        if reduceTransparency || contrast == .increased {
            content
                .background(Color(nsColor: .windowBackgroundColor), in: shape)
                .overlay(shape.stroke(.primary.opacity(0.55), lineWidth: 1))
        } else if #available(macOS 26.0, *) {
            if interactive {
                content.glassEffect(.regular.interactive(), in: shape)
            } else {
                content.glassEffect(.regular, in: shape)
            }
        } else {
            content
                .background(.regularMaterial, in: shape)
                .overlay(shape.stroke(.separator, lineWidth: 0.5))
        }
    }
}
