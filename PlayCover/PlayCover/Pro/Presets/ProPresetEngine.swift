//
//  ProPresetEngine.swift
//  PlayCover
//

import Foundation

public enum ProAppCategory: String, Codable, CaseIterable, Sendable {
    case social = "社交"
    case shortVideo = "短视频"
    case video = "影音"
    case shopping = "购物/外卖"
    case reading = "阅读/资讯"
    case gaming = "手游"
    case general = "通用"
}

public struct ProRuntimeInputPreset: Codable, Equatable, Sendable {
    public var safeMode: Bool = false
    public var scrollMode: String = "nativeEnhanced" // "nativeEnhanced" | "touchEmulated"
    public var scrollSpeed: Double = 1.6
    public var invertScroll: Bool = false
    public var rightClickAction: String = "back" // "back" | "longPress" | "native"
    public var escToBack: Bool = true
    public var pinchZoomEnabled: Bool = true
    public var cmdWHidesWindow: Bool = true
    public var fixMacShortcuts: Bool = true
    public var fileBridgeEnabled: Bool = true
    public var macrosEnabled: Bool = true
    public var floatingToolbarEnabled: Bool = true

    public init(
        safeMode: Bool = false,
        scrollMode: String = "nativeEnhanced",
        scrollSpeed: Double = 1.6,
        invertScroll: Bool = false,
        rightClickAction: String = "back",
        escToBack: Bool = true,
        pinchZoomEnabled: Bool = true,
        cmdWHidesWindow: Bool = true,
        fixMacShortcuts: Bool = true,
        fileBridgeEnabled: Bool = true,
        macrosEnabled: Bool = true,
        floatingToolbarEnabled: Bool = true
    ) {
        self.safeMode = safeMode
        self.scrollMode = scrollMode
        self.scrollSpeed = scrollSpeed
        self.invertScroll = invertScroll
        self.rightClickAction = rightClickAction
        self.escToBack = escToBack
        self.pinchZoomEnabled = pinchZoomEnabled
        self.cmdWHidesWindow = cmdWHidesWindow
        self.fixMacShortcuts = fixMacShortcuts
        self.fileBridgeEnabled = fileBridgeEnabled
        self.macrosEnabled = macrosEnabled
        self.floatingToolbarEnabled = floatingToolbarEnabled
    }
}

extension ProRuntimeInputPreset {
    /// Missing keys fall back to their defaults, so adding an option does not invalidate saved presets.
    public init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        safeMode = try values.decodeIfPresent(Bool.self, forKey: .safeMode) ?? safeMode
        scrollMode = try values.decodeIfPresent(String.self, forKey: .scrollMode) ?? scrollMode
        scrollSpeed = try values.decodeIfPresent(Double.self, forKey: .scrollSpeed) ?? scrollSpeed
        invertScroll = try values.decodeIfPresent(Bool.self, forKey: .invertScroll) ?? invertScroll
        rightClickAction = try values.decodeIfPresent(String.self, forKey: .rightClickAction) ?? rightClickAction
        escToBack = try values.decodeIfPresent(Bool.self, forKey: .escToBack) ?? escToBack
        pinchZoomEnabled = try values.decodeIfPresent(Bool.self, forKey: .pinchZoomEnabled) ?? pinchZoomEnabled
        cmdWHidesWindow = try values.decodeIfPresent(Bool.self, forKey: .cmdWHidesWindow) ?? cmdWHidesWindow
        fixMacShortcuts = try values.decodeIfPresent(Bool.self, forKey: .fixMacShortcuts) ?? fixMacShortcuts
        fileBridgeEnabled = try values.decodeIfPresent(Bool.self, forKey: .fileBridgeEnabled) ?? fileBridgeEnabled
        macrosEnabled = try values.decodeIfPresent(Bool.self, forKey: .macrosEnabled) ?? macrosEnabled
        floatingToolbarEnabled = try values.decodeIfPresent(Bool.self, forKey: .floatingToolbarEnabled)
            ?? floatingToolbarEnabled
    }
}

public struct ProMacroPointDTO: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
}

