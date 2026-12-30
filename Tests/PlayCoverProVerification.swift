import Foundation

// Standalone verification runner compiled against the production files listed in scripts/run_tests.sh

var passed = 0
var failed = 0

func assertTrue(_ cond: Bool, _ msg: String) {
    if cond {
        passed += 1
        print("  [PASS] \(msg)")
    } else {
        failed += 1
        print("  [FAIL] \(msg)")
    }
}

func testSemVerAndAggregation() {
    print("==> Test 1: ProSemVer & Multi-Source Aggregation")
    assertTrue(ProSemVer.isVersion("1.2.10", newerThan: "1.2.9"), "1.2.10 > 1.2.9")
    assertTrue(ProSemVer.isVersion("v2.0.0", newerThan: "1.9.99"), "v2.0.0 > 1.9.99")
    assertTrue(!ProSemVer.isVersion("1.2.9", newerThan: "1.2.10"), "1.2.9 is not > 1.2.10")
    assertTrue(ProSemVer.isVersion("1.0.0", newerThan: "1.0.0", candidateBuild: "205", currentBuild: "204"), "Build number tiebreaker works")
    assertTrue(!ProSemVer.isVersion("1.0.0", newerThan: "1.0.0", candidateBuild: "204", currentBuild: "204"), "Equal version + build is not newer")

    let itemOld = ProStoreAppItem(
        bundleID: "com.tencent.xin",
        name: "微信",
        version: "8.0.48",
        downloadSpec: .direct(url: URL(string: "https://a.example/wc48.ipa")!, headers: [:]),
        sourceID: "s1",
        sourceName: "Source A"
    )
    let itemNew = ProStoreAppItem(
        bundleID: "com.tencent.xin",
        name: "微信",
        version: "8.0.50",
        downloadSpec: .direct(url: URL(string: "https://b.example/wc50.ipa")!, headers: [:]),
        sourceID: "s2",
        sourceName: "Source B"
    )
    let grouped = Dictionary(grouping: [itemOld, itemNew], by: \.bundleID)
    let sorted = grouped["com.tencent.xin"]!.sorted {
        ProSemVer.isVersion($0.version, newerThan: $1.version)
    }
    assertTrue(sorted.count == 2, "Merged 2 variants for same bundleID")
    assertTrue(sorted.first?.version == "8.0.50", "Newest version selected first")
}

func testVersionEdgeCases() {
    print("==> Test 1c: Version Edge Cases & Recommended Variant")
    assertTrue(ProSemVer("v1.2") == ProSemVer("1.2.0"), "v1.2 equals 1.2.0")
    assertTrue(!ProSemVer.isVersion("1.0.0", newerThan: "1.0"), "1.0.0 is not newer than 1.0")
    assertTrue(ProSemVer.isVersion("v1.2", newerThan: "1.2", candidateBuild: "9", currentBuild: "8"), "Build tiebreak applies across spellings")
    assertTrue(!ProSemVer.isVersion("1.3b4", newerThan: "1.4"), "1.3b4 is not read as 1.34")

    func variant(_ version: String, direct: Bool, build: String? = nil) -> ProStoreAppItem {
        let url = URL(string: "https://x.example/\(version)")!
        return ProStoreAppItem(
            bundleID: "com.example", name: "Example", version: version, buildNumber: build,
            downloadSpec: direct ? .direct(url: url, headers: [:]) : .webPage(url: url, hint: nil),
            sourceID: "s", sourceName: "S"
        )
    }
    func app(_ variants: [ProStoreAppItem]) -> ProAggregatedApp {
        ProAggregatedApp(bundleID: "com.example", name: "Example", latestVersion: variants[0].version, variants: variants)
    }
    let outdatedDirect = app([variant("2.0", direct: false), variant("1.0", direct: true)])
    assertTrue(outdatedDirect.recommendedVariant.version == "2.0", "Outdated direct link does not hide a newer version")
    assertTrue(!outdatedDirect.hasDirectDownload, "Direct badge describes the recommended variant")
    let tied = app([variant("2.0", direct: false), variant("v2.0.0", direct: true)])
    assertTrue(tied.recommendedVariant.isDirectDownload, "Direct link preferred among equal versions")
}

