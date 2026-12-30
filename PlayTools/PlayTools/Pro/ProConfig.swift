//
//  ProConfig.swift
//  PlayTools
//

import Foundation

public enum ProScrollMode: String, Codable {
    case nativeEnhanced
    case touchEmulated
}

public enum ProRightClickAction: String, Codable {
    case back
    case longPress
    case native
}

public struct ProRuntimeConfig: Codable {
    public var safeMode: Bool = false
    public var scrollMode: ProScrollMode = .nativeEnhanced
    public var scrollSpeed: Double = 1.6
    public var invertScroll: Bool = false
    public var rightClickAction: ProRightClickAction = .back
    public var escToBack: Bool = true
    public var pinchZoomEnabled: Bool = true
    public var cmdWHidesWindow: Bool = true
    public var fixMacShortcuts: Bool = true
    public var fileBridgeEnabled: Bool = true
    public var macrosEnabled: Bool = true
    public var floatingToolbarEnabled: Bool = true

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        safeMode = try c.decodeIfPresent(Bool.self, forKey: .safeMode) ?? false
        scrollMode = try c.decodeIfPresent(ProScrollMode.self, forKey: .scrollMode) ?? .nativeEnhanced
        scrollSpeed = try c.decodeIfPresent(Double.self, forKey: .scrollSpeed) ?? 1.6
        invertScroll = try c.decodeIfPresent(Bool.self, forKey: .invertScroll) ?? false
        rightClickAction = try c.decodeIfPresent(ProRightClickAction.self, forKey: .rightClickAction) ?? .back
        escToBack = try c.decodeIfPresent(Bool.self, forKey: .escToBack) ?? true
        pinchZoomEnabled = try c.decodeIfPresent(Bool.self, forKey: .pinchZoomEnabled) ?? true
        cmdWHidesWindow = try c.decodeIfPresent(Bool.self, forKey: .cmdWHidesWindow) ?? true
        fixMacShortcuts = try c.decodeIfPresent(Bool.self, forKey: .fixMacShortcuts) ?? true
        fileBridgeEnabled = try c.decodeIfPresent(Bool.self, forKey: .fileBridgeEnabled) ?? true
        macrosEnabled = try c.decodeIfPresent(Bool.self, forKey: .macrosEnabled) ?? true
        floatingToolbarEnabled = try c.decodeIfPresent(Bool.self, forKey: .floatingToolbarEnabled) ?? true
    }

    public static var sharedContainerProDir: URL {
        URL(fileURLWithPath: "/Users/\(NSUserName())/Library/Containers/io.playcover.PlayCover")
            .appendingPathComponent("Pro")
    }

    public static func load(for bundleIdentifier: String) -> ProRuntimeConfig {
        let presetsDir = sharedContainerProDir.appendingPathComponent("Presets")
        let exactURL = presetsDir.appendingPathComponent("\(bundleIdentifier).json")
        if let data = try? Data(contentsOf: exactURL),
           let decoded = try? JSONDecoder().decode(ProRuntimeConfig.self, from: data) {
            return decoded
        }
        // If cloned bundle (e.g. com.foo.bar.pcclone.2), fall back to original bundle config
        if let range = bundleIdentifier.range(of: ".pcclone.") {
            let originalID = String(bundleIdentifier[..<range.lowerBound])
            let origURL = presetsDir.appendingPathComponent("\(originalID).json")
            if let data = try? Data(contentsOf: origURL),
               let decoded = try? JSONDecoder().decode(ProRuntimeConfig.self, from: data) {
                return decoded
            }
        }
        return ProRuntimeConfig()
    }
}
