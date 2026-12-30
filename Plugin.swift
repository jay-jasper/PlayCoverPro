//
//  Plugin.swift
//  PlayTools
//
//  Created by Isaac Marovitz on 13/09/2022.
//

import Foundation

@objc(Plugin)
public protocol Plugin: NSObjectProtocol {
    init()

    var screenCount: Int { get }
    var mousePoint: CGPoint { get }
    var windowFrame: CGRect { get }
    var mainScreenFrame: CGRect { get }
    var isMainScreenEqualToFirst: Bool { get }
    var isFullscreen: Bool { get }
    var cmdPressed: Bool { get }

    func hideCursor()
    func hideCursorMove()
    func warpCursor()
    func unhideCursor()
    func terminateApplication()
    func setupKeyboard(keyboard: @escaping (UInt16, Bool, Bool, Bool) -> Bool,
                       swapMode: @escaping () -> Bool)
    func setupMouseMoved(_ mouseMoved: @escaping (CGFloat, CGFloat) -> Bool)
    func setupMouseButton(left: Bool, right: Bool, _ consumed: @escaping (Int, Bool) -> Bool)
    func setupScrollWheel(_ onMoved: @escaping (CGFloat, CGFloat) -> Bool)
    func urlForApplicationWithBundleIdentifier(_ value: String) -> URL?
    func setMenuBarVisible(_ value: Bool)

    // MARK: - PlayCover Pro AppKit Bridge
    /// Multiplies native scroll events by the returned factor; negative values invert the direction.
    func setupScrollScale(_ factor: @escaping () -> CGFloat)
    func setupMagnify(_ handler: @escaping (CGFloat, Bool) -> Bool)
    /// Handler arguments: key code, modifier flags, whether this is an auto-repeat, characters
    func setupProShortcuts(_ handler: @escaping (UInt16, UInt, Bool, String?) -> Bool)
    var isWindowFloating: Bool { get }
    func toggleFloatingWindow() -> Bool
    func setWindowAspectPreset(width: CGFloat, height: CGFloat, freeResize: Bool)
    func hideMainWindow()
    func readMacPasteboardImageData() -> Data?
    func openDirectoryInFinder(_ path: String)
    func setupFileDrop(_ handler: @escaping ([String]) -> Void)
}