func testStableHelpers() {
    print("==> Test 1d: Stable IDs, Query Encoding & Cookie Scope")
    assertTrue(ProStableID.hash("a") == "af63dc4c8601ec8c", "FNV-1a matches the reference vector")
    assertTrue("a&b=c+d".proQueryValueEncoded == "a%26b%3Dc%2Bd", "Query value separators are escaped")
    assertTrue(ProCookieScope.matches(host: "cdn.example.com", cookieDomain: ".example.com"), "Domain cookie matches subdomain")
    assertTrue(!ProCookieScope.matches(host: "evil-example.com", cookieDomain: ".example.com"), "Domain cookie not sent to lookalike host")
    assertTrue(!ProCookieScope.matches(host: "cdn.example.com", cookieDomain: "example.com"), "Host-only cookie not sent to subdomain")
}

func testFileSwapAndArchiveValidation() {
    print("==> Test 2b: Safe Replace & Sandbox Archive Validation")
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent("pcpro_swap_\(UUID().uuidString)")
    try! fm.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: dir) }

    let dest = dir.appendingPathComponent("App"), source = dir.appendingPathComponent("New")
    try! "old".write(to: dest, atomically: true, encoding: .utf8)
    try! "new".write(to: source, atomically: true, encoding: .utf8)
    try! ProFileSwap.replace(dest, with: source)
    assertTrue((try? String(contentsOf: dest, encoding: .utf8)) == "new", "Replacement is in place")
    assertTrue((try? fm.contentsOfDirectory(atPath: dir.path)) == ["App"], "No leftovers after replacing")

    let failed = (try? ProFileSwap.replace(dest, with: dir.appendingPathComponent("Missing"))) == nil
    assertTrue(failed && (try? String(contentsOf: dest, encoding: .utf8)) == "new", "Failed replace restores the original")

    let foreign = dir.appendingPathComponent("foreign")
    try! fm.createDirectory(at: foreign.appendingPathComponent("photos"), withIntermediateDirectories: true)
    assertTrue((try? ProContainerArchive.dataRoot(inExtracted: foreign)) == nil, "Unrelated archive is rejected")
    let backup = dir.appendingPathComponent("backup")
    try! fm.createDirectory(at: backup.appendingPathComponent("Library"), withIntermediateDirectories: true)
    assertTrue((try? ProContainerArchive.dataRoot(inExtracted: backup))?.path == backup.path, "Sandbox archive is accepted")
    let nested = dir.appendingPathComponent("nested")
    try! fm.createDirectory(at: nested.appendingPathComponent("Data/Documents"), withIntermediateDirectories: true)
    assertTrue((try? ProContainerArchive.dataRoot(inExtracted: nested))?.lastPathComponent == "Data", "Archive with a Data folder is accepted")
}

func testSourceURLAndRepoMerge() {
    print("==> Test 1b: Source URL Normalize & Repo Merge")
    assertTrue(ProSourceURL.normalize("  cdn.example.com/apps.json ") == "https://cdn.example.com/apps.json", "Bare host gets https:// prefix")
    assertTrue(ProSourceURL.normalize("https://cdn.example.com/apps.json") == "https://cdn.example.com/apps.json", "Valid https URL stays intact")
    assertTrue(ProSourceURL.normalize("not a url") == nil, "Invalid source URL is rejected")
    assertTrue(ProSourceURL.looksLikePackageLink("https://cdn.example.com/app.ipa"), "IPA direct link is detected")
    assertTrue(!ProSourceURL.looksLikePackageLink("https://cdn.example.com/apps.json"), "JSON repo is not treated as package link")

    let existing = [ProCustomRepo(id: "a", name: "A", url: "https://a.example/repo.json")]
    let incoming = [
        ProCustomRepo(id: "dup", name: "Dup", url: "https://a.example/repo.json"),
        ProCustomRepo(id: "b", name: "B", url: "https://b.example/repo.json")
    ]
    let merged = ProRepoListCodec.merge(existing: existing, incoming: incoming)
    assertTrue(merged.count == 2, "Merge skips duplicate source URLs")
    assertTrue(merged.contains(where: { $0.id == "b" }), "Merge keeps newly imported source")
}

