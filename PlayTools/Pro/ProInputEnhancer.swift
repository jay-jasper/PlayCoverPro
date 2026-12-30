//
//  ProInputEnhancer.swift
//  PlayTools
//

import Foundation
import UIKit

final class ProInputEnhancer {
    static let shared = ProInputEnhancer()

    private var config: ProRuntimeConfig = ProRuntimeConfig()
    private var isTouchScrolling = false
    private var scrollTouchID: Int?
    private var scrollAnchorPoint: CGPoint = .zero
    private var scrollCurrentPoint: CGPoint = .zero
    private var scrollEndWorkItem: DispatchWorkItem?

    private var pinchTouchID1: Int?
    private var pinchTouchID2: Int?
    private var pinchDistance: CGFloat = 80
    private var pinchCenter: CGPoint = .zero

    private var rightClickTouchID: Int?
    private var rightClickWorkItem: DispatchWorkItem?

    func initialize(config: ProRuntimeConfig) {
        self.config = config
        setupScrollEnhancement()
        setupRightClickEnhancement()
        setupPinchEnhancement()
    }

    func toggleTouchScrollMode() {
        config.scrollMode = (config.scrollMode == .touchEmulated) ? .nativeEnhanced : .touchEmulated
        ProFloatingToolbar.shared.syncStates(touchScroll: config.scrollMode == .touchEmulated)
        let label = config.scrollMode == .touchEmulated ? "触控模拟滚轮: 开" : "原生增强滚轮: 开"
        Toast.showHint(title: label)
    }

    // MARK: - Current Cursor in UIKit Window Coordinates
    func currentCursorPointInKeyWindow() -> CGPoint {
        guard let ak = AKInterface.shared, let window = PlayScreen.shared.keyWindow else {
            return CGPoint(x: PlayScreen.shared.width * 0.5, y: PlayScreen.shared.height * 0.5)
        }
        let nsPoint = ak.mousePoint
        let frame = ak.windowFrame
        guard frame.width > 0, frame.height > 0 else {
            return CGPoint(x: window.bounds.midX, y: window.bounds.midY)
        }
        let normX = max(0, min(1, nsPoint.x / frame.width))
        let normY = max(0, min(1, 1.0 - (nsPoint.y / frame.height)))
        return CGPoint(x: normX * window.bounds.width, y: normY * window.bounds.height)
    }

