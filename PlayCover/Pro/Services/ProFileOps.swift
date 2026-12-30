//
//  ProFileOps.swift
//  PlayCover
//
//  Foundation-only helpers. Compiled directly by scripts/run_tests.sh, so keep this file free of
//  AppKit and app singletons.
//

import Foundation

// MARK: - Process-stable identifiers
enum ProStableID {
    /// FNV-1a. `String.hashValue` is seeded per process and must never be persisted or used in IDs.
    static func hash(_ string: String) -> String {
        var value: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in string.utf8 {
            value ^= UInt64(byte)
            value = value &* 0x0000_0100_0000_01b3
        }
        return String(value, radix: 16)
    }
}

extension String {
    /// Percent-encodes a query *value*. `.urlQueryAllowed` leaves `&`, `=` and `+` untouched.
    var proQueryValueEncoded: String {
        var allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz")
        allowed.insert(charactersIn: "0123456789-._~")
        return addingPercentEncoding(withAllowedCharacters: allowed) ?? self
    }
}

// MARK: - Cookie scoping
enum ProCookieScope {
    static func matches(host: String, cookieDomain: String) -> Bool {
        let host = host.lowercased()
        let domain = cookieDomain.lowercased()
        guard !host.isEmpty, !domain.isEmpty else { return false }
        guard domain.hasPrefix(".") else { return host == domain }
        return host == domain.dropFirst() || host.hasSuffix(domain)
    }
}

// MARK: - Replace a file or directory without a window where both copies are gone
enum ProFileSwap {
    static func replace(_ destination: URL, with source: URL) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: destination.path) else {
            try fm.moveItem(at: source, to: destination)
            return
        }
        let aside = destination.deletingLastPathComponent()
            .appendingPathComponent(".\(destination.lastPathComponent).\(UUID().uuidString).old")
        try fm.moveItem(at: destination, to: aside)
        do {
            try fm.moveItem(at: source, to: destination)
        } catch {
            try? fm.moveItem(at: aside, to: destination)
            throw error
        }
        try? fm.removeItem(at: aside)
    }
}

// MARK: - Sandbox archive validation
enum ProContainerArchive {
    /// Returns the directory that really holds the container's `Data` contents, or throws when the
    /// archive is not a sandbox backup.
    static func dataRoot(inExtracted directory: URL) throws -> URL {
        let nested = directory.appendingPathComponent("Data", isDirectory: true)
        for candidate in [directory, nested] where looksLikeContainerData(candidate) {
            return candidate
        }
        throw NSError(
            domain: "ProContainerManager",
            code: 3001,
            userInfo: [NSLocalizedDescriptionKey: "所选压缩包不是沙盒存档（缺少 Documents / Library 目录），原数据未改动"]
        )
    }

    private static func looksLikeContainerData(_ url: URL) -> Bool {
        ["Library", "Documents"].contains { name in
            var isDirectory: ObjCBool = false
            let path = url.appendingPathComponent(name).path
            return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
        }
    }
}

// MARK: - Per-app data matching
enum ProAppDataMatcher {
    private static let dataExtensions: Set<String> = ["savedstate", "binarycookies", "plist"]

    /// Whether an entry of `~/Library/Containers`, `Caches` etc. belongs to exactly this app. A substring
    /// match would also hit its clones (`<id>.pcclone.2`) and unrelated apps with a longer ID.
    static func belongs(_ fileName: String, to bundleID: String) -> Bool {
        guard !bundleID.isEmpty else { return false }
        if fileName == bundleID { return true }
        let name = fileName as NSString
        return name.deletingPathExtension == bundleID && dataExtensions.contains(name.pathExtension.lowercased())
    }
}

// MARK: - Clone bundle rewriting
enum ProBundleRewriter {
    static func rewriteEntitlements(_ original: [String: Any], cloneSuffix: String) -> [String: Any] {
        func suffixed(_ value: String) -> String {
            value.hasSuffix(cloneSuffix) ? value : value + cloneSuffix
        }
        var updated = original
        for key in ["com.apple.security.application-groups", "keychain-access-groups"] {
            if let groups = original[key] as? [String] {
                updated[key] = groups.map(suffixed)
            }
        }
        if let appID = original["application-identifier"] as? String {
            updated["application-identifier"] = suffixed(appID)
        }
        return updated
    }

    static func rewriteInfoPlist(at infoPlistURL: URL, cloneBundleID: String, displayName: String) throws {
        let data = try Data(contentsOf: infoPlistURL)
        guard var plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw NSError(
                domain: "ProCloneEngine",
                code: 2001,
                userInfo: [NSLocalizedDescriptionKey: "无法读取 Info.plist"]
            )
        }
        plist["CFBundleIdentifier"] = cloneBundleID
        plist["CFBundleDisplayName"] = displayName
        plist["CFBundleName"] = displayName
        let outData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try outData.write(to: infoPlistURL, options: .atomic)
    }
}