func testClonePlistAndEntitlementsIsolation() {
    print("==> Test 2: Clone Info.plist & Entitlements Isolation")
    let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("pcpro_test_\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmpDir) }

    // Info.plist rewrite check
    let infoURL = tmpDir.appendingPathComponent("Info.plist")
    let origPlist: [String: Any] = [
        "CFBundleIdentifier": "com.tencent.xin",
        "CFBundleDisplayName": "微信",
        "CFBundleName": "WeChat"
    ]
    let plistData = try! PropertyListSerialization.data(fromPropertyList: origPlist, format: .xml, options: 0)
    try! plistData.write(to: infoURL)

    try! ProBundleRewriter.rewriteInfoPlist(at: infoURL, cloneBundleID: "com.tencent.xin.pcclone.2", displayName: "微信 #2")

    let verified = try! PropertyListSerialization.propertyList(from: Data(contentsOf: infoURL), format: nil) as! [String: Any]
    assertTrue((verified["CFBundleIdentifier"] as? String) == "com.tencent.xin.pcclone.2", "Info.plist BundleID rewritten to .pcclone.2")
    assertTrue((verified["CFBundleDisplayName"] as? String) == "微信 #2", "Info.plist DisplayName badged")

    // Entitlements isolation check
    let suffix = ".pcclone.2"
    let origEnts: [String: Any] = [
        "com.apple.security.application-groups": ["group.com.tencent.xin"],
        "keychain-access-groups": ["TEAMID.com.tencent.xin"],
        "application-identifier": "TEAMID.com.tencent.xin"
    ]
    let updated = ProBundleRewriter.rewriteEntitlements(origEnts, cloneSuffix: suffix)
    let twice = ProBundleRewriter.rewriteEntitlements(updated, cloneSuffix: suffix)
    assertTrue(NSDictionary(dictionary: twice).isEqual(to: updated), "Rewriting twice does not add the suffix again")
    let newAppGroups = updated["com.apple.security.application-groups"] as? [String] ?? []
    let newKeychain = updated["keychain-access-groups"] as? [String] ?? []
    assertTrue(newAppGroups == ["group.com.tencent.xin.pcclone.2"], "App Group isolated with .pcclone.2")
    assertTrue(newKeychain == ["TEAMID.com.tencent.xin.pcclone.2"], "Keychain Access Group isolated with .pcclone.2")
    assertTrue((updated["application-identifier"] as? String) == "TEAMID.com.tencent.xin.pcclone.2", "application-identifier isolated")
}

func testNestedZipAndIPAExtraction() {
    print("==> Test 3: Nested ZIP -> IPA Archive Extraction")
    let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("pcpro_zip_\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmpDir) }

    // Create a mock valid IPA (Payload/Mock.app/Info.plist)
    let payloadApp = tmpDir.appendingPathComponent("ipa_src/Payload/Mock.app", isDirectory: true)
    try! FileManager.default.createDirectory(at: payloadApp, withIntermediateDirectories: true)
    func writePlist(_ bundleID: String, to url: URL) {
        let data = try! PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": bundleID], format: .binary, options: 0)
        try! data.write(to: url)
    }
    writePlist("com.example.mock", to: payloadApp.appendingPathComponent("Info.plist"))
    // Nested Watch app: must not be mistaken for the main app
    let watchApp = payloadApp.appendingPathComponent("Watch/A.app", isDirectory: true)
    try! FileManager.default.createDirectory(at: watchApp, withIntermediateDirectories: true)
    writePlist("com.example.mock.watch", to: watchApp.appendingPathComponent("Info.plist"))

    let mockIPA = tmpDir.appendingPathComponent("MockApp.ipa")
    let proc1 = Process()
    proc1.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
    proc1.arguments = ["-ck", tmpDir.appendingPathComponent("ipa_src").path, mockIPA.path]
    try! proc1.run()
    proc1.waitUntilExit()
    assertTrue(proc1.terminationStatus == 0 && FileManager.default.fileExists(atPath: mockIPA.path), "Created mock .ipa")

    // Wrap mock IPA inside an outer .zip (simulating netdisk/site wrapper)
    let outerSrc = tmpDir.appendingPathComponent("outer_src", isDirectory: true)
    try! FileManager.default.createDirectory(at: outerSrc, withIntermediateDirectories: true)
    try! FileManager.default.copyItem(at: mockIPA, to: outerSrc.appendingPathComponent("MockApp.ipa"))
    let outerZip = tmpDir.appendingPathComponent("wrapper.zip")
    let proc2 = Process()
    proc2.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
    proc2.arguments = ["-ck", outerSrc.path, outerZip.path]
    try! proc2.run()
    proc2.waitUntilExit()

    assertTrue(ProArchiveExtractor.bundleIdentifier(inIPA: mockIPA) == "com.example.mock", "Main bundle ID read from the IPA")

    let workDir = tmpDir.appendingPathComponent("work", isDirectory: true)
    try! FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)

    let plainDownload = workDir.appendingPathComponent("plain_1.0.download")
    try! FileManager.default.copyItem(at: mockIPA, to: plainDownload)
    let plain = try? ProArchiveExtractor.extractIPAIfNeeded(from: plainDownload, workDir: workDir)
    assertTrue(plain?.lastPathComponent == "plain_1.0.ipa", "Plain IPA is recognised and renamed")

    let wrappedDownload = workDir.appendingPathComponent("wrapped_1.0.download")
    try! FileManager.default.moveItem(at: outerZip, to: wrappedDownload)
    let recovered = try? ProArchiveExtractor.extractIPAIfNeeded(from: wrappedDownload, workDir: workDir)
    assertTrue(recovered?.lastPathComponent == "wrapped_1.0.ipa", "Embedded .ipa recovered and named after the download")
    assertTrue(recovered.flatMap(ProArchiveExtractor.bundleIdentifier(inIPA:)) == "com.example.mock", "Recovered .ipa is intact")

    let html = workDir.appendingPathComponent("page.download")
    try! "<html></html>".write(to: html, atomically: true, encoding: .utf8)
    assertTrue((try? ProArchiveExtractor.extractIPAIfNeeded(from: html, workDir: workDir)) == nil, "HTML page is rejected")
    let left = Set((try? FileManager.default.contentsOfDirectory(atPath: workDir.path)) ?? [])
    assertTrue(left == ["plain_1.0.ipa", "wrapped_1.0.ipa", "page.download"], "No temporary files left behind")
}

func testDownloadQueuePersistence() {
    print("==> Test 5: Download Queue Persistence & Package Cleanup")
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent("pcpro_queue_\(UUID().uuidString)", isDirectory: true)
    try! fm.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: dir) }
    func file(_ name: String) -> URL {
        let url = dir.appendingPathComponent(name)
        try! Data("x".utf8).write(to: url)
        return url
    }
    let now = Date()
    func record(_ id: String, _ status: ProDownloadStatus, ipa: URL? = nil, age: TimeInterval = 0, autoInstall: Bool = true) -> ProDownloadRecord {
        let link = URL(string: "https://example.com/\(id).ipa")!
        return ProDownloadRecord(
            id: id,
            appItem: ProStoreAppItem(bundleID: "com.\(id)", name: id, version: "1.0",
                                     downloadSpec: .direct(url: link, headers: [:]), sourceID: "s", sourceName: "S"),
            status: status, totalBytes: 10, completedBytes: 4, errorMessage: nil, localIPAPath: ipa,
            resolvedURL: link, resolvedHeaders: ["Cookie": "a=b"], resumeData: Data([1, 2, 3]),
            autoInstall: autoInstall, isUpgrade: true, syncClonesOnUpgrade: true,
            finishedAt: now.addingTimeInterval(-age)
        )
    }
    let day: TimeInterval = 24 * 3600
    let store = dir.appendingPathComponent("queue.json")
    try! ProDownloadStore.save([
        record("running", .downloading),
        record("installing", .installing, ipa: file("installing.ipa")),
        record("failed", .failed),
        record("recent", .completed, ipa: file("recent.ipa"), age: day),
        record("old", .completed, ipa: file("old.ipa"), age: 8 * day),
        record("manual", .completed, ipa: file("manual.ipa"), age: 8 * day, autoInstall: false),
        record("missing", .completed, ipa: dir.appendingPathComponent("missing.ipa"))
    ], to: store)
    let mode = (try? fm.attributesOfItem(atPath: store.path))?[.posixPermissions] as? Int
    assertTrue(mode == 0o600, "Queue file is readable by the user only")

    let (kept, expired) = ProDownloadStore.restore(ProDownloadStore.load(from: store), now: now)
    assertTrue(kept.map(\.id) == ["running", "installing", "failed", "recent", "manual"], "Queue restored in order")
    assertTrue(kept[0].status == .paused && kept[1].status == .paused, "Interrupted tasks come back paused")
    assertTrue(kept[0].resumeData == Data([1, 2, 3]) && kept[0].resolvedHeaders["Cookie"] == "a=b", "Resume data and headers survive")
    assertTrue(expired.map(\.id) == ["old", "missing"], "Expired and missing packages are dropped")

    let shared = file("shared.ipa")
    ProDownloadStore.deletePackage(shared, in: dir, stillUsed: [shared])
    assertTrue(fm.fileExists(atPath: shared.path), "Package used by another task is kept")
    ProDownloadStore.deletePackage(shared, in: dir, stillUsed: [nil])
    assertTrue(!fm.fileExists(atPath: shared.path), "Unused package is deleted")
    let outside = file("outside.ipa")
    ProDownloadStore.deletePackage(outside, in: dir.appendingPathComponent("Downloads"), stillUsed: [])
    assertTrue(fm.fileExists(atPath: outside.path), "Files outside the download folder are never deleted")
}

