import XCTest
@testable import PulseBarCore

final class JunkCleanerSafetyTests: XCTestCase {
    private var sandboxHome: URL!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        sandboxHome = fm.temporaryDirectory.appendingPathComponent("pulsebar_cleaner_test_\(UUID().uuidString)")
        try fm.createDirectory(at: sandboxHome, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let sandboxHome {
            try? fm.removeItem(at: sandboxHome)
        }
    }

    @discardableResult
    private func createFile(_ relativePath: String, byteCount: Int) throws -> URL {
        let url = sandboxHome.appendingPathComponent(relativePath)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = Data(repeating: 0xAB, count: byteCount)
        try data.write(to: url)
        return url
    }

    func testZeroDoubleCountingAndProtectedPathsSkipped() throws {
        // Protected system & sensitive developer directories that MUST NEVER be touched
        let safariProtected = try createFile("Library/Caches/com.apple.Safari/Cache.db", byteCount: 8_192)
        let cloudKitProtected = try createFile("Library/Caches/CloudKit/state.db", byteCount: 8_192)
        let pulseBarProtected = try createFile("Library/Caches/com.pulsebar.app/self.dat", byteCount: 4_096)
        let xcodeArchive = try createFile("Library/Developer/Xcode/Archives/2026-12-28/Release.xcarchive/app.dSYM", byteCount: 16_384)
        let hfModel = try createFile(".cache/huggingface/hub/model.safetensors", byteCount: 32_768)
        let pulseBarLog = try createFile("Library/Logs/PulseBar/report.txt", byteCount: 4_096)

        // Legitimate cleanable caches across distinct developer & system categories
        try createFile("Library/Caches/com.thirdparty.App/blob.bin", byteCount: 12_288)          // userCaches
        try createFile("Library/Caches/Homebrew/downloads/pkg.bottle.tar.gz", byteCount: 20_480) // systemsDev
        try createFile("Library/Caches/Google/Chrome/Default/Cache/f_001", byteCount: 16_384)    // browserCaches
        try createFile("Library/Caches/Google/AndroidStudio2025.1/index.dat", byteCount: 24_576) // androidJvmDev
        try createFile("Library/Developer/Xcode/DerivedData/OldApp/build.o", byteCount: 40_960)  // xcodeBuild
        try createFile("Library/Developer/Xcode/iOS DeviceSupport/17.4/Symbols", byteCount: 32_768) // xcodeDeviceSupport
        try createFile(".bun/install/cache/pkg.tgz", byteCount: 28_672)                          // frontendDev
        try createFile("Library/Application Support/Cursor/CachedData/code.jsc", byteCount: 16_384) // ideCaches
        try createFile("Library/Logs/SomeApp/crash.log", byteCount: 8_192)                       // userLogs
        try createFile(".Trash/deleted_video.mov", byteCount: 12_288)                            // trash

        let defs = JunkCleanerManager.categoryDefinitions(homeDirectory: sandboxHome.path)
        var resultsByID: [JunkCategoryID: CategoryScanOutput] = [:]
        var allRemovablePaths: [String] = []

        for def in defs {
            let output = JunkCleanerManager.scanCategory(def)
            resultsByID[def.id] = output
            allRemovablePaths.append(contentsOf: output.removablePaths)
        }

        // Verify zero duplicate paths across all 10 categories
        XCTAssertEqual(allRemovablePaths.count, Set(allRemovablePaths).count, "Duplicate removable path found across categories!")

        // Verify each category found its exact item
        XCTAssertEqual(resultsByID[.userCaches]?.itemCount, 1)
        XCTAssertEqual(resultsByID[.systemsDev]?.itemCount, 1)
        XCTAssertEqual(resultsByID[.browserCaches]?.itemCount, 1)
        XCTAssertEqual(resultsByID[.androidJvmDev]?.itemCount, 1)
        XCTAssertEqual(resultsByID[.xcodeBuild]?.itemCount, 1)
        XCTAssertEqual(resultsByID[.xcodeDeviceSupport]?.itemCount, 1)
        XCTAssertEqual(resultsByID[.frontendDev]?.itemCount, 1)
        XCTAssertEqual(resultsByID[.ideCaches]?.itemCount, 1)
        XCTAssertEqual(resultsByID[.userLogs]?.itemCount, 1)
        XCTAssertEqual(resultsByID[.trash]?.itemCount, 1)

        // Verify caution flags: only DeviceSupport and Trash are opt-in caution items
        let cautionIDs = Set(defs.filter(\.isCaution).map(\.id))
        XCTAssertEqual(cautionIDs, [.xcodeDeviceSupport, .trash])

        // Clean all scanned paths and verify protected files remain 100% intact
        let allowedRoots = JunkCleanerManager.allowedDeletionRoots(homeDirectory: sandboxHome.path)
        let cleanResult = JunkCleanerManager.cleanPaths(allRemovablePaths, allowedRoots: allowedRoots)
        XCTAssertGreaterThan(cleanResult.freedBytes, 0)
        XCTAssertEqual(cleanResult.skippedCount, 0)

        XCTAssertTrue(fm.fileExists(atPath: safariProtected.path))
        XCTAssertTrue(fm.fileExists(atPath: cloudKitProtected.path))
        XCTAssertTrue(fm.fileExists(atPath: pulseBarProtected.path))
        XCTAssertTrue(fm.fileExists(atPath: xcodeArchive.path))
        XCTAssertTrue(fm.fileExists(atPath: hfModel.path))
        XCTAssertTrue(fm.fileExists(atPath: pulseBarLog.path))
    }

