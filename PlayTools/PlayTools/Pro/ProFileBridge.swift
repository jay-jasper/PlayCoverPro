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
                do {
                    try FileManager.default.copyItem(at: sourceURL, to: destDrop)
                } catch {
                    print("[PlayTools Pro] Failed to import \(sourceURL.lastPathComponent): \(error)")
                    continue
                }
                importedFileURLs.append(destDrop)

                if imageExtensions.contains(ext),
                   let data = try? Data(contentsOf: sourceURL),
                   let image = UIImage(data: data) {
                    importedImages.append(image)
                } else {
                    let destInbox = uniqueDestination(in: inboxDir, filename: sourceURL.lastPathComponent)
                    guard (try? FileManager.default.copyItem(at: sourceURL, to: destInbox)) != nil else { continue }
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

        if !importedImages.isEmpty {
            // Setting `.image` afterwards would replace the whole list with a single picture
            UIPasteboard.general.images = importedImages
            Toast.showHint(title: "已复制 \(importedImages.count) 张图片到剪贴板，可按 ⌘V 粘贴")
        } else if !importedFileURLs.isEmpty {
            Toast.showHint(title: "已导入 \(importedFileURLs.count) 个文件到沙盒 MacDrop/Inbox")
        } else {
            Toast.showHint(title: "文件导入失败")
        }
    }

    private func uniqueDestination(in directory: URL, filename: String) -> URL {
        let base = directory.appendingPathComponent(filename)
        let stem = base.deletingPathExtension().lastPathComponent
        let ext = base.pathExtension
        var candidate = base
        var index = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            let newName = ext.isEmpty ? "\(stem)_\(index)" : "\(stem)_\(index).\(ext)"
            candidate = directory.appendingPathComponent(newName)
            index += 1
        }
        return candidate
    }
}