public struct ProMacroActionDTO: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var key: String
    public var type: String // "tap" | "sequence" | "swipe" | "autoClick"
    public var points: [ProMacroPointDTO]
    public var intervalMs: Int
    public var jitterMs: Int
    public var durationMs: Int
    public var toggleMode: Bool

    public init(
        id: String = UUID().uuidString,
        name: String,
        key: String,
        type: String,
        points: [ProMacroPointDTO],
        intervalMs: Int = 120,
        jitterMs: Int = 20,
        durationMs: Int = 180,
        toggleMode: Bool = true
    ) {
        self.id = id
        self.name = name
        self.key = key
        self.type = type
        self.points = points
        self.intervalMs = intervalMs
        self.jitterMs = jitterMs
        self.durationMs = durationMs
        self.toggleMode = toggleMode
    }
}

public struct ProMacroProfileDTO: Codable, Equatable, Sendable {
    public var bundleIdentifier: String
    public var actions: [ProMacroActionDTO]
}

public struct ProAppPreset: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var displayName: String
    public var bundleID: String?
    public var category: ProAppCategory
    public var iosDeviceModel: String
    public var windowWidth: Int
    public var windowHeight: Int
    public var customScaler: Double
    public var resolutionMode: Int // 6 = resizable, 2 = custom
    public var resizableAspectRatioWidth: Int
    public var resizableAspectRatioHeight: Int
    public var floatingWindow: Bool
    public var bypass: Bool
    public var input: ProRuntimeInputPreset
    public var defaultMacros: [ProMacroActionDTO]
    public var customizedKeys: Set<String>

    public init(
        id: String,
        displayName: String,
        bundleID: String? = nil,
        category: ProAppCategory = .general,
        iosDeviceModel: String = "iPhone15,3",
        windowWidth: Int = 430,
        windowHeight: Int = 932,
        customScaler: Double = 2.0,
        resolutionMode: Int = 6,
        resizableAspectRatioWidth: Int = 9,
        resizableAspectRatioHeight: Int = 19,
        floatingWindow: Bool = false,
        bypass: Bool = false,
        input: ProRuntimeInputPreset = ProRuntimeInputPreset(),
        defaultMacros: [ProMacroActionDTO] = [],
        customizedKeys: Set<String> = []
    ) {
        self.id = id
        self.displayName = displayName
        self.bundleID = bundleID
        self.category = category
        self.iosDeviceModel = iosDeviceModel
        self.windowWidth = windowWidth
        self.windowHeight = windowHeight
        self.customScaler = customScaler
        self.resolutionMode = resolutionMode
        self.resizableAspectRatioWidth = resizableAspectRatioWidth
        self.resizableAspectRatioHeight = resizableAspectRatioHeight
        self.floatingWindow = floatingWindow
        self.bypass = bypass
        self.input = input
        self.defaultMacros = defaultMacros
        self.customizedKeys = customizedKeys
    }
}

@MainActor
final class ProPresetEngine: ObservableObject {
    static let shared = ProPresetEngine()

    @Published var userPresets: [String: ProAppPreset] = [:]

