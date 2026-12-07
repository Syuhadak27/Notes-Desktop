import XCTest
@testable import MyNoteKit

final class RepoTests: XCTestCase {

    private var dir: URL!
    private var repo: Repository!

    override func setUpWithError() throws {
        dir = try makeTempDir()
        repo = Repository(baseURL: dir)
    }

    override func tearDownWithError() throws {
        repo?.flushNow()
        repo = nil
        try? FileManager.default.removeItem(at: dir)
    }

    func testCreateEditPersistAcrossReopen() {
        let note = repo.createNote(now: 1000)
        var edited = note
        edited.title = "Halo"
        edited.content = "<p>Isi</p>"
        edited.plainText = "Isi"
        edited.updatedAt = 2000
        repo.upsertNote(edited)
        repo.flushNow()

        let reopened = Repository(baseURL: dir)
        defer { reopened.flushNow() }
        XCTAssertEqual(reopened.note(note.id)?.title, "Halo")
        XCTAssertEqual(reopened.note(note.id)?.content, "<p>Isi</p>")
    }

    func testTrashRestoreDelete() {
        let note = repo.createNote(now: 1000)
        repo.setNoteFlags([note.id], now: 1500) { n in var c = n; c.isArchived = true; return c }
        repo.trashNotes([note.id], now: 2000)
        XCTAssertEqual(repo.note(note.id)?.isDeleted, true)
        XCTAssertEqual(repo.note(note.id)?.deletedAt, 2000)
        XCTAssertEqual(repo.note(note.id)?.isArchived, false)

        repo.restoreNotes([note.id], now: 3000)
        XCTAssertEqual(repo.note(note.id)?.isDeleted, false)
        XCTAssertNil(repo.note(note.id)?.deletedAt)

        repo.deleteNotesPermanently([note.id])
        XCTAssertNil(repo.note(note.id))
        XCTAssertTrue(repo.store.tombstones.contains { $0.id == note.id && $0.kind == "note" })
    }

    func testPurgeExpiredTrash() {
        let note = repo.createNote(now: 1000)
        repo.trashNotes([note.id], now: nowMs() - 40 * DAY_MS)
        let purged = repo.purgeExpiredTrash(now: nowMs())
        XCTAssertEqual(purged, 1)
        XCTAssertNil(repo.note(note.id))
    }

    func testPurgeDisabledKeepsTrash() {
        let note = repo.createNote(now: 1000)
        repo.updateSettings { s in var c = s; c.autoPurgeTrash = false; return c }
        repo.trashNotes([note.id], now: nowMs() - 40 * DAY_MS)
        XCTAssertEqual(repo.purgeExpiredTrash(now: nowMs()), 0)
        XCTAssertNotNil(repo.note(note.id))
    }

    func testEmptyTrash() {
        let a = repo.createNote(now: 1)
        let b = repo.createNote(now: 2)
        repo.trashNotes([a.id], now: 3)
        repo.emptyTrash()
        XCTAssertNil(repo.note(a.id))
        XCTAssertNotNil(repo.note(b.id))
    }

    func testDeleteCategoryKeepsNotes() {
        let cat = Category(id: "c1", name: "Folder")
        repo.upsertCategory(cat)
        let note = repo.createNote(categoryId: cat.id, now: 1)
        repo.deleteCategory(cat.id)
        XCTAssertNil(repo.note(note.id)?.categoryId)
        XCTAssertTrue(repo.store.categories.isEmpty)
        XCTAssertTrue(repo.store.tombstones.contains { $0.id == "c1" && $0.kind == "category" })
    }

    func testPruneRevisionsKeepsNewest() {
        let note = repo.createNote(now: 1)
        for i in 0..<30 {
            repo.addRevision(Revision(id: "r\(i)", noteId: note.id, createdAt: Int64(i)))
        }
        repo.pruneRevisions(note.id, keep: 24)
        let left = repo.revisionsFor(note.id)
        XCTAssertEqual(left.count, 24)
        XCTAssertEqual(left.first?.id, "r29")
        XCTAssertEqual(repo.store.tombstones.filter { $0.kind == "revision" }.count, 6)
    }

    func testDuplicateNote() {
        let note = repo.createNote(now: 1)
        var edited = note
        edited.title = "Asli"
        repo.upsertNote(edited)
        let copy = repo.duplicateNote(note.id, now: 5)
        XCTAssertNotNil(copy)
        XCTAssertEqual(copy?.title, "Asli (salinan)")
        XCTAssertNotEqual(copy?.id, note.id)
        XCTAssertEqual(repo.store.notes.count, 2)
    }

    func testSettingsUpdateTouchesTimestamp() {
        repo.updateSettings { s in var c = s; c.theme = "dark"; return c }
        XCTAssertEqual(repo.store.settings.theme, "dark")
        XCTAssertGreaterThan(repo.store.settings.settingsUpdatedAt, 0)
    }

    func testRecentSearchesDeduplicatedAndCapped() {
        for i in 0..<10 { repo.pushRecentSearch("term \(i)") }
        repo.pushRecentSearch("TERM 9")
        XCTAssertEqual(repo.store.settings.recentSearches.count, 8)
        XCTAssertEqual(repo.store.settings.recentSearches.first, "TERM 9")
        repo.clearRecentSearches()
        XCTAssertTrue(repo.store.settings.recentSearches.isEmpty)
    }

    func testMergeAllKeepsIncomingNewItems() {
        let local = repo.createNote(now: 1)
        let incoming = Store(notes: [Note(id: "incoming", updatedAt: 5)], categories: [],
                             revisions: [], settings: AppSettings(), tombstones: [])
        repo.mergeAll(incoming)
        XCTAssertEqual(repo.store.notes.count, 2)
        XCTAssertNotNil(repo.note(local.id))
        XCTAssertNotNil(repo.note("incoming"))
    }

    func testScopeSwitchSeparatesAccounts() {
        let localNote = repo.createNote(now: 1)
        repo.flushNow()
        repo.switchScope("uid-1")
        XCTAssertTrue(repo.store.notes.isEmpty)
        let accountNote = repo.createNote(now: 2)
        repo.flushNow()
        repo.switchScope("local")
        XCTAssertNotNil(repo.note(localNote.id))
        XCTAssertNil(repo.note(accountNote.id))
        repo.switchScope("uid-1")
        XCTAssertNotNil(repo.note(accountNote.id))
    }

    func testImportAndroidStoreFixture() throws {
        let data = try fixtureData("android-store.json")
        try repo.importAndroidStore(mainJSON: data)
        XCTAssertEqual(repo.store.notes.first?.id, "n1")
        XCTAssertEqual(repo.store.categories.first?.name, "Ponsel")
        XCTAssertEqual(repo.store.tombstones.first?.id, "gone-note")
        XCTAssertEqual(repo.store.settings.theme, "system")
    }

    func testClearEverything() {
        repo.createNote(now: 1)
        repo.upsertCategory(Category(id: "c"))
        repo.clearEverything()
        XCTAssertTrue(repo.store.notes.isEmpty)
        XCTAssertTrue(repo.store.categories.isEmpty)
    }

    func testStorageUsageReportsFiles() {
        repo.createNote(now: 1)
        repo.flushNow()
        let (used, _) = repo.storageUsage()
        XCTAssertGreaterThan(used, 0)
    }
}
