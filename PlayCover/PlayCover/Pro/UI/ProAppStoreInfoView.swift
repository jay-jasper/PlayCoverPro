//
//  ProAppStoreInfoView.swift
//  PlayCover
//

import AppKit
import SwiftUI

struct ProRegionPicker: View {
    @Binding var region: String

    var body: some View {
        Picker("商店地区", selection: $region) {
            ForEach(ProAppStoreCatalog.regions, id: \.code) { item in
                Text("\(item.name) (\(item.code.uppercased()))").tag(item.code)
            }
        }
        .labelsHidden()
        .fixedSize()
        .help("App Store 地区")
    }
}

/// Public App Store details of an app: facts, screenshots, release notes and description.
struct ProAppStoreInfoView: View {
    let bundleID: String
    /// Already loaded by a search, for the region selected in the store.
    var preloaded: ProAppStoreListing?

    @State private var region = ProSourceEngine.shared.selectedRegion
    @State private var listing: ProAppStoreListing?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var showFullDescription = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("App Store 信息").font(.headline)
                if isLoading { ProgressView().controlSize(.small) }
                Spacer()
                ProRegionPicker(region: $region)
                if let url = listing?.storeURL {
                    Button("在 App Store 查看") { NSWorkspace.shared.open(url) }
                        .buttonStyle(ProGlassSecondaryButtonStyle(compact: true))
                }
            }

            if let listing {
                facts(of: listing)
                screenshots(of: listing)
                releaseNotes(of: listing)
                description(of: listing)
            } else if !isLoading {
                Text(errorMessage ?? "该应用未在\(ProAppStoreCatalog.regionName(region))区上架，可以换个地区看看")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .proGlassCard(cornerRadius: 12, padding: 12)
            }
        }
        .task(id: region) { await load() }
    }

    private func load() async {
        errorMessage = nil
        if let preloaded, region == ProSourceEngine.shared.selectedRegion {
            listing = preloaded
            isLoading = false
            return
        }
        isLoading = true
        listing = nil
        do {
            let found = try await ProSourceEngine.shared.appStoreListing(bundleID: bundleID, region: region)
            guard !Task.isCancelled else { return }
            listing = found
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = "读取 App Store 失败: \(error.localizedDescription)"
        }
        isLoading = false
    }

    private func facts(of listing: ProAppStoreListing) -> some View {
        var items: [(String, String)] = []
        if let version = listing.version { items.append(("商店版本", version)) }
        if let date = listing.releaseDate {
            items.append(("更新日期", date.formatted(date: .abbreviated, time: .omitted)))
        }
        if let system = listing.minimumOsVersion { items.append(("系统要求", "iOS \(system)+")) }
        if let size = listing.sizeBytes {
            items.append(("大小", ByteCountFormatter.string(fromByteCount: size, countStyle: .file)))
        }
        if let rating = listing.averageUserRating, let count = listing.userRatingCount, count > 0 {
            items.append(("评分", String(format: "%.1f", rating) + "（\(count.formatted(.number.notation(.compactName)))）"))
        }
        if let price = listing.formattedPrice { items.append(("价格", price)) }
        if let age = listing.contentAdvisoryRating { items.append(("年龄分级", age)) }
        if let category = listing.category { items.append(("分类", category)) }
        if let seller = listing.sellerName { items.append(("开发者", seller)) }

        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), alignment: .leading)], alignment: .leading, spacing: 10) {
            ForEach(items, id: \.0) { item in
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.0).font(.caption2).foregroundColor(.secondary)
                    Text(item.1).font(.caption.weight(.semibold)).lineLimit(2).textSelection(.enabled)
                }
            }
        }
        .proGlassCard(cornerRadius: 12, padding: 12)
    }

    @ViewBuilder
    private func screenshots(of listing: ProAppStoreListing) -> some View {
        if !listing.screenshots.isEmpty {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 10) {
                    ForEach(listing.screenshots, id: \.self) { url in
                        AsyncImage(url: url) { image in
                            image.resizable().scaledToFit()
                        } placeholder: {
                            Color.secondary.opacity(0.12).frame(width: 120)
                        }
                        .frame(height: 240)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .onTapGesture { NSWorkspace.shared.open(url) }
                    }
                }
                .padding(.bottom, 8)
            }
            .frame(height: 250)
        }
    }

    @ViewBuilder
    private func releaseNotes(of listing: ProAppStoreListing) -> some View {
        if let notes = listing.releaseNotes, !notes.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("更新说明").font(.subheadline.weight(.semibold))
                Text(notes).font(.callout).textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .proGlassCard(cornerRadius: 12, padding: 12)
        }
    }

    @ViewBuilder
    private func description(of listing: ProAppStoreListing) -> some View {
        if let text = listing.description, !text.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("应用介绍").font(.subheadline.weight(.semibold))
                Text(text)
                    .font(.callout)
                    .lineLimit(showFullDescription ? nil : 5)
                    .textSelection(.enabled)
                Button(showFullDescription ? "收起" : "展开全文") { showFullDescription.toggle() }
                    .buttonStyle(.link)
                    .font(.caption)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .proGlassCard(cornerRadius: 12, padding: 12)
        }
    }
}
