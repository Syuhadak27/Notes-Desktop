import Foundation

/* ============================================================
   Query — search, filter, sort, group (port of Android Query.kt)
   ============================================================ */

struct ParsedQuery: Equatable {
    var text: String = ""
    var tags: [String] = []
    var isFilters: [String] = []
    var hasFilters: [String] = []
    var before: Int64?
    var after: Int64?
}

struct UiFilters: Equatable {
    var favorite = false
    var checklist = false
    var image = false
    var audio = false
    var archived = false

    var isEmpty: Bool { !favorite && !checklist && !image && !audio && !archived }
}

enum Query {

    /* ----------------------------------------------------------
       Tokenize query: "phrase", #tag, is:x, has:x, before:, after:
       ---------------------------------------------------------- */

    private static let tokenRe = try! NSRegularExpression(pattern: "\"([^\"]+)\"|(\\S+)")

    static func parse(_ raw: String) -> ParsedQuery {
        let input = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if input.isEmpty { return ParsedQuery() }

        let ns = input as NSString
        let tokens: [String] = tokenRe.matches(in: input, range: NSRange(location: 0, length: ns.length)).map { m in
            let quoted = m.range(at: 1)
            if quoted.location != NSNotFound, quoted.length > 0 {
                return "\"" + ns.substring(with: quoted) + "\""
            }
            return m.range(at: 2).location != NSNotFound ? ns.substring(with: m.range(at: 2)) : ""
        }.filter { !$0.isEmpty }

        var textParts: [String] = []
        var tags: [String] = []
        var isFilters: [String] = []
        var hasFilters: [String] = []
        var before: Int64?
        var after: Int64?

        for tok in tokens {
            let lower = tok.lowercased()
            if tok.count >= 2 && tok.hasPrefix("\"") && tok.hasSuffix("\"") {
                textParts.append(String(tok.dropFirst().dropLast()))
            } else if tok.hasPrefix("#") && tok.count > 1 {
                tags.append(String(tok.dropFirst()).lowercased())
            } else if tok.count > 3 && lower.hasPrefix("is:") {
                isFilters.append(String(lower.dropFirst(3)))
            } else if tok.count > 4 && lower.hasPrefix("has:") {
                hasFilters.append(String(lower.dropFirst(4)))
            } else if tok.count > 7 && lower.hasPrefix("before:") {
                if let d = parseDate(String(tok.dropFirst(7))) { before = endOfDay(d) }
            } else if tok.count > 6 && lower.hasPrefix("after:") {
                if let d = parseDate(String(tok.dropFirst(6))) { after = startOfDay(d) }
            } else {
                textParts.append(tok)
            }
        }

        var seenTags = Set<String>()
        tags = tags.filter { seenTags.insert($0).inserted }

        return ParsedQuery(text: textParts.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines),
                           tags: tags, isFilters: isFilters, hasFilters: hasFilters,
                           before: before, after: after)
    }

    private static func parseDate(_ value: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = .current
        return f.date(from: value.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private static func startOfDay(_ d: Date) -> Int64 {
        let start = Calendar.current.startOfDay(for: d)
        return Int64(start.timeIntervalSince1970 * 1000)
    }

    private static func endOfDay(_ d: Date) -> Int64 {
        let start = Calendar.current.startOfDay(for: d)
        let next = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start
        return Int64(next.timeIntervalSince1970 * 1000) - 1
    }

    /* ----------------------------------------------------------
       Base filter per page
       ---------------------------------------------------------- */

    static func baseNotes(_ notes: [Note], view: String, folderId: String? = nil, tag: String? = nil) -> [Note] {
        switch view {
        case "trash": return notes.filter { $0.isDeleted }
        case "archive": return notes.filter { $0.isArchived && !$0.isDeleted }
        case "favorites": return notes.filter { $0.isFavorite && !$0.isDeleted && !$0.isArchived }
        case "folder": return notes.filter { !$0.isDeleted && !$0.isArchived && $0.categoryId == folderId }
        case "tag": return notes.filter {
            guard !$0.isDeleted && !$0.isArchived else { return false }
            guard let tag = tag else { return false }
            return HtmlCodec.noteTags($0).contains(tag)
        }
        default: return notes.filter { !$0.isDeleted && !$0.isArchived }
        }
    }

    static func quickCounts(_ notes: [Note]) -> [String: Int] {
        var checklist = 0, image = 0, audio = 0
        for n in notes {
            if HtmlCodec.hasChecklist(n.content) { checklist += 1 }
            if HtmlCodec.hasImage(n.content) { image += 1 }
            if HtmlCodec.hasAudio(n.content) { audio += 1 }
        }
        return ["all": notes.count, "checklist": checklist, "image": image, "audio": audio]
    }

    static func applyQuickFilter(_ notes: [Note], quick: String) -> [Note] {
        switch quick {
        case "checklist": return notes.filter { HtmlCodec.hasChecklist($0.content) }
        case "image": return notes.filter { HtmlCodec.hasImage($0.content) }
        case "audio": return notes.filter { HtmlCodec.hasAudio($0.content) }
        default: return notes
        }
    }

    /* ----------------------------------------------------------
       Search
       ---------------------------------------------------------- */

    static func search(_ notes: [Note], rawQuery: String, ui: UiFilters,
                       folderId: String?, categories: [Category]) -> [Note] {
        let q = parse(rawQuery)
        var pool = notes

        let wantsTrash = q.isFilters.contains("trash")
        if wantsTrash { pool = pool.filter { $0.isDeleted } }
        if q.isFilters.contains("locked") { return [] }

        if ui.archived || q.isFilters.contains("archived") {
            pool = pool.filter { $0.isArchived && !$0.isDeleted }
        } else if !wantsTrash {
            pool = pool.filter { !$0.isArchived }
        }

        if ui.favorite || q.isFilters.contains("favorite") { pool = pool.filter { $0.isFavorite } }
        if q.isFilters.contains("pinned") { pool = pool.filter { $0.isPinned } }

        if ui.checklist || q.hasFilters.contains("checklist") { pool = pool.filter { HtmlCodec.hasChecklist($0.content) } }
        if ui.image || q.hasFilters.contains("image") { pool = pool.filter { HtmlCodec.hasImage($0.content) } }
        if ui.audio || q.hasFilters.contains("audio") { pool = pool.filter { HtmlCodec.hasAudio($0.content) } }
        if q.hasFilters.contains("link") { pool = pool.filter { HtmlCodec.hasLink($0.content) } }
        if q.hasFilters.contains("table") { pool = pool.filter { HtmlCodec.hasTable($0.content) } }

        if let folderId = folderId { pool = pool.filter { $0.categoryId == folderId } }

        if !q.tags.isEmpty {
            pool = pool.filter { note in
                let noteTags = HtmlCodec.noteTags(note)
                return q.tags.allSatisfy { noteTags.contains($0) }
            }
        }

        if let boundary = q.before { pool = pool.filter { $0.updatedAt <= boundary } }
        if let boundary = q.after { pool = pool.filter { $0.updatedAt >= boundary } }

        let words = q.text.lowercased().split(whereSeparator: { $0.isWhitespace }).map(String.init).filter { !$0.isEmpty }
        if !words.isEmpty {
            var folderName: [String: String] = [:]
            for c in categories { folderName[c.id] = c.name.lowercased() }
            pool = pool.filter { note in
                var haystack = note.title.lowercased() + " " + note.plainText.lowercased()
                haystack += " " + HtmlCodec.noteTags(note).joined(separator: " ").lowercased()
                if let cid = note.categoryId { haystack += " " + (folderName[cid] ?? "") }
                return words.allSatisfy { haystack.contains($0) }
            }
        }

        return pool
    }

    /* ----------------------------------------------------------
       Sorting
       ---------------------------------------------------------- */

    static func sortNotes(_ notes: [Note], sortBy: String, trashView: Bool = false) -> [Note] {
        let timeOf: (Note) -> Int64 = { n in
            trashView ? (n.deletedAt ?? n.updatedAt) : n.updatedAt
        }
        let comparator: (Note, Note) -> Bool
        switch sortBy {
        case "title": comparator = { $0.title.lowercased() < $1.title.lowercased() }
        case "createdAt": comparator = { $0.createdAt > $1.createdAt }
        case "oldest": comparator = { $0.createdAt < $1.createdAt }
        default: comparator = { timeOf($0) > timeOf($1) }
        }
        let pinned = trashView ? [] : notes.filter { $0.isPinned }
        let rest = trashView ? notes : notes.filter { !$0.isPinned }
        return pinned.sorted(by: comparator) + rest.sorted(by: comparator)
    }

    /* ----------------------------------------------------------
       Date grouping
       ---------------------------------------------------------- */

    static func groupNotes(_ notes: [Note], groupByDate: Bool, trashView: Bool) -> [(String, [Note])] {
        if notes.isEmpty { return [] }
        if !groupByDate {
            return [(trashView ? "Sampah" : "Catatan", notes)]
        }
        var out: [(String, [Note])] = []
        let pinned = notes.filter { $0.isPinned }
        let rest = notes.filter { !$0.isPinned }
        if !pinned.isEmpty { out.append(("Disematkan", pinned)) }
        if !rest.isEmpty {
            var groups: [(String, [Note])] = []
            var index: [String: Int] = [:]
            for n in rest {
                let ts = trashView ? (n.deletedAt ?? n.updatedAt) : n.updatedAt
                let label = dateGroupLabel(ts)
                if let i = index[label] {
                    groups[i].1.append(n)
                } else {
                    index[label] = groups.count
                    groups.append((label, [n]))
                }
            }
            out.append(contentsOf: groups)
        }
        return out
    }

    /* ----------------------------------------------------------
       Tags (stored tags + hashtags from content)
       ---------------------------------------------------------- */

    static func allTags(_ notes: [Note]) -> [(String, Int)] {
        var counts: [(String, Int)] = []
        var index: [String: Int] = [:]
        for n in notes {
            if n.isDeleted || n.isArchived { continue }
            for t in HtmlCodec.noteTags(n) {
                if let i = index[t] { counts[i].1 += 1 }
                else { index[t] = counts.count; counts.append((t, 1)) }
            }
        }
        return counts
    }

    static func folderCounts(_ notes: [Note]) -> [String: Int] {
        var counts: [String: Int] = [:]
        for n in notes {
            if n.isDeleted || n.isArchived { continue }
            guard let id = n.categoryId else { continue }
            counts[id, default: 0] += 1
        }
        return counts
    }
}
