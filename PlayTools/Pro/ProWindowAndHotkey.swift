//
//  ProWindowAndHotkey.swift
//  PlayTools
//

import Foundation
import UIKit

final class ProWindowAndHotkey {
    static let shared = ProWindowAndHotkey()

    private struct AspectPreset {
        let name: String
        let width: CGFloat
        let height: CGFloat
        let freeResize: Bool
    }

    private let presets: [AspectPreset] = [
        AspectPreset(name: "高清横屏 (16:9)", width: 1280, height: 720, freeResize: false),
        AspectPreset(name: "高清大窗 (16:10)", width: 1440, height: 900, freeResize: false),
        AspectPreset(name: "平板比例 (4:3)", width: 1024, height: 768, freeResize: false),
        AspectPreset(name: "手机竖屏 (9:19.5)", width: 430, height: 932, freeResize: false),
        AspectPreset(name: "自由拉伸", width: 0, height: 0, freeResize: true)
    ]

    private var presetIndex = 0
    private var config = ProRuntimeConfig()

    // NSEvent.ModifierFlags raw bitmasks
    private let flagShift: UInt = 1 << 17
    private let flagCommand: UInt = 1 << 20
    private let keyCodeEscape: UInt16 = 53

    func initialize(config: ProRuntimeConfig) {
        self.config = config
        unlockWindowResizeRestrictions()
        setupGlobalShortcuts()
    }

    private func unlockWindowResizeRestrictions() {
        let applyUnlock: () -> Void = {
            for scene in UIApplication.shared.connectedScenes {
                if let windowScene = scene as? UIWindowScene {
                    windowScene.sizeRestrictions?.minimumSize = CGSize(width: 360, height: 360)
                    windowScene.sizeRestrictions?.maximumSize = CGSize(width: 10000, height: 10000)
                }
            }
        }

        applyUnlock()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: applyUnlock)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: applyUnlock)

        NotificationCenter.default.addObserver(
            forName: UIWindow.didBecomeKeyNotification,
            object: nil,
            queue: .main
        ) { _ in
            applyUnlock()
        }
    }

    private func setupGlobalShortcuts() {
        AKInterface.shared?.setupProShortcuts { [weak self] keyCode, flags, chars in
            guard let self else { return false }
            let hasCmd = (flags & self.flagCommand) != 0
            let hasShift = (flags & self.flagShift) != 0
            let lower = chars?.lowercased() ?? ""

            // Esc -> Back gesture (when no modifiers)
            if keyCode == self.keyCodeEscape && !hasCmd && self.config.escToBack {
                ProInputEnhancer.shared.performBackGesture()
                return true
            }

            // Cmd + Shift + P -> Toggle Always on Top
            if hasCmd && hasShift && lower == "p" {
                self.toggleAlwaysOnTop()
                return true
            }

            // Cmd + Shift + R -> Cycle Window Aspect Ratio
            if hasCmd && hasShift && lower == "r" {
                self.cycleWindowAspectPreset()
                return true
            }

            // Cmd + Shift + O -> Open Sandbox Documents Folder in Finder
            if hasCmd && hasShift && lower == "o" {
                self.openSandboxDocumentsInFinder()
                return true
            }

            // Cmd + Q -> Always terminate cleanly (even in macOS fullscreen or when game captures input)
            if hasCmd && !hasShift && lower == "q" {
                AKInterface.shared?.terminateApplication()
                return true
            }

            // Cmd + W -> Hide window instead of terminating process (exit fullscreen first if needed)
            if hasCmd && !hasShift && lower == "w" && self.config.cmdWHidesWindow {
                AKInterface.shared?.hideMainWindow()
                return true
            }

            // Fix Mac Cmd+C/V/X/A/Z clipboard & responder actions
            if hasCmd && !hasShift && self.config.fixMacShortcuts {
                if self.handleMacEditShortcut(lower) {
                    return true
                }
            }

            // Macro hotkeys (when not holding Command)
            if !hasCmd && self.config.macrosEnabled {
                if ProMacroEngine.shared.handleKeyDown(keyCode: keyCode, character: lower) {
                    return true
                }
            }

            return false
        }
    }

    func toggleAlwaysOnTop() {
        let isFloating = AKInterface.shared?.toggleFloatingWindow() ?? false
        ProFloatingToolbar.shared.syncStates(pinned: isFloating)
        Toast.showHint(title: isFloating ? "窗口已置顶" : "已取消窗口置顶")
    }

    func cycleWindowAspectPreset() {
        let preset = presets[presetIndex % presets.count]
        presetIndex = (presetIndex + 1) % presets.count
        AKInterface.shared?.setWindowAspectPreset(
            width: preset.width,
            height: preset.height,
            freeResize: preset.freeResize
        )
        Toast.showHint(title: "窗口比例: \(preset.name)")
    }

    func openSandboxDocumentsInFinder() {
        if let docs = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first {
            AKInterface.shared?.openDirectoryInFinder(docs)
            Toast.showHint(title: "已在 Finder 打开沙盒目录")
        }
    }

    private func handleMacEditShortcut(_ key: String) -> Bool {
        switch key {
        case "v":
            // Bridge macOS screenshot / image pasteboard directly to UIPasteboard before paste
            if let imageData = AKInterface.shared?.readMacPasteboardImageData(),
               let image = UIImage(data: imageData) {
                UIPasteboard.general.image = image
            }
            return UIApplication.shared.sendAction(#selector(UIResponderStandardEditActions.paste(_:)), to: nil, from: nil, for: nil)
        case "c":
            return UIApplication.shared.sendAction(#selector(UIResponderStandardEditActions.copy(_:)), to: nil, from: nil, for: nil)
        case "x":
            return UIApplication.shared.sendAction(#selector(UIResponderStandardEditActions.cut(_:)), to: nil, from: nil, for: nil)
        case "a":
            return UIApplication.shared.sendAction(#selector(UIResponderStandardEditActions.selectAll(_:)), to: nil, from: nil, for: nil)
        default:
            return false
        }
    }
}
