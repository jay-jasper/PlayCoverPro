//
//  ProToolboxView.swift
//  PlayCover
//

import AppKit
import SwiftUI

struct ProToolboxView: View {
    @EnvironmentObject var apps: AppsVM
    @ObservedObject var cloneEngine = ProCloneEngine.shared
    @ObservedObject var presetEngine = ProPresetEngine.shared

    @State private var selectedAppID: String? = nil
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
        HSplitView {
            // Left: Installed Apps List (macOS 12 compatible)
            List(selection: $selectedAppID) {
                ForEach(apps.apps, id: \.info.bundleIdentifier) { app in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.name).font(.headline)
                        Text(app.info.bundleIdentifier)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                    .tag(Optional(app.info.bundleIdentifier))
                    .padding(.vertical, 2)
                }
            }
            .frame(minWidth: 200, maxWidth: 260)

            // Right: Preset, Clones, Sandbox & Macros
            if let app = selectedApp {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        // Header
                        HStack {
                            VStack(alignment: .leading) {
                                Text(app.name).font(.title2).bold()
                                Text(app.info.bundleIdentifier).font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                            Button {
                                cloneEngine.openSandboxDocuments(for: app.info.bundleIdentifier)
                            } label: {
                                Label("打开沙盒目录", systemImage: "folder")
                            }
                            Button {
                                cloneEngine.clearCacheKeepingLogin(for: app.info.bundleIdentifier)
                                statusBanner = "已清理 \(app.name) 缓存（保留登录态）"
                            } label: {
                                Label("清缓存保登录", systemImage: "sparkles")
                            }
                        }

                        if let banner = statusBanner {
                            Text(banner)
                                .font(.caption)
                                .foregroundColor(.accentColor)
                        }

                        Divider()

                        // Section 1: Multi-Instance Clones
                        GroupBox("多开与独立容器隔离") {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text("为当前应用创建完全隔离的独立副本（独立 BundleID、容器、Keychain 与图标角标）")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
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
                                    .disabled(isCloning || app.info.bundleIdentifier.contains(".pcclone."))
                                }

                                let clones = cloneEngine.clones(forOriginal: app.info.bundleIdentifier)
                                if clones.isEmpty {
                                    Text("暂无多开副本").font(.caption).foregroundColor(.secondary)
                                } else {
                                    ForEach(clones) { rec in
                                        HStack {
                                            Text(rec.displayName).bold()
                                            Text(rec.cloneBundleID).font(.caption2).foregroundColor(.secondary)
                                            Spacer()
                                            Button("沙盒") {
                                                cloneEngine.openSandboxDocuments(for: rec.cloneBundleID)
                                            }
                                            Button("删除副本", role: .destructive) {
                                                cloneEngine.deleteClone(rec, removeContainer: true)
                                            }
                                        }
                                        .controlSize(.small)
                                    }
                                }
                            }
                            .padding(6)
                        }

