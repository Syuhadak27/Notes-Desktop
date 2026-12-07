import Foundation

/* ============================================================
   Model data — kontrak sama dengan Android Models.kt / versi web
   (normalizeNote). Field names and JSON semantics are preserved.
   ============================================================ */

extension KeyedDecodingContainer {
    /// Decode a value, falling back to the Kotlin default when the key is
    /// absent, null or malformed (mirrors kotlinx `coerceInputValues`).
    func value<T: Decodable>(_ key: Key, default fallback: T) -> T {
        do {
            if let decoded = try decodeIfPresent(T.self, forKey: key) { return decoded }
        } catch {}
        return fallback
    }
}

struct Note: Codable, Equatable, Identifiable, Hashable {
    var id: String
    var title: String = ""
    var content: String = ""          // HTML (source of truth for the note body)
    var plainText: String = ""
    var categoryId: String?
    var tags: [String] = []
    var color: String?               // paper tint, nil = none
    var paper: String = "blank"       // blank | lines | grid | dots
    var font: String?                // sans | serif | mono
    var isPinned: Bool = false
    var isFavorite: Bool = false
    var isArchived: Bool = false
    var isDeleted: Bool = false
    var isLocked: Bool = false
    var createdAt: Int64 = 0
    var updatedAt: Int64 = 0
    var deletedAt: Int64?
    var revAt: Int64 = 0
    var wordCount: Int = 0

    var isTrashed: Bool { isDeleted }

    init(id: String, title: String = "", content: String = "", plainText: String = "",
         categoryId: String? = nil, tags: [String] = [], color: String? = nil,
         paper: String = "blank", font: String? = nil, isPinned: Bool = false,
         isFavorite: Bool = false, isArchived: Bool = false, isDeleted: Bool = false,
         isLocked: Bool = false, createdAt: Int64 = 0, updatedAt: Int64 = 0,
         deletedAt: Int64? = nil, revAt: Int64 = 0, wordCount: Int = 0) {
        self.id = id; self.title = title; self.content = content; self.plainText = plainText
        self.categoryId = categoryId; self.tags = tags; self.color = color; self.paper = paper
        self.font = font; self.isPinned = isPinned; self.isFavorite = isFavorite
        self.isArchived = isArchived; self.isDeleted = isDeleted; self.isLocked = isLocked
        self.createdAt = createdAt; self.updatedAt = updatedAt; self.deletedAt = deletedAt
        self.revAt = revAt; self.wordCount = wordCount
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, default: "")
        title = c.value(.title, default: "")
        content = c.value(.content, default: "")
        plainText = c.value(.plainText, default: "")
        categoryId = c.value(.categoryId, default: nil)
        tags = c.value(.tags, default: [])
        color = c.value(.color, default: nil)
        paper = c.value(.paper, default: "blank")
        font = c.value(.font, default: nil)
        isPinned = c.value(.isPinned, default: false)
        isFavorite = c.value(.isFavorite, default: false)
        isArchived = c.value(.isArchived, default: false)
        isDeleted = c.value(.isDeleted, default: false)
        isLocked = c.value(.isLocked, default: false)
        createdAt = c.value(.createdAt, default: 0)
        updatedAt = c.value(.updatedAt, default: 0)
        deletedAt = c.value(.deletedAt, default: nil)
        revAt = c.value(.revAt, default: 0)
        wordCount = c.value(.wordCount, default: 0)
    }
}

struct Category: Codable, Equatable, Identifiable, Hashable {
    var id: String
    var name: String = "Folder"
    var color: String = "#5b7cfa"
    var icon: String = "folder"
    var createdAt: Int64 = 0
    var updatedAt: Int64 = 0

    init(id: String, name: String = "Folder", color: String = "#5b7cfa",
         icon: String = "folder", createdAt: Int64 = 0, updatedAt: Int64 = 0) {
        self.id = id; self.name = name; self.color = color; self.icon = icon
        self.createdAt = createdAt; self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, default: "")
        name = c.value(.name, default: "Folder")
        color = c.value(.color, default: "#5b7cfa")
        icon = c.value(.icon, default: "folder")
        createdAt = c.value(.createdAt, default: 0)
        updatedAt = c.value(.updatedAt, default: 0)
    }
}

