import XCTest
@testable import MyNoteKit

final class MediaStoreTests: XCTestCase {

    private var dir: URL!
    private var media: MediaStore!

    override func setUpWithError() throws {
        dir = try makeTempDir()
        media = MediaStore()
        media.configure(base: dir, scopeDirName: "media")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func testSaveDataUrlCreatesFileAndPointer() {
        let pointer = media.save(tinyPNGDataUrl())
        XCTAssertTrue(pointer.hasPrefix(MediaStore.prefix))
        let file = media.fileFor(pointer)
        XCTAssertNotNil(file)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file!.path))
        XCTAssertTrue(file!.lastPathComponent.hasSuffix(".png"))
    }

    func testExportContentTurnsPointerBackIntoDataUrl() {
        let pointer = media.save(tinyPNGDataUrl())
        let html = "<p>x</p><img src=\"\(pointer)\">"
        let exported = media.exportContent(html)
        XCTAssertTrue(exported.contains("data:image/png;base64,"))
        XCTAssertFalse(exported.contains(MediaStore.prefix))
    }

    func testImportContentTurnsDataUrlIntoPointer() {
        let imported = media.importContent("<img src=\"\(tinyPNGDataUrl())\">")
        XCTAssertTrue(imported.contains(MediaStore.prefix))
        XCTAssertFalse(imported.contains("data:image"))
    }

    func testPruneRemovesUnreferencedFiles() {
        let used = media.save(tinyPNGDataUrl())
        let unused = media.save(tinyPNGDataUrl())
        XCTAssertNotEqual(used, unused)
        media.prune(notes: [Note(id: "n", content: "<img src=\"\(used)\">")])
        XCTAssertNotNil(media.fileFor(used))
        XCTAssertNil(media.fileFor(unused))
    }

    func testRejectsUnsafeFileNames() {
        XCTAssertNil(media.fileNamed("../secret"))
        XCTAssertNil(media.fileFor(MediaStore.prefix + "../secret"))
    }

    func testCopyAllFromOtherScope() {
        let pointer = media.save(tinyPNGDataUrl())
        let name = String(pointer.dropFirst(MediaStore.prefix.count))
        media.configure(base: dir, scopeDirName: "media-uid")
        media.copyAllFrom("media")
        XCTAssertNotNil(media.fileNamed(name))
    }
}

final class SyncMergeTests: XCTestCase {

    private struct Item: Equatable {
        var id: String
        var time: Int64
    }

    func testRemoteWinsOnEqualTimestamp() {
        let local = [Item(id: "a", time: 5)]
        let remote = [Item(id: "a", time: 5)]
        let merged = SyncMerge.mergeById(local: local, remote: remote, id: { $0.id }, time: { $0.time })
        XCTAssertEqual(merged, remote)
    }

    func testLocalWinsWhenNewer() {
        let local = [Item(id: "a", time: 9)]
        let remote = [Item(id: "a", time: 5)]
        let merged = SyncMerge.mergeById(local: local, remote: remote, id: { $0.id }, time: { $0.time })
        XCTAssertEqual(merged, local)
    }

    func testRemoteWinsWhenNewer() {
        let local = [Item(id: "a", time: 1)]
        let remote = [Item(id: "a", time: 5)]
        let merged = SyncMerge.mergeById(local: local, remote: remote, id: { $0.id }, time: { $0.time })
        XCTAssertEqual(merged, remote)
    }

    func testUnionKeepsRemoteOrderThenLocalOnly() {
        let local = [Item(id: "b", time: 1), Item(id: "localOnly", time: 1)]
        let remote = [Item(id: "a", time: 1), Item(id: "b", time: 2)]
        let merged = SyncMerge.mergeById(local: local, remote: remote, id: { $0.id }, time: { $0.time })
        XCTAssertEqual(merged.map { $0.id }, ["a", "b", "localOnly"])
        XCTAssertEqual(merged[1].time, 2)
    }

    func testDropTombstoned() {
        let map = ["a": 1, "b": 2]
        let tombstones = [Tombstone(id: "a", kind: "note")]
        XCTAssertEqual(SyncMerge.dropTombstoned(map, tombstones: tombstones, kind: "note"), ["b": 2])
        XCTAssertEqual(SyncMerge.dropTombstoned(map, tombstones: tombstones, kind: "category"), map)
    }

    func testMergeSettings() {
        var local = AppSettings(); local.theme = "light"; local.settingsUpdatedAt = 10
        var remote = AppSettings(); remote.theme = "dark"; remote.settingsUpdatedAt = 20
        XCTAssertEqual(SyncMerge.mergeSettings(local: local, remote: remote).theme, "dark")
        remote.settingsUpdatedAt = 5
        XCTAssertEqual(SyncMerge.mergeSettings(local: local, remote: remote).theme, "light")
        XCTAssertEqual(SyncMerge.mergeSettings(local: local, remote: nil).theme, "light")
    }
}

final class FormattersTests: XCTestCase {

    func testTrashDaysLeft() {
        XCTAssertEqual(trashDaysLeft(nil), 30)
        XCTAssertEqual(trashDaysLeft(nowMs() - 5 * DAY_MS), 25)
        XCTAssertEqual(trashDaysLeft(nowMs() - 100 * DAY_MS), 0)
    }

    func testFormatDuration() {
        XCTAssertEqual(formatDuration(0), "00:00")
        XCTAssertEqual(formatDuration(65), "01:05")
        XCTAssertEqual(formatDuration(600), "10:00")
    }

    func testHexHelpers() {
        XCTAssertEqual(hexToRgb("#5b7cfa").0, 91)
        XCTAssertEqual(hexToRgb("zz").0, 99) // fallback
        XCTAssertEqual(contrastColor("#ffffff"), "#111827")
        XCTAssertEqual(contrastColor("#000000"), "#ffffff")
        XCTAssertEqual(darkenHex("#646464", percent: 10), "#5a5a5a")
    }

    func testSanitizeFilename() {
        XCTAssertEqual(sanitizeFilename("a/b:c*d"), "a-b-c-d")
        XCTAssertEqual(sanitizeFilename("   "), "catatan")
    }
}
