//
//  ProMenuBarController.swift
//  PlayCover
//

import AppKit
import Carbon
import Foundation

@MainActor
final class ProMenuBarController: NSObject {
    static let shared = ProMenuBarController()

    private var statusItem: NSStatusItem?
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var bossHiddenApps: [NSRunningApplication] = []
    private var isBossHidden = false

    func start() {
        setupStatusItem()
        registerBossHotKey()
    }

    private func setupStatusItem() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let btn = item.button {
            btn.image = NSImage(systemSymbolName: "gamecontroller.fill", accessibilityDescription: "PlayCover Pro")
            btn.image?.isTemplate = true
        }
        statusItem = item
        rebuildMenu()
    }

    func rebuildMenu() {
        let menu = NSMenu()

        let openMain = NSMenuItem(title: "打开 PlayCover Pro 主窗口", action: #selector(showMainWindow), keyEquivalent: "")
        openMain.target = self
        menu.addItem(openMain)

        let bossTitle = isBossHidden ? "恢复已隐藏的 iOS 应用 (⌥Space)" : "老板键：一键隐藏所有 iOS 应用 (⌥Space)"
        let bossItem = NSMenuItem(title: bossTitle, action: #selector(toggleBossKey), keyEquivalent: "")
        bossItem.target = self
        menu.addItem(bossItem)

        menu.addItem(.separator())

        let appsHeader = NSMenuItem(title: "快速启动应用", action: nil, keyEquivalent: "")
        appsHeader.isEnabled = false
        menu.addItem(appsHeader)

        let installedApps = AppsVM.shared.apps.prefix(15)
        if installedApps.isEmpty {
            let empty = NSMenuItem(title: "暂无已安装应用", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        } else {
            for app in installedApps {
                let appItem = NSMenuItem(title: app.name, action: #selector(launchAppFromMenu(_:)), keyEquivalent: "")
                appItem.target = self
                appItem.representedObject = app
                menu.addItem(appItem)
            }
        }

        menu.addItem(.separator())

        let refreshItem = NSMenuItem(title: "刷新菜单列表", action: #selector(refreshMenu), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        let quitItem = NSMenuItem(title: "退出 PlayCover Pro", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem?.menu = menu
    }

    @objc private func showMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.windows.first?.makeKeyAndOrderFront(nil)
    }

    @objc private func refreshMenu() {
        AppsVM.shared.fetchApps()
        rebuildMenu()
    }

    @objc private func launchAppFromMenu(_ sender: NSMenuItem) {
        guard let app = sender.representedObject as? PlayApp else { return }
        Task {
            await app.launch()
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - Global Boss Key (Option + Space)
    private func registerBossHotKey() {
        guard hotKeyRef == nil else { return }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let selfPtr = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())

        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData in
                guard let userData else { return noErr }
                let controller = Unmanaged<ProMenuBarController>.fromOpaque(userData).takeUnretainedValue()
                Task { @MainActor in
                    controller.toggleBossKey()
                }
                return noErr
            },
            1,
            &eventType,
            selfPtr,
            &eventHandlerRef
        )

        let hotKeyID = EventHotKeyID(signature: OSType(0x50435052), id: 1) // 'PCPR'
        // KeyCode 49 = Space, optionKey modifier
        RegisterEventHotKey(
            UInt32(kVK_Space),
            UInt32(optionKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
    }

    @objc func toggleBossKey() {
        let managedBundleIDs = Set(AppsVM.shared.apps.map { $0.info.bundleIdentifier })

        if isBossHidden {
            for running in bossHiddenApps where !running.isTerminated {
                running.unhide()
            }
            bossHiddenApps.removeAll()
            isBossHidden = false
        } else {
            let runningManaged = NSWorkspace.shared.runningApplications.filter { app in
                guard let bid = app.bundleIdentifier else { return false }
                return managedBundleIDs.contains(bid)
            }
            for running in runningManaged {
                running.hide()
            }
            bossHiddenApps = runningManaged
            isBossHidden = true
        }
        rebuildMenu()
    }
}