                        // Section 2: Preset & Mac Interaction Controls
                        GroupBox("国内 App 预设与 Mac 交互增强（PlayTools Pro）") {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Menu("一键套用分类模板") {
                                        ForEach(ProAppCategory.allCases, id: \.self) { cat in
                                            Button(cat.rawValue) {
                                                if let tmpl = ProPresetEngine.builtInCategoryPresets[cat] {
                                                    currentPreset = tmpl
                                                    presetEngine.apply(preset: tmpl, to: app, markCustomized: false)
                                                    statusBanner = "已套用 \(cat.rawValue) 模板"
                                                }
                                            }
                                        }
                                    }
                                    Spacer()
                                    Button("保存并生效") {
                                        presetEngine.apply(preset: currentPreset, to: app, markCustomized: true)
                                        statusBanner = "已保存预设与 Mac 交互配置（重启该 App 生效）"
                                    }
                                    .buttonStyle(.borderedProminent)
                                }

                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Text("滚轮模式").frame(width: 110, alignment: .leading)
                                        Picker("", selection: $currentPreset.input.scrollMode) {
                                            Text("原生增强").tag("nativeEnhanced")
                                            Text("触控模拟滑动（解决滑不动）").tag("touchEmulated")
                                        }
                                        .labelsHidden()
                                    }
                                    HStack {
                                        Text("滚轮速度 (\(String(format: "%.1fx", currentPreset.input.scrollSpeed)))")
                                            .frame(width: 110, alignment: .leading)
                                        Slider(value: $currentPreset.input.scrollSpeed, in: 0.5...3.5, step: 0.1)
                                    }
                                    HStack {
                                        Text("鼠标右键行为").frame(width: 110, alignment: .leading)
                                        Picker("", selection: $currentPreset.input.rightClickAction) {
                                            Text("返回手势").tag("back")
                                            Text("长按屏幕").tag("longPress")
                                            Text("保留原生").tag("native")
                                        }
                                        .labelsHidden()
                                    }
                                }

                                HStack(spacing: 18) {
                                    Toggle("Esc 返回", isOn: $currentPreset.input.escToBack)
                                    Toggle("双指捏合缩放", isOn: $currentPreset.input.pinchZoomEnabled)
                                    Toggle("⌘W 隐藏窗口", isOn: $currentPreset.input.cmdWHidesWindow)
                                    Toggle("修复 ⌘C/V 截图粘贴", isOn: $currentPreset.input.fixMacShortcuts)
                                }
                                HStack(spacing: 18) {
                                    Toggle("文件拖拽互通", isOn: $currentPreset.input.fileBridgeEnabled)
                                    Toggle("窗口置顶", isOn: $currentPreset.floatingWindow)
                                    Toggle("安全模式（临时关闭 Pro Hook）", isOn: $currentPreset.input.safeMode)
                                }
                            }
                            .padding(6)
                        }

                        // Section 3: Everyday Shortcut & Auto-Click Macros
                        GroupBox("日常快捷键映射与连点宏（归一化坐标 0.0~1.0）") {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    TextField("名称", text: $newMacroName).frame(width: 100)
                                    TextField("按键", text: $newMacroKey).frame(width: 44)
                                    Picker("", selection: $newMacroType) {
                                        Text("点击").tag("tap")
                                        Text("滑动").tag("swipe")
                                        Text("连点").tag("autoClick")
                                    }
                                    .frame(width: 78)
                                    TextField("X", text: $newMacroX).frame(width: 48)
                                    TextField("Y", text: $newMacroY).frame(width: 48)
                                    if newMacroType == "swipe" {
                                        Text("→")
                                        TextField("X2", text: $newMacroEndX).frame(width: 48)
                                        TextField("Y2", text: $newMacroEndY).frame(width: 48)
                                    }
                                    if newMacroType == "autoClick" {
                                        TextField("ms", text: $newMacroInterval).frame(width: 56)
                                    }
                                    Button("添加") {
                                        addMacro(for: app)
                                    }
                                }

                                ForEach(macroProfile.actions) { act in
                                    HStack {
                                        Text("[\(act.key.uppercased())]")
                                            .font(.system(.caption, design: .monospaced))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.accentColor.opacity(0.2))
                                            .cornerRadius(4)
                                        Text("\(act.name) (\(act.type))")
                                        Spacer()
                                        Button(role: .destructive) {
                                            macroProfile.actions.removeAll { $0.id == act.id }
                                            presetEngine.saveMacroProfile(macroProfile)
                                        } label: {
                                            Image(systemName: "trash")
                                        }
                                        .buttonStyle(.borderless)
                                    }
                                }
                            }
                            .padding(6)
                        }
                    }
                    .padding(16)
                }
                .onChange(of: selectedAppID) { _ in loadAppState(app) }
                .onAppear { loadAppState(app) }
            } else {
                Text("请先安装至少一个 iOS 应用")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            if selectedAppID == nil, let first = apps.apps.first {
                selectedAppID = first.info.bundleIdentifier
            }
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
