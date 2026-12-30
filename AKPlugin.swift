//
//  MacPlugin.swift
//  AKInterface
//
//  Created by Isaac Marovitz on 13/09/2022.
//

import AppKit
import CoreGraphics
import Foundation

// Add a lightweight struct so we can decode only the flag we care about
private struct AKAppSettingsData: Codable {
    var hideTitleBar: Bool?
    var floatingWindow: Bool?
    var resolution: Int?
    var windowWidth: Int?
    var windowHeight: Int?
    var resizableAspectRatioWidth: Int?
    var resizableAspectRatioHeight: Int?
}

private struct AKSavedWindowFrame: Codable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double
}

class AKPlugin: NSObject, Plugin {
    private var didRestoreInitialFrame = false
    private var saveFrameWorkItem: DispatchWorkItem?
    private let saveFrameQueue = DispatchQueue(label: "io.playcover.pro.saveframe", qos: .utility)

    // MARK: - Game window

    private weak var cachedGameWindow: NSWindow?

    /// The window the game draws in. System windows of the same process (settings, open panels, alerts)
    /// must never be restyled, nor have their input taken by the key mapper.
    private var gameWindow: NSWindow? {
        if let cachedGameWindow { return cachedGameWindow }
        let windows = NSApplication.shared.windows
        // UIKit hosts app scenes in UINSWindow. Until one exists, fall back without caching the guess
        if let host = windows.first(where: { Self.hostsUIKitScene($0) }) {
            cachedGameWindow = host
            return host
        }
        return windows.first
    }

    private static func hostsUIKitScene(_ window: NSWindow) -> Bool {
        guard let hostClass = NSClassFromString("UINSWindow") else { return false }
        return window.isKind(of: hostClass)
    }

    private func isGameWindow(_ window: NSWindow) -> Bool {
        window === gameWindow
    }

    /// Events without a window (e.g. while the cursor is locked) belong to the game.
    private func isForGame(_ event: NSEvent) -> Bool {
        guard let window = event.window else { return true }
        return isGameWindow(window)
    }

    required override init() {
        super.init()
        if let window = gameWindow {
            configureDesktopWindow(window)
            restoreSavedOrDefaultFrame(for: window)
        }

        // Apply appearance & frame restoration rules to any subsequent windows
        NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: nil,
            queue: .main) { [weak self] notif in
                guard let self, let win = notif.object as? NSWindow, self.isGameWindow(win) else { return }
                self.configureDesktopWindow(win)
                if !self.didRestoreInitialFrame {
                    self.restoreSavedOrDefaultFrame(for: win)
                }
        }

