//
//  HoverMonitor.swift
//  Pinnest
//

import AppKit

/// Watches the pointer everywhere on screen.
///
/// A pin in piercing mode ignores mouse events, so it can never report hover itself —
/// and even a solid pin sees nothing while another app is frontmost. One process-wide
/// monitor serves every pin; the global variant covers other apps, the local one covers
/// Pinnest's own events, which the global monitor deliberately skips.
@MainActor
final class HoverMonitor {
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private let handler: (CGPoint, Bool) -> Void
    private var pointerTimer: Timer?
    private var lastPoint: CGPoint?
    private var lastDragging = false

    init(handler: @escaping (CGPoint, Bool) -> Void) {
        self.handler = handler
        let events: NSEvent.EventTypeMask = [
            .mouseMoved,
            .leftMouseDown,
            .rightMouseDown,
            .leftMouseDragged,
            .rightMouseDragged,
            .leftMouseUp,
            .rightMouseUp
        ]

        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] event in
            MainActor.assumeIsolated {
                self?.report(dragging: Self.isDragging(event))
            }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: events) { [weak self] event in
            MainActor.assumeIsolated {
                // A toolbar press isn't a drag until the pointer moves.
                let toolbarPress = event
                    .window is ToolbarPanel && (event.type == .leftMouseDown || event.type == .rightMouseDown)
                self?.report(dragging: !toolbarPress && Self.isDragging(event))
            }
            return event
        }
    }

    /// A click-through window doesn't receive moves, and a global monitor only
    /// sees events delivered to other apps. Sample once for all piercing pins
    /// to cover gaps, without re-running hover logic for a stationary pointer.
    func samplePiercingPointer(_ enabled: Bool) {
        guard enabled != (pointerTimer != nil) else { return }
        if !enabled {
            pointerTimer?.invalidate()
            pointerTimer = nil
            return
        }
        let timer = Timer(timeInterval: 0.125, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.report(dragging: NSEvent.pressedMouseButtons != 0, onlyChanges: true)
            }
        }
        timer.tolerance = 0.025
        pointerTimer = timer
        RunLoop.main.add(timer, forMode: .default)
    }

    private func report(dragging: Bool, onlyChanges: Bool = false) {
        let point = NSEvent.mouseLocation
        if onlyChanges, point == lastPoint, dragging == lastDragging { return }
        lastPoint = point
        lastDragging = dragging
        handler(point, dragging)
    }

    private nonisolated static func isDragging(_ event: NSEvent) -> Bool {
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .leftMouseDragged, .rightMouseDragged:
            true
        default:
            false
        }
    }

    deinit {
        pointerTimer?.invalidate()
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
    }
}