    func testSymlinkAttackAndWhitelistEscapeAreBlocked() throws {
        // Sensitive user document outside caches
        let secretDoc = try createFile("Documents/important_tax.pdf", byteCount: 16_384)
        let docsDir = sandboxHome.appendingPathComponent("Documents")
        let cachesDir = sandboxHome.appendingPathComponent("Library/Caches")
        try fm.createDirectory(at: cachesDir, withIntermediateDirectories: true)

        // Place a malicious symlink inside ~/Library/Caches pointing to ~/Documents
        let evilSymlink = cachesDir.appendingPathComponent("evil_link")
        try fm.createSymbolicLink(at: evilSymlink, withDestinationURL: docsDir)

        // 1. Scanner MUST ignore the symlink completely
        let defs = JunkCleanerManager.categoryDefinitions(homeDirectory: sandboxHome.path)
        let userCacheDef = try XCTUnwrap(defs.first { $0.id == .userCaches })
        let scanOut = JunkCleanerManager.scanCategory(userCacheDef)
        XCTAssertEqual(scanOut.itemCount, 0)
        XCTAssertTrue(scanOut.removablePaths.isEmpty)

        // 2. Cleaner MUST refuse to delete either the symlink or an unwhitelisted Documents path
        let allowedRoots = JunkCleanerManager.allowedDeletionRoots(homeDirectory: sandboxHome.path)
        let attackResult = JunkCleanerManager.cleanPaths(
            [evilSymlink.path, secretDoc.path, cachesDir.path],
            allowedRoots: allowedRoots
        )
        XCTAssertEqual(attackResult.freedBytes, 0)
        XCTAssertEqual(attackResult.removedCount, 0)
        XCTAssertEqual(attackResult.skippedCount, 3)
        XCTAssertTrue(fm.fileExists(atPath: secretDoc.path), "Protected user document was deleted!")
    }

    func testPrecisionSingleItemDeletionPreservesSiblings() throws {
        let oldProject = try createFile("Library/Developer/Xcode/DerivedData/OldApp/build.o", byteCount: 24_576)
        let activeProject = try createFile("Library/Developer/Xcode/DerivedData/ActiveApp/build.o", byteCount: 24_576)

        let defs = JunkCleanerManager.categoryDefinitions(homeDirectory: sandboxHome.path)
        let xcodeDef = try XCTUnwrap(defs.first { $0.id == .xcodeBuild })
        let scanOut = JunkCleanerManager.scanCategory(xcodeDef)
        XCTAssertEqual(scanOut.topItems.count, 2)

        let oldItem = try XCTUnwrap(scanOut.topItems.first { $0.name.contains("OldApp") })
        let allowedRoots = JunkCleanerManager.allowedDeletionRoots(homeDirectory: sandboxHome.path)
        let result = JunkCleanerManager.cleanPaths([oldItem.path], allowedRoots: allowedRoots)

        XCTAssertGreaterThan(result.freedBytes, 0)
        XCTAssertFalse(fm.fileExists(atPath: oldProject.path))
        XCTAssertTrue(fm.fileExists(atPath: activeProject.path), "Sibling DerivedData project should remain intact")
    }
}
