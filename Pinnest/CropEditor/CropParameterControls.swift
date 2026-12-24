import SFSafeSymbols
import SwiftUI

struct CropParameterField: View {
    @Binding var value: Double
    let label: LocalizedStringKey
    let unit: String

    @FocusState private var editing: Bool
    @Binding var draft: String?

    private var text: Binding<String> {
        Binding(
            get: { draft ?? value.formatted(.number.grouping(.never).precision(.fractionLength(0 ... 2))) },
            set: { draft = $0 }
        )
    }

    var body: some View {
        HStack(spacing: 3) {
            TextField(label, text: text)
                .textFieldStyle(.plain)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
                .frame(width: 60)
                .focused($editing)
                .onSubmit { commit(); editing = false }
                .onExitCommand { draft = nil; editing = false }
                .onChange(of: editing) { _, focused in
                    if !focused { commit() }
                }
            Text(verbatim: unit).foregroundStyle(.secondary).fixedSize()
        }
        .padding(.horizontal, 7)
        .frame(height: 24)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
        .overlay {
            if editing {
                RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accentColor)
                    .allowsHitTesting(false)
            }
        }
    }

    private func commit() {
        if let number = Self.consume(&draft, unit: unit) { value = number }
    }

    static func consume(_ draft: inout String?, unit: String) -> Double? {
        guard let text = draft else { return nil }
        draft = nil
        let input = text.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: unit)))
        if let number = try? Double(input, format: .number.grouping(.never), lenient: false),
           number.isFinite
        {
            return number
        }
        return nil
    }
}

struct CropRotationDial: View {
    @Binding var degrees: Double
    @State private var previousAngle: CGFloat?
    @State private var rawAngle: CGFloat = 0
    @State private var snapping = false
    @State private var hovering = false
    private static let diameter: CGFloat = 36

    var body: some View {
        ZStack {
            Circle().fill(.quaternary)
            Circle().strokeBorder(.secondary.opacity(0.5), lineWidth: 1)
            ForEach(0 ..< 12) { index in
                Capsule()
                    .fill(.secondary)
                    .frame(width: 1, height: index.isMultiple(of: 3) ? 4 : 2)
                    .offset(y: -14)
                    .rotationEffect(.degrees(Double(index) * 30))
            }
            Image(systemSymbol: .arrowTrianglehead2ClockwiseRotate90)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            Capsule()
                .fill(hovering || previousAngle != nil ? Color.accentColor : Color.primary)
                .frame(width: 3, height: 7)
                .offset(y: -13)
                .rotationEffect(.degrees(-degrees))
        }
        .frame(width: Self.diameter, height: Self.diameter)
        .contentShape(Circle())
        .onHover { hovering = $0 }
        .onModifierKeysChanged(mask: .shift) { _, flags in
            snapping = flags.contains(.shift)
            if previousAngle != nil { applyAngle() }
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    let next = Self.angle(at: drag.location)
                    if let previousAngle, let next {
                        rawAngle += CropEditorGeometry.normalizedAngle(next - previousAngle)
                        applyAngle()
                    } else if previousAngle == nil {
                        rawAngle = CGFloat(degrees / 180) * .pi
                    }
                    previousAngle = next
                }
                .onEnded { _ in previousAngle = nil }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Rotation"))
        .accessibilityValue(Text(
            verbatim: degrees
                .formatted(.number.precision(.fractionLength(0 ... 2))) + "°"
        ))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: degrees += 1
            case .decrement: degrees -= 1
            @unknown default: break
            }
        }
    }

    private func applyAngle() {
        let radians = snapping ? CropEditorGeometry.snappedRotation(rawAngle) : rawAngle
        degrees = Double(radians / .pi) * 180
    }

    /// SwiftUI's y-axis runs down, AppKit's runs up. Re-grab after crossing the
    /// centre rather than jumping half a turn where the pointer angle is undefined.
    static func angle(at point: CGPoint) -> CGFloat? {
        let radius = diameter / 2
        let horizontal = point.x - radius
        let vertical = radius - point.y
        guard hypot(horizontal, vertical) >= 4 else { return nil }
        return atan2(vertical, horizontal)
    }
}