    /// Built-in domestic app presets (Tier 1: Exact BundleID, Tier 2: Category, Tier 3: Global Default)
    nonisolated static let builtInExactPresets: [String: ProAppPreset] = [
        "com.tencent.jkchess": ProAppPreset(
            id: "builtin.jkchess",
            displayName: "金铲铲之战 (可拖动超清桌面窗口)",
            bundleID: "com.tencent.jkchess",
            category: .gaming,
            iosDeviceModel: "iPad13,8",
            windowWidth: 1280,
            windowHeight: 720,
            customScaler: 2.0,
            resolutionMode: 6,
            resizableAspectRatioWidth: 0,
            resizableAspectRatioHeight: 0,
            input: ProRuntimeInputPreset(scrollMode: "nativeEnhanced", rightClickAction: "native", escToBack: false)
        ),
        "com.tencent.smoba": ProAppPreset(
            id: "builtin.smoba",
            displayName: "王者荣耀 (可拖动超清桌面窗口)",
            bundleID: "com.tencent.smoba",
            category: .gaming,
            iosDeviceModel: "iPad13,8",
            windowWidth: 1280,
            windowHeight: 720,
            customScaler: 2.0,
            resolutionMode: 6,
            resizableAspectRatioWidth: 0,
            resizableAspectRatioHeight: 0,
            input: ProRuntimeInputPreset(scrollMode: "nativeEnhanced", rightClickAction: "native", escToBack: false)
        ),
        "com.tencent.xin": ProAppPreset(
            id: "builtin.wechat",
            displayName: "微信 (手机竖屏优化)",
            bundleID: "com.tencent.xin",
            category: .social,
            iosDeviceModel: "iPhone15,3",
            windowWidth: 460,
            windowHeight: 920,
            input: ProRuntimeInputPreset(scrollMode: "nativeEnhanced", scrollSpeed: 1.5, rightClickAction: "back", escToBack: true)
        ),
        "com.xingin.discover": ProAppPreset(
            id: "builtin.xiaohongshu",
            displayName: "小红书 (平板双列优化)",
            bundleID: "com.xingin.discover",
            category: .reading,
            iosDeviceModel: "iPad13,8",
            windowWidth: 960,
            windowHeight: 1080,
            resizableAspectRatioWidth: 8,
            resizableAspectRatioHeight: 9,
            input: ProRuntimeInputPreset(scrollMode: "touchEmulated", scrollSpeed: 1.8, rightClickAction: "back", escToBack: true)
        ),
        "com.ss.iphone.ugc.Aweme": ProAppPreset(
            id: "builtin.douyin",
            displayName: "抖音 (竖屏 + J/K 切视频宏)",
            bundleID: "com.ss.iphone.ugc.Aweme",
            category: .shortVideo,
            iosDeviceModel: "iPhone15,3",
            windowWidth: 430,
            windowHeight: 932,
            input: ProRuntimeInputPreset(scrollMode: "touchEmulated", scrollSpeed: 2.0, rightClickAction: "back", escToBack: true),
            defaultMacros: [
                ProMacroActionDTO(name: "下一个视频", key: "j", type: "swipe", points: [
                    ProMacroPointDTO(x: 0.5, y: 0.78),
                    ProMacroPointDTO(x: 0.5, y: 0.22)
                ]),
                ProMacroActionDTO(name: "上一个视频", key: "k", type: "swipe", points: [
                    ProMacroPointDTO(x: 0.5, y: 0.25),
                    ProMacroPointDTO(x: 0.5, y: 0.80)
                ])
            ]
        ),
        "tv.danmaku.bilianime": ProAppPreset(
            id: "builtin.bilibili",
            displayName: "哔哩哔哩 (iPad 横屏大窗)",
            bundleID: "tv.danmaku.bilianime",
            category: .video,
            iosDeviceModel: "iPad13,8",
            windowWidth: 1280,
            windowHeight: 800,
            resizableAspectRatioWidth: 16,
            resizableAspectRatioHeight: 10,
            input: ProRuntimeInputPreset(scrollMode: "nativeEnhanced", scrollSpeed: 1.6, rightClickAction: "back", escToBack: true)
        ),
        "com.meituan.imeituan": ProAppPreset(
            id: "builtin.meituan",
            displayName: "美团 (竖屏外卖优化)",
            bundleID: "com.meituan.imeituan",
            category: .shopping,
            iosDeviceModel: "iPhone15,3",
            windowWidth: 430,
            windowHeight: 932,
            input: ProRuntimeInputPreset(scrollMode: "touchEmulated", scrollSpeed: 1.7, rightClickAction: "back", escToBack: true)
        ),
        "com.taobao.taobao4iphone": ProAppPreset(
            id: "builtin.taobao",
            displayName: "淘宝 (竖屏购物优化)",
            bundleID: "com.taobao.taobao4iphone",
            category: .shopping,
            iosDeviceModel: "iPhone15,3",
            windowWidth: 440,
            windowHeight: 932,
            input: ProRuntimeInputPreset(scrollMode: "touchEmulated", scrollSpeed: 1.7, rightClickAction: "back", escToBack: true)
        ),
        "com.360buy.jdmobile": ProAppPreset(
            id: "builtin.jd",
            displayName: "京东 (竖屏购物优化)",
            bundleID: "com.360buy.jdmobile",
            category: .shopping,
            iosDeviceModel: "iPhone15,3",
            windowWidth: 440,
            windowHeight: 932,
            input: ProRuntimeInputPreset(scrollMode: "touchEmulated", scrollSpeed: 1.7, rightClickAction: "back", escToBack: true)
        ),
        "com.zhihu.ios": ProAppPreset(
            id: "builtin.zhihu",
            displayName: "知乎 (平板阅读优化)",
            bundleID: "com.zhihu.ios",
            category: .reading,
            iosDeviceModel: "iPad13,8",
            windowWidth: 820,
            windowHeight: 1024,
            resizableAspectRatioWidth: 4,
            resizableAspectRatioHeight: 5,
            input: ProRuntimeInputPreset(scrollMode: "nativeEnhanced", scrollSpeed: 1.5, rightClickAction: "back", escToBack: true)
        ),
        "com.netease.cloudmusic": ProAppPreset(
            id: "builtin.neteasemusic",
            displayName: "网易云音乐 (平板横屏)",
            bundleID: "com.netease.cloudmusic",
            category: .video,
            iosDeviceModel: "iPad13,8",
            windowWidth: 1120,
            windowHeight: 760,
            resizableAspectRatioWidth: 14,
            resizableAspectRatioHeight: 10,
            input: ProRuntimeInputPreset(scrollMode: "nativeEnhanced", scrollSpeed: 1.5, rightClickAction: "back", escToBack: true)
        )
    ]