func testAppDataMatching() {
    print("==> Test 6: App Data Matching")
    let id = "com.tencent.xin"
    assertTrue(ProAppDataMatcher.belongs(id, to: id), "Own container matches")
    assertTrue(ProAppDataMatcher.belongs("\(id).savedState", to: id), "Own saved state matches")
    assertTrue(!ProAppDataMatcher.belongs("\(id).pcclone.2", to: id), "Clone container is not touched")
    assertTrue(!ProAppDataMatcher.belongs("com.tencent.xinyue", to: id), "Similar bundle ID is not touched")
}

func testEncryptedPackageDetection() {
    print("==> Test 7: Encrypted Package Detection")
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent("pcpro_macho_\(UUID().uuidString)", isDirectory: true)
    defer { try? fm.removeItem(at: dir) }
    func little(_ values: [UInt32]) -> Data { values.reduce(into: Data()) { data, value in withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } } }
    func big(_ values: [UInt32]) -> Data { values.reduce(into: Data()) { data, value in withUnsafeBytes(of: value.bigEndian) { data.append(contentsOf: $0) } } }
    // 64-bit header, one unrelated command, LC_ENCRYPTION_INFO_64, then a body that need not be read
    func machO(cryptID: UInt32) -> Data {
        little([0xfeed_facf, 0x0100_000c, 0, 2, 2, 40, 0, 0]) + little([0x1b, 16, 0, 0])
            + little([0x2c, 24, 0x4000, 0x4000, cryptID, 0]) + Data(repeating: 7, count: 300_000)
    }
    func fat(_ slice: Data) -> Data {
        var data = big([0xcafe_babe, 2, 12, 9, 4096, 100, 0, 0x0100_000c, 0, 100_000, UInt32(slice.count), 0])
        data.append(Data(count: 100_000 - data.count))
        return data + slice
    }
    func flag(_ data: Data) -> Bool? { ProMachOHeader.isEncrypted { $0 <= data.count ? data : nil } }
    assertTrue(flag(machO(cryptID: 1)) == true, "cryptid 1 is encrypted")
    assertTrue(flag(machO(cryptID: 0)) == false, "cryptid 0 is not encrypted")
    assertTrue(flag(fat(machO(cryptID: 1))) == true, "arm64 slice of a universal binary is checked")
    assertTrue(flag(Data("not a binary at all".utf8)) == nil, "Other files are not judged")
    assertTrue(flag(Data(machO(cryptID: 1).prefix(50))) == nil, "Truncated header is not judged")

    func makeIPA(_ name: String, main: Data, framework: Data) -> URL {
        let root = dir.appendingPathComponent(name, isDirectory: true)
        let app = root.appendingPathComponent("Payload/My [App].app", isDirectory: true)
        let kit = app.appendingPathComponent("Frameworks/Kit.framework", isDirectory: true)
        try! fm.createDirectory(at: kit, withIntermediateDirectories: true)
        let plist = try! PropertyListSerialization.data(fromPropertyList: ["CFBundleExecutable": "My App"], format: .binary, options: 0)
        try! plist.write(to: app.appendingPathComponent("Info.plist"))
        try! main.write(to: app.appendingPathComponent("My App"))
        try! framework.write(to: kit.appendingPathComponent("Kit"))
        let ipa = dir.appendingPathComponent("\(name).ipa")
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        proc.arguments = ["-ck", root.path, ipa.path]
        try! proc.run()
        proc.waitUntilExit()
        return ipa
    }
    let plain = machO(cryptID: 0), locked = machO(cryptID: 1)
    assertTrue(!ProIPAInspector.isEncrypted(ipa: makeIPA("plain", main: plain, framework: plain)), "Decrypted IPA passes")
    assertTrue(ProIPAInspector.isEncrypted(ipa: makeIPA("main", main: locked, framework: plain)), "Encrypted main binary is found")
    assertTrue(ProIPAInspector.isEncrypted(ipa: makeIPA("kit", main: plain, framework: locked)), "Encrypted framework is found")
}

