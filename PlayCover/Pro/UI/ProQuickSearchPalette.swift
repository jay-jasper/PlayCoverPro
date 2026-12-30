//
//  ProQuickSearchPalette.swift
//  PlayCover
//

import AppKit
import SwiftUI

struct ProQuickSearchPalette: View {
    @Binding var isPresented: Bool
    @EnvironmentObject var apps: AppsVM
    @ObservedObject var sourceEngine = ProSourceEngine.shared
    @State private var query = ""

    private var matchingInstalled: [PlayApp] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return Array(apps.apps.prefix(5)) }
        return apps.apps.filter {
            $0.name.lowercased().contains(q) || $0.info.bundleIdentifier.lowercased().contains(q)
        }
    }

    private var matchingStore: [ProAggregatedApp] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return [] }
        return Array(sourceEngine.aggregatedApps.filter {
            $0.name.lowercased().contains(q) || $0.bundleID.lowercased().contains(q)
        }.prefix(8))
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.32)
                .ignoresSafeArea()
                .onTapGesture { isPresented = false }

            VStack(spacing: 12) {
                // Spotlight-style search bar
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.title3)
                        .foregroundColor(.accentColor)
                    TextField("快速启动已装应用，或搜索 240+ 聚合商店应用...", text: $query)
                        .textFieldStyle(.plain)
                        .font(.title3)
                        .onSubmit {
                            if let first = matchingInstalled.first {
                                launchAndClose(first)
                            } else if let storeFirst = matchingStore.first {
                                ProDownloadEngine.shared.enqueue(storeFirst.recommendedVariant, autoInstall: true)
                                isPresented = false
                            }
                        }
                    Button {
                        isPresented = false
                    } label: {
                        Text("ESC")
                            .font(.caption2.weight(.bold))
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.thinMaterial))

                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if !matchingInstalled.isEmpty {
                            Text("已安装应用（回车直接启动）")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.secondary)
                                .padding(.horizontal, 4)

                            ForEach(matchingInstalled, id: \.info.bundleIdentifier) { app in
                                Button {
                                    launchAndClose(app)
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                                            .resizable()
                                            .frame(width: 32, height: 32)
                                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(app.name).font(.subheadline.weight(.semibold))
                                            Text(app.info.bundleIdentifier).font(.caption2).foregroundColor(.secondary)
                                        }
                                        Spacer()
                                        ProGlassPill(text: "启动", color: .blue)
                                    }
                                    .padding(8)
                                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if !matchingStore.isEmpty {
                            Text("多源聚合商店（点击一键下载安装）")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.secondary)
                                .padding(.horizontal, 4)
                                .padding(.top, 4)

                            ForEach(matchingStore) { item in
                                Button {
                                    ProDownloadEngine.shared.enqueue(item.recommendedVariant, autoInstall: true)
                                    isPresented = false
                                } label: {
                                    HStack(spacing: 10) {
                                        AsyncImage(url: item.iconURL) { img in
                                            img.resizable().scaledToFill()
                                        } placeholder: {
                                            RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.2))
                                        }
                                        .frame(width: 32, height: 32)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(item.name).font(.subheadline.weight(.semibold))
                                            Text("v\(item.latestVersion) · \(item.recommendedVariant.sourceName)")
                                                .font(.caption2)
                                                .foregroundColor(.secondary)
                                        }
                                        Spacer()
                                        ProGlassPill(text: "安装", color: .green)
                                    }
                                    .padding(8)
                                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if matchingInstalled.isEmpty && matchingStore.isEmpty {
                            Text("未找到匹配应用")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 24)
                        }
                    }
                }
                .frame(maxHeight: 340)
            }
            .proGlassCard(cornerRadius: 20, padding: 16)
            .frame(width: 560)
            .shadow(color: .black.opacity(0.35), radius: 28, y: 12)
        }
    }

    private func launchAndClose(_ app: PlayApp) {
        isPresented = false
        Task { await app.launch() }
    }
}
