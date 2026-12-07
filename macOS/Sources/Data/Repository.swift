import Foundation
import Combine

/* ============================================================
   Repository — SQLite-backed document store + every data
   operation from Android data/Repo.kt. Writes are debounced
   (900 ms) and always flushed on scope switch / quit / editor exit.
   ============================================================ */

final class Repository: ObservableObject {

    @Published private(set) var store: Store = Store()

    private let baseURL: URL
    private let ioQueue = DispatchQueue(label: "mynote.repo.io")
    private let lock = NSLock()

    private var generation: Int64 = 0
    private var pendingSnapshot: Store?
    private var db: SQLiteDatabase?

    private(set) var scopeKey: String = "local"

    let jsonEncoder: JSONEncoder
    let jsonDecoder: JSONDecoder

    var current: Store { store }
    var scope: String { scopeKey }
    var isAccountScope: Bool { scopeKey != "local" }
    var mediaDirName: String { isAccountScope ? "media-\(scopeKey)" : "media" }

    /// Read-only publisher of store changes (keeps `store` private(set)).
    var storePublisher: AnyPublisher<Store, Never> { $store.eraseToAnyPublisher() }

    init(baseURL: URL? = nil, initialScope: String = "local") {
        let support = baseURL ?? FileManager.default.urls(for: .applicationSupportDirectory,
                                                           in: .userDomainMask)[0]
            .appendingPathComponent("MyNote", isDirectory: true)
        self.baseURL = support
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let decoder = JSONDecoder()
        jsonEncoder = encoder
        jsonDecoder = decoder

        scopeKey = Self.normalizeScope(initialScope)
        openScope(scopeKey)
    }

    /* ----------------------------------------------------------
       Storage scope: "local" or Firebase uid
       ---------------------------------------------------------- */

    private static func normalizeScope(_ value: String) -> String {
        let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
            .filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        if clean.isEmpty || clean == "local" { return "local" }
        return String(clean.prefix(80))
    }

    private func databaseURL(for key: String) -> URL {
        baseURL.appendingPathComponent("catatan-store-\(key).sqlite")
    }

    private func openScope(_ key: String) {
        if let db = db { _ = db; self.db = nil }
        do {
            let database = try SQLiteDatabase(url: databaseURL(for: key))
            try migrate(database)
            db = database
            store = try load(from: database)
        } catch {
            db = nil
            store = Store()
            NSLog("MyNote: failed to open store: \(error)")
        }
    }

    /// Switch account scope. Old scope data stays intact in its own file.
    func switchScope(_ next: String) {
        let normalized = Self.normalizeScope(next)
        if normalized == scopeKey { return }
        flushNow()
        scopeKey = normalized
        openScope(normalized)
    }

    /* ----------------------------------------------------------
       Schema
       ---------------------------------------------------------- */

    private func migrate(_ db: SQLiteDatabase) throws {
        let versionStmt = try db.prepare("PRAGMA user_version;")
        var version = 0
        if try versionStmt.step() { version = versionStmt.int(0) }
        versionStmt.finalize()
        if version >= 1 { return }
        try db.transaction {
            try db.execute("""
            CREATE TABLE IF NOT EXISTS notes (
                id TEXT PRIMARY KEY,
                json TEXT NOT NULL,
                updated_at INTEGER NOT NULL DEFAULT 0,
                created_at INTEGER NOT NULL DEFAULT 0,
                deleted INTEGER NOT NULL DEFAULT 0,
                archived INTEGER NOT NULL DEFAULT 0,
                favorite INTEGER NOT NULL DEFAULT 0,
                pinned INTEGER NOT NULL DEFAULT 0,
                category_id TEXT
            );
            CREATE TABLE IF NOT EXISTS categories (
                id TEXT PRIMARY KEY,
                json TEXT NOT NULL,
                updated_at INTEGER NOT NULL DEFAULT 0
            );
            CREATE TABLE IF NOT EXISTS revisions (
                id TEXT PRIMARY KEY,
                note_id TEXT NOT NULL,
                json TEXT NOT NULL,
                created_at INTEGER NOT NULL DEFAULT 0
            );
            CREATE TABLE IF NOT EXISTS settings (
                id INTEGER PRIMARY KEY CHECK (id = 1),
                json TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS tombstones (
                id TEXT NOT NULL,
                kind TEXT NOT NULL,
                deleted_at INTEGER NOT NULL DEFAULT 0,
                PRIMARY KEY (id, kind)
            );
            CREATE INDEX IF NOT EXISTS idx_notes_updated ON notes(updated_at);
            CREATE INDEX IF NOT EXISTS idx_notes_category ON notes(category_id);
            CREATE INDEX IF NOT EXISTS idx_revisions_note ON revisions(note_id);
            PRAGMA user_version = 1;
            """)
        }
    }

