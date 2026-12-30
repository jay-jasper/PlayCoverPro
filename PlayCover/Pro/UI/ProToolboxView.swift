//
//  ProToolboxView.swift
//  PlayCover
//

import AppKit
import SwiftUI

private enum ProToolboxTab: String, CaseIterable {
    case clones = "多开隔离"
    case presets = "预设与 Mac 交互"
    case macros = "快捷键与连点宏"
    case storageAndSystem = "存档与系统"
}

struct ProToolboxView: View {
    @EnvironmentObject var apps: AppsVM
    @ObservedObject var cloneEngine = ProCloneEngine.shared
    @ObservedObject var presetEngine = ProPresetEngine.shared
    @ObservedObject var containerManager = ProContainerManager.shared
    @ObservedObject var watchService = ProWatchFolderService.shared
    @ObservedObject var metadataStore = ProAppMetadataStore.shared

    @State private var selectedAppID: String? = nil
    @State private var activeTab: ProToolboxTab = .presets
    @State private var isCloning = false
    @State private var statusBanner: String?
    @State private var currentPreset = ProAppPreset(id: "temp", displayName: "默认")
    @State private var macroProfile = ProMacroProfileDTO(bundleIdentifier: "", actions: [])

    @State private var newMacroName = ""
    @State private var newMacroKey = "j"
    @State private var newMacroType = "tap"
    @State private var newMacroX = "0.5"
    @State private var newMacroY = "0.5"
    @State private var newMacroEndX = "0.5"
    @State private var newMacroEndY = "0.2"
    @State private var newMacroInterval = "120"

    private var selectedApp: PlayApp? {
        apps.apps.first { $0.info.bundleIdentifier == selectedAppID } ?? apps.apps.first
    }

    var body: some View {
            HStack(spacing: 14) {
                // Left: Frosted App Rail
                VStack(alignment: .leading, spacing: 10) {
                    Text("已安装应用 (\(apps.apps.count))")
                        .font(.caption.weight(.bold))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 6)

                    if apps.apps.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "app.dashed")
                                .font(.title2)
                                .foregroundColor(.secondary)
                            Text("暂无应用")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 6) {
                                ForEach(apps.apps, id: \.info.bundleIdentifier) { app in
                                    let isSelected = (selectedApp?.info.bundleIdentifier == app.info.bundleIdentifier)
                                    Button {
                                        selectedAppID = app.info.bundleIdentifier
                                        loadAppState(app)
                                    } label: {
                                        HStack(spacing: 10) {
                                            Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                                                .resizable()
                                                .frame(width: 34, height: 34)
                                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(app.name)
                                                    .font(.subheadline.weight(isSelected ? .semibold : .regular))
                                                    .lineLimit(1)
                                                Text(app.info.bundleIdentifier)
                                                    .font(.caption2)
                                                    .foregroundColor(.secondary)
                                                    .lineLimit(1)
                                            }
                                            Spacer()
                                        }
                                        .padding(8)
                                        .background(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .fill(isSelected ? Color.accentColor.opacity(0.22) : Color.clear)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .strokeBorder(isSelected ? Color.accentColor.opacity(0.45) : Color.clear, lineWidth: 0.9)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .proGlassCard(cornerRadius: 18, padding: 12)
                .frame(width: 235)

                // Right: Glass Control Dashboard
                if let app = selectedApp {
                    VStack(spacing: 14) {
                        // App Identity & Quick Actions Header
                        HStack(spacing: 14) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                                .resizable()
                                .frame(width: 52, height: 52)
                                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                                .shadow(color: .black.opacity(0.2), radius: 6, y: 3)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(app.name)
                                    .font(.title3.weight(.bold))
                                    .lineLimit(1)
                                Text(app.info.bundleIdentifier)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                            .layoutPriority(1)
                            Spacer(minLength: 10)

                            Button {
                                Task { await app.launch() }
                            } label: {
                                Label("启动", systemImage: "play.fill")
                            }
                            .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))

                            Button {
                                cloneEngine.openSandboxDocuments(for: app.info.bundleIdentifier)
                            } label: {
                                Label("沙盒目录", systemImage: "folder")
                            }
                            .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))

                            Button {
                                cloneEngine.clearCacheKeepingLogin(for: app.info.bundleIdentifier)
                                statusBanner = "已清理 \(app.name) 缓存（保留登录态）"
                            } label: {
                                Label("清缓存", systemImage: "sparkles")
                            }
                            .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                        }
                        .proGlassCard(cornerRadius: 18, padding: 14)