    // MARK: - Scroll Enhancement
    private func setupScrollEnhancement() {
        AKInterface.shared?.setupScrollWheel { [weak self] deltaX, deltaY in
            guard let self else { return false }

            // Cmd + Scroll -> Pinch Zoom for external mouse users
            if self.config.pinchZoomEnabled, AKInterface.shared?.cmdPressed == true {
                let mag = (deltaY / 180.0)
                self.handlePinch(magnificationDelta: mag, ended: false)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
                    self?.handlePinch(magnificationDelta: 0, ended: true)
                }
                return true
            }

            guard self.config.scrollMode == .touchEmulated else {
                return false
            }

            let sign: CGFloat = self.config.invertScroll ? -1.0 : 1.0
            let speed = CGFloat(self.config.scrollSpeed)
            self.handleTouchScroll(dx: deltaX * speed * sign, dy: deltaY * speed * sign)
            return true
        }
    }

    private func handleTouchScroll(dx: CGFloat, dy: CGFloat) {
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = PlayScreen.shared.keyWindow else { return }
            self.scrollEndWorkItem?.cancel()

            if !self.isTouchScrolling {
                self.isTouchScrolling = true
                let start = self.currentCursorPointInKeyWindow()
                self.scrollAnchorPoint = start
                self.scrollCurrentPoint = start
                Toucher.touchcam(
                    point: start,
                    phase: .began,
                    tid: &self.scrollTouchID,
                    actionName: "ProScroll",
                    keyName: "Wheel"
                )
            }

            let nextX = max(8, min(window.bounds.width - 8, self.scrollCurrentPoint.x + dx))
            let nextY = max(8, min(window.bounds.height - 8, self.scrollCurrentPoint.y + dy))
            self.scrollCurrentPoint = CGPoint(x: nextX, y: nextY)

            Toucher.touchcam(
                point: self.scrollCurrentPoint,
                phase: .moved,
                tid: &self.scrollTouchID,
                actionName: "ProScroll",
                keyName: "Wheel"
            )

            let endWork = DispatchWorkItem { [weak self] in
                guard let self, self.isTouchScrolling else { return }
                Toucher.touchcam(
                    point: self.scrollCurrentPoint,
                    phase: .ended,
                    tid: &self.scrollTouchID,
                    actionName: "ProScroll",
                    keyName: "Wheel"
                )
                self.isTouchScrolling = false
            }
            self.scrollEndWorkItem = endWork
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: endWork)
        }
    }

    // MARK: - Right-Click Back / Long-Press
    private func setupRightClickEnhancement() {
        guard config.rightClickAction != .native else { return }
        AKInterface.shared?.setupMouseButton(left: false, right: true) { [weak self] _, isDown in
            guard let self else { return false }
            switch self.config.rightClickAction {
            case .native:
                return false
            case .back:
                if isDown {
                    self.performBackGesture()
                }
                return true
            case .longPress:
                if isDown {
                    self.beginRightClickLongPress()
                } else {
                    self.endRightClickLongPress()
                }
                return true
            }
        }
    }

    func performBackGesture() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = PlayScreen.shared.keyWindow else { return }
            // First try dismissing keyboard if active
            if window.endEditing(false), self.findFirstResponder(in: window) != nil {
                return
            }
            // Synthesize iOS edge-swipe right from left edge
            let midY = window.bounds.height * 0.5
            let start = CGPoint(x: 4, y: midY)
            let end = CGPoint(x: min(160, window.bounds.width * 0.45), y: midY)
            self.synthesizeSwipe(from: start, to: end, steps: 8, duration: 0.14)
        }
    }

    private func beginRightClickLongPress() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let pt = self.currentCursorPointInKeyWindow()
            Toucher.touchcam(point: pt, phase: .began, tid: &self.rightClickTouchID, actionName: "ProLongPress", keyName: "RMB")
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.rightClickTouchID != nil else { return }
                Toucher.touchcam(point: pt, phase: .stationary, tid: &self.rightClickTouchID, actionName: "ProLongPress", keyName: "RMB")
            }
            self.rightClickWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
        }
    }

    private func endRightClickLongPress() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.rightClickWorkItem?.cancel()
            guard self.rightClickTouchID != nil else { return }
            let pt = self.currentCursorPointInKeyWindow()
            Toucher.touchcam(point: pt, phase: .ended, tid: &self.rightClickTouchID, actionName: "ProLongPress", keyName: "RMB")
        }
    }

    // MARK: - Trackpad Pinch-to-Zoom
    private func setupPinchEnhancement() {
        guard config.pinchZoomEnabled else { return }
        AKInterface.shared?.setupMagnify { [weak self] delta, ended in
            guard let self else { return false }
            self.handlePinch(magnificationDelta: delta, ended: ended)
            return true
        }
    }

    private func handlePinch(magnificationDelta: CGFloat, ended: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = PlayScreen.shared.keyWindow else { return }
            if ended {
                if self.pinchTouchID1 != nil || self.pinchTouchID2 != nil {
                    let p1 = CGPoint(x: self.pinchCenter.x - self.pinchDistance, y: self.pinchCenter.y)
                    let p2 = CGPoint(x: self.pinchCenter.x + self.pinchDistance, y: self.pinchCenter.y)
                    Toucher.touchcam(point: p1, phase: .ended, tid: &self.pinchTouchID1, actionName: "ProPinch", keyName: "F1")
                    Toucher.touchcam(point: p2, phase: .ended, tid: &self.pinchTouchID2, actionName: "ProPinch", keyName: "F2")
                }
                return
            }

            if self.pinchTouchID1 == nil {
                self.pinchCenter = self.currentCursorPointInKeyWindow()
                self.pinchDistance = 70
                let p1 = CGPoint(x: max(10, self.pinchCenter.x - self.pinchDistance), y: self.pinchCenter.y)
                let p2 = CGPoint(x: min(window.bounds.width - 10, self.pinchCenter.x + self.pinchDistance), y: self.pinchCenter.y)
                Toucher.touchcam(point: p1, phase: .began, tid: &self.pinchTouchID1, actionName: "ProPinch", keyName: "F1")
                Toucher.touchcam(point: p2, phase: .began, tid: &self.pinchTouchID2, actionName: "ProPinch", keyName: "F2")
            }

            self.pinchDistance = max(18, min(window.bounds.width * 0.45, self.pinchDistance * (1.0 + magnificationDelta)))
            let p1 = CGPoint(x: max(8, self.pinchCenter.x - self.pinchDistance), y: self.pinchCenter.y)
            let p2 = CGPoint(x: min(window.bounds.width - 8, self.pinchCenter.x + self.pinchDistance), y: self.pinchCenter.y)
            Toucher.touchcam(point: p1, phase: .moved, tid: &self.pinchTouchID1, actionName: "ProPinch", keyName: "F1")
            Toucher.touchcam(point: p2, phase: .moved, tid: &self.pinchTouchID2, actionName: "ProPinch", keyName: "F2")
        }
    }

    // MARK: - Helpers
    func synthesizeSwipe(from start: CGPoint, to end: CGPoint, steps: Int = 10, duration: TimeInterval = 0.18) {
        var tid: Int?
        Toucher.touchcam(point: start, phase: .began, tid: &tid, actionName: "ProSwipe", keyName: "Swipe")
        let stepInterval = duration / Double(max(1, steps))
        for step in 1...steps {
            let progress = CGFloat(step) / CGFloat(steps)
            let pt = CGPoint(
                x: start.x + (end.x - start.x) * progress,
                y: start.y + (end.y - start.y) * progress
            )
            DispatchQueue.main.asyncAfter(deadline: .now() + stepInterval * Double(step)) {
                let phase: UITouch.Phase = (step == steps) ? .ended : .moved
                Toucher.touchcam(point: pt, phase: phase, tid: &tid, actionName: "ProSwipe", keyName: "Swipe")
            }
        }
    }

    private func findFirstResponder(in view: UIView) -> UIView? {
        if view.isFirstResponder { return view }
        for sub in view.subviews {
            if let found = findFirstResponder(in: sub) { return found }
        }
        return nil
    }
}
