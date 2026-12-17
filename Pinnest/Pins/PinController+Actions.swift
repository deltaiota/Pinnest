//
//  PinController+Actions.swift
//  Pinnest
//

import AppKit

extension PinController {
    func togglePiercing() {
        let piercing = !state.isPiercing
        state.apply(isPiercing: piercing)
        panel.ignoresMouseEvents = state.isHidden ? false : piercing
        chrome?.updateOptions(state)
        layoutToolbar()
    }

    func toggleStubborn() {
        let stubborn = !state.isStubborn
        let shared = !stubborn
        state.apply(isStubborn: stubborn)
        chrome?.updateOptions(state)

        // `collectionBehavior` alone does not migrate an already ordered all-Spaces
        // window. Re-order the image first so managed mode binds it to the active
        // Desktop, then re-home its toolbar and hint windows onto that same Desktop.
        panel.orderOut(nil)
        panel.applySpacePolicy(shared: shared)
        panel.orderFrontRegardless()
        chrome?.rehome(attachedTo: panel, shared: shared)
        layoutToolbar()
    }

    func renderedImage() -> NSImage {
        ImageRotation.rotated(state.image, quarterTurns: state.quarterTurns, reflection: state.reflection)
    }

    func copyImage() {
        ClipboardImage.write(renderedImage())
    }

    func move(by delta: CGSize) {
        guard !isTransforming else { return }
        if state.isHidden {
            let old = panel.frame
            let proposed = old.offsetBy(dx: delta.width, dy: delta.height)
            let centre = CGPoint(x: proposed.midX, y: proposed.midY)
            let screen = NSScreen.screens.first { $0.frame.contains(centre) } ?? panel.screen
            let indicator = PinGeometry.constrain(proposed, to: screen?.visibleFrame ?? screenFrame)
            exactFrame = exactFrame.offsetBy(dx: indicator.minX - old.minX, dy: indicator.minY - old.minY)

            isApplyingGeometry = true
            panel.setFrameOrigin(indicator.origin)
            isApplyingGeometry = false
        } else {
            let proposed = exactFrame.offsetBy(dx: delta.width, dy: delta.height)
            exactFrame = PinGeometry.constrain(proposed, to: screenFrame)
            isApplyingGeometry = true
            panel.setFrameOrigin(exactFrame.origin)
            isApplyingGeometry = false
            layoutToolbar()
        }
    }

    func close() {
        hintWork?.cancel()
        if isCropping {
            isCropping = false
            cropEditor?.cancel()
            manager?.editingPin = nil
        }
        cropEditor = nil
        state.turn = nil
        cancelFeedback()
        manager?.suspendHover(for: self)
        if let moveObserver {
            NotificationCenter.default.removeObserver(moveObserver)
        }
        shadowRefreshWork?.cancel()
        chrome?.close()
        chrome = nil
        panel.orderOut(nil)
        // Hosted views retain the controller through deferred SwiftUI updates.
        // Detach them here rather than letting a late render access a dead owner.
        panel.contentView = nil
        panel.close()
        manager?.remove(self)
    }
}