struct Revision: Codable, Equatable, Identifiable, Hashable {
    var id: String
    var noteId: String
    var title: String = ""
    var content: String = ""
    var plainText: String = ""
    var wordCount: Int = 0
    var createdAt: Int64 = 0

    init(id: String, noteId: String, title: String = "", content: String = "",
         plainText: String = "", wordCount: Int = 0, createdAt: Int64 = 0) {
        self.id = id; self.noteId = noteId; self.title = title; self.content = content
        self.plainText = plainText; self.wordCount = wordCount; self.createdAt = createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, default: "")
        noteId = c.value(.noteId, default: "")
        title = c.value(.title, default: "")
        content = c.value(.content, default: "")
        plainText = c.value(.plainText, default: "")
        wordCount = c.value(.wordCount, default: 0)
        createdAt = c.value(.createdAt, default: 0)
    }
}

struct AppSettings: Codable, Equatable {
    var theme: String = "system"          // light | dark | system
    var accent: String = "#5b7cfa"
    var viewMode: String = "list"         // list | grid
    var sortBy: String = "updatedAt"      // updatedAt | createdAt | title | oldest
    var groupByDate: Bool = true
    var fontSize: Int = 17                // 14..24
    var editorFont: String = "sans"       // sans | serif | mono
    var haptics: Bool = true
    var confirmDelete: Bool = true
    var swipeActions: Bool = true
    var autoPurgeTrash: Bool = true
    var moveChecked: Bool = false
    var spellcheck: Bool = true
    var enterCreatesBlock: Bool = false
    var lastBackupAt: Int64 = 0
    var recentSearches: [String] = []
    /// Used by sync to decide which settings version wins.
    var settingsUpdatedAt: Int64 = 0

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        theme = c.value(.theme, default: "system")
        accent = c.value(.accent, default: "#5b7cfa")
        viewMode = c.value(.viewMode, default: "list")
        sortBy = c.value(.sortBy, default: "updatedAt")
        groupByDate = c.value(.groupByDate, default: true)
        fontSize = c.value(.fontSize, default: 17)
        editorFont = c.value(.editorFont, default: "sans")
        haptics = c.value(.haptics, default: true)
        confirmDelete = c.value(.confirmDelete, default: true)
        swipeActions = c.value(.swipeActions, default: true)
        autoPurgeTrash = c.value(.autoPurgeTrash, default: true)
        moveChecked = c.value(.moveChecked, default: false)
        spellcheck = c.value(.spellcheck, default: true)
        enterCreatesBlock = c.value(.enterCreatesBlock, default: false)
        lastBackupAt = c.value(.lastBackupAt, default: 0)
        recentSearches = c.value(.recentSearches, default: [])
        settingsUpdatedAt = c.value(.settingsUpdatedAt, default: 0)
    }
}

/// Marker for permanently deleted items so sync never restores them.
struct Tombstone: Codable, Equatable, Hashable {
    var id: String
    var kind: String = "note"   // note | category | revision
    var deletedAt: Int64 = 0

    init(id: String, kind: String = "note", deletedAt: Int64 = 0) {
        self.id = id; self.kind = kind; self.deletedAt = deletedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, default: "")
        kind = c.value(.kind, default: "note")
        deletedAt = c.value(.deletedAt, default: 0)
    }
}

/// Entire storage contents (replaces IndexedDB from the web version).
struct Store: Codable, Equatable {
    var notes: [Note] = []
    var categories: [Category] = []
    var revisions: [Revision] = []
    var settings: AppSettings = AppSettings()
    var tombstones: [Tombstone] = []

    init() {}

    init(notes: [Note], categories: [Category], revisions: [Revision],
         settings: AppSettings, tombstones: [Tombstone]) {
        self.notes = notes; self.categories = categories; self.revisions = revisions
        self.settings = settings; self.tombstones = tombstones
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        notes = c.value(.notes, default: [])
        categories = c.value(.categories, default: [])
        revisions = c.value(.revisions, default: [])
        settings = c.value(.settings, default: AppSettings())
        tombstones = c.value(.tombstones, default: [])
    }
}

/* ============================================================
   Backup format — compatible with the web version
   ============================================================ */

struct BackupCounts: Codable, Equatable {
    var notes: Int = 0
    var categories: Int = 0
    var revisions: Int = 0
    var settings: Int = 0