func testAppStoreCatalog() {
    print("==> Test 8: App Store Catalog")
    func query(_ input: String) -> String { ProAppStoreCatalog.endpoint(for: input, region: "jp")?.absoluteString ?? "nil" }
    assertTrue(query("微信 A&B").hasPrefix("https://itunes.apple.com/search?term=%E5%BE%AE%E4%BF%A1%20A%26B&country=jp"), "Name is searched and encoded")
    assertTrue(query("414478124").contains("/lookup?id=414478124&"), "App ID is looked up")
    assertTrue(query("com.tencent.xin").contains("/lookup?bundleId=com.tencent.xin&"), "Bundle ID is looked up")
    assertTrue(query("https://apps.apple.com/cn/app/wechat/id414478124?uo=4").contains("/lookup?id=414478124&"), "Store link is looked up")
    assertTrue(query("https://apps.apple.com/cn/developer/wechat") == "nil", "Link without an app is rejected")
    let json = """
    {"results":[{"wrapperType":"artist"},{"trackId":1,"bundleId":"a.b.c","trackName":"A","minimumOsVersion":"15.0",
    "fileSizeBytes":"1024","genres":["社交"],"primaryGenreName":"Social Networking","currentVersionReleaseDate":"2026-12-03T09:49:27Z",
    "screenshotUrls":["https://x.com/1.png","https://x.com/1.png"],"ipadScreenshotUrls":["https://x.com/2.png"]}]}
    """
    let listings = (try? ProAppStoreCatalog.parse(Data(json.utf8))) ?? []
    assertTrue(listings.count == 1 && listings[0].bundleId == "a.b.c", "Unusable entries are skipped")
    assertTrue(listings.first?.screenshots.count == 2, "Duplicate screenshots are removed")
    assertTrue(listings.first?.category == "社交" && listings.first?.sizeBytes == 1024 && listings.first?.releaseDate != nil, "Details are parsed")
}