        // Save frame ONLY when resize ends or window closes, and debounced on move (ZERO main-thread disk I/O during live drag!)
        NotificationCenter.default.addObserver(
            forName: NSWindow.didEndLiveResizeNotification,
            object: nil,
            queue: .main) { [weak self] notif in
                guard let self, let win = notif.object as? NSWindow, self.isGameWindow(win) else { return }
                self.scheduleSaveWindowFrame(win, immediate: true)
        }
        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: nil,
            queue: .main) { [weak self] notif in
                guard let self, let win = notif.object as? NSWindow, self.isGameWindow(win) else { return }
                self.scheduleSaveWindowFrame(win, immediate: true)
                // A closed window can stay alive; the game may open a new one
                self.cachedGameWindow = nil
        }
        NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: nil,
            queue: .main) { [weak self] notif in
                guard let self, let win = notif.object as? NSWindow, self.isGameWindow(win) else { return }
                guard !win.inLiveResize else { return }
                self.scheduleSaveWindowFrame(win, immediate: false)
        }

        // Secondary pass after Catalyst/Unity finishes initial layout so first-launch window stays windowed & sized cleanly
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self, let win = self.gameWindow else { return }
            self.configureDesktopWindow(win)
            if !self.didRestoreInitialFrame {
                self.restoreSavedOrDefaultFrame(for: win)
            }
        }
    }

    private func configureDesktopWindow(_ win: NSWindow) {
        if !win.styleMask.contains(.resizable) {
            win.styleMask.insert([.resizable])
        }
        if win.minSize != NSSize(width: 360, height: 360) {
            win.minSize = NSSize(width: 360, height: 360)
        }
        if win.maxSize != NSSize(width: 10000, height: 10000) {
            win.maxSize = NSSize(width: 10000, height: 10000)
        }
        if win.resizeIncrements != NSSize(width: 1, height: 1) {
            win.resizeIncrements = NSSize(width: 1, height: 1)
        }
        win.collectionBehavior = [.fullScreenPrimary, .managed, .participatesInCycle]
        win.isMovable = true
        win.isMovableByWindowBackground = true

        if self.hideTitleBarSetting == true {
            win.styleMask.insert([.fullSizeContentView])
            win.titlebarAppearsTransparent = true
            win.titleVisibility = .hidden
            win.toolbar = nil
            win.title = ""
        }

        if self.floatingWindowSetting == true {
            win.level = .floating
        }

        NSWindow.allowsAutomaticWindowTabbing = true
    }

    private static var savedFrameURL: URL {
        let bundleIdentifier = Bundle.main.bundleIdentifier ?? "unknown"
        let dir = URL(fileURLWithPath: "/Users/\(NSUserName())/Library/Containers/io.playcover.PlayCover/Pro/WindowFrames", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("\(bundleIdentifier).json")
    }

    private func scheduleSaveWindowFrame(_ win: NSWindow, immediate: Bool) {
        guard !win.styleMask.contains(.fullScreen),
              win.frame.width >= 320,
              win.frame.height >= 320 else { return }
        let payload = AKSavedWindowFrame(
            x: Double(win.frame.origin.x),
            y: Double(win.frame.origin.y),
            width: Double(win.frame.width),
            height: Double(win.frame.height)
        )
        let targetURL = Self.savedFrameURL
        saveFrameWorkItem?.cancel()
        let work = DispatchWorkItem {
            if let data = try? JSONEncoder().encode(payload) {
                try? data.write(to: targetURL, options: .atomic)
            }
        }
        saveFrameWorkItem = work
        if immediate {
            saveFrameQueue.async(execute: work)
        } else {
            saveFrameQueue.asyncAfter(deadline: .now() + 0.6, execute: work)
        }
    }

    private func saveWindowFrame(_ win: NSWindow) {
        scheduleSaveWindowFrame(win, immediate: true)
    }

    private func restoreSavedOrDefaultFrame(for win: NSWindow) {
        guard !win.styleMask.contains(.fullScreen) else { return }
        didRestoreInitialFrame = true

        let visible = (win.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        if let data = try? Data(contentsOf: Self.savedFrameURL),
           let saved = try? JSONDecoder().decode(AKSavedWindowFrame.self, from: data),
           saved.width >= 360, saved.height >= 360 {
            let w = min(CGFloat(saved.width), visible.width - 20)
            let h = min(CGFloat(saved.height), visible.height - 20)
            let x = max(visible.minX + 10, min(visible.maxX - w - 10, CGFloat(saved.x)))
            let y = max(visible.minY + 10, min(visible.maxY - h - 10, CGFloat(saved.y)))
            win.setFrame(NSRect(x: x, y: y, width: w, height: h), display: true, animate: false)
            return
        }

        // First launch: use preset windowWidth x windowHeight (centered on desktop, never fullscreen)
        let prefW = CGFloat(Self.akAppSettingsData?.windowWidth ?? 1280)
        let prefH = CGFloat(Self.akAppSettingsData?.windowHeight ?? 720)
        let scale = min(1.0, min((visible.width - 60) / max(360, prefW), (visible.height - 60) / max(360, prefH)))
        let w = floor(max(360, prefW) * scale)
        let h = floor(max(360, prefH) * scale)
        let x = visible.midX - w / 2
        let y = visible.midY - h / 2
        win.setFrame(NSRect(x: x, y: y, width: w, height: h), display: true, animate: false)
    }

    var screenCount: Int {
        NSScreen.screens.count
    }

    var mousePoint: CGPoint {
        gameWindow?.mouseLocationOutsideOfEventStream ?? CGPoint()
    }

    var windowFrame: CGRect {
        gameWindow?.frame ?? CGRect()
    }

    var isMainScreenEqualToFirst: Bool {
        return NSScreen.main == NSScreen.screens.first
    }

    var mainScreenFrame: CGRect {
        return (NSScreen.main ?? NSScreen.screens.first)?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
    }

    var isFullscreen: Bool {
        gameWindow?.styleMask.contains(.fullScreen) ?? false
    }

    var cmdPressed: Bool = false
    var cursorHideLevel = 0
    func hideCursor() {
        NSCursor.hide()
        cursorHideLevel += 1
        CGAssociateMouseAndMouseCursorPosition(0)
        warpCursor()
    }

    func hideCursorMove() {
        NSCursor.setHiddenUntilMouseMoves(true)
    }

    func warpCursor() {
        guard let firstScreen = NSScreen.screens.first else {return}
        let frame = windowFrame
        // Convert from NS coordinates to CG coordinates
        CGWarpMouseCursorPosition(CGPoint(x: frame.midX, y: firstScreen.frame.height - frame.midY))
    }

    func unhideCursor() {
        NSCursor.unhide()
        cursorHideLevel -= 1
        if cursorHideLevel <= 0 {
            CGAssociateMouseAndMouseCursorPosition(1)
        }
    }

    func terminateApplication() {
        NSApplication.shared.terminate(self)
    }

    private var modifierFlag: UInt = 0

    // swiftlint:disable:next function_body_length
    func setupKeyboard(keyboard: @escaping (UInt16, Bool, Bool, Bool) -> Bool,
                       swapMode: @escaping () -> Bool) {
        func checkCmd(modifier: NSEvent.ModifierFlags) -> Bool {
            if modifier.contains(.command) {
                self.cmdPressed = true
                return true
            } else if self.cmdPressed {
                self.cmdPressed = false
            }
            return false
        }
        // Keys pressed in the game are also released there, even if another window became key meanwhile
        var heldKeys = Set<UInt16>()
        NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { event in
            if checkCmd(modifier: event.modifierFlags) {
                return event
            }
            guard self.isForGame(event) else { return event }
            heldKeys.insert(event.keyCode)
            let consumed = keyboard(event.keyCode, true, event.isARepeat,
                                    event.modifierFlags.contains(.control))
            if consumed {
                return nil
            }
            return event
        })
        NSEvent.addLocalMonitorForEvents(matching: .keyUp, handler: { event in
            let wasHeld = heldKeys.remove(event.keyCode) != nil
            if checkCmd(modifier: event.modifierFlags) {
                return event
            }
            guard wasHeld || self.isForGame(event) else { return event }
            let consumed = keyboard(event.keyCode, false, false,
                                    event.modifierFlags.contains(.control))
            if consumed {
                return nil
            }
            return event
        })
        NSEvent.addLocalMonitorForEvents(matching: .flagsChanged, handler: { event in
            if checkCmd(modifier: event.modifierFlags) {
                return event
            }
            let pressed = self.modifierFlag < event.modifierFlags.rawValue
            let changed = self.modifierFlag ^ event.modifierFlags.rawValue
            self.modifierFlag = event.modifierFlags.rawValue
            let changedFlags = NSEvent.ModifierFlags(rawValue: changed)
            // Releases always go through, so that no modifier stays pressed in the game
            guard !pressed || self.isForGame(event) else { return event }
            if pressed && changedFlags.contains(.option) {
                if swapMode() {
                    return nil
                }
                return event
            }
            let consumed = keyboard(event.keyCode, pressed, false,
                                    event.modifierFlags.contains(.control))
            if consumed {
                return nil
            }
            return event
        })
    }

    func setupMouseMoved(_ mouseMoved: @escaping (CGFloat, CGFloat) -> Bool) {
        let mask: NSEvent.EventTypeMask = [.leftMouseDragged, .otherMouseDragged, .rightMouseDragged]
        NSEvent.addLocalMonitorForEvents(matching: mask, handler: { event in
            guard self.isForGame(event) else { return event }
            let consumed = mouseMoved(event.deltaX, event.deltaY)
            if consumed {
                return nil
            }
            return event
        })
        // transpass mouse moved event when no button pressed, for traffic light button to light up
        NSEvent.addLocalMonitorForEvents(matching: .mouseMoved, handler: { event in
            if self.isForGame(event) {
                _ = mouseMoved(event.deltaX, event.deltaY)
            }
            return event
        })
    }

    func setupMouseButton(left: Bool, right: Bool, _ consumed: @escaping (Int, Bool) -> Bool) {
        let downType: NSEvent.EventTypeMask = left ? .leftMouseDown : right ? .rightMouseDown : .otherMouseDown
        let upType: NSEvent.EventTypeMask = left ? .leftMouseUp : right ? .rightMouseUp : .otherMouseUp

        // Helper to detect whether the event is inside any of the window "traffic-light" buttons
        func isInTrafficLightArea(_ event: NSEvent) -> Bool {
            guard let win = event.window else { return false }
            let pointInWindow = event.locationInWindow
            let buttonTypes: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton, .fullScreenButton]
            for type in buttonTypes {
                if let button = win.standardWindowButton(type), !button.isHiddenOrHasHiddenAncestor {
                    let localPoint = button.convert(pointInWindow, from: nil) // convert from window coords
                    if button.bounds.contains(localPoint) {
                        return true
                    }
                }
            }
            return false
        }

        // A release is only offered to the game when it also got the press. Taking any other release
        // leaves the clicked control waiting for it, e.g. the close button of the settings window.
        var pressedInGame = Set<Int>()

        NSEvent.addLocalMonitorForEvents(matching: downType, handler: { event in
            guard let win = event.window, self.isGameWindow(win) else {
                return event
            }
            // Always allow clicks on the window traffic-light buttons to pass through
            if isInTrafficLightArea(event) {
                return event
            }

            // Detect double-clicks on the title-bar area (respecting system preference)

            if left && event.clickCount == 2, self.hideTitleBarSetting {
                let contentRect = win.contentLayoutRect
                // Title-bar area is the region above contentLayoutRect
                if event.locationInWindow.y > contentRect.maxY {
                    win.performZoom(nil)
                    return nil
                }
            }

            if consumed(event.buttonNumber, true) {
                pressedInGame.insert(event.buttonNumber)
                return nil
            }
            return event
        })
        NSEvent.addLocalMonitorForEvents(matching: upType, handler: { event in
            guard pressedInGame.remove(event.buttonNumber) != nil else {
                return event
            }
            if consumed(event.buttonNumber, false) {
                return nil
            }
            return event
        })
    }

    func setupScrollWheel(_ onMoved: @escaping (CGFloat, CGFloat) -> Bool) {
        NSEvent.addLocalMonitorForEvents(matching: NSEvent.EventTypeMask.scrollWheel, handler: { event in
            guard self.isForGame(event) else { return event }
            var deltaX = event.scrollingDeltaX, deltaY = event.scrollingDeltaY
            if !event.hasPreciseScrollingDeltas {
                deltaX *= 16
                deltaY *= 16
            }
            let consumed = onMoved(deltaX, deltaY)
            if consumed {
                return nil
            }
            return event
        })
    }

    func urlForApplicationWithBundleIdentifier(_ value: String) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: value)
    }

    func setMenuBarVisible(_ visible: Bool) {
        NSMenu.setMenuBarVisible(visible)
    }

    // MARK: - PlayCover Pro AppKit Bridge

    private var fileDropOverlay: ProFileDropOverlayView?

    func setupScrollScale(_ factor: @escaping () -> CGFloat) {
        NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            guard self.isForGame(event) else { return event }
            let scale = Double(factor())
            guard scale != 1, let copy = event.cgEvent?.copy() else { return event }

            let lineFields: [CGEventField] = [.scrollWheelEventDeltaAxis1, .scrollWheelEventDeltaAxis2]
            let preciseFields: [CGEventField] = [
                .scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis2,
                .scrollWheelEventPointDeltaAxis1, .scrollWheelEventPointDeltaAxis2
            ]
            // Read everything first: writing the line delta makes the system recompute the other fields
            let lines = lineFields.map { Double(copy.getIntegerValueField($0)) }
            let precise = preciseFields.map { copy.getDoubleValueField($0) }
            for (field, value) in zip(lineFields, lines) {
                copy.setIntegerValueField(field, value: Int64((value * scale).rounded()))
            }
            for (field, value) in zip(preciseFields, precise) {
                copy.setDoubleValueField(field, value: value * scale)
            }
            // An event that lost its window would not reach the app at all
            guard let scaled = NSEvent(cgEvent: copy), scaled.windowNumber == event.windowNumber else { return event }
            return scaled
        }
    }

    func setupMagnify(_ handler: @escaping (CGFloat, Bool) -> Bool) {
        NSEvent.addLocalMonitorForEvents(matching: .magnify) { event in
            guard self.isForGame(event) else { return event }
            let ended = event.phase == .ended || event.phase == .cancelled
            if handler(event.magnification, ended) {
                return nil
            }
            return event
        }
    }

    func setupProShortcuts(_ handler: @escaping (UInt16, UInt, Bool, String?) -> Bool) {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard self.isForGame(event) else {
                // System windows of an iOS app have no menu item that closes them
                let closes = event.keyCode == 53 || (modifiers == .command && event.charactersIgnoringModifiers == "w")
                if closes, let window = event.window, window.styleMask.contains(.closable), window.attachedSheet == nil {
                    window.performClose(nil)
                    return nil
                }
                return event
            }
            let flags = modifiers.rawValue
            let chars = event.charactersIgnoringModifiers
            if handler(event.keyCode, flags, event.isARepeat, chars) {
                return nil
            }
            return event
        }
    }

    var isWindowFloating: Bool { gameWindow?.level == .floating }

    func toggleFloatingWindow() -> Bool {
        guard let window = gameWindow else {
            return false
        }
        let nextFloating = window.level != .floating
        window.level = nextFloating ? .floating : .normal
        return nextFloating
    }

    func setWindowAspectPreset(width: CGFloat, height: CGFloat, freeResize: Bool) {
        guard let window = gameWindow else {
            return
        }
        // Exit macOS fullscreen first so resizing never leaves giant black fullscreen letterbox bars
        if window.styleMask.contains(.fullScreen) {
            window.toggleFullScreen(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in
                self?.setWindowAspectPreset(width: width, height: height, freeResize: freeResize)
            }
            return
        }

        window.styleMask.insert(.resizable)
        if freeResize {
            window.resizeIncrements = NSSize(width: 1, height: 1)
            return
        }
        guard width > 0, height > 0 else { return }
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        // Scale down proportionally if preset exceeds screen visible bounds
        let scale = min(1.0, min((visible.width - 40) / width, (visible.height - 40) / height))
        let targetW = floor(width * scale)
        let targetH = floor(height * scale)

        let centerX = window.frame.midX
        let centerY = window.frame.midY
        var newX = centerX - targetW / 2
        var newY = centerY - targetH / 2
        newX = max(visible.minX + 10, min(visible.maxX - targetW - 10, newX))
        newY = max(visible.minY + 10, min(visible.maxY - targetH - 10, newY))

        // Setting resizeIncrements to (1, 1) cleanly clears any prior contentAspectRatio without NaN
        window.resizeIncrements = NSSize(width: 1, height: 1)
        window.setFrame(NSRect(x: newX, y: newY, width: targetW, height: targetH), display: true, animate: true)
        saveWindowFrame(window)
    }

    func hideMainWindow() {
        if let window = gameWindow {
            if window.styleMask.contains(.fullScreen) {
                window.toggleFullScreen(nil)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                    window.orderOut(nil)
                }
            } else {
                window.orderOut(nil)
            }
        }
    }

    func readMacPasteboardImageData() -> Data? {
        let pb = NSPasteboard.general
        if let pngData = pb.data(forType: .png) {
            return pngData
        }
        if let tiffData = pb.data(forType: .tiff),
           let rep = NSBitmapImageRep(data: tiffData),
           let png = rep.representation(using: .png, properties: [:]) {
            return png
        }
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] {
            let imageExts: Set<String> = ["png", "jpg", "jpeg", "heic", "gif", "webp", "bmp", "tiff"]
            if let imgURL = urls.first(where: { imageExts.contains($0.pathExtension.lowercased()) }) {
                return try? Data(contentsOf: imgURL)
            }
        }
        return nil
    }

    func openDirectoryInFinder(_ path: String) {
        let url = URL(fileURLWithPath: path)
        if !FileManager.default.fileExists(atPath: path) {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        NSWorkspace.shared.open(url)
    }

    func setupFileDrop(_ handler: @escaping ([String]) -> Void) {
        let attachOverlay: (NSWindow) -> Void = { [weak self] window in
            guard let self, let contentView = window.contentView else { return }
            if let existing = self.fileDropOverlay, existing.superview === contentView {
                existing.onFilesDropped = handler
                return
            }
            let overlay = ProFileDropOverlayView(frame: contentView.bounds)
            overlay.autoresizingMask = [.width, .height]
            overlay.onFilesDropped = handler
            contentView.addSubview(overlay)
            self.fileDropOverlay = overlay
        }

        if let window = gameWindow {
            attachOverlay(window)
        }
        NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: nil,
            queue: .main
        ) { [weak self] notif in
            if let self, let window = notif.object as? NSWindow, self.isGameWindow(window) {
                attachOverlay(window)
            }
        }
    }

    /// Convenience instance property that exposes the cached static preference.
    private var hideTitleBarSetting: Bool { Self.akAppSettingsData?.hideTitleBar ?? false }
    private var floatingWindowSetting: Bool { Self.akAppSettingsData?.floatingWindow ?? false }
    private var aspectRatioSetting: NSSize? {
        guard Self.akAppSettingsData?.resolution == 6 else {
            return nil
        }
        let width = Self.akAppSettingsData?.resizableAspectRatioWidth ?? 0
        let height = Self.akAppSettingsData?.resizableAspectRatioHeight ?? 0
        guard width > 0 && height > 0 else {
            return nil
        }
        return NSSize(width: width, height: height)
    }

    fileprivate static var akAppSettingsData: AKAppSettingsData? = {
        let bundleIdentifier = Bundle.main.bundleIdentifier ?? ""
        let settingsURL = URL(fileURLWithPath: "/Users/\(NSUserName())/Library/Containers/io.playcover.PlayCover")
            .appendingPathComponent("App Settings")
            .appendingPathComponent("\(bundleIdentifier).plist")
        guard let data = try? Data(contentsOf: settingsURL),
              let decoded = try? PropertyListDecoder().decode(AKAppSettingsData.self, from: data) else {
            return nil
        }
        return decoded
    }()
}

// MARK: - Transparent Drag & Drop Receiver Overlay
private final class ProFileDropOverlayView: NSView {
    var onFilesDropped: (([String]) -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForDraggedTypes([.fileURL])
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Never intercept normal mouse events; AppKit still delivers drag-and-drop to registered views.
        return nil
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        return .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let pb = sender.draggingPasteboard
        guard let urls = pb.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !urls.isEmpty else {
            return false
        }
        let paths = urls.map { $0.path }
        DispatchQueue.main.async { [weak self] in
            self?.onFilesDropped?(paths)
        }
        return true
    }
}