    /* ----------------------------------------------------------
       Load & save
       ---------------------------------------------------------- */

    private func load(from db: SQLiteDatabase) throws -> Store {
        var s = Store()

        let noteStmt = try db.prepare("SELECT json FROM notes;")
        while try noteStmt.step() {
            if let json = noteStmt.text(0), let data = json.data(using: .utf8),
               let note = try? jsonDecoder.decode(Note.self, from: data) {
                s.notes.append(note)
            }
        }
        noteStmt.finalize()

        let catStmt = try db.prepare("SELECT json FROM categories;")
        while try catStmt.step() {
            if let json = catStmt.text(0), let data = json.data(using: .utf8),
               let category = try? jsonDecoder.decode(Category.self, from: data) {
                s.categories.append(category)
            }
        }
        catStmt.finalize()

        let revStmt = try db.prepare("SELECT json FROM revisions;")
        while try revStmt.step() {
            if let json = revStmt.text(0), let data = json.data(using: .utf8),
               let revision = try? jsonDecoder.decode(Revision.self, from: data) {
                s.revisions.append(revision)
            }
        }
        revStmt.finalize()

        let setStmt = try db.prepare("SELECT json FROM settings WHERE id = 1;")
        if try setStmt.step(), let json = setStmt.text(0), let data = json.data(using: .utf8),
           let settings = try? jsonDecoder.decode(AppSettings.self, from: data) {
            s.settings = settings
        }
        setStmt.finalize()

        let tombStmt = try db.prepare("SELECT id, kind, deleted_at FROM tombstones;")
        while try tombStmt.step() {
            s.tombstones.append(Tombstone(id: tombStmt.text(0) ?? "",
                                          kind: tombStmt.text(1) ?? "note",
                                          deletedAt: tombStmt.int64(2)))
        }
        tombStmt.finalize()

        return s
    }

    private func write(_ snapshot: Store, to db: SQLiteDatabase) {
        do {
            try db.transaction {
                try db.execute("DELETE FROM notes; DELETE FROM categories; DELETE FROM revisions; DELETE FROM tombstones;")
                for note in snapshot.notes {
                    let json = String(data: (try? jsonEncoder.encode(note)) ?? Data(), encoding: .utf8) ?? "{}"
                    try db.run("INSERT INTO notes (id,json,updated_at,created_at,deleted,archived,favorite,pinned,category_id) VALUES (?,?,?,?,?,?,?,?,?);",
                               [note.id, json, note.updatedAt, note.createdAt, note.isDeleted,
                                note.isArchived, note.isFavorite, note.isPinned, note.categoryId])
                }
                for category in snapshot.categories {
                    let json = String(data: (try? jsonEncoder.encode(category)) ?? Data(), encoding: .utf8) ?? "{}"
                    try db.run("INSERT INTO categories (id,json,updated_at) VALUES (?,?,?);",
                               [category.id, json, category.updatedAt])
                }
                for revision in snapshot.revisions {
                    let json = String(data: (try? jsonEncoder.encode(revision)) ?? Data(), encoding: .utf8) ?? "{}"
                    try db.run("INSERT INTO revisions (id,note_id,json,created_at) VALUES (?,?,?,?);",
                               [revision.id, revision.noteId, json, revision.createdAt])
                }
                let settingsJSON = String(data: (try? jsonEncoder.encode(snapshot.settings)) ?? Data(), encoding: .utf8) ?? "{}"
                try db.run("INSERT INTO settings (id,json) VALUES (1,?) ON CONFLICT(id) DO UPDATE SET json=excluded.json;",
                           [settingsJSON])
                for tomb in snapshot.tombstones {
                    try db.run("INSERT OR REPLACE INTO tombstones (id,kind,deleted_at) VALUES (?,?,?);",
                               [tomb.id, tomb.kind, tomb.deletedAt])
                }
            }
        } catch {
            NSLog("MyNote: failed to save store: \(error)")
        }
    }

    private func scheduleSave() {
        lock.lock()
        generation += 1
        let gen = generation
        pendingSnapshot = store
        lock.unlock()
        ioQueue.asyncAfter(deadline: .now() + 0.9) { [weak self] in
            self?.writeLatest(minGeneration: gen)
        }
    }

    private func writeLatest(minGeneration gen: Int64) {
        lock.lock()
        guard gen == generation, let snapshot = pendingSnapshot, let db = db else {
            lock.unlock()
            return
        }
        pendingSnapshot = nil
        lock.unlock()
        write(snapshot, to: db)
    }

