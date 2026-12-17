import AppKit

extension PinController {
    func beginCrop() {
        guard let manager, manager.editingPin == nil, !isHidden, !isTransforming,
              !isDraggingImage, let screen = panel.screen ?? NSScreen.main else { return }
        let inset = state.frameInset
        let selection = exactFrame.insetBy(dx: inset, dy: inset)
        guard selection.intersects(screen.frame) else { return }
        if isEditingNumber { endEditingNumber() }
        cancelFeedback()
        manager.editingPin = self
        isCropping = true
        panel.orderOut(nil)
        if let cropEditor {
            cropEditor.updatePresentation(
                frame: selection, screen: screen, quarterTurns: state.quarterTurns,
                reflection: state.reflection
            )
        } else {
            cropEditor = CropEditor(
                image: renderedImage(),
                selection: selection,
                screen: screen
            ) { [weak self] result, rect in
                self?.finishCrop(result, selection: rect)
            }
        }
        cropEditor?.show()
    }

    private func finishCrop(_ result: NSImage?, selection: CGRect) {
        guard isCropping else { return }
        isCropping = false
        if let result {
            let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(
                x: selection.midX,
                y: selection.midY
            )) }
            state.applyCrop(result, selection: selection, backingScale: screen?.backingScaleFactor ?? 1)
            let centre = CGPoint(x: selection.midX, y: selection.midY)
            commitGeometry(PinGeometry.frame(centeredOn: centre, size: state.displaySize))
        } else if !state.hasCrop {
            cropEditor = nil
        }
        panel.orderFrontRegardless()
        updateShadow()
        layoutToolbar()
        manager?.editingPin = nil
    }
}
