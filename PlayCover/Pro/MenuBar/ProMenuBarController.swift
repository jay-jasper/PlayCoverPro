//
//  ProMenuBarController.swift
//  PlayCover
//

import AppKit
import Carbon
import Foundation
import SwiftUI

@MainActor
final class ProMenuBarController: NSObject, NSPopoverDelegate {
    static let shared = ProMenuBarController()

    private var statusItem: NSStatusItem?
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var bossHiddenApps: [NSRunningApplication] = []
    private let state = ProMenuBarState()
    private var popover: NSPopover?
    private var outsideClickMonitor: Any?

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
        item.button?.target = self
        item.button?.action = #selector(togglePanel)
        statusItem = item
    }

    // MARK: - Panel
    @objc private func togglePanel() {
        if popover != nil {
            closePanel()
        } else {
            openPanel()
        }
    }

    private func openPanel() {
        guard let button = statusItem?.button else { return }
        updateRunningApps()
        let panel = ProMenuBarPanel(
            state: state,
            onLaunch: { [weak self] app in
                self?.closePanel()
                self?.launchOrActivate(app)
            },
            onOpenMain: { [weak self] in
                self?.closePanel()
                self?.showMainWindow()
            },
            onToggleHidden: { [weak self] in
                self?.closePanel()
                self?.toggleBossKey()
            },
            onQuit: { NSApp.terminate(nil) }
        )
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self
        popover.contentViewController = NSHostingController(rootView: panel)
        self.popover = popover
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        // Key, so that Esc closes it and the search field takes typing
        popover.contentViewController?.view.window?.makeKey()
        popover.contentViewController?.view.window?.makeFirstResponder(nil)
        // A transient popover does not notice clicks in other apps while this app is inactive
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.closePanel() }
        }
    }

    private func closePanel() {
        popover?.close()
    }

    func popoverDidClose(_ notification: Notification) {
        popover = nil
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        outsideClickMonitor = nil
    }

    private func runningManagedApps() -> [NSRunningApplication] {
        let installed = Set(AppsVM.shared.apps.map { $0.info.bundleIdentifier })
        return NSWorkspace.shared.runningApplications.filter { app in
            app.bundleIdentifier.map(installed.contains) ?? false
        }
    }

    private func updateRunningApps() {
        state.running = Set(runningManagedApps().compactMap(\.bundleIdentifier))
        // Apps that were hidden and then quit leave nothing to bring back
        bossHiddenApps.removeAll { $0.isTerminated }
        state.isHidden = !bossHiddenApps.isEmpty
    }

    private func launchOrActivate(_ app: PlayApp) {
        if let running = runningManagedApps().first(where: { $0.bundleIdentifier == app.info.bundleIdentifier }) {
            running.unhide()
            running.activate(options: [.activateAllWindows])
            return
        }
        Task { await app.launch() }
    }

    @objc func showMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.proMainWindow, window.isVisible || window.isMiniaturized {
            window.makeKeyAndOrderFront(nil)
        } else {
            // The window was closed: a reopen event makes SwiftUI create a new one
            NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: .init())
        }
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

    func toggleBossKey() {
        updateRunningApps()
        if state.isHidden {
            bossHiddenApps.forEach { $0.unhide() }
            bossHiddenApps.removeAll()
        } else {
            bossHiddenApps = runningManagedApps()
            bossHiddenApps.forEach { $0.hide() }
        }
        state.isHidden = !bossHiddenApps.isEmpty
    }
}

extension NSApplication {
    /// `windows.first` can be the status item's window, which must not be styled or brought to front.
    var proMainWindow: NSWindow? {
        windows.first { $0.canBecomeMain && !($0 is NSPanel) }
    }
}
