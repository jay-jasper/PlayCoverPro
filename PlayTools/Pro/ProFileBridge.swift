//
//  ProFileBridge.swift
//  PlayTools
//

import Foundation
import UIKit

final class ProFileBridge {
    static let shared = ProFileBridge()

    private let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "gif", "webp", "bmp", "tiff"]

    func initialize(config: ProRuntimeConfig) {
        guard config.fileBridgeEnabled else { return }
        AKInterface.shared?.setupFileDrop { [weak self] paths in
            self?.handleDroppedPaths(paths)
        }
    }

    private func handleDroppedPaths(_ paths: [String]) {
        guard !paths.isEmpty else { return }
        guard let docsPath = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first else {
            return
        }
        let docsURL = URL(fileURLWithPath: docsPath)
        let dropDir = docsURL.appendingPathComponent("MacDrop", isDirectory: true)
        let inboxDir = docsURL.appendingPathComponent("Inbox", isDirectory: true)
        try? FileManager.default.createDirectory(at: dropDir, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: inboxDir, withIntermediateDirectories: true)

        var importedImages: [UIImage] = []
        var importedFileURLs: [URL] = []

        for path in paths {
            let sourceURL = URL(fileURLWithPath: path)
            let ext = sourceURL.pathExtension.lowercased()
            let destDrop = uniqueDestination(in: dropDir, filename: sourceURL.lastPathComponent)

            if FileManager.default.isReadableFile(atPath: sourceURL.path) {
                try? FileManager.default.copyItem(at: sourceURL, to: destDrop)
                importedFileURLs.append(destDrop)

                if imageExtensions.contains(ext),
                   let data = try? Data(contentsOf: sourceURL),
                   let image = UIImage(data: data) {
                    importedImages.append(image)
                } else {
                    let destInbox = uniqueDestination(in: inboxDir, filename: sourceURL.lastPathComponent)
                    try? FileManager.default.copyItem(at: sourceURL, to: destInbox)
                    DispatchQueue.main.async {
                        _ = UIApplication.shared.delegate?.application?(
                            UIApplication.shared,
                            open: destInbox,
                            options: [:]
                        )
                    }
                }
            }
        }

        if let firstImage = importedImages.first {
            UIPasteboard.general.images = importedImages
            UIPasteboard.general.image = firstImage
            Toast.showHint(title: "已复制 \(importedImages.count) 张图片到剪贴板，可按 ⌘V 粘贴")
        } else if !importedFileURLs.isEmpty {
            Toast.showHint(title: "已导入 \(importedFileURLs.count) 个文件到沙盒 MacDrop/Inbox")
        }
    }

    private func uniqueDestination(in directory: URL, filename: String) -> URL {
        let base = directory.appendingPathComponent(filename)
        if !FileManager.default.fileExists(atPath: base.path) {
            return base
        }
        let stem = base.deletingPathExtension().lastPathComponent
        let ext = base.pathExtension
        let stamp = Int(Date().timeIntervalSince1970)
        let newName = ext.isEmpty ? "\(stem)_\(stamp)" : "\(stem)_\(stamp).\(ext)"
        return directory.appendingPathComponent(newName)
    }
}
