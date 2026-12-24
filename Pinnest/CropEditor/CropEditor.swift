//
//  CropEditor.swift
//  Pinnest
//

import AppKit
import Observation
import SFSafeSymbols
import SwiftUI
import TranslateKit

@MainActor
final class CropEditor {
    private let image: NSImage
    private let onFinish: (NSImage?, CGRect) -> Void
    private var screen: NSScreen
    private var originalCenter: CGPoint
    private var committedGeometry: CropEditorGeometry
    var geometry: CropEditorGeometry
    let model = CropEditorModel()
    private var panel: CropEditorPanel?
    private var previousApplication: NSRunningApplication?
    private var resetOffset = CGSize.zero

    init(
        image: NSImage,
        selection: CGRect,
        screen: NSScreen,
        onFinish: @escaping (NSImage?, CGRect) -> Void
    ) {
        self.image = image
        self.screen = screen
        self.onFinish = onFinish
        let localSelection = selection.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
        let localBounds = CGRect(origin: .zero, size: screen.frame.size)
        originalCenter = CGPoint(x: localSelection.midX, y: localSelection.midY)
        let initial = CropEditorGeometry(
            imageSize: selection.size,
            pixelSize: CropEditorRenderer.pixelSize(of: image),
            selection: localSelection,
            bounds: localBounds
        )
        committedGeometry = initial
        geometry = initial
        synchronizeModel()
    }

    /// Presents the last committed edit. Closing with Escape never changes this state,
    /// so reopening after a cancelled adjustment is deterministic.
    func show() {
        if let panel, panel.isVisible {
            panel.makeKeyAndOrderFront(nil)
            return
        }

        synchronizeModel()
        previousApplication = NSWorkspace.shared.frontmostApplication

        let panel = CropEditorPanel(editor: self)
        panel.setFrame(screen.frame, display: false)
        let root = CropEditorRootView(image: image, editor: self)
        panel.contentView = root
        self.panel = panel
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(root.surface)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Cancels the active presentation and restores the most recently committed edit.
    /// Calling it while the editor is closed has no effect.
    func cancel() {
        guard panel != nil else { return }
        geometry = committedGeometry
        let frame = screenRect(for: committedGeometry.cropRect)
        dismiss()
        onFinish(nil, frame)
    }

    /// Always start from the committed source mapping. A cancelled presentation
    /// must not accumulate transforms or turn screen clipping into a permanent crop.
    func updatePresentation(frame: CGRect, screen: NSScreen, quarterTurns: Int, reflection: ImageReflection) {
        guard panel == nil else { return }
        geometry = committedGeometry
        geometry.reflect(reflection)
        let localFrame = frame.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
        // Follow moves of the pin, not pans of the image inside the crop editor.
        originalCenter = CGPoint(
            x: localFrame.midX + resetOffset.width,
            y: localFrame.midY + resetOffset.height
        )
        geometry.rebase(
            to: localFrame,
            in: CGRect(origin: .zero, size: screen.frame.size),
            quarterTurnDelta: quarterTurns
        )
        self.screen = screen
    }

    func applyGeometry(_ newGeometry: CropEditorGeometry) {
        geometry = newGeometry
        synchronizeModel()
        (panel?.contentView as? CropEditorRootView)?.surface.geometryDidChange()
    }

    func setScale(percent: Double) {
        guard percent.isFinite, percent > 0 else { return }
        var updated = geometry
        let anchor = CGPoint(x: updated.cropRect.midX, y: updated.cropRect.midY)
        updated.zoom(by: CGFloat(percent / 100) / updated.imageScale, around: anchor)
        applyGeometry(updated)
    }

    func setRotation(degrees: Double) {
        guard degrees.isFinite else { return }
        var updated = geometry
        updated.setRotation(CGFloat(degrees / 180) * .pi)
        applyGeometry(updated)
    }

    func resetCrop() {
        let size = geometry.imageSize
        let bounds = geometry.bounds
        let fit = PinGeometry.openingScale(base: size, available: bounds.size)
        let frame = PinGeometry.openingFrame(
            centeredOn: originalCenter,
            size: CGSize(width: size.width * fit, height: size.height * fit),
            in: bounds
        )
        var reset = CropEditorGeometry(
            imageSize: frame.size, pixelSize: CropEditorRenderer.pixelSize(of: image),
            selection: frame, bounds: bounds
        )
        reset.reflection = geometry.reflection
        applyGeometry(reset)
    }

    func confirm() {
        guard panel != nil, let output = CropEditorRenderer.render(image, geometry: geometry) else {
            NSSound.beep()
            return
        }
        committedGeometry = geometry
        resetOffset = CGSize(
            width: originalCenter.x - geometry.cropRect.midX,
            height: originalCenter.y - geometry.cropRect.midY
        )
        let frame = screenRect(for: geometry.cropRect)
        dismiss()
        onFinish(output, frame)
    }

    private func synchronizeModel() {
        model.angleDegrees = Double(geometry.rotation / .pi) * 180
        model.scalePercent = Double(geometry.imageScale) * 100
        model.minimumPercent = Double(geometry.minimumCoveringScale) * 100
    }

    private func screenRect(for localRect: CGRect) -> CGRect {
        localRect.offsetBy(dx: screen.frame.minX, dy: screen.frame.minY)
    }

    private func dismiss() {
        let closingPanel = panel
        panel = nil
        closingPanel?.contentView = nil
        closingPanel?.orderOut(nil)
        closingPanel?.close()
        if let previousApplication, previousApplication != NSRunningApplication.current {
            previousApplication.activate(options: [])
        }
        previousApplication = nil
    }
}

@MainActor
@Observable
final class CropEditorModel {
    var angleDegrees = 0.0
    var scalePercent = 100.0
    var minimumPercent = 100.0
}

private final class CropEditorPanel: NSPanel {
    weak var editor: CropEditor?

