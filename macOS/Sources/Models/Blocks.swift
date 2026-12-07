import Foundation

/* ============================================================
   Editor blocks — internal model while writing. Not persisted;
   the source of truth stays HTML in Note.content.
   ============================================================ */

enum MarkType: String, Hashable {
    case bold, italic, underline, strike, highlight, color, link
}

struct Mark: Equatable, Hashable {
    var start: Int
    var end: Int
    var type: MarkType
    var value: String?

    init(_ start: Int, _ end: Int, _ type: MarkType, _ value: String? = nil) {
        self.start = start; self.end = end; self.type = type; self.value = value
    }
}

struct BlockItem: Identifiable, Equatable, Hashable {
    var id: String = uid()
    var text: String = ""
    var done: Bool = false
    var marks: [Mark] = []

    init(id: String = uid(), text: String = "", done: Bool = false, marks: [Mark] = []) {
        self.id = id; self.text = text; self.done = done; self.marks = marks
    }
}

struct Block: Identifiable, Equatable, Hashable {
    enum Kind: Equatable, Hashable {
        case paragraph
        case heading(Int)
        case quote
        case code
        case checklist
        case bulletList
        case numberedList
        case divider
        case image
        case audio
        case table
    }

    var id: String = uid()
    var kind: Kind = .paragraph
    var text: String = ""
    var marks: [Mark] = []
    var align: Int = 0              // 0 left · 1 center · 2 right
    var items: [BlockItem] = []     // checklist / bullet / numbered
    var src: String = ""           // image / audio
    var alt: String = ""
    var widthPct: Int = 100
    var drawing: Bool = false
    var rows: [[String]] = []      // table
    var header: Bool = false

    init() {}

    init(id: String = uid(), kind: Kind, text: String = "", marks: [Mark] = [],
         align: Int = 0, items: [BlockItem] = [], src: String = "", alt: String = "",
         widthPct: Int = 100, drawing: Bool = false, rows: [[String]] = [],
         header: Bool = false) {
        self.id = id; self.kind = kind; self.text = text; self.marks = marks
        self.align = align; self.items = items; self.src = src; self.alt = alt
        self.widthPct = widthPct; self.drawing = drawing; self.rows = rows
        self.header = header
    }

    static func paragraph(text: String = "", marks: [Mark] = [], align: Int = 0) -> Block {
        Block(kind: .paragraph, text: text, marks: marks, align: align)
    }
    static func heading(level: Int, text: String = "", marks: [Mark] = [], align: Int = 0) -> Block {
        Block(kind: .heading(level), text: text, marks: marks, align: align)
    }
    static func quote(text: String = "", marks: [Mark] = []) -> Block {
        Block(kind: .quote, text: text, marks: marks)
    }
    static func code(text: String = "") -> Block {
        Block(kind: .code, text: text)
    }
    static func checklist(items: [BlockItem] = [BlockItem()]) -> Block {
        Block(kind: .checklist, items: items)
    }
    static func bulletList(items: [BlockItem] = [BlockItem()]) -> Block {
        Block(kind: .bulletList, items: items)
    }
    static func numberedList(items: [BlockItem] = [BlockItem()]) -> Block {
        Block(kind: .numberedList, items: items)
    }
    static var divider: Block { Block(kind: .divider) }
    static func image(src: String, alt: String = "", widthPct: Int = 100, drawing: Bool = false) -> Block {
        Block(kind: .image, src: src, alt: alt, widthPct: widthPct, drawing: drawing)
    }
    static func audio(src: String) -> Block {
        Block(kind: .audio, src: src)
    }
    static func table(rows: [[String]], header: Bool = false) -> Block {
        Block(kind: .table, rows: rows, header: header)
    }

    var isTextBlock: Bool {
        switch kind {
        case .paragraph, .heading, .quote, .code: return true
        default: return false
        }
    }

    var isList: Bool {
        switch kind {
        case .checklist, .bulletList, .numberedList: return true
        default: return false
        }
    }

    var isEmptyText: Bool {
        switch kind {
        case .paragraph, .heading, .quote, .code: return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .checklist, .bulletList, .numberedList:
            return items.allSatisfy { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        default: return false
        }
    }
}

extension Array where Element == Block {
    var textLength: Int {
        reduce(0) { total, block in
            switch block.kind {
            case .paragraph, .heading, .quote, .code: return total + block.text.count
            case .checklist, .bulletList, .numberedList: return total + block.items.reduce(0) { $0 + $1.text.count }
            default: return total
            }
        }
    }
}