    /// Write immediately (used before switching scope, quitting, leaving editor).
    func flushNow() {
        lock.lock()
        generation += 1
        let snapshot = store
        pendingSnapshot = nil
        let database = db
        lock.unlock()
        ioQueue.sync {
            if let database = database { self.write(snapshot, to: database) }
        }
    }

    /// Synchronous save of a specific snapshot (tests / critical paths).
    func saveNow() { flushNow() }

    private func mutate(_ transform: (Store) -> Store) {
        store = transform(store)
        scheduleSave()
    }

    /* ----------------------------------------------------------
       Tombstones
       ---------------------------------------------------------- */

    private func withTombstones(_ list: [Tombstone], ids: [String], kind: String, now: Int64) -> [Tombstone] {
        if ids.isEmpty { return list }
        var known = Set(list.map { "\($0.id)|\($0.kind)" })
        var out = list
        for id in ids {
            let key = "\(id)|\(kind)"
            if known.insert(key).inserted {
                out.append(Tombstone(id: id, kind: kind, deletedAt: now))
            }
        }
        return out
    }

    /// Remove markers after the deletion has been pushed to the cloud.
    func clearTombstones(_ items: [Tombstone]) {
        guard !items.isEmpty else { return }
        let keys = Set(items.map { "\($0.id)|\($0.kind)" })
        mutate { s in
            var copy = s
            copy.tombstones = s.tombstones.filter { !keys.contains("\($0.id)|\($0.kind)") }
            return copy
        }
    }

    /* ----------------------------------------------------------
       Notes
       ---------------------------------------------------------- */

    func note(_ id: String) -> Note? {
        store.notes.first { $0.id == id }
    }

    /// Store for backup: local media turned back into data URLs.
    func exportableStore() -> Store {
        var copy = store
        copy.notes = store.notes.map { note in
            var n = note
            n.content = MediaStore.shared.exportContent(note.content)
            return n
        }
        return copy
    }

    func upsertNote(_ note: Note) {
        mutate { s in
            var copy = s
            if let i = s.notes.firstIndex(where: { $0.id == note.id }) {
                copy.notes[i] = note
            } else {
                copy.notes.insert(note, at: 0)
            }
            return copy
        }
    }

    func upsertNotes(_ notes: [Note]) {
        guard !notes.isEmpty else { return }
        mutate { s in
            var copy = s
            let map = Dictionary(uniqueKeysWithValues: notes.map { ($0.id, $0) })
            let existing = Set(s.notes.map { $0.id })
            let kept = s.notes.map { map[$0.id] ?? $0 }
            let fresh = notes.filter { !existing.contains($0.id) }
            copy.notes = fresh + kept
            return copy
        }
    }

    func deleteNotesPermanently(_ ids: [String], now: Int64 = nowMs()) {
        guard !ids.isEmpty else { return }
        mutate { s in
            var copy = s
            let idSet = Set(ids)
            let revIds = s.revisions.filter { idSet.contains($0.noteId) }.map { $0.id }
            copy.notes = s.notes.filter { !idSet.contains($0.id) }
            copy.revisions = s.revisions.filter { !idSet.contains($0.noteId) }
            copy.tombstones = withTombstones(withTombstones(s.tombstones, ids: ids, kind: "note", now: now),
                                            ids: revIds, kind: "revision", now: now)
            return copy
        }
    }

    /// Move to trash.
    func trashNotes(_ ids: [String], now: Int64) {
        guard !ids.isEmpty else { return }
        let idSet = Set(ids)
        mutate { s in
            var copy = s
            copy.notes = s.notes.map { n in
                if idSet.contains(n.id) && !n.isDeleted {
                    var note = n
                    note.isDeleted = true
                    note.deletedAt = now
                    note.isArchived = false
                    note.updatedAt = now
                    return note
                }
                return n
            }
            return copy
        }
    }

    /// Restore from trash.
    func restoreNotes(_ ids: [String], now: Int64) {
        guard !ids.isEmpty else { return }
        let idSet = Set(ids)
        mutate { s in
            var copy = s
            copy.notes = s.notes.map { n in
                if idSet.contains(n.id) && n.isDeleted {
                    var note = n
                    note.isDeleted = false
                    note.deletedAt = nil
                    note.updatedAt = now
                    return note
                }
                return n
            }
            return copy
        }
    }

    func setNoteFlags(_ ids: [String], now: Int64, _ block: (Note) -> Note) {
        guard !ids.isEmpty else { return }
        let idSet = Set(ids)
        mutate { s in
            var copy = s
            copy.notes = s.notes.map { n in
                guard idSet.contains(n.id) else { return n }
                var note = block(n)
                note.updatedAt = now
                return note
            }
            return copy
        }
    }

