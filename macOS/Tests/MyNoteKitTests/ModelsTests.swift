import XCTest
@testable import MyNoteKit

final class ModelsTests: XCTestCase {

    func testMinimalNoteUsesKotlinDefaults() throws {
        let note = try JSONDecoder().decode(Note.self, from: Data(#"{"id":"x"}"#.utf8))
        XCTAssertEqual(note.id, "x")
        XCTAssertEqual(note.title, "")
        XCTAssertEqual(note.paper, "blank")
        XCTAssertNil(note.categoryId)
        XCTAssertNil(note.deletedAt)
        XCTAssertFalse(note.isDeleted)
        XCTAssertEqual(note.wordCount, 0)
    }

    func testNoteIgnoresUnknownKeysAndNulls() throws {
        let json = #"{"id":"y","title":"T","deletedAt":null,"futureField":123}"#
        let note = try JSONDecoder().decode(Note.self, from: Data(json.utf8))
        XCTAssertEqual(note.title, "T")
        XCTAssertNil(note.deletedAt)
    }

    func testNoteRoundTripPreservesEveryField() throws {
        var note = Note(id: "n", title: "Judul", content: "<p>x</p>", plainText: "x",
                        categoryId: "c", tags: ["a", "b"], color: "#fff", paper: "grid",
                        font: "mono", isPinned: true, isFavorite: true, isArchived: true,
                        isDeleted: true, isLocked: true, createdAt: 1, updatedAt: 2,
                        deletedAt: 3, revAt: 4, wordCount: 5)
        note.title = "Judul 2"
        let data = try JSONEncoder().encode(note)
        let decoded = try JSONDecoder().decode(Note.self, from: data)
        XCTAssertEqual(decoded, note)
    }

    func testAndroidBackupDecodesAllSections() throws {
        let data = try fixtureData("android-backup-v2.json")
        let file = try JSONDecoder().decode(BackupFile.self, from: data)
        XCTAssertEqual(file.app, "Catatan Premium")
        XCTAssertEqual(file.version, 2)
        XCTAssertEqual(file.data.notes.count, 2)
        XCTAssertEqual(file.data.categories.first?.name, "Belanja")
        XCTAssertEqual(file.data.revisions.first?.noteId, "n1")
        XCTAssertEqual(file.data.settings.count, 17)
        XCTAssertEqual(file.data.notes.first?.tags, ["belanja", "#rutin"])
        XCTAssertEqual(file.data.notes.first?.paper, "lines")
        XCTAssertNil(file.data.notes.last?.font)
    }

    func testStoreDefaultsWhenFieldsMissing() throws {
        let store = try JSONDecoder().decode(Store.self, from: Data("{}".utf8))
        XCTAssertTrue(store.notes.isEmpty)
        XCTAssertEqual(store.settings.theme, "system")
        XCTAssertEqual(store.settings.fontSize, 17)
    }

    func testSettingsBackupRowDecodingPreservesTypes() throws {
        let json = #"{"key":"fontSize","value":19}"#
        let row = try JSONDecoder().decode(BackupSettingRow.self, from: Data(json.utf8))
        XCTAssertEqual(row.key, "fontSize")
        XCTAssertEqual(row.value?.intOrNil, 19)

        let boolRow = try JSONDecoder().decode(BackupSettingRow.self, from: Data(#"{"key":"haptics","value":true}"#.utf8))
        XCTAssertEqual(boolRow.value?.boolOrNil, true)
    }
}