    nonisolated static let builtInCategoryPresets: [ProAppCategory: ProAppPreset] = [
        .social: ProAppPreset(id: "cat.social", displayName: "社交默认模板", category: .social, iosDeviceModel: "iPhone15,3", windowWidth: 450, windowHeight: 900),
        .shortVideo: ProAppPreset(id: "cat.shortVideo", displayName: "短视频默认模板", category: .shortVideo, iosDeviceModel: "iPhone15,3", windowWidth: 430, windowHeight: 932, input: ProRuntimeInputPreset(scrollMode: "touchEmulated", scrollSpeed: 1.9)),
        .video: ProAppPreset(id: "cat.video", displayName: "影音横屏模板", category: .video, iosDeviceModel: "iPad13,8", windowWidth: 1280, windowHeight: 800, resizableAspectRatioWidth: 16, resizableAspectRatioHeight: 10),
        .shopping: ProAppPreset(id: "cat.shopping", displayName: "购物外卖模板", category: .shopping, iosDeviceModel: "iPhone15,3", windowWidth: 430, windowHeight: 932, input: ProRuntimeInputPreset(scrollMode: "touchEmulated", scrollSpeed: 1.7)),
        .reading: ProAppPreset(id: "cat.reading", displayName: "阅读平板模板", category: .reading, iosDeviceModel: "iPad13,8", windowWidth: 840, windowHeight: 1040, resizableAspectRatioWidth: 4, resizableAspectRatioHeight: 5),
        .gaming: ProAppPreset(id: "cat.gaming", displayName: "手游可拖动高清模板 (Retina)", category: .gaming, iosDeviceModel: "iPad13,8", windowWidth: 1280, windowHeight: 720, customScaler: 2.0, resolutionMode: 6, resizableAspectRatioWidth: 0, resizableAspectRatioHeight: 0, input: ProRuntimeInputPreset(scrollMode: "nativeEnhanced", rightClickAction: "native", escToBack: false)),
        .general: ProAppPreset(id: "cat.general", displayName: "全局可拖动高清模板", category: .general, iosDeviceModel: "iPad13,8", windowWidth: 1120, windowHeight: 720, customScaler: 2.0, resolutionMode: 6, resizableAspectRatioWidth: 0, resizableAspectRatioHeight: 0)
    ]

    private init() {
        loadUserPresets()
    }

