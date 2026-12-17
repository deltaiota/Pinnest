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

    init(handler: @escaping (CGPoint, Bool) -> Void) {
        let events: NSEvent.EventTypeMask = [
            .mouseMoved,
            .leftMouseDown,
            .rightMouseDown,
            .leftMouseDragged,
            .rightMouseDragged,
            .leftMouseUp,
            .rightMouseUp
        ]

        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: events) { event in
            MainActor.assumeIsolated {
                handler(NSEvent.mouseLocation, Self.isDragging(event))
            }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: events) { event in
            MainActor.assumeIsolated {
                // Clicking a toggle keeps its live hint; only a real drag clears it.
                let toolbarPress = event
                    .window is ToolbarPanel && (event.type == .leftMouseDown || event.type == .rightMouseDown)
                handler(NSEvent.mouseLocation, !toolbarPress && Self.isDragging(event))
            }
            return event
        }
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
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
    }
}
