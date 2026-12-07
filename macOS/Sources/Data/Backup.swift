import Foundation

/* ============================================================
   Backup — JSON export/import (compatible with web & Android)
   plus Markdown export. Port of Android data/Backup.kt.
   ============================================================ */

enum Backup {

    static let appID = "Catatan Premium"
    static let backupVersion = 2
    static let appVersion = "2.0.0"

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return e
    }

    private static var decoder: JSONDecoder { JSONDecoder() }

    /* ----------------------------------------------------------
       Export
       ---------------------------------------------------------- */

    static func build(_ store: Store) -> BackupFile {
        let rows = settingsRows(store.settings)
        return BackupFile(
            app: appID,
            version: backupVersion,
            appVersion: appVersion,
            exportedAt: ISO8601DateFormatter().string(from: Date()),
            counts: BackupCounts(notes: store.notes.count, categories: store.categories.count,
                                 revisions: store.revisions.count, settings: rows.count),
            data: BackupData(notes: store.notes, categories: store.categories,
                             settings: rows, revisions: store.revisions)
        )
    }

    static func encode(_ file: BackupFile) throws -> String {
        let data = try encoder.encode(file)
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    static func fileName() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd-HH-mm-ss"
        return "catatan-backup-\(f.string(from: Date())).json"
    }

    static func markdownFileName() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return "catatan-\(f.string(from: Date())).md"
    }

    private static func settingsRows(_ s: AppSettings) -> [BackupSettingRow] {
        [
            BackupSettingRow(key: "theme", value: .string(s.theme)),
            BackupSettingRow(key: "accent", value: .string(s.accent)),
            BackupSettingRow(key: "viewMode", value: .string(s.viewMode)),
            BackupSettingRow(key: "sortBy", value: .string(s.sortBy)),
            BackupSettingRow(key: "groupByDate", value: .bool(s.groupByDate)),
            BackupSettingRow(key: "fontSize", value: .int(s.fontSize)),
            BackupSettingRow(key: "editorFont", value: .string(s.editorFont)),
            BackupSettingRow(key: "haptics", value: .bool(s.haptics)),
            BackupSettingRow(key: "confirmDelete", value: .bool(s.confirmDelete)),
            BackupSettingRow(key: "swipeActions", value: .bool(s.swipeActions)),
            BackupSettingRow(key: "autoPurgeTrash", value: .bool(s.autoPurgeTrash)),
            BackupSettingRow(key: "moveChecked", value: .bool(s.moveChecked)),
            BackupSettingRow(key: "spellcheck", value: .bool(s.spellcheck)),
            BackupSettingRow(key: "enterCreatesBlock", value: .bool(s.enterCreatesBlock)),
            BackupSettingRow(key: "lastBackupAt", value: .int(Int(s.lastBackupAt))),
            BackupSettingRow(key: "settingsUpdatedAt", value: .int(Int(s.settingsUpdatedAt))),
            BackupSettingRow(key: "recentSearches", value: .array(s.recentSearches.map { .string($0) }))
        ]
    }

    /* ----------------------------------------------------------
       Import
       ---------------------------------------------------------- */

    /// Read & validate; throws Indonesian messages like Android.
    static func decode(_ text: String) throws -> BackupFile {
        guard let raw = text.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: raw),
              let obj = parsed as? [String: Any] else {
            throw BackupError.message("File JSON rusak atau tidak dapat dibaca.")
        }

        let app = obj["app"] as? String
        if app != appID && app != "Catatan" {
            throw BackupError.message("File ini bukan backup aplikasi Catatan.")
        }

        guard let version = (obj["version"] as? NSNumber)?.intValue else {
            throw BackupError.message("Versi backup tidak dikenali.")
        }

        guard let data = obj["data"] as? [String: Any] else {
            throw BackupError.message("Struktur data backup tidak dikenali.")
        }

        guard let notesEl = data["notes"] as? [Any] else {
            throw BackupError.message("Data catatan pada backup tidak valid.")
        }
        guard let catsEl = data["categories"] as? [Any] else {
            throw BackupError.message("Struktur data backup tidak dikenali.")
        }
        guard let settingsEl = data["settings"] as? [Any] else {
            throw BackupError.message("Struktur data backup tidak dikenali.")
        }
        let revsEl = data["revisions"] as? [Any]

        guard let file = try? decoder.decode(BackupFile.self, from: raw) else {
            throw BackupError.message("Data catatan pada backup tidak valid.")
        }

        if file.data.notes.contains(where: { $0.id.trimmingCharacters(in: .whitespaces).isEmpty }) {
            throw BackupError.message("Ditemukan catatan tanpa ID yang valid pada backup.")
        }
        if file.data.categories.contains(where: { $0.id.trimmingCharacters(in: .whitespaces).isEmpty }) {
            throw BackupError.message("Struktur data backup tidak dikenali.")
        }
        if revsEl != nil && file.data.revisions.contains(where: { $0.id.trimmingCharacters(in: .whitespaces).isEmpty }) {
            throw BackupError.message("Struktur data backup tidak dikenali.")
        }

        var result = file
        result.version = version
        result.data.notes = file.data.notes.map { note in
            var n = note
            n.content = HtmlCodec.clean(note.content)
            return n
        }
        result.counts = BackupCounts(notes: notesEl.count, categories: catsEl.count,
                                     revisions: revsEl?.count ?? 0, settings: settingsEl.count)
        return result
    }

    static func summarize(_ file: BackupFile) -> BackupSummary {
        let notes = file.data.notes
        return BackupSummary(
            total: notes.count,
            active: notes.filter { !$0.isDeleted && !$0.isArchived }.count,
            archived: notes.filter { $0.isArchived && !$0.isDeleted }.count,
            trash: notes.filter { $0.isDeleted }.count,
            favorites: notes.filter { $0.isFavorite && !$0.isDeleted }.count,
            pinned: notes.filter { $0.isPinned && !$0.isDeleted && !$0.isArchived }.count,
            withImages: notes.filter { HtmlCodec.hasImage($0.content) }.count,
            categories: file.data.categories.count,
            settings: file.data.settings.count,
            revisions: file.data.revisions.count,
            exportedAt: file.exportedAt,
            version: file.version,
            file: file
        )
    }

    /// Apply the import. mode: "merge" | "replace"
    static func toStore(_ file: BackupFile, mode: String, existing: Store) -> Store {
        let settings = settingsFromRows(file.data.settings, fallback: existing.settings)
        let incoming = Store(notes: file.data.notes.map(normalizeImported),
                             categories: file.data.categories,
                             revisions: file.data.revisions,
                             settings: settings,
                             tombstones: [])
        if mode == "replace" {
            let now = nowMs()
            let goneNotes = Set(existing.notes.map { $0.id }).subtracting(incoming.notes.map { $0.id })
            let goneCats = Set(existing.categories.map { $0.id }).subtracting(incoming.categories.map { $0.id })
            let goneRevs = Set(existing.revisions.map { $0.id }).subtracting(incoming.revisions.map { $0.id })
            var result = incoming
            result.tombstones = existing.tombstones
                + goneNotes.map { Tombstone(id: $0, kind: "note", deletedAt: now) }
                + goneCats.map { Tombstone(id: $0, kind: "category", deletedAt: now) }
                + goneRevs.map { Tombstone(id: $0, kind: "revision", deletedAt: now) }
            return result
        }

        let noteMap = Dictionary(uniqueKeysWithValues: incoming.notes.map { ($0.id, $0) })
        let catMap = Dictionary(uniqueKeysWithValues: incoming.categories.map { ($0.id, $0) })
        let revMap = Dictionary(uniqueKeysWithValues: incoming.revisions.map { ($0.id, $0) })
        let noteIds = Set(existing.notes.map { $0.id })
        let catIds = Set(existing.categories.map { $0.id })
        let revIds = Set(existing.revisions.map { $0.id })
        return Store(
            notes: incoming.notes.filter { !noteIds.contains($0.id) } + existing.notes.map { noteMap[$0.id] ?? $0 },
            categories: incoming.categories.filter { !catIds.contains($0.id) } + existing.categories.map { catMap[$0.id] ?? $0 },
            revisions: incoming.revisions.filter { !revIds.contains($0.id) } + existing.revisions.map { revMap[$0.id] ?? $0 },
            settings: settings,
            tombstones: existing.tombstones
        )
    }

    private static func normalizeImported(_ n: Note) -> Note {
        var note = n
        note.content = HtmlCodec.clean(n.content)
        let plain = HtmlCodec.htmlToText(note.content)
        note.plainText = plain
        var seen = Set<String>()
        note.tags = n.tags.map { $0.trimmingCharacters(in: .whitespaces) }
            .map { $0.hasPrefix("#") ? String($0.dropFirst()) : $0 }
            .map { $0.lowercased() }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
        note.tags = Array(note.tags.prefix(30))
        note.paper = ["blank", "lines", "grid", "dots"].contains(n.paper) ? n.paper : "blank"
        if let font = n.font, !["sans", "serif", "mono"].contains(font) { note.font = nil }
        note.wordCount = HtmlCodec.countWords(plain)
        return note
    }

    private static func settingsFromRows(_ rows: [BackupSettingRow], fallback: AppSettings) -> AppSettings {
        var map: [String: JSONValue] = [:]
        for row in rows where row.value != nil { map[row.key] = row.value }

        func raw(_ key: String) -> String? { map[key]?.content }
        func bool(_ key: String, _ def: Bool) -> Bool { map[key]?.boolOrNil ?? def }
        func int(_ key: String, _ def: Int) -> Int { map[key]?.intOrNil ?? def }
        func pick(_ key: String, _ def: String, _ allowed: Set<String>) -> String {
            guard let v = raw(key), allowed.contains(v) else { return def }
            return v
        }

        let recent: [String]
        if case .array(let arr)? = map["recentSearches"] {
            recent = Array(arr.compactMap { $0.content }.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.prefix(8))
        } else {
            recent = fallback.recentSearches
        }

        var s = AppSettings()
        s.theme = pick("theme", fallback.theme, ["light", "dark", "system"])
        if let accent = raw("accent"), accent.range(of: "^#[0-9a-fA-F]{6}$", options: .regularExpression) != nil {
            s.accent = accent
        } else { s.accent = fallback.accent }
        s.viewMode = pick("viewMode", fallback.viewMode, ["list", "grid"])
        s.sortBy = pick("sortBy", fallback.sortBy, ["updatedAt", "createdAt", "title", "oldest"])
        s.groupByDate = bool("groupByDate", fallback.groupByDate)
        s.fontSize = min(24, max(14, int("fontSize", fallback.fontSize)))
        s.editorFont = pick("editorFont", fallback.editorFont, ["sans", "serif", "mono"])
        s.haptics = bool("haptics", fallback.haptics)
        s.confirmDelete = bool("confirmDelete", fallback.confirmDelete)
        s.swipeActions = bool("swipeActions", fallback.swipeActions)
        s.autoPurgeTrash = bool("autoPurgeTrash", fallback.autoPurgeTrash)
        s.moveChecked = bool("moveChecked", fallback.moveChecked)
        s.spellcheck = bool("spellcheck", fallback.spellcheck)
        s.enterCreatesBlock = bool("enterCreatesBlock", fallback.enterCreatesBlock)
        s.lastBackupAt = Int64(raw("lastBackupAt") ?? "") ?? fallback.lastBackupAt
        s.recentSearches = recent
        s.settingsUpdatedAt = Int64(raw("settingsUpdatedAt") ?? "") ?? fallback.settingsUpdatedAt
        return s
    }

    /* ----------------------------------------------------------
       Markdown export
       ---------------------------------------------------------- */

    static func toMarkdown(_ notes: [Note], _ categories: [Category]) -> String {
        let catName = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0.name) })
        return notes.map { note -> String in
            var out = "# " + (note.title.isEmpty ? "Tanpa judul" : note.title) + "\n"
            var meta: [String] = []
            if let cid = note.categoryId, let name = catName[cid] { meta.append("Folder: \(name)") }
            let tags = HtmlCodec.noteTags(note)
            if !tags.isEmpty { meta.append("Tag: " + tags.map { "#\($0)" }.joined(separator: ", ")) }
            meta.append("Dibuat: " + fmtDate(note.createdAt))
            meta.append("Diperbarui: " + fmtDate(note.updatedAt))
            out += meta.joined(separator: " · ") + "\n\n"
            out += htmlToMarkdown(note.content)
            return out
        }.joined(separator: "\n\n---\n\n")
    }

    static func htmlToMarkdown(_ html: String) -> String {
        if html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "" }
        let doc = HTMLParser.parseFragment(html)
        var sb = ""

        func walk(_ node: HTMLNode, _ listDepth: Int) {
            switch node {
            case .text(let text):
                sb += text
            case .element:
                let tag = (node.tag ?? "").lowercased()
                switch true {
                case tag == "br": sb += "\n"
                case tag == "hr": sb += "\n\n---\n\n"
                case tag == "strong" || tag == "b":
                    sb += "**"; for c in node.children { walk(c, listDepth) }; sb += "**"
                case tag == "em" || tag == "i":
                    sb += "*"; for c in node.children { walk(c, listDepth) }; sb += "*"
                case tag == "u" || tag == "ins":
                    sb += "__"; for c in node.children { walk(c, listDepth) }; sb += "__"
                case tag == "s" || tag == "del" || tag == "strike":
                    sb += "~~"; for c in node.children { walk(c, listDepth) }; sb += "~~"
                case tag == "code":
                    sb += "`"; for c in node.children { walk(c, listDepth) }; sb += "`"
                case tag == "pre":
                    sb += "\n\n```\n" + node.textValue.trimmingCharacters(in: .whitespacesAndNewlines) + "\n```\n\n"
                case tag == "a":
                    sb += "["
                    for c in node.children { walk(c, listDepth) }
                    sb += "](" + node.attr("href") + ")"
                case tag == "img":
                    let alt = node.attr("alt").isEmpty ? "gambar" : node.attr("alt")
                    let src = node.attr("src")
                    sb += src.hasPrefix("data:") ? "![\(alt)](gambar)" : "![\(alt)](\(src))"
                case tag == "audio":
                    sb += "\n\n[rekaman audio]\n\n"
                case ["h1", "h2", "h3", "h4", "h5", "h6"].contains(tag):
                    let level = min(6, max(1, Int(String(tag.dropFirst())) ?? 1))
                    sb += "\n\n" + String(repeating: "#", count: level) + " "
                    for c in node.children { walk(c, listDepth) }
                    sb += "\n\n"
                case tag == "blockquote":
                    sb += "\n\n"
                    for c in node.children { walk(c, listDepth) }
                    sb += "\n\n"
                case tag == "li":
                    let input = node.selectFirst("input")
                    sb += "\n" + String(repeating: " ", count: listDepth * 2)
                    if let input = input {
                        sb += input.hasAttr("checked") ? "- [x] " : "- [ ] "
                        for c in node.children where (c.tag ?? "").lowercased() != "input" { walk(c, listDepth) }
                    } else {
                        sb += "- "
                        for c in node.children { walk(c, listDepth) }
                    }
                case tag == "ol":
                    var i = 1
                    for child in node.elementChildren() where (child.tag ?? "") == "li" {
                        sb += "\n" + String(repeating: " ", count: listDepth * 2) + "\(i). "
                        for c in child.children { walk(c, listDepth + 1) }
                        i += 1
                    }
                case tag == "ul":
                    for child in node.elementChildren() where (child.tag ?? "") == "li" { walk(child, listDepth) }
                case tag == "table":
                    sb += "\n\n"
                    for tr in node.select("tr") {
                        let cells = tr.elementChildren().map { $0.normalizedText }
                        sb += "| " + cells.joined(separator: " | ") + " |\n"
                    }
                    sb += "\n\n"
                case tag == "p" || tag == "div" || tag == "figure" || tag == "figcaption":
                    for c in node.children { walk(c, listDepth) }
                    sb += "\n\n"
                case tag == "script" || tag == "style" || tag == "template":
                    return
                default:
                    for c in node.children { walk(c, listDepth) }
                }
            }
        }

        for child in doc.children { walk(child, 0) }
        return sb.replacingOccurrences(of: "[ \\t]+\\n", with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum BackupError: Error, LocalizedError {
    case message(String)
    var errorDescription: String? {
        if case .message(let m) = self { return m }
        return nil
    }
}