    init(editor: CropEditor) {
        self.editor = editor
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        acceptsMouseMovedEvents = true
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func constrainFrameRect(_ frameRect: NSRect, to _: NSScreen?) -> NSRect {
        frameRect
    }

    override func cancelOperation(_: Any?) {
        editor?.cancel()
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76:
            editor?.confirm()
        case 53:
            editor?.cancel()
        default:
            super.keyDown(with: event)
        }
    }
}

struct CropEditorToolbar: View {
    static let glassRoom: CGFloat = 10
    let model: CropEditorModel
    let editor: CropEditor
    @State private var scaleDraft: String?
    @State private var angleDraft: String?

    private var scale: Binding<Double> {
        Binding(get: { model.scalePercent }, set: { editor.setScale(percent: $0) })
    }

    private var angle: Binding<Double> {
        Binding(get: { model.angleDegrees }, set: {
            angleDraft = nil
            editor.setRotation(degrees: $0)
        })
    }

    /// Equal slider distances double the zoom, keeping small adjustments near 100% usable.
    private var logarithmicScale: Binding<Double> {
        Binding(get: { log2(min(model.scalePercent, Double(CropEditorGeometry.maximumScale) * 100)) }, set: {
            scaleDraft = nil
            editor.setScale(percent: exp2($0))
        })
    }

    var body: some View {
        HStack(spacing: 10) {
            Button(TK.Action.cancel) {
                editor.cancel()
            }
            .keyboardShortcut(.cancelAction)

            Divider().frame(height: 20)

            let maximum = Double(CropEditorGeometry.maximumScale) * 100
            let minimum = min(model.minimumPercent, maximum)
            Image(systemSymbol: .magnifyingglass).foregroundStyle(.secondary).accessibilityHidden(true)
            Slider(value: logarithmicScale, in: log2(minimum) ... log2(max(maximum, minimum + 1)))
                .frame(width: 106)
                .disabled(minimum >= maximum)
                .accessibilityLabel(Text("Scale"))
                .accessibilityValue(Text(
                    model.scalePercent / 100,
                    format: .percent.precision(.fractionLength(0 ... 1))
                ))
            CropParameterField(value: scale, label: "Scale", unit: "%", draft: $scaleDraft)

            Divider().frame(height: 20)
            CropRotationDial(degrees: angle)
            CropParameterField(value: angle, label: "Rotation", unit: "°", draft: $angleDraft)

            Divider().frame(height: 20)

            Button(#tk("Reset", c: "Restore the full crop and its original orientation")) {
                scaleDraft = nil
                angleDraft = nil
                editor.resetCrop()
            }
            .buttonStyle(.bordered)

            Button(NSLocalizedString("Crop", comment: "Confirm image crop")) {
                // Clicking a default button need not end field editing on macOS.
                if let degrees = CropParameterField.consume(&angleDraft, unit: "°") {
                    editor.setRotation(degrees: degrees)
                }
                if let percent = CropParameterField.consume(&scaleDraft, unit: "%") {
                    editor.setScale(percent: percent)
                }
                editor.confirm()
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .accessibilityLabel(#tk("Crop image", c: "Confirm image crop"))
        }
        .controlSize(.regular)
        .font(.system(size: 12))
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .pinGlass(in: Capsule(), interactive: true)
        .padding(Self.glassRoom)
        .fixedSize()
    }
}
