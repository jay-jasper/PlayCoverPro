//
//  ProIPAInspector.swift
//  PlayCover
//

import Foundation

// MARK: - Mach-O header parsing
enum ProMachOHeader {
    /// Reads the FairPlay flag (`cryptid`) from the load commands.
    /// - Parameter prefix: returns at least the requested number of leading bytes, or nil when the file is shorter.
    /// - Returns: nil when the data is not a Mach-O file this parser understands.
    static func isEncrypted(prefix: (Int) -> Data?) -> Bool? {
        guard let start = prefix(8) else { return nil }
        var base = 0
        if bigEndian32(start, 0) == 0xcafe_babe {
            guard let count = bigEndian32(start, 4), count > 0, count <= 16,
                  let table = prefix(8 + Int(count) * 20) else { return nil }
            let slices = (0..<Int(count)).compactMap { index -> (cpu: UInt32, offset: Int)? in
                guard let cpu = bigEndian32(table, 8 + index * 20),
                      let offset = bigEndian32(table, 8 + index * 20 + 8) else { return nil }
                return (cpu, Int(offset))
            }
            let arm64: UInt32 = 0x0100_000c
            guard let slice = slices.first(where: { $0.cpu == arm64 }) ?? slices.first else { return nil }
            base = slice.offset
        }

        guard let header = prefix(base + 28), let magic = littleEndian32(header, base) else { return nil }
        let headerSize: Int
        switch magic {
        case 0xfeed_facf: headerSize = 32
        case 0xfeed_face: headerSize = 28
        default: return nil
        }
        guard let commandCount = littleEndian32(header, base + 16),
              let commandsSize = littleEndian32(header, base + 20), commandsSize < 16 * 1024 * 1024 else { return nil }
        let end = base + headerSize + Int(commandsSize)
        guard let data = prefix(end) else { return nil }

        var offset = base + headerSize
        for _ in 0..<commandCount {
            guard offset + 8 <= end, let command = littleEndian32(data, offset),
                  let size = littleEndian32(data, offset + 4), size >= 8, offset + Int(size) <= end else { return nil }
            // LC_ENCRYPTION_INFO, LC_ENCRYPTION_INFO_64
            if command == 0x21 || command == 0x2c {
                guard size >= 20, let cryptID = littleEndian32(data, offset + 16) else { return nil }
                return cryptID != 0
            }
            offset += Int(size)
        }
        return false
    }

    private static func littleEndian32(_ data: Data, _ offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= data.count else { return nil }
        return (0..<4).reduce(UInt32(0)) { $0 | UInt32(data[data.startIndex + offset + $1]) << UInt32(8 * $1) }
    }

    private static func bigEndian32(_ data: Data, _ offset: Int) -> UInt32? {
        littleEndian32(data, offset)?.byteSwapped
    }
}

// MARK: - IPA preflight
enum ProIPAInspector {
    static let encryptedMessage = "此安装包仍有 FairPlay 加密，无法安装，请换用未加密的安装包"

    /// Whether the main app, a framework or an extension in the IPA is still FairPlay encrypted. Only the
    /// headers are read, so this takes a moment even for packages of several GB. Returns false when it
    /// cannot tell: the installer checks every binary again after unpacking.
    static func isEncrypted(ipa: URL) -> Bool {
        binaryEntries(in: ipa).contains { entry in
            let reader = EntryReader(archive: ipa, entry: entry)
            defer { reader.close() }
            return ProMachOHeader.isEncrypted(prefix: reader.prefix) == true
        }
    }

    /// The main executable first, then the binaries of embedded frameworks, dylibs and extensions.
    static func binaryEntries(in ipa: URL) -> [String] {
        guard let listing = output(of: ["-Z1", ipa.path]) else { return [] }
        let entries = String(decoding: listing, as: UTF8.self).split(whereSeparator: \.isNewline).map(String.init)
        guard let infoEntry = entries.first(where: {
            let parts = $0.split(separator: "/")
            return parts.count == 3 && parts[0] == "Payload" && parts[1].hasSuffix(".app") && parts[2] == "Info.plist"
        }) else { return [] }
        let appRoot = String(infoEntry.dropLast("Info.plist".count))

        var binaries: [String] = []
        if let data = output(of: ["-p", ipa.path, escaped(infoEntry)]),
           let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
           let executable = plist["CFBundleExecutable"] as? String {
            binaries.append(appRoot + executable)
        }
        binaries += entries.filter { entry in
            guard entry.hasPrefix(appRoot), !entry.contains(".app/Watch/") else { return false }
            let parts = entry.split(separator: "/")
            guard parts.count >= 2, let name = parts.last else { return false }
            let folder = parts[parts.count - 2]
            return name.hasSuffix(".dylib") || folder == "\(name).framework" || folder == "\(name).appex"
        }
        return binaries
    }

    /// `unzip` treats member names as wildcard patterns.
    private static func escaped(_ entry: String) -> String {
        entry.reduce(into: "") { result, char in
            if "[]*?\\".contains(char) { result.append("\\") }
            result.append(char)
        }
    }

    private static func output(of arguments: [String]) -> Data? {
        guard let (process, pipe) = try? launch(arguments) else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        // 1 means "finished with warnings"
        return process.terminationStatus <= 1 ? data : nil
    }

    private static func launch(_ arguments: [String]) throws -> (Process, Pipe) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        try process.run()
        return (process, pipe)
    }

    /// Unpacks only as much of one archive member as is asked for.
    private final class EntryReader {
        private var process: Process?
        private var handle: FileHandle?
        private var buffer = Data()

        init(archive: URL, entry: String) {
            guard let (process, pipe) = try? launch(["-p", archive.path, escaped(entry)]) else { return }
            self.process = process
            handle = pipe.fileHandleForReading
        }

        func prefix(_ count: Int) -> Data? {
            while buffer.count < count {
                guard let chunk = try? handle?.read(upToCount: max(64 * 1024, count - buffer.count)),
                      !chunk.isEmpty else { return nil }
                buffer.append(chunk)
            }
            return buffer
        }

        func close() {
            process?.terminate()
            try? handle?.close()
            process?.waitUntilExit()
        }
    }
}