func testBuiltAppBundleStructure() {
    print("==> Test 4: Built PlayCover.app & PlayTools.framework Integrity")
    guard let appPath = ProcessInfo.processInfo.environment["TEST_APP_PATH"] else {
        assertTrue(false, "TEST_APP_PATH is not set")
        return
    }
    let fm = FileManager.default
    assertTrue(fm.fileExists(atPath: "\(appPath)/Contents/MacOS/PlayCover"), "PlayCover executable exists")
    assertTrue(fm.fileExists(atPath: "\(appPath)/Contents/Frameworks/PlayTools.framework/PlayTools"), "Embedded PlayTools binary exists")
    assertTrue(fm.fileExists(atPath: "\(appPath)/Contents/Frameworks/PlayTools.framework/PlugIns/AKInterface.bundle"), "Embedded AKInterface.bundle exists")
}

@main
struct TestRunner {
    static func main() {
        testSemVerAndAggregation()
        testVersionEdgeCases()
        testStableHelpers()
        testSourceURLAndRepoMerge()
        testFileSwapAndArchiveValidation()
        testClonePlistAndEntitlementsIsolation()
        testNestedZipAndIPAExtraction()
        testDownloadQueuePersistence()
        testAppDataMatching()
        testEncryptedPackageDetection()
        testAppStoreCatalog()
        testBuiltAppBundleStructure()
        print("\n=== Summary: \(passed) passed, \(failed) failed ===")
        if failed > 0 { exit(1) }
    }
}
