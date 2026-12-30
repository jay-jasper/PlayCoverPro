//
//  ProMacroEngine.swift
//  PlayTools
//

import Foundation
import UIKit

public enum ProMacroActionType: String, Codable {
    case tap
    case sequence
    case swipe
    case autoClick
}

public struct ProNormalizedPoint: Codable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public struct ProMacroAction: Codable, Identifiable {
    public var id: String
    public var name: String
    public var key: String // lowercase character, e.g. "j", "k", "f"
    public var type: ProMacroActionType
    public var points: [ProNormalizedPoint]
    public var intervalMs: Int
    public var jitterMs: Int
    public var durationMs: Int
    public var toggleMode: Bool

    public init(
        id: String = UUID().uuidString,
        name: String,
        key: String,
        type: ProMacroActionType,
        points: [ProNormalizedPoint],
        intervalMs: Int = 120,
        jitterMs: Int = 20,
        durationMs: Int = 180,
        toggleMode: Bool = true
    ) {
        self.id = id
        self.name = name
        self.key = key.lowercased()
        self.type = type
        self.points = points
        self.intervalMs = intervalMs
        self.jitterMs = jitterMs
        self.durationMs = durationMs
        self.toggleMode = toggleMode
    }
}

public struct ProMacroProfile: Codable {
    public var bundleIdentifier: String
    public var actions: [ProMacroAction]

    public init(bundleIdentifier: String, actions: [ProMacroAction] = []) {
        self.bundleIdentifier = bundleIdentifier
        self.actions = actions
    }
}

final class ProMacroEngine {
    static let shared = ProMacroEngine()

    private var profile = ProMacroProfile(bundleIdentifier: "")
    private var activeTimers: [String: DispatchSourceTimer] = [:]
    private var isEnabled = true

    func initialize(bundleIdentifier: String, enabled: Bool) {
        self.isEnabled = enabled
        reloadProfile(for: bundleIdentifier)

        // Automatically stop auto-clickers when app resigns active
        NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.stopAllAutoClickers()
        }
    }

    func reloadProfile(for bundleIdentifier: String) {
        let macrosDir = ProRuntimeConfig.sharedContainerProDir.appendingPathComponent("macros")
        let exactURL = macrosDir.appendingPathComponent("\(bundleIdentifier).json")
        if let data = try? Data(contentsOf: exactURL),
           let decoded = try? JSONDecoder().decode(ProMacroProfile.self, from: data) {
            self.profile = decoded
            return
        }
        if let range = bundleIdentifier.range(of: ".pcclone.") {
            let orig = String(bundleIdentifier[..<range.lowerBound])
            let origURL = macrosDir.appendingPathComponent("\(orig).json")
            if let data = try? Data(contentsOf: origURL),
               let decoded = try? JSONDecoder().decode(ProMacroProfile.self, from: data) {
                self.profile = decoded
                return
            }
        }
        self.profile = ProMacroProfile(bundleIdentifier: bundleIdentifier, actions: [])
    }

    func toggleEnabled() {
        isEnabled.toggle()
        if !isEnabled {
            stopAllAutoClickers()
        }
        ProFloatingToolbar.shared.syncStates(macros: isEnabled)
        Toast.showHint(title: isEnabled ? "日常快捷键宏: 开" : "日常快捷键宏: 关")
    }

    func stopAllAutoClickers() {
        for (_, timer) in activeTimers {
            timer.cancel()
        }
        activeTimers.removeAll()
    }

    func handleKeyDown(keyCode: UInt16, character: String) -> Bool {
        guard isEnabled, !character.isEmpty else { return false }
        // Do not intercept typing when user is focused in a text field
        if let window = PlayScreen.shared.keyWindow, hasActiveTextInput(in: window) {
            return false
        }
        guard let action = profile.actions.first(where: { $0.key.lowercased() == character.lowercased() }) else {
            return false
        }
        execute(action)
        return true
    }

    private func execute(_ action: ProMacroAction) {
        guard let window = PlayScreen.shared.keyWindow else { return }
        let absPoints = action.points.map {
            CGPoint(x: CGFloat($0.x) * window.bounds.width, y: CGFloat($0.y) * window.bounds.height)
        }
        guard !absPoints.isEmpty else { return }

        switch action.type {
        case .tap:
            synthesizeTap(at: absPoints[0])
        case .sequence:
            let delaySec = Double(max(40, action.intervalMs)) / 1000.0
            for (idx, pt) in absPoints.enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + delaySec * Double(idx)) { [weak self] in
                    self?.synthesizeTap(at: pt)
                }
            }
        case .swipe:
            guard absPoints.count >= 2 else { return }
            let dur = Double(max(60, action.durationMs)) / 1000.0
            ProInputEnhancer.shared.synthesizeSwipe(from: absPoints[0], to: absPoints[1], steps: 10, duration: dur)
        case .autoClick:
            toggleAutoClicker(action: action, point: absPoints[0])
        }
    }

    private func synthesizeTap(at point: CGPoint) {
        var tid: Int?
        Toucher.touchcam(point: point, phase: .began, tid: &tid, actionName: "ProMacro", keyName: "Tap")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
            Toucher.touchcam(point: point, phase: .ended, tid: &tid, actionName: "ProMacro", keyName: "Tap")
        }
    }

    private func toggleAutoClicker(action: ProMacroAction, point: CGPoint) {
        if let existing = activeTimers.removeValue(forKey: action.id) {
            existing.cancel()
            Toast.showHint(title: "连点已停止: \(action.name)")
            return
        }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        let interval = max(40, action.intervalMs)
        timer.schedule(deadline: .now(), repeating: .milliseconds(interval))
        timer.setEventHandler { [weak self] in
            let jitter = action.jitterMs > 0 ? Int.random(in: 0...action.jitterMs) : 0
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(jitter)) {
                self?.synthesizeTap(at: point)
            }
        }
        activeTimers[action.id] = timer
        timer.resume()
        Toast.showHint(title: "连点已启动: \(action.name)")
    }

    private func hasActiveTextInput(in view: UIView) -> Bool {
        if view.isFirstResponder && (view is UITextField || view is UITextView || view.conforms(to: UITextInput.self)) {
            return true
        }
        for sub in view.subviews {
            if hasActiveTextInput(in: sub) { return true }
        }
        return false
    }
}