    func loadUserPresets() {
        let files = (try? FileManager.default.contentsOfDirectory(at: ProPaths.presetsDir, includingPropertiesForKeys: nil)) ?? []
        var loaded: [String: ProAppPreset] = [:]
        for file in files where file.pathExtension == "json" && file.lastPathComponent.hasSuffix(".preset.json") {
            if let data = try? Data(contentsOf: file),
               let preset = try? JSONDecoder().decode(ProAppPreset.self, from: data) {
                let key = preset.bundleID ?? file.deletingPathExtension().lastPathComponent
                loaded[key] = preset
            }
        }
        userPresets = loaded
    }

    nonisolated static func resolvePreset(
        bundleID: String,
        category: ProAppCategory? = nil,
        userPresets: [String: ProAppPreset] = [:]
    ) -> ProAppPreset {
        let baseBundleID: String
        if let range = bundleID.range(of: ".pcclone.") {
            baseBundleID = String(bundleID[..<range.lowerBound])
        } else {
            baseBundleID = bundleID
        }

        // Tier 0: Exact user preset
        if let user = userPresets[bundleID] ?? userPresets[baseBundleID] {
            return user
        }
        // Tier 1: Built-in exact BundleID preset
        if let exact = builtInExactPresets[baseBundleID] {
            return exact
        }
        // Tier 2: Category template
        if let cat = category, let catPreset = builtInCategoryPresets[cat] {
            return catPreset
        }
        // Tier 3: Global default
        return builtInCategoryPresets[.general]!
    }

    nonisolated static func mergePresetOnUpgrade(existing: ProAppPreset, incoming: ProAppPreset) -> ProAppPreset {
        var merged = incoming
        merged.customizedKeys = existing.customizedKeys
        if existing.customizedKeys.contains("window") {
            merged.windowWidth = existing.windowWidth
            merged.windowHeight = existing.windowHeight
            merged.resolutionMode = existing.resolutionMode
            merged.resizableAspectRatioWidth = existing.resizableAspectRatioWidth
            merged.resizableAspectRatioHeight = existing.resizableAspectRatioHeight
            merged.floatingWindow = existing.floatingWindow
        }
        if existing.customizedKeys.contains("device") {
            merged.iosDeviceModel = existing.iosDeviceModel
            merged.customScaler = existing.customScaler
            merged.bypass = existing.bypass
        }
        if existing.customizedKeys.contains("input") {
            merged.input = existing.input
        }
        return merged
    }

    /// Window and device options can also be edited in the native app settings. Takes those edits over
    /// as customizations, otherwise re-applying the saved preset would silently revert them.
    nonisolated static func absorbingNativeChanges(
        _ preset: ProAppPreset,
        native: AppSettingsData,
        defaults: AppSettingsData = AppSettingsData()
    ) -> ProAppPreset {
        func window(_ data: AppSettingsData) -> [Int] {
            [data.windowWidth, data.windowHeight, data.resolution,
             data.resizableAspectRatioWidth, data.resizableAspectRatioHeight, data.floatingWindow ? 1 : 0]
        }
        func device(_ data: AppSettingsData) -> [String] {
            [data.iosDeviceModel, "\(data.customScaler)", "\(data.bypass)"]
        }
        // Untouched defaults mean the settings file was removed or reset, not that they were chosen
        guard window(native) != window(defaults) || device(native) != device(defaults) else { return preset }

        var result = preset
        result.windowWidth = native.windowWidth
        result.windowHeight = native.windowHeight
        result.resolutionMode = native.resolution
        result.resizableAspectRatioWidth = native.resizableAspectRatioWidth
        result.resizableAspectRatioHeight = native.resizableAspectRatioHeight
        result.floatingWindow = native.floatingWindow
        if result != preset { result.customizedKeys.insert("window") }

        let withWindow = result
        result.iosDeviceModel = native.iosDeviceModel
        result.customScaler = native.customScaler
        result.bypass = native.bypass
        if result != withWindow { result.customizedKeys.insert("device") }
        return result
    }

    /// The preset currently in effect for an installed app.
    func effectivePreset(for app: PlayApp) -> ProAppPreset {
        let bid = app.info.bundleIdentifier
        if let saved = userPresets[bid] {
            return Self.absorbingNativeChanges(saved, native: app.settings.settings)
        }
        return Self.resolvePreset(bundleID: bid, category: inferCategory(for: app), userPresets: userPresets)
    }

