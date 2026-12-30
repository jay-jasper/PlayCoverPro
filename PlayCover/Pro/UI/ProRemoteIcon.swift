//
//  ProRemoteIcon.swift
//  PlayCover
//

import AppKit
import ImageIO
import SwiftUI

/// Store icons, cached in memory and on disk so lists do not download them again on every visit.
final class ProRemoteIconCache {
    static let shared = ProRemoteIconCache()

    private let memory = NSCache<NSURL, NSImage>()
    private let lifetime: TimeInterval = 30 * 24 * 3600

    private init() {
        memory.countLimit = 300
        let lifetime = lifetime
        Task.detached(priority: .utility) {
            let files = (try? FileManager.default.contentsOfDirectory(
                at: ProPaths.iconCacheDir, includingPropertiesForKeys: [.contentModificationDateKey]
            )) ?? []
            for file in files {
                let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
                if let modified, Date().timeIntervalSince(modified) > lifetime {
                    try? FileManager.default.removeItem(at: file)
                }
            }
        }
    }

    func cached(_ url: URL) -> NSImage? {
        memory.object(forKey: url as NSURL)
    }

    /// Decodes here, at display size. `NSImage(data:)` would decode the full image on the main thread
    /// the first time it is drawn, which stalls scrolling.
    private static func thumbnail(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 192
        ] as CFDictionary)
    }

    func load(_ url: URL) async -> NSImage? {
        if let image = cached(url) { return image }
        let file = ProPaths.iconCacheDir.appendingPathComponent(ProStableID.hash(url.absoluteString))
        let decoded = await Task.detached(priority: .utility) { () -> CGImage? in
            if let data = try? Data(contentsOf: file) { return Self.thumbnail(data) }
            guard let data = try? await ProHTTP.data(for: URLRequest(url: url, timeoutInterval: 20)),
                  let image = Self.thumbnail(data) else { return nil }
            try? data.write(to: file, options: .atomic)
            return image
        }.value
        let image = decoded.map { NSImage(cgImage: $0, size: NSSize(width: $0.width / 2, height: $0.height / 2)) }
        if let image { memory.setObject(image, forKey: url as NSURL) }
        return image
    }
}

struct ProRemoteIcon: View {
    let url: URL?
    var size: CGFloat = 56
    /// Shown while there is no remote icon, e.g. the icon of the installed app.
    var fallback: NSImage?

    @State private var image: NSImage?
    @State private var shownURL: URL?

    init(url: URL?, size: CGFloat = 56, fallback: NSImage? = nil) {
        self.url = url
        self.size = size
        self.fallback = fallback
        // A cached icon is there from the first frame, without a second render once the task has run
        let cached = url.flatMap(ProRemoteIconCache.shared.cached)
        _image = State(initialValue: cached)
        _shownURL = State(initialValue: cached == nil ? nil : url)
    }

    var body: some View {
        Group {
            if let image = image ?? fallback {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    LinearGradient(
                        colors: [Color.blue.opacity(0.28), Color.purple.opacity(0.28)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Image(systemName: "app.fill")
                        .font(.system(size: size * 0.4))
                        .foregroundColor(.white.opacity(0.85))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.25, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                .strokeBorder(Color.black.opacity(0.08), lineWidth: 0.5)
        )
        .task(id: url) {
            guard url != shownURL else { return }
            image = nil
            shownURL = nil
            guard let url else { return }
            let loaded = await ProRemoteIconCache.shared.load(url)
            guard !Task.isCancelled, let loaded else { return }
            image = loaded
            shownURL = url
        }
    }
}