// MARK: - IPA Archive Extractor
enum ProArchiveExtractor {
    static func extractIPAIfNeeded(from downloadedURL: URL, workDir: URL) throws -> URL {
        let handle = try FileHandle(forReadingFrom: downloadedURL)
        let header = try handle.read(upToCount: 4) ?? Data()
        try handle.close()

        guard header.count >= 2, header[0] == 0x50, header[1] == 0x4B else {
            throw NSError(
                domain: "ProDownloadEngine",
                code: 1001,
                userInfo: [NSLocalizedDescriptionKey: "下载的文件不是有效的 IPA 或 ZIP 压缩包（可能是网页或失效链接）"]
            )
        }

        let fm = FileManager.default
        // Always name the result after the download: archive member names may collide between tasks.
        let finalIPA = workDir.appendingPathComponent(
            downloadedURL.deletingPathExtension().lastPathComponent + ".ipa"
        )

        if mainInfoPlistEntry(in: downloadedURL) != nil {
            if finalIPA != downloadedURL {
                try ProFileSwap.replace(finalIPA, with: downloadedURL)
            }
            return finalIPA
        }

        let extractDir = workDir.appendingPathComponent("extract_\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: extractDir) }

        try runProcess("/usr/bin/ditto", args: ["-xk", downloadedURL.path, extractDir.path])

        let enumerator = fm.enumerator(at: extractDir, includingPropertiesForKeys: nil)
        while let file = enumerator?.nextObject() as? URL {
            // "__MACOSX/._App.ipa" is AppleDouble metadata, not an archive
            if file.pathExtension.lowercased() == "ipa", !file.lastPathComponent.hasPrefix("._") {
                try ProFileSwap.replace(finalIPA, with: file)
                if finalIPA != downloadedURL {
                    try? fm.removeItem(at: downloadedURL)
                }
                return finalIPA
            }
        }

        throw NSError(
            domain: "ProDownloadEngine",
            code: 1002,
            userInfo: [NSLocalizedDescriptionKey: "压缩包内未找到有效的 .ipa 文件"]
        )
    }

    /// Bundle identifier of the main app inside an IPA, without unpacking the archive.
    static func bundleIdentifier(inIPA ipaURL: URL) -> String? {
        guard let entry = mainInfoPlistEntry(in: ipaURL) else { return nil }
        let pattern = entry.reduce(into: "") { result, char in
            if "[]*?\\".contains(char) { result.append("\\") }
            result.append(char)
        }
        guard let data = try? runProcess("/usr/bin/unzip", args: ["-p", ipaURL.path, pattern]),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return nil
        }
        return plist["CFBundleIdentifier"] as? String
    }

    /// `unzip` wildcards also match "/", so nested Watch apps have to be filtered out by depth.
    private static func mainInfoPlistEntry(in archive: URL) -> String? {
        guard let data = try? runProcess(
            "/usr/bin/unzip",
            args: ["-Z1", archive.path, "Payload/*.app/Info.plist"]
        ) else { return nil }
        return String(decoding: data, as: UTF8.self)
            .split(whereSeparator: \.isNewline)
            .map(String.init)
            .first { entry in
                let parts = entry.split(separator: "/")
                return parts.count == 3 && parts[0] == "Payload"
                    && parts[1].hasSuffix(".app") && parts[2] == "Info.plist"
            }
    }

    @discardableResult
    private static func runProcess(_ launchPath: String, args: [String]) throws -> Data {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: launchPath)
        proc.arguments = args
        let errorLog = FileManager.default.temporaryDirectory
            .appendingPathComponent("pcpro_proc_\(UUID().uuidString).log")
        FileManager.default.createFile(atPath: errorLog.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: errorLog) }
        let errorHandle = try FileHandle(forWritingTo: errorLog)
        defer { try? errorHandle.close() }

        // stderr goes to a file: binary stdout must stay clean, and two pipes could deadlock.
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = errorHandle
        try proc.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()

        // unzip exits with 1 for warnings after completing successfully
        let isUnzipWarning = launchPath.hasSuffix("/unzip") && proc.terminationStatus == 1
        guard proc.terminationStatus == 0 || isUnzipWarning else {
            let message = (try? String(contentsOf: errorLog, encoding: .utf8)) ?? ""
            throw NSError(
                domain: "ProArchiveExtractor",
                code: Int(proc.terminationStatus),
                userInfo: [NSLocalizedDescriptionKey: message.isEmpty ? "解压失败" : message]
            )
        }
        return data
    }
}
