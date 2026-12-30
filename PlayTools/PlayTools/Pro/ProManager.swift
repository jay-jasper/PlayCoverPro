//
//  ProManager.swift
//  PlayTools
//

import Foundation
import UIKit

public final class ProManager {
    public static let shared = ProManager()

    private var config = ProRuntimeConfig()

    public func initialize() {
        let bundleID = Bundle.main.bundleIdentifier ?? ""
        let loaded = ProRuntimeConfig.load(for: bundleID)
        self.config = loaded

        guard !loaded.safeMode else {
            print("[PlayTools Pro] Safe mode enabled for \(bundleID); skipping Pro hooks.")
            return
        }

        ProInputEnhancer.shared.initialize(config: loaded)
        ProWindowAndHotkey.shared.initialize(config: loaded)
        ProFileBridge.shared.initialize(config: loaded)
        ProMacroEngine.shared.initialize(bundleIdentifier: bundleID, enabled: loaded.macrosEnabled)
        ProFloatingToolbar.shared.initialize(enabled: loaded.floatingToolbarEnabled)
        ProControlPanel.shared.syncStates(
            touchScroll: loaded.scrollMode == .touchEmulated,
            macros: loaded.macrosEnabled
        )
    }
}

// MARK: - UIApplication Menu Selectors for PlayCover Pro
extension UIApplication {
    @objc func proToggleControlPanel(_ sender: AnyObject) {
        ProControlPanel.shared.toggle()
    }

    @objc func proApplyWindowRatio(_ sender: AnyObject) {
        guard let index = (sender.propertyList as? [String: Any])?["ratioIndex"] as? Int else { return }
        ProWindowAndHotkey.shared.applyPreset(at: index)
    }

    @objc func proToggleAlwaysOnTop(_ sender: AnyObject) {
        ProWindowAndHotkey.shared.toggleAlwaysOnTop()
    }

    @objc func proCycleWindowAspect(_ sender: AnyObject) {
        ProWindowAndHotkey.shared.cycleWindowAspectPreset()
    }

    @objc func proOpenSandboxDocuments(_ sender: AnyObject) {
        ProWindowAndHotkey.shared.openSandboxDocumentsInFinder()
    }

    @objc func proToggleTouchScroll(_ sender: AnyObject) {
        ProInputEnhancer.shared.toggleTouchScrollMode()
    }

    @objc func proToggleMacros(_ sender: AnyObject) {
        ProMacroEngine.shared.toggleEnabled()
    }

    @objc func proToggleFloatingToolbar(_ sender: AnyObject) {
        ProFloatingToolbar.shared.toggleVisibility()
    }
}
