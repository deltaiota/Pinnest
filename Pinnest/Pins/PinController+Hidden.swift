//
//  PinController+Hidden.swift
//  Pinnest
//

import AppKit

extension PinController {
    /// Keep the expanded frame for restore even when its top centre is off screen.
    func hide() {
        guard !state.isHidden, !isTransforming else { return }
        isTransforming = true
        if isEditingNumber {
            endEditingNumber()
        }
        cancelFeedback()
        manager?.suspendHover(for: self)
        setToolbar(visible: false)
        setHint(nil)

        state.apply(isHidden: true)
        if state.isPiercing { manager?.updatePiercingMonitor() }
        panel.ignoresMouseEvents = false
        panel.hasShadow = true
        let target = hiddenFrame(for: exactFrame)

        isApplyingGeometry = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.transformDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(target, display: true)
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isApplyingGeometry = false
                // Swap content only after the frame reaches 44pt. Animating this
                // conditional replacement keeps the transformed image alive beneath
                // the circle and lets its rotated corners flash past the mask.
                self.state.apply(isHiddenIndicatorVisible: true)
                self.isTransforming = false
                self.scheduleShadowRefresh()
            }
        }
    }

    /// Piercing resumes only after the transform so the restoring surface remains reachable.
    func restore() {
        guard state.isHidden, !isTransforming else { return }
        isTransforming = true
        state.apply(isHiddenIndicatorVisible: false)
        panel.ignoresMouseEvents = false
        let target = exactFrame

        isApplyingGeometry = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.transformDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(target, display: true)
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isApplyingGeometry = false
                self.isTransforming = false
                self.state.apply(isHidden: false)
                self.panel.ignoresMouseEvents = self.state.isPiercing
                if self.state.isPiercing { self.manager?.updatePiercingMonitor() }
                self.updateShadow()
                self.layoutToolbar()
                self.manager?.resumeHover()
            }
        }
    }

    func hiddenFrame(for expandedFrame: CGRect) -> CGRect {
        let indicator = PinGeometry.frame(
            size: Self.hiddenIndicatorSize,
            anchoredAt: .topCentre,
            in: expandedFrame
        )
        // AppKit selects the display containing the largest portion of the panel,
        // even when an oversized image's centre is outside that display.
        return PinGeometry.constrain(indicator, to: panel.screen?.visibleFrame ?? screenFrame)
    }
}
