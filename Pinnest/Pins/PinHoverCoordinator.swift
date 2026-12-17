//
//  PinHoverCoordinator.swift
//  Pinnest
//

import AppKit

/// Resolves all pin hover through one intent state machine so overlapping pins never
/// expose competing toolbars.
@MainActor
final class PinHoverCoordinator {
    static let dwellDelay: TimeInterval = 0.15
    static let hideDelay: TimeInterval = 0.2
    static let piercingStripHeight: CGFloat = 12

    private let pinsProvider: @MainActor () -> [PinController]

    private weak var activePin: PinController?
    private weak var pendingPin: PinController?
    private weak var toolbarDragPin: PinController?
    private weak var hintWarmupPin: PinController?

    private var dwellTimer: Timer?
    private var dwellOrigin = CGPoint.zero
    private var hideWork: DispatchWorkItem?
    private var lastPoint: CGPoint?
    private var lastDragging = false

    init(pins: @escaping @MainActor () -> [PinController]) {
        pinsProvider = pins
    }

    func update(at point: CGPoint, dragging: Bool) {
        let previousPoint = lastPoint
        lastPoint = point
        lastDragging = dragging

        let pins = pinsProvider()
        if let activePin, !isAcquirable(activePin), !activePin.isTransforming {
            hide(activePin)
        }

        if let activePin, activePin.holdsToolbar {
            toolbarDragPin = nil
            hintWarmupPin = nil
            cancelDwell()
            cancelHide()
            return
        }

        if !dragging {
            toolbarDragPin = nil
        } else if toolbarDragPin == nil,
                  let activePin,
                  previousPoint.map({ isInToolbar($0, of: activePin) }) == true
        {
            toolbarDragPin = activePin
            hintWarmupPin = activePin
        }

        if let toolbarDragPin, dragging {
            toolbarDragPin.setHint(nil)
            if !isInToolbar(point, of: toolbarDragPin) {
                hintWarmupPin = nil
            }
            cancelDwell()
            cancelHide()
            return
        }

        updateHintWarmup(at: point)
        if let activePin, !isInToolbar(point, of: activePin) {
            activePin.leaveToolbar()
        }

        if pins.contains(where: \.isManipulating) {
            cancelDwell()
            if let activePin {
                hide(activePin)
            }
            return
        }

        if let activePin, isInToolbarOrCorridor(point, of: activePin) {
            cancelDwell()
            cancelHide()
            return
        }

        let candidate = dragging ? nil : acquisitionTarget(at: point, among: pins)
        if let activePin, visibleImageFrame(of: activePin).contains(point) {
            cancelHide()
            if candidate === activePin {
                cancelDwell()
            } else if let candidate {
                scheduleDwell(for: candidate, at: point)
            } else {
                cancelDwell()
            }
            return
        }

        if let activePin {
            scheduleHide(for: activePin)
        }

        guard let candidate else {
            cancelDwell()
            return
        }
        scheduleDwell(for: candidate, at: point)
    }

    func suspend(for pin: PinController) {
        if pendingPin === pin {
            cancelDwell()
        }
        hide(pin)
    }