    init(notes: Int = 0, categories: Int = 0, revisions: Int = 0, settings: Int = 0) {
        self.notes = notes; self.categories = categories
        self.revisions = revisions; self.settings = settings
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        notes = c.value(.notes, default: 0)
        categories = c.value(.categories, default: 0)
        revisions = c.value(.revisions, default: 0)
        settings = c.value(.settings, default: 0)
    }
}

/// Mirror of kotlinx JsonElement for heterogeneous settings rows.
enum JSONValue: Codable, Equatable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case null
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let single = try decoder.singleValueContainer()
        if single.decodeNil() { self = .null; return }
        if let b = try? single.decode(Bool.self) { self = .bool(b); return }
        if let i = try? single.decode(Int.self) { self = .int(i); return }
        if let d = try? single.decode(Double.self) { self = .double(d); return }
        if let s = try? single.decode(String.self) { self = .string(s); return }
        if let a = try? single.decode([JSONValue].self) { self = .array(a); return }
        let o = try single.decode([String: JSONValue].self)
        self = .object(o)
    }

    func encode(to encoder: Encoder) throws {
        var single = encoder.singleValueContainer()
        switch self {
        case .string(let s): try single.encode(s)
        case .int(let i): try single.encode(i)
        case .double(let d): try single.encode(d)
        case .bool(let b): try single.encode(b)
        case .null: try single.encodeNil()
        case .array(let a): try single.encode(a)
        case .object(let o): try single.encode(o)
        }
    }

    /// kotlinx JsonPrimitive.content equivalent.
    var content: String? {
        switch self {
        case .string(let s): return s
        case .int(let i): return String(i)
        case .double(let d): return d == d.rounded() ? String(Int(d)) : String(d)
        case .bool(let b): return String(b)
        case .array, .object, .null: return nil
        }
    }

    var boolOrNil: Bool? {
        switch self {
        case .bool(let b): return b
        case .string(let s): return Bool(s)
        default: return nil
        }
    }

    var intOrNil: Int? {
        switch self {
        case .int(let i): return i
        case .double(let d): return Int(d)
        case .string(let s): return Int(s)
        default: return nil
        }
    }
}

struct BackupSettingRow: Codable, Equatable {
    var key: String
    var value: JSONValue?

    init(key: String, value: JSONValue? = nil) {
        self.key = key; self.value = value
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = c.value(.key, default: "")
        value = c.value(.value, default: nil)
    }
}

struct BackupData: Codable, Equatable {
    var notes: [Note] = []
    var categories: [Category] = []
    var settings: [BackupSettingRow] = []
    var revisions: [Revision] = []

    init(notes: [Note] = [], categories: [Category] = [],
         settings: [BackupSettingRow] = [], revisions: [Revision] = []) {
        self.notes = notes; self.categories = categories
        self.settings = settings; self.revisions = revisions
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        notes = c.value(.notes, default: [])
        categories = c.value(.categories, default: [])
        settings = c.value(.settings, default: [])
        revisions = c.value(.revisions, default: [])
    }
}

struct BackupFile: Codable, Equatable {
    var app: String = "Catatan Premium"
    var version: Int = 2
    var appVersion: String = "2.0.0"
    var exportedAt: String = ""
    var counts: BackupCounts = BackupCounts()
    var data: BackupData = BackupData()

    init(app: String = "Catatan Premium", version: Int = 2, appVersion: String = "2.0.0",
         exportedAt: String = "", counts: BackupCounts = BackupCounts(),
         data: BackupData = BackupData()) {
        self.app = app; self.version = version; self.appVersion = appVersion
        self.exportedAt = exportedAt; self.counts = counts; self.data = data
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        app = c.value(.app, default: "Catatan Premium")
        version = c.value(.version, default: 2)
        appVersion = c.value(.appVersion, default: "2.0.0")
        exportedAt = c.value(.exportedAt, default: "")
        counts = c.value(.counts, default: BackupCounts())
        data = c.value(.data, default: BackupData())
    }
}

/// Summary shown in the import dialog.
struct BackupSummary: Equatable {
    var total: Int
    var active: Int
    var archived: Int
    var trash: Int
    var favorites: Int
    var pinned: Int
    var withImages: Int
    var categories: Int
    var settings: Int
    var revisions: Int
    var exportedAt: String
    var version: Int
    var file: BackupFile
}
