import AppKit

extension PinController {
    func toggleFrame() {
        guard !isTransforming, !isHidden else { return }
        let previous = state.frameInset
        state.apply(isFramed: !state.isFramed)
        let delta = previous - state.frameInset
        let next = PinGeometry.constrain(exactFrame.insetBy(dx: delta, dy: delta), to: screenFrame)
        commitGeometry(next, toolbar: chrome?.frame)
        chrome?.updateWidth()
        updateShadow()
    }

    var rotationLayout: PinTurn {
        PinTurn(pin: exactFrame, toolbar: chrome?.frame ?? .zero, screen: screenFrame)
    }

    func animateTurn(
        _ layout: PinTurn,
        clockwise: Bool,
        quarterTurns: Int,
        updateExactFrame: Bool = true
    ) {
        let turn = FramedTurn(
            layout: layout,
            clockwise: clockwise,
            quarterTurns: quarterTurns,
            displays: NSScreen.screens
        )
        isTransforming = true
        isApplyingGeometry = true
        if updateExactFrame { exactFrame = layout.target }
        state.turn = turn
        panel.setFrame(turn.canvas, display: true)
        chrome?.hold(at: layout.toolbar)
        finishTurn(turn)
    }

    func finishTurn(_ turn: FramedTurn) {
        DispatchQueue.main.asyncAfter(deadline: .now() + FramedTurn.duration) { [weak self] in
            guard let self, state.turn === turn else { return }
            state.turn = nil
            if !pendingTurns.isEmpty {
                let pending = pendingTurns.removeFirst()
                panel.setFrame(turn.layout.target, display: true)
                animateTurn(
                    pending.layout,
                    clockwise: pending.clockwise,
                    quarterTurns: pending.quarterTurns,
                    updateExactFrame: false
                )
                return
            }

            isTransforming = false
            commitGeometry(turn.layout.target, toolbar: turn.layout.toolbar)
            updateShadow()
            if !isDraggingImage { manager?.resumeHover() }
        }
    }

    func beginImageDrag() {
        isDraggingImage = true
        cancelFeedback()
        manager?.suspendHover(for: self)
    }

    func endImageDrag() {
        isDraggingImage = false
        if feedbackTimer == nil, !isTransforming { manager?.resumeHover() }
    }

    func resize(to scale: CGFloat, fixing anchor: CGPoint, from originalFrame: CGRect) {
        guard !isTransforming, !isHidden else { return }
        state.apply(scale: PinGeometry.clamp(scale, to: state.scaleRange))
        let proposed = PinGeometry.frame(
            size: state.displaySize,
            anchoredAt: .screenPoint(anchor),
            in: originalFrame
        )
        commitGeometry(PinGeometry.constrain(proposed, to: screenFrame))
        showFeedback(.scale)
    }

    func showFeedback(_ metric: PinMetric) {
        guard !isEditingNumber, !isAdjustingNumber else { return }
        if let feedbackTimer {
            feedbackTimer.fireDate = Date(timeIntervalSinceNow: 0.6)
        } else {
            let timer = Timer(timeInterval: 0.6, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.cancelFeedback()
                    self?.manager?.resumeHover()
                }
            }
            feedbackTimer = timer
            RunLoop.main.add(timer, forMode: .common)
            manager?.suspendHover(for: self)
        }
        let value = metric == .scale ? state.scale : state.opacity
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }?
            .visibleFrame ?? screenFrame
        chrome?.showHUD(
            metric, value: value, pin: exactFrame,
            screen: screen.intersects(exactFrame) ? screen : screenFrame
        )
    }

    func cancelFeedback() {
        guard let feedbackTimer else { return }
        feedbackTimer.invalidate()
        self.feedbackTimer = nil
        chrome?.hideHint()
    }
}
