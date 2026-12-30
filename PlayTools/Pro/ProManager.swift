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
        ProFloatingToolbar.shared.initialize(
            enabled: loaded.floatingToolbarEnabled,
            initialTouchScroll: loaded.scrollMode == .touchEmulated,
            initialMacros: loaded.macrosEnabled
        )
    }
}

// MARK: - UIApplication Menu Selectors for PlayCover Pro
extension UIApplication {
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