    @discardableResult
    func createNote(categoryId: String? = nil, tags: [String] = [],
                    editorFont: String = "sans", now: Int64 = nowMs()) -> Note {
        let note = Note(id: uid(), title: "", content: "", plainText: "",
                        categoryId: categoryId, tags: tags, paper: "blank",
                        font: editorFont, createdAt: now, updatedAt: now)
        mutate { s in
            var copy = s
            copy.notes.insert(note, at: 0)
            return copy
        }
        return note
    }

    @discardableResult
    func duplicateNote(_ id: String, now: Int64) -> Note? {
        guard let src = note(id) else { return nil }
        var copy = src
        copy.id = uid()
        copy.title = src.title + " (salinan)"
        copy.isPinned = false
        copy.isDeleted = false
        copy.deletedAt = nil
        copy.revAt = 0
        copy.createdAt = now
        copy.updatedAt = now
        mutate { s in
            var st = s
            st.notes.insert(copy, at: 0)
            return st
        }
        return copy
    }

    /* ----------------------------------------------------------
       Folders
       ---------------------------------------------------------- */

    func upsertCategory(_ category: Category) {
        mutate { s in
            var copy = s
            if let i = s.categories.firstIndex(where: { $0.id == category.id }) {
                copy.categories[i] = category
            } else {
                copy.categories.append(category)
            }
            return copy
        }
    }

    func deleteCategory(_ id: String) {
        mutate { s in
            var copy = s
            copy.categories = s.categories.filter { $0.id != id }
            copy.notes = s.notes.map { n in
                guard n.categoryId == id else { return n }
                var note = n
                note.categoryId = nil
                return note
            }
            copy.tombstones = withTombstones(s.tombstones, ids: [id], kind: "category", now: nowMs())
            return copy
        }
    }

    /* ----------------------------------------------------------
       Revisions
       ---------------------------------------------------------- */

    func addRevision(_ rev: Revision) {
        mutate { s in
            var copy = s
            copy.revisions.insert(rev, at: 0)
            return copy
        }
    }

    func pruneRevisions(_ noteId: String, keep: Int = 24) {
        mutate { s in
            let mine = s.revisions.filter { $0.noteId == noteId }.sorted { $0.createdAt > $1.createdAt }
            if mine.count <= keep { return s }
            let drop = Set(mine.dropFirst(keep).map { $0.id })
            var copy = s
            copy.revisions = s.revisions.filter { !drop.contains($0.id) }
            copy.tombstones = withTombstones(s.tombstones, ids: Array(drop), kind: "revision", now: nowMs())
            return copy
        }
    }

    func deleteRevisions(_ noteId: String) {
        mutate { s in
            let ids = s.revisions.filter { $0.noteId == noteId }.map { $0.id }
            var copy = s
            copy.revisions = s.revisions.filter { $0.noteId != noteId }
            copy.tombstones = withTombstones(s.tombstones, ids: ids, kind: "revision", now: nowMs())
            return copy
        }
    }

    func revisionsFor(_ noteId: String) -> [Revision] {
        store.revisions.filter { $0.noteId == noteId }.sorted { $0.createdAt > $1.createdAt }
    }

    /* ----------------------------------------------------------
       Settings
       ---------------------------------------------------------- */

    func updateSettings(_ block: (AppSettings) -> AppSettings) {
        mutate { s in
            var copy = s
            var settings = block(s.settings)
            settings.settingsUpdatedAt = nowMs()
            copy.settings = settings
            return copy
        }
    }

    func resetSettings(preserveBackup: Bool = true) {
        mutate { s in
            var copy = s
            var def = AppSettings()
            def.lastBackupAt = preserveBackup ? s.settings.lastBackupAt : 0
            def.recentSearches = s.settings.recentSearches
            def.settingsUpdatedAt = nowMs()
            copy.settings = def
            return copy
        }
    }

    func pushRecentSearch(_ term: String) {
        let t = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        mutate { s in
            var copy = s
            var list = [t] + s.settings.recentSearches.filter { $0.lowercased() != t.lowercased() }
            var seen = Set<String>()
            list = list.filter { seen.insert($0.lowercased()).inserted }
            copy.settings.recentSearches = Array(list.prefix(8))
            copy.settings.settingsUpdatedAt = nowMs()
            return copy
        }
    }

    func clearRecentSearches() {
        mutate { s in
            var copy = s
            copy.settings.recentSearches = []
            copy.settings.settingsUpdatedAt = nowMs()
            return copy
        }
    }

