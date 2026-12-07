import XCTest
@testable import MyNoteKit

final class BackupTests: XCTestCase {

    func testDecodeAndroidBackupFixture() throws {
        let file = try Backup.decode(try fixtureText("android-backup-v2.json"))
        XCTAssertEqual(file.version, 2)
        XCTAssertEqual(file.data.notes.count, 2)
        XCTAssertEqual(file.counts.notes, 2)
        XCTAssertEqual(file.counts.categories, 1)
        XCTAssertEqual(file.counts.revisions, 1)
        XCTAssertEqual(file.counts.settings, 17)
    }

    func testDecodeSanitizesNoteHtml() throws {
        let text = """
        {"app":"Catatan Premium","version":2,"data":{"notes":[{"id":"n","content":"<script>x</script><p onclick=\\"y\\">Halo</p>"}],"categories":[],"settings":[]}}
        """
        let file = try Backup.decode(text)
        XCTAssertFalse(file.data.notes[0].content.contains("<script"))
        XCTAssertFalse(file.data.notes[0].content.contains("onclick"))
        XCTAssertTrue(file.data.notes[0].content.contains("Halo"))
    }

    func testDecodeRejectsWrongApp() {
        XCTAssertThrowsError(try Backup.decode("{\"app\":\"Lain\",\"version\":2,\"data\":{}}"))
    }

    func testDecodeRejectsMissingVersion() {
        let text = "{\"app\":\"Catatan Premium\",\"data\":{\"notes\":[],\"categories\":[],\"settings\":[]}}"
        XCTAssertThrowsError(try Backup.decode(text))
    }

    func testDecodeRejectsBrokenJson() {
        XCTAssertThrowsError(try Backup.decode("not json"))
    }

    func testDecodeRejectsNotesWithoutId() {
        let text = """
        {"app":"Catatan Premium","version":2,"data":{"notes":[{"id":""}],"categories":[],"settings":[]}}
        """
        XCTAssertThrowsError(try Backup.decode(text))
    }

    func testSummarize() throws {
        let file = try Backup.decode(try fixtureText("android-backup-v2.json"))
        let summary = Backup.summarize(file)
        XCTAssertEqual(summary.total, 2)
        XCTAssertEqual(summary.active, 1)
        XCTAssertEqual(summary.trash, 1)
        XCTAssertEqual(summary.favorites, 1)
        XCTAssertEqual(summary.pinned, 1)
        XCTAssertEqual(summary.withImages, 1)
        XCTAssertEqual(summary.categories, 1)
        XCTAssertEqual(summary.revisions, 1)
        XCTAssertEqual(summary.settings, 17)
    }

    func testToStoreMergeKeepsExistingNotes() throws {
        let file = try Backup.decode(try fixtureText("android-backup-v2.json"))
        let existing = Store(notes: [Note(id: "keep", title: "Lokal")],
                             categories: [], revisions: [],
                             settings: AppSettings(), tombstones: [])
        let merged = Backup.toStore(file, mode: "merge", existing: existing)
        XCTAssertTrue(merged.notes.contains { $0.id == "keep" })
        XCTAssertTrue(merged.notes.contains { $0.id == "n1" })
        XCTAssertEqual(merged.settings.theme, "dark")
        XCTAssertEqual(merged.settings.viewMode, "grid")
        XCTAssertEqual(merged.settings.fontSize, 19)
        XCTAssertEqual(merged.settings.recentSearches, ["susu", "#rutin"])
    }

    func testToStoreReplaceCreatesTombstonesForRemovedItems() throws {
        let file = try Backup.decode(try fixtureText("android-backup-v2.json"))
        let existing = Store(notes: [Note(id: "gone")],
                             categories: [Category(id: "gone-cat")], revisions: [Revision(id: "gone-rev", noteId: "gone")],
                             settings: AppSettings(), tombstones: [])
        let replaced = Backup.toStore(file, mode: "replace", existing: existing)
        XCTAssertFalse(replaced.notes.contains { $0.id == "gone" })
        XCTAssertTrue(replaced.tombstones.contains { $0.id == "gone" && $0.kind == "note" })
        XCTAssertTrue(replaced.tombstones.contains { $0.id == "gone-cat" && $0.kind == "category" })
        XCTAssertTrue(replaced.tombstones.contains { $0.id == "gone-rev" && $0.kind == "revision" })
    }

    func testImportNormalizesTagsAndMediaType() throws {
        let text = """
        {"app":"Catatan Premium","version":2,"data":{"notes":[{"id":"n","content":"<p>x</p>","tags":["#A","a","b"],"paper":"weird","font":"comic"}],"categories":[],"settings":[]}}
        """
        let file = try Backup.decode(text)
        let store = Backup.toStore(file, mode: "merge", existing: Store())
        let note = store.notes[0]
        XCTAssertEqual(note.tags, ["a", "b"])
        XCTAssertEqual(note.paper, "blank")
        XCTAssertNil(note.font)
        XCTAssertEqual(note.plainText, "x")
    }

    func testBuildAndEncodeRoundTrip() throws {
        let store = Store(notes: [Note(id: "n", title: "T", content: "<p>x</p>", plainText: "x", wordCount: 1)],
                          categories: [Category(id: "c")],
                          revisions: [Revision(id: "r", noteId: "n")],
                          settings: AppSettings(), tombstones: [])
        let encoded = try Backup.encode(Backup.build(store))
        let decoded = try Backup.decode(encoded)
        XCTAssertEqual(decoded.data.notes.count, 1)
        XCTAssertEqual(decoded.data.categories.count, 1)
        XCTAssertEqual(decoded.data.revisions.count, 1)
        XCTAssertEqual(decoded.data.settings.count, 17)
        XCTAssertEqual(decoded.app, "Catatan Premium")
    }

    func testMarkdownExport() throws {
        let file = try Backup.decode(try fixtureText("android-backup-v2.json"))
        let md = Backup.toMarkdown(file.data.notes, file.data.categories)
        XCTAssertTrue(md.contains("# Belanja mingguan"))
        XCTAssertTrue(md.contains("Folder: Belanja"))
        XCTAssertTrue(md.contains("#belanja"))
        XCTAssertTrue(md.contains("- [x] Beli susu"))
        XCTAssertTrue(md.contains("- [ ] Roti"))
        XCTAssertTrue(md.contains("---"))
    }

    func testHtmlToMarkdown() {
        let md = Backup.htmlToMarkdown("<h2>Judul</h2><p><strong>tebal</strong> dan <em>miring</em></p><ul><li>satu</li></ul>")
        XCTAssertTrue(md.contains("## Judul"))
        XCTAssertTrue(md.contains("**tebal**"))
        XCTAssertTrue(md.contains("*miring*"))
        XCTAssertTrue(md.contains("- satu"))
    }

    func testFileNameFormat() {
        XCTAssertTrue(Backup.fileName().hasPrefix("catatan-backup-"))
        XCTAssertTrue(Backup.fileName().hasSuffix(".json"))
        XCTAssertTrue(Backup.markdownFileName().hasSuffix(".md"))
    }
}