    func applyPresetIfNeeded(for app: PlayApp, category: ProAppCategory? = nil, isUpgrade: Bool) {
        let bid = app.info.bundleIdentifier
        if let saved = userPresets[bid] {
            userPresets[bid] = Self.absorbingNativeChanges(saved, native: app.settings.settings)
        }
        let inferredCategory = category ?? inferCategory(for: app)
        let incoming = Self.resolvePreset(bundleID: bid, category: inferredCategory, userPresets: [:])
        let finalPreset: ProAppPreset
        if isUpgrade, let existing = userPresets[bid] {
            finalPreset = Self.mergePresetOnUpgrade(existing: existing, incoming: incoming)
        } else {
            finalPreset = Self.resolvePreset(bundleID: bid, category: inferredCategory, userPresets: userPresets)
        }
        apply(preset: finalPreset, to: app, markCustomized: false)
    }

    private func inferCategory(for app: PlayApp) -> ProAppCategory? {
        if let orientations = app.info[object: "UISupportedInterfaceOrientations"] as? [String], !orientations.isEmpty {
            let hasPortrait = orientations.contains { $0.contains("Portrait") }
            let hasLandscape = orientations.contains { $0.contains("Landscape") }
            if hasLandscape && !hasPortrait {
                return .gaming
            }
        }
        return nil
    }

    func apply(preset: ProAppPreset, to app: PlayApp, markCustomized: Bool = true) {
        let bid = app.info.bundleIdentifier
        var toSave = preset
        toSave.bundleID = bid
        if markCustomized {
            toSave.customizedKeys.insert("window")
            toSave.customizedKeys.insert("device")
            toSave.customizedKeys.insert("input")
        }

        // 1. Apply to PlayCover native AppSettings
        var native = app.settings.settings
        native.iosDeviceModel = toSave.iosDeviceModel
        native.windowWidth = toSave.windowWidth
        native.windowHeight = toSave.windowHeight
        native.customScaler = toSave.customScaler
        native.resolution = toSave.resolutionMode
        native.resizableAspectRatioWidth = toSave.resizableAspectRatioWidth
        native.resizableAspectRatioHeight = toSave.resizableAspectRatioHeight
        native.floatingWindow = toSave.floatingWindow
        native.bypass = toSave.bypass
        app.settings.settings = native

        // 2. Write PlayTools Pro runtime config JSON (read by PlayTools inside sandboxed iOS app)
        let runtimeURL = ProPaths.presetsDir.appendingPathComponent("\(bid).json")
        if let runtimeData = try? JSONEncoder().encode(toSave.input) {
            try? runtimeData.write(to: runtimeURL, options: .atomic)
        }

        // 3. Write full preset metadata for PlayCover UI & upgrade merging
        let metaURL = ProPaths.presetsDir.appendingPathComponent("\(bid).preset.json")
        if let metaData = try? JSONEncoder().encode(toSave) {
            try? metaData.write(to: metaURL, options: .atomic)
        }
        userPresets[bid] = toSave

        // 4. Write default macros if user has no macro file yet
        let macroURL = ProPaths.macrosDir.appendingPathComponent("\(bid).json")
        if !toSave.defaultMacros.isEmpty && !FileManager.default.fileExists(atPath: macroURL.path) {
            let profile = ProMacroProfileDTO(bundleIdentifier: bid, actions: toSave.defaultMacros)
            if let macroData = try? JSONEncoder().encode(profile) {
                try? macroData.write(to: macroURL, options: .atomic)
            }
        }
    }

    func loadMacroProfile(for bundleID: String) -> ProMacroProfileDTO {
        let url = ProPaths.macrosDir.appendingPathComponent("\(bundleID).json")
        if let data = try? Data(contentsOf: url),
           let profile = try? JSONDecoder().decode(ProMacroProfileDTO.self, from: data) {
            return profile
        }
        return ProMacroProfileDTO(bundleIdentifier: bundleID, actions: [])
    }

    func saveMacroProfile(_ profile: ProMacroProfileDTO) {
        let url = ProPaths.macrosDir.appendingPathComponent("\(profile.bundleIdentifier).json")
        if let data = try? JSONEncoder().encode(profile) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