    private func scheduleDwell(for pin: PinController, at point: CGPoint) {
        // Crossing a wide image can take much longer than 150 ms. Require a pause,
        // allowing small trackpad movements without restarting the timer.
        if pendingPin === pin, let dwellTimer {
            if hypot(point.x - dwellOrigin.x, point.y - dwellOrigin.y) > 6 {
                dwellOrigin = point
                dwellTimer.fireDate = Date(timeIntervalSinceNow: Self.dwellDelay)
            }
            return
        }
        cancelDwell()
        pendingPin = pin
        dwellOrigin = point
        let timer = Timer(timeInterval: Self.dwellDelay, repeats: false) { [weak self, weak pin] _ in
            MainActor.assumeIsolated {
                guard let self, let pin, self.pendingPin === pin else { return }
                self.pendingPin = nil
                self.dwellTimer = nil

                let pins = self.pinsProvider()
                guard !self.lastDragging, !pins.contains(where: \.isManipulating),
                      let point = self.lastPoint,
                      self.acquisitionTarget(at: point, among: pins) === pin
                else { return }
                self.show(pin, among: pins)
            }
        }
        dwellTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func cancelDwell() {
        dwellTimer?.invalidate()
        dwellTimer = nil
        pendingPin = nil
    }

    private func scheduleHide(for pin: PinController) {
        guard activePin === pin, hideWork == nil else { return }
        let work = DispatchWorkItem { [weak self, weak pin] in
            MainActor.assumeIsolated {
                guard let self, let pin, self.activePin === pin else { return }
                self.hideWork = nil
                guard !pin.holdsToolbar,
                      let point = self.lastPoint,
                      !self.isInMaintenanceRegion(point, of: pin)
                else { return }
                self.hide(pin)
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.hideDelay, execute: work)
    }

    private func cancelHide() {
        hideWork?.cancel()
        hideWork = nil
    }

    private func show(_ pin: PinController, among pins: [PinController]) {
        cancelDwell()
        cancelHide()
        for other in pins where other !== pin && other.state.isToolbarVisible {
            other.setToolbar(visible: false)
        }
        activePin = pin
        pin.setToolbar(visible: true)
    }

    private func hide(_ pin: PinController) {
        if activePin === pin {
            activePin = nil
            cancelHide()
        }
        if toolbarDragPin === pin {
            toolbarDragPin = nil
        }
        if hintWarmupPin === pin {
            hintWarmupPin = nil
        }
        pin.setToolbar(visible: false)
    }

    private func updateHintWarmup(at point: CGPoint) {
        guard let pin = hintWarmupPin else { return }
        guard isInToolbar(point, of: pin) else {
            hintWarmupPin = nil
            return
        }
        pin.setHint(nil)
    }

    private func acquisitionTarget(at point: CGPoint, among pins: [PinController]) -> PinController? {
        var first: PinController?
        for pin in pins
            where pin.exactFrame.contains(point) && isAcquirable(pin) && acquisitionRegion(of: pin)
            .contains(point)
        {
            guard first == nil else {
                return frontmostTarget(at: point, among: pins)
            }
            first = pin
        }
        return first
    }

    /// AppKit's window-number list is the actual front-to-back order and includes
    /// nonactivating panels. It is consulted only for overlapping image regions; the
    /// common single-hit path allocates nothing.
    private func frontmostTarget(at point: CGPoint, among pins: [PinController]) -> PinController? {
        if let windowNumbers = NSWindow.windowNumbers(options: []) {
            for number in windowNumbers {
                for pin in pins where pin.panel.windowNumber == number.intValue {
                    if isAcquirable(pin), acquisitionRegion(of: pin).contains(point) {
                        return pin
                    }
                }
            }
        }

        // A newly ordered panel can briefly be absent while the window server commits
        // it. Newer pins are the closest truthful fallback.
        for pin in pins.reversed() where isAcquirable(pin) && acquisitionRegion(of: pin).contains(point) {
            return pin
        }
        return nil
    }

    private func isAcquirable(_ pin: PinController) -> Bool {
        pin.panel.isVisible
            && pin.isOnActiveSpace
            && !pin.state.isHidden
            && !pin.isTransforming
            && !pin.isManipulating
    }

    private func isInMaintenanceRegion(_ point: CGPoint, of pin: PinController) -> Bool {
        visibleImageFrame(of: pin).contains(point) || isInToolbarOrCorridor(point, of: pin)
    }

    private func isInToolbarOrCorridor(_ point: CGPoint, of pin: PinController) -> Bool {
        guard pin.state.isToolbarVisible, let toolbar = pin.chrome?.frame else { return false }
        return toolbar.contains(point) || connectingCorridorContains(
            point,
            image: visibleImageFrame(of: pin),
            toolbar: toolbar
        )
    }

    private func isInToolbar(_ point: CGPoint, of pin: PinController) -> Bool {
        pin.state.isToolbarVisible && pin.chrome?.frame.contains(point) == true
    }

    func acquisitionRegion(of pin: PinController) -> CGRect {
        let visible = visibleImageFrame(of: pin)
        guard pin.state.isPiercing, visible.height > Self.piercingStripHeight else { return visible }
        return CGRect(
            x: visible.minX,
            y: visible.maxY - Self.piercingStripHeight,
            width: visible.width,
            height: Self.piercingStripHeight
        )
    }

    private func visibleImageFrame(of pin: PinController) -> CGRect {
        let visible = pin.exactFrame.intersection(pin.screenFrame)
        return visible.isNull ? .zero : visible
    }

    /// The short gap between image and toolbar widens toward whichever edge is wider.
    /// Interpolating its horizontal bounds gives a tapered quadrilateral without a Path
    /// allocation on every mouse event.
    func connectingCorridorContains(_ point: CGPoint, image: CGRect, toolbar: CGRect) -> Bool {
        guard image.width > 0, image.height > 0 else { return false }

        let imageY: CGFloat
        let toolbarY: CGFloat
        if toolbar.minY >= image.maxY {
            imageY = image.maxY
            toolbarY = toolbar.minY
        } else if toolbar.maxY <= image.minY {
            imageY = image.minY
            toolbarY = toolbar.maxY
        } else {
            return false
        }

        let gap = abs(toolbarY - imageY)
        guard gap > 0,
              point.y >= min(imageY, toolbarY),
              point.y <= max(imageY, toolbarY)
        else { return false }

        let anchorX = min(max(toolbar.midX, image.minX), image.maxX)
        let imageHalfWidth = min(image.width / 2, toolbar.width / 2 + 16)
        let imageMinX = max(image.minX, anchorX - imageHalfWidth)
        let imageMaxX = min(image.maxX, anchorX + imageHalfWidth)
        let progress = abs(point.y - imageY) / gap
        let minX = imageMinX + (toolbar.minX - imageMinX) * progress
        let maxX = imageMaxX + (toolbar.maxX - imageMaxX) * progress
        return point.x >= minX && point.x <= maxX
    }
}