                        // Frosted Segmented Tabs
                        HStack(spacing: 8) {
                            ForEach(ProToolboxTab.allCases, id: \.self) { tab in
                                Button {
                                    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                        activeTab = tab
                                    }
                                } label: {
                                    Text(tab.rawValue)
                                        .font(.subheadline.weight(activeTab == tab ? .semibold : .medium))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 7)
                                        .background(
                                            Capsule(style: .continuous)
                                                .fill(activeTab == tab ? Color.accentColor.opacity(0.25) : Color.clear)
                                        )
                                        .overlay(
                                            Capsule(style: .continuous)
                                                .strokeBorder(activeTab == tab ? Color.accentColor.opacity(0.5) : Color.clear, lineWidth: 0.8)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(4)
                        .proGlassCard(cornerRadius: 16, padding: 4)

                        if let banner = statusBanner {
                            HStack(spacing: 6) {
                                Image(systemName: "checkmark.circle.fill").foregroundColor(.accentColor)
                                Text(banner).font(.caption)
                                Spacer()
                            }
                            .proGlassCard(cornerRadius: 12, padding: 9)
                        }

                        ScrollView {
                            VStack(alignment: .leading, spacing: 14) {
                                switch activeTab {
                                case .clones:
                                    clonesSection(for: app)
                                case .presets:
                                    presetsSection(for: app)
                                case .macros:
                                    macrosSection(for: app)
                                case .storageAndSystem:
                                    storageAndSystemSection(for: app)
                                }
                            }
                            .padding(.bottom, 20)
                        }
                    }
                    .onAppear { loadAppState(app) }
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 36))
                            .foregroundColor(.secondary)
                        Text("安装应用后即可在此配置多开、国内预设与 Mac 交互增强")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .proGlassCard(cornerRadius: 20, padding: 28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        .onAppear {
            if selectedAppID == nil, let first = apps.apps.first {
                selectedAppID = first.info.bundleIdentifier
            }
        }
    }

    // MARK: - Tab 1: Multi-Instance Clones
    @ViewBuilder
    private func clonesSection(for app: PlayApp) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("独立容器多开克隆")
                    .font(.headline)
                Text("自动改写 BundleID、隔离 App Group 与 Keychain，叠加编号角标，与原版同时运行互不挤号。")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button {
                isCloning = true
                Task {
                    defer { isCloning = false }
                    do {
                        let rec = try await cloneEngine.createClone(from: app)
                        statusBanner = "多开副本创建成功: \(rec.displayName)"
                    } catch {
                        statusBanner = "多开失败: \(error.localizedDescription)"
                    }
                }
            } label: {
                Label(isCloning ? "正在克隆..." : "新建多开副本", systemImage: "plus.square.on.square")
            }
            .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
            .disabled(isCloning || app.info.bundleIdentifier.contains(".pcclone."))
        }
        .proGlassCard(cornerRadius: 16, padding: 14)

        let clones = cloneEngine.clones(forOriginal: app.info.bundleIdentifier)
        if clones.isEmpty {
            Text("当前应用暂无多开副本，点击上方「新建多开副本」即可一键生成。")
                .font(.caption)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .proGlassCard(cornerRadius: 14, padding: 14)
        } else {
            ForEach(clones) { rec in
                HStack(spacing: 12) {
                    ProGlassPill(text: "#\(rec.cloneIndex)", color: .blue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(rec.displayName).font(.subheadline.weight(.semibold))
                        Text(rec.cloneBundleID).font(.caption2).foregroundColor(.secondary)
                    }
                    Spacer()
                    Button("沙盒目录") {
                        cloneEngine.openSandboxDocuments(for: rec.cloneBundleID)
                    }
                    .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                    Button("删除副本") {
                        cloneEngine.deleteClone(rec, removeContainer: true)
                    }
                    .buttonStyle(ProGlassSecondaryButtonStyle(compact: true, destructive: true))
                }
                .proGlassCard(cornerRadius: 14, padding: 12, interactive: true)
            }
        }
    }

    // MARK: - Tab 2: Presets & Mac Controls
    @ViewBuilder
    private func presetsSection(for app: PlayApp) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("快速套用国内 App 分类模板").font(.headline)
                Spacer()
                Button("保存并生效") {
                    presetEngine.apply(preset: currentPreset, to: app, markCustomized: true)
                    statusBanner = "已保存预设与 Mac 交互配置（重启该 App 生效）"
                }
                .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 8)], spacing: 8) {
                ForEach(ProAppCategory.allCases, id: \.self) { cat in
                    Button {
                        if let tmpl = ProPresetEngine.builtInCategoryPresets[cat] {
                            currentPreset = tmpl
                            presetEngine.apply(preset: tmpl, to: app, markCustomized: false)
                            statusBanner = "已套用「\(cat.rawValue)」模板"
                        }
                    } label: {
                        Text(cat.rawValue)
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(currentPreset.category == cat ? Color.accentColor.opacity(0.24) : Color.primary.opacity(0.06))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(currentPreset.category == cat ? Color.accentColor.opacity(0.5) : Color.white.opacity(0.15), lineWidth: 0.8)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .proGlassCard(cornerRadius: 16, padding: 14)

        VStack(alignment: .leading, spacing: 12) {
            Text("鼠标、触控板与窗口增强").font(.headline)

            HStack {
                Text("滚轮模式").frame(width: 110, alignment: .leading).font(.subheadline)
                Picker("", selection: $currentPreset.input.scrollMode) {
                    Text("原生增强").tag("nativeEnhanced")
                    Text("触控模拟滑动（解决滑不动）").tag("touchEmulated")
                }
                .labelsHidden()
            }

            HStack {
                Text("滚轮速度 \(String(format: "%.1fx", currentPreset.input.scrollSpeed))")
                    .frame(width: 110, alignment: .leading)
                    .font(.subheadline)
                Slider(value: $currentPreset.input.scrollSpeed, in: 0.5...3.5, step: 0.1)
            }

            HStack {
                Text("鼠标右键行为").frame(width: 110, alignment: .leading).font(.subheadline)
                Picker("", selection: $currentPreset.input.rightClickAction) {
                    Text("左滑返回").tag("back")
                    Text("长按屏幕").tag("longPress")
                    Text("保留原生").tag("native")
                }
                .labelsHidden()
            }

            Divider()

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: 10)], alignment: .leading, spacing: 10) {
                Toggle("Esc 返回", isOn: $currentPreset.input.escToBack)
                Toggle("双指捏合缩放", isOn: $currentPreset.input.pinchZoomEnabled)
                Toggle("⌘W 隐藏窗口", isOn: $currentPreset.input.cmdWHidesWindow)
                Toggle("修复 ⌘C/V 截图直贴", isOn: $currentPreset.input.fixMacShortcuts)
                Toggle("拖拽文件/图片互通", isOn: $currentPreset.input.fileBridgeEnabled)
                Toggle("贴边极简悬浮工具栏", isOn: $currentPreset.input.floatingToolbarEnabled)
                Toggle("默认窗口置顶", isOn: $currentPreset.floatingWindow)
                Toggle("安全模式（关闭 Pro Hook）", isOn: $currentPreset.input.safeMode)
            }
            .font(.caption)
        }
        .proGlassCard(cornerRadius: 16, padding: 14)
    }

    // MARK: - Tab 3: Everyday Macros & Shortcut Cheat Sheet
    @ViewBuilder
    private func macrosSection(for app: PlayApp) -> some View {
        // Built-in Mac Shortcuts Cheat Sheet
        VStack(alignment: .leading, spacing: 8) {
            Text("内置系统级快捷键").font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 8)], spacing: 8) {
                shortcutBadge("⌘⇧P", "切换窗口置顶")
                shortcutBadge("⌘⇧R", "切换竖屏/平板/横屏")
                shortcutBadge("⌘⇧O", "打开沙盒目录")
                shortcutBadge("⌥Space", "全局老板键隐藏")
                shortcutBadge("⌘W", "隐藏而不退出")
                shortcutBadge("⌘+滚轮", "双指缩放手势")
            }
        }
        .proGlassCard(cornerRadius: 16, padding: 14)

        VStack(alignment: .leading, spacing: 12) {
            Text("自定义日常按键与连点宏（归一化坐标 0.0~1.0）").font(.headline)

            HStack(spacing: 8) {
                TextField("动作名称", text: $newMacroName).textFieldStyle(.roundedBorder).frame(width: 110)
                TextField("键", text: $newMacroKey).textFieldStyle(.roundedBorder).frame(width: 44)
                Picker("", selection: $newMacroType) {
                    Text("点击").tag("tap")
                    Text("滑动").tag("swipe")
                    Text("连点").tag("autoClick")
                }
                .frame(width: 78)
                TextField("X", text: $newMacroX).textFieldStyle(.roundedBorder).frame(width: 48)
                TextField("Y", text: $newMacroY).textFieldStyle(.roundedBorder).frame(width: 48)
                if newMacroType == "swipe" {
                    Text("→")
                    TextField("X2", text: $newMacroEndX).textFieldStyle(.roundedBorder).frame(width: 48)
                    TextField("Y2", text: $newMacroEndY).textFieldStyle(.roundedBorder).frame(width: 48)
                }
                if newMacroType == "autoClick" {
                    TextField("ms", text: $newMacroInterval).textFieldStyle(.roundedBorder).frame(width: 56)
                }
                Button("添加") { addMacro(for: app) }
                    .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
            }

            if macroProfile.actions.isEmpty {
                Text("暂无自定义宏。例如可将 J/K 绑定为上下滑动刷视频，或添加定时连点。")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                ForEach(macroProfile.actions) { act in
                    HStack {
                        ProGlassPill(text: act.key.uppercased(), color: .indigo)
                        Text(act.name).font(.subheadline.weight(.medium))
                        ProGlassPill(text: act.type, color: .teal)
                        Spacer()
                        Button {
                            macroProfile.actions.removeAll { $0.id == act.id }
                            presetEngine.saveMacroProfile(macroProfile)
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(ProGlassSecondaryButtonStyle(compact: true, destructive: true))
                    }
                    .proGlassCard(cornerRadius: 12, padding: 10)
                }
            }
        }
        .proGlassCard(cornerRadius: 16, padding: 14)
    }

    // MARK: - Tab 4: Container Backup/Restore, Disk Slimming & System Automation
    @ViewBuilder
    private func storageAndSystemSection(for app: PlayApp) -> some View {
        let stats = containerManager.statsByBundleID[app.info.bundleIdentifier]

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("沙盒数据存档与磁盘瘦身").font(.headline)
                    if let stats {
                        Text("当前容器占用：\(stats.formattedTotal)（可清理缓存：\(stats.formattedCache)）")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else {
                        Text("点击「扫描占用」查看各应用容器与缓存大小")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                Spacer()
                Button(containerManager.isScanning ? "扫描中..." : "扫描全库占用") {
                    let ids = apps.apps.map { $0.info.bundleIdentifier }
                    Task { await containerManager.scanDiskUsage(for: ids) }
                }
                .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                .disabled(containerManager.isScanning)
            }

            HStack(spacing: 10) {
                Button {
                    containerManager.backupContainerWithPanel(bundleID: app.info.bundleIdentifier, appName: app.name)
                } label: {
                    Label("备份沙盒数据 (.zip)", systemImage: "archivebox.fill")
                }
                .buttonStyle(ProGlassPrimaryButtonStyle(compact: true))
                .disabled(containerManager.isBusy)

                Button {
                    containerManager.restoreContainerWithPanel(bundleID: app.info.bundleIdentifier, appName: app.name)
                } label: {
                    Label("从存档恢复数据", systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                .disabled(containerManager.isBusy)

                Button {
                    let ids = apps.apps.map { $0.info.bundleIdentifier }
                    Task { _ = await containerManager.slimAllCaches(for: ids) }
                } label: {
                    Label("一键全库清缓存瘦身", systemImage: "sparkles")
                }
                .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                .disabled(containerManager.isBusy)

                Button {
                    let frameFile = ProPaths.windowFramesDir.appendingPathComponent("\(app.info.bundleIdentifier).json")
                    try? FileManager.default.removeItem(at: frameFile)
                    statusBanner = "已重置 \(app.name) 的记忆窗口大小与位置，下次启动将恢复默认 1280×720"
                } label: {
                    Label("重置窗口记忆", systemImage: "arrow.uturn.backward")
                }
                .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
            }

            if let msg = containerManager.statusMessage {
                Text(msg).font(.caption).foregroundColor(.accentColor)
            }
        }
        .proGlassCard(cornerRadius: 16, padding: 14)
        .onAppear {
            if containerManager.statsByBundleID[app.info.bundleIdentifier] == nil && !containerManager.isScanning {
                let ids = apps.apps.map { $0.info.bundleIdentifier }
                Task { await containerManager.scanDiskUsage(for: ids) }
            }
        }

        VStack(alignment: .leading, spacing: 12) {
            Text("下载目录自动监听安装（Watch Folder）").font(.headline)
            HStack {
                Toggle("启用目录监听（发现新 .ipa 自动提醒）", isOn: $watchService.isEnabled)
                Spacer()
                Toggle("发现后静默自动安装", isOn: $watchService.autoInstall)
            }
            .font(.caption)

            HStack {
                Text("监听目录：\(watchService.watchedDirectoryPath)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                Spacer()
                Button("更改目录") { watchService.chooseWatchDirectory() }
                    .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
            }
        }
        .proGlassCard(cornerRadius: 16, padding: 14)

        VStack(alignment: .leading, spacing: 12) {
            Text("菜单栏常驻与开机自启").font(.headline)
            HStack(spacing: 24) {
                Toggle("关闭主窗口时保持菜单栏托盘常驻", isOn: $metadataStore.keepRunningInMenuBar)
                Toggle("开机自动启动 PlayCover Pro", isOn: Binding(
                    get: { metadataStore.launchAtLogin },
                    set: { metadataStore.setLaunchAtLogin($0) }
                ))
            }
            .font(.caption)
        }
        .proGlassCard(cornerRadius: 16, padding: 14)
    }

    private func shortcutBadge(_ key: String, _ desc: String) -> some View {
        HStack(spacing: 8) {
            Text(key)
                .font(.system(.caption, design: .monospaced).weight(.bold))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.accentColor.opacity(0.2)))
            Text(desc)
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(1)
            Spacer()
        }
    }

    private func loadAppState(_ app: PlayApp) {
        let bid = app.info.bundleIdentifier
        currentPreset = ProPresetEngine.resolvePreset(bundleID: bid, userPresets: presetEngine.userPresets)
        macroProfile = presetEngine.loadMacroProfile(for: bid)
    }

    private func addMacro(for app: PlayApp) {
        let x1 = Double(newMacroX) ?? 0.5
        let y1 = Double(newMacroY) ?? 0.5
        var pts = [ProMacroPointDTO(x: x1, y: y1)]
        if newMacroType == "swipe" {
            pts.append(ProMacroPointDTO(x: Double(newMacroEndX) ?? 0.5, y: Double(newMacroEndY) ?? 0.2))
        }
        let action = ProMacroActionDTO(
            name: newMacroName.isEmpty ? "快捷操作" : newMacroName,
            key: newMacroKey.lowercased(),
            type: newMacroType,
            points: pts,
            intervalMs: Int(newMacroInterval) ?? 120
        )
        macroProfile.bundleIdentifier = app.info.bundleIdentifier
        macroProfile.actions.append(action)
        presetEngine.saveMacroProfile(macroProfile)
        newMacroName = ""
        statusBanner = "已添加快捷键宏 [\(action.key.uppercased())]"
    }
}
