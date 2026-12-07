import XCTest
@testable import MyNoteKit

final class QueryTests: XCTestCase {

    private func sampleNotes() -> [Note] {
        [
            Note(id: "a", title: "Resep Ayam", content: "<p>ayam goreng #masak</p>",
                 plainText: "ayam goreng", categoryId: "c1", tags: ["masak"],
                 isPinned: true, createdAt: 100, updatedAt: 400),
            Note(id: "b", title: "Ide Proyek", content: "<p>ide baru</p><img src=\"x\">",
                 plainText: "ide baru", isFavorite: true, createdAt: 200, updatedAt: 300),
            Note(id: "c", title: "Arsip", content: "<p>lama</p>", plainText: "lama",
                 isArchived: true, createdAt: 300, updatedAt: 200),
            Note(id: "d", title: "Sampah", content: "<p>buang</p>", plainText: "buang",
                 isDeleted: true, deletedAt: 500, createdAt: 400, updatedAt: 100)
        ]
    }

    func testParseQueryOperators() {
        let q = Query.parse("\"ide proyek\" #Kuliah is:pinned has:image before:2026-01-02 after:2025-12-01 sisa")
        XCTAssertEqual(q.text, "ide proyek sisa")
        XCTAssertEqual(q.tags, ["kuliah"])
        XCTAssertEqual(q.isFilters, ["pinned"])
        XCTAssertEqual(q.hasFilters, ["image"])
        XCTAssertNotNil(q.before)
        XCTAssertNotNil(q.after)
        XCTAssertLessThan(q.after ?? 0, q.before ?? 0)
    }

    func testParseEmpty() {
        let q = Query.parse("   ")
        XCTAssertEqual(q, ParsedQuery())
    }

    func testBaseNotesPerView() {
        let notes = sampleNotes()
        XCTAssertEqual(Query.baseNotes(notes, view: "notes").map { $0.id }.sorted(), ["a", "b"])
        XCTAssertEqual(Query.baseNotes(notes, view: "favorites").map { $0.id }, ["b"])
        XCTAssertEqual(Query.baseNotes(notes, view: "archive").map { $0.id }, ["c"])
        XCTAssertEqual(Query.baseNotes(notes, view: "trash").map { $0.id }, ["d"])
        XCTAssertEqual(Query.baseNotes(notes, view: "folder", folderId: "c1").map { $0.id }, ["a"])
        XCTAssertEqual(Query.baseNotes(notes, view: "tag", tag: "masak").map { $0.id }, ["a"])
    }

    func testSearchTextMatchesTitleAndBody() {
        let notes = sampleNotes()
        XCTAssertEqual(Query.search(notes, rawQuery: "ayam", ui: UiFilters(),
                                    folderId: nil, categories: []).map { $0.id }, ["a"])
        XCTAssertEqual(Query.search(notes, rawQuery: "ide baru", ui: UiFilters(),
                                    folderId: nil, categories: []).map { $0.id }, ["b"])
    }

    func testSearchTagAndFilters() {
        let notes = sampleNotes()
        XCTAssertEqual(Query.search(notes, rawQuery: "#masak", ui: UiFilters(),
                                    folderId: nil, categories: []).map { $0.id }, ["a"])
        XCTAssertEqual(Query.search(notes, rawQuery: "", ui: UiFilters(favorite: true),
                                    folderId: nil, categories: []).map { $0.id }, ["b"])
        XCTAssertEqual(Query.search(notes, rawQuery: "has:image", ui: UiFilters(),
                                    folderId: nil, categories: []).map { $0.id }, ["b"])
    }

    func testSearchTrashAndLocked() {
        let notes = sampleNotes()
        XCTAssertEqual(Query.search(notes, rawQuery: "is:trash", ui: UiFilters(),
                                    folderId: nil, categories: []).map { $0.id }, ["d"])
        XCTAssertTrue(Query.search(notes, rawQuery: "is:locked", ui: UiFilters(),
                                   folderId: nil, categories: []).isEmpty)
    }

    func testSearchFolderName() {
        let notes = sampleNotes()
        let cats = [Category(id: "c1", name: "Masakan")]
        XCTAssertEqual(Query.search(notes, rawQuery: "masakan", ui: UiFilters(),
                                    folderId: nil, categories: cats).map { $0.id }, ["a"])
    }

    func testSearchBeforeAfter() {
        let notes = sampleNotes()
        let before = Query.search(notes, rawQuery: "before:2030-01-01", ui: UiFilters(),
                                  folderId: nil, categories: [])
        let after = Query.search(notes, rawQuery: "after:2030-01-01", ui: UiFilters(),
                                 folderId: nil, categories: [])
        XCTAssertEqual(before.count, 2) // archived and trash excluded by default
        XCTAssertTrue(after.isEmpty)
    }

    func testSortPinnedFirstThenComparator() {
        let notes = sampleNotes()
        let sorted = Query.sortNotes(notes, sortBy: "updatedAt")
        XCTAssertEqual(sorted.first?.id, "a") // pinned
        XCTAssertEqual(sorted.dropFirst().first?.id, "b")
        XCTAssertEqual(Query.sortNotes(notes, sortBy: "title").first?.id, "a")
        XCTAssertEqual(Query.sortNotes(notes, sortBy: "oldest").first?.id, "a")
    }

    func testSortTrashUsesDeletedAtAndNoPinning() {
        let notes = sampleNotes()
        let sorted = Query.sortNotes(notes.filter { $0.isDeleted }, sortBy: "updatedAt", trashView: true)
        XCTAssertEqual(sorted.map { $0.id }, ["d"])
    }

    func testGroupNotesByDate() {
        let recent = nowMs() - 3 * DAY_MS
        let notes = [Note(id: "old", updatedAt: recent), Note(id: "new", updatedAt: nowMs())]
        let groups = Query.groupNotes(notes, groupByDate: true, trashView: false)
        XCTAssertEqual(groups.first?.0, "7 hari terakhir")
        XCTAssertTrue(groups.contains { $0.0 == "Hari ini" })
    }

    func testGroupDisabledUsesSingleLabel() {
        let groups = Query.groupNotes([Note(id: "x")], groupByDate: false, trashView: false)
        XCTAssertEqual(groups.first?.0, "Catatan")
    }

    func testQuickCountsAndFilter() {
        let notes = sampleNotes()
        let counts = Query.quickCounts(notes)
        XCTAssertEqual(counts["all"], 4)
        XCTAssertEqual(counts["image"], 1)
        XCTAssertEqual(Query.applyQuickFilter(notes, quick: "image").map { $0.id }, ["b"])
    }

    func testFolderCountsAndAllTags() {
        let notes = sampleNotes()
        XCTAssertEqual(Query.folderCounts(notes), ["c1": 1])
        let tags = Query.allTags(notes)
        XCTAssertEqual(tags.first?.0, "masak")
        XCTAssertEqual(tags.first?.1, 1)
    }
}