    /* ----------------------------------------------------------
       Trash
       ---------------------------------------------------------- */

    @discardableResult
    func purgeExpiredTrash(now: Int64 = nowMs()) -> Int {
        let s = store
        if !s.settings.autoPurgeTrash { return 0 }
        let cutoff = now - 30 * DAY_MS
        let expired = s.notes.filter {
            $0.isDeleted && (($0.deletedAt ?? 0) > 0) && (($0.deletedAt ?? 0) < cutoff)
        }
        if expired.isEmpty { return 0 }
        let ids = Set(expired.map { $0.id })
        mutate { st in
            var copy = st
            let revIds = st.revisions.filter { ids.contains($0.noteId) }.map { $0.id }
            copy.notes = st.notes.filter { !ids.contains($0.id) }
            copy.revisions = st.revisions.filter { !ids.contains($0.noteId) }
            copy.tombstones = withTombstones(withTombstones(st.tombstones, ids: Array(ids), kind: "note", now: now),
                                            ids: revIds, kind: "revision", now: now)
            return copy
        }
        return expired.count
    }

    func emptyTrash() {
        mutate { s in
            var copy = s
            let ids = Set(s.notes.filter { $0.isDeleted }.map { $0.id })
            let revIds = s.revisions.filter { ids.contains($0.noteId) }.map { $0.id }
            let now = nowMs()
            copy.notes = s.notes.filter { !$0.isDeleted }
            copy.revisions = s.revisions.filter { !ids.contains($0.noteId) }
            copy.tombstones = withTombstones(withTombstones(s.tombstones, ids: Array(ids), kind: "note", now: now),
                                            ids: revIds, kind: "revision", now: now)
            return copy
        }
    }

    /* ----------------------------------------------------------
       Import / export
       ---------------------------------------------------------- */

    func replaceAll(_ store: Store) {
        self.store = store
        scheduleSave()
    }

    func mergeAll(_ incoming: Store) {
        mutate { s in
            var copy = s
            let noteMap = Dictionary(uniqueKeysWithValues: incoming.notes.map { ($0.id, $0) })
            let catMap = Dictionary(uniqueKeysWithValues: incoming.categories.map { ($0.id, $0) })
            let revMap = Dictionary(uniqueKeysWithValues: incoming.revisions.map { ($0.id, $0) })
            let noteIds = Set(s.notes.map { $0.id })
            let catIds = Set(s.categories.map { $0.id })
            let revIds = Set(s.revisions.map { $0.id })
            copy.notes = incoming.notes.filter { !noteIds.contains($0.id) } + s.notes.map { noteMap[$0.id] ?? $0 }
            copy.categories = incoming.categories.filter { !catIds.contains($0.id) } + s.categories.map { catMap[$0.id] ?? $0 }
            copy.revisions = incoming.revisions.filter { !revIds.contains($0.id) } + s.revisions.map { revMap[$0.id] ?? $0 }
            if incoming.settings.settingsUpdatedAt > s.settings.settingsUpdatedAt {
                copy.settings = incoming.settings
            }
            var seen = Set<String>()
            copy.tombstones = (s.tombstones + incoming.tombstones).filter {
                seen.insert("\($0.id)|\($0.kind)").inserted
            }
            return copy
        }
    }

    func clearEverything() {
        mutate { _ in Store() }
    }

    /* ----------------------------------------------------------
       Device storage
       ---------------------------------------------------------- */

    /// Used vs total capacity of the device.
    func storageUsage() -> (Int64, Int64) {
        let used = directorySize(baseURL)
        var total: Int64 = 0
        if let values = try? baseURL.resourceValues(forKeys: [.volumeTotalCapacityKey]),
           let cap = values.volumeTotalCapacity {
            total = Int64(cap)
        }
        return (used, total)
    }

    func storeFileSize() -> Int64 {
        directorySize(baseURL)
    }

    private func directorySize(_ url: URL) -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in enumerator {
            if let v = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), v.isRegularFile == true {
                total += Int64(v.fileSize ?? 0)
            }
        }
        return total
    }

    /* ----------------------------------------------------------
       Android data import (raw store JSON files)
       ---------------------------------------------------------- */

    /// Import Android's catatan-store.json (+ optional revisions file).
    func importAndroidStore(mainJSON: Data, revisionsJSON: Data? = nil) throws {
        var imported = try jsonDecoder.decode(Store.self, from: mainJSON)
        if let revData = revisionsJSON,
           let revisions = try? jsonDecoder.decode([Revision].self, from: revData) {
            imported.revisions = revisions
        }
        replaceAll(imported)
        flushNow()
    }
}
