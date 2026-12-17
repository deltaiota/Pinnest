//
//  PinPanels.swift
//  Pinnest
//

import AppKit

/// The image window. It never takes key status, in either mode: a reference image
/// that steals your text cursor is worse than useless.
class PinPanel: NSPanel {
    override var canBecomeKey: Bool {
        false
    }

    override var canBecomeMain: Bool {
        false
    }

    /// AppKit otherwise nudges a window so its top stays clear of the menu bar, which
    /// silently contradicts the geometry the controller just computed. A pin zoomed
    /// under the cursor near the top of a screen would then drift, because the window
    /// ended up somewhere other than where it was put.
    override func constrainFrameRect(_ frameRect: NSRect, to _: NSScreen?) -> NSRect {
        frameRect
    }
}

/// Only an expanded number field may take focus. A normal hint is click-through.
final class HintPanel: PinPanel {
    var onResign: (() -> Void)?
    override var canBecomeKey: Bool { !ignoresMouseEvents }

    override func resignKey() {
        super.resignKey()
        onResign?()
    }
}

final class ToolbarPanel: NSPanel {
    override var canBecomeKey: Bool { false }

    override var canBecomeMain: Bool {
        false
    }

    /// Placement is clamped into the visible frame deliberately, by `PinGeometry` —
    /// AppKit second-guessing it would only reintroduce drift.
    override func constrainFrameRect(_ frameRect: NSRect, to _: NSScreen?) -> NSRect {
        frameRect
    }
}

extension NSPanel {
    /// Shared configuration for both of a pin's windows: borderless, transparent,
    /// floating above ordinary windows, and invisible to window cycling.
    func configureAsPinSurface() {
        isOpaque = false
        backgroundColor = .clear
        level = .floating
        applySpacePolicy(shared: true)
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        hasShadow = false
    }

    /// `canJoinAllSpaces` is the always-visible behavior. `managed` is the documented
    /// opposite: the window belongs to one Space and participates in Mission Control
    /// normally. If that Space is removed, macOS reassigns managed windows to the
    /// surviving Desktop selected by Mission Control; the child chrome follows.
    func applySpacePolicy(shared: Bool) {
        collectionBehavior = shared
            ? [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            : [.managed, .ignoresCycle]
    }
}
