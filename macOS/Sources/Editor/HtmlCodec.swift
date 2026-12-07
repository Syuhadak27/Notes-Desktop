import Foundation
import AppKit

/* ============================================================
   HtmlCodec — bridge between note HTML and editor blocks
   (compatible with backups and the web sanitizer).
   Direct port of ANDROID data/HtmlCodec.kt using a native parser.
   ============================================================ */

enum HtmlCodec {

    private static let blockTags: Set<String> = [
        "p", "div", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "pre",
        "ul", "ol", "table", "figure", "section", "article", "figcaption", "hr"
    ]
    private static let containerTags: Set<String> = [
        "div", "section", "article", "figure", "main", "body", "span",
        "strong", "em", "b", "i", "u", "a", "mark", "code", "small", "ins", "del"
    ]

    private static let colorRe = try! NSRegularExpression(pattern: "color:\\s*(#[0-9a-f]{3,8}|[a-z]+)")
    private static let bgColorRe = try! NSRegularExpression(pattern: "background-color:\\s*(#[0-9a-f]{3,8}|[a-z]+)")
    private static let widthRe = try! NSRegularExpression(pattern: "width:\\s*(\\d{1,3})%")
    private static let dataImageRe = try! NSRegularExpression(
        pattern: "^data:image/(png|jpe?g|gif|webp);base64,", options: [.caseInsensitive])
    private static let dataAudioRe = try! NSRegularExpression(
        pattern: "^data:audio/[^;]+;base64,", options: [.caseInsensitive])
    private static let checkboxRe = try! NSRegularExpression(
        pattern: "<input[^>]+type=[\"']?checkbox", options: [.caseInsensitive])
    private static let imgRe = try! NSRegularExpression(pattern: "<img[\\s>]", options: [.caseInsensitive])
    private static let audioRe = try! NSRegularExpression(pattern: "<audio[\\s>]", options: [.caseInsensitive])
    private static let linkRe = try! NSRegularExpression(pattern: "<a[\\s>]", options: [.caseInsensitive])
    private static let tableRe = try! NSRegularExpression(pattern: "<table[\\s>]", options: [.caseInsensitive])
    private static let hashRe = try! NSRegularExpression(pattern: "(?:^|[\\s(])#([\\p{L}\\p{N}_-]{1,40})")
    private static let wsRe = try! NSRegularExpression(pattern: "\\s+")

    private struct Style {
        var bold = false
        var italic = false
        var underline = false
        var strike = false
        var highlight: String?
        var color: String?
        var link: String?
    }

    private final class Flow {
        var sb = ""
        var marks: [Mark] = []
        var hasText: Bool { !sb.isEmpty }

        func append(_ text: String, _ style: Style) {
            if text.isEmpty { return }
            let start = sb.count
            sb += text
            let end = sb.count
            func add(_ type: MarkType, _ value: String? = nil) {
                marks.append(Mark(start, end, type, value))
            }
            if style.bold { add(.bold) }
            if style.italic { add(.italic) }
            if style.underline { add(.underline) }
            if style.strike { add(.strike) }
            if let h = style.highlight { add(.highlight, h) }
            if let c = style.color { add(.color, c) }
            if let l = style.link { add(.link, l) }
        }

        func take() -> (String, [Mark]) {
            let text = sb
            let result = marks.filter { $0.end > $0.start && $0.start < text.count }
                .map { m -> Mark in
                    var m = m
                    m.end = min(m.end, text.count)
                    return m
                }
            sb = ""
            marks = []
            return (text, result)
        }
    }

    /* ----------------------------------------------------------
       HTML → blocks
       ---------------------------------------------------------- */

    static func parse(_ html: String) -> [Block] {
        if html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return [Block.paragraph()]
        }
        let doc = HTMLParser.parseFragment(html)
        var out: [Block] = []
        parseChildren(doc, into: &out)
        if out.isEmpty { out.append(Block.paragraph()) }
        return out
    }

    private static func parseChildren(_ parent: HTMLNode, into out: inout [Block]) {
        for node in parent.children {
            switch node {
            case .text(let text):
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { out.append(Block.paragraph(text: trimmed)) }
                }
            case .element:
                parseElement(node, into: &out)
            }
        }
    }

    private static func parseElement(_ el: HTMLNode, into out: inout [Block]) {
        let tag = (el.tag ?? "").lowercased()
        switch true {
        case tag == "hr":
            out.append(.divider)
        case tag == "img":
            if let block = imageBlock(el) { out.append(block) }
        case tag == "audio":
            if let block = audioBlock(el) { out.append(block) }
        case tag == "table":
            if let block = tableBlock(el) { out.append(block) }
        case tag == "ul" || tag == "ol":
            parseList(el, into: &out)
        case ["h1", "h2", "h3", "h4", "h5", "h6"].contains(tag):
            let level = min(3, max(1, Int(String(tag.dropFirst())) ?? 1))
            parseContent(el, into: &out) { text, marks in
                Block.heading(level: level, text: text, marks: marks, align: alignOf(el))
            }
        case tag == "blockquote":
            parseContent(el, into: &out) { text, marks in Block.quote(text: text, marks: marks) }
        case tag == "pre":
            out.append(Block.code(text: el.textValue.trimmingCharacters(in: .whitespacesAndNewlines)))
        case tag == "li":
            parseContent(el, into: &out) { text, marks in Block.paragraph(text: text, marks: marks) }
        case containerTags.contains(tag) && hasBlockChildren(el):
            parseChildren(el, into: &out)
        case tag == "td" || tag == "th":
            parseContent(el, into: &out) { text, marks in Block.paragraph(text: text, marks: marks) }
        default:
            parseContent(el, into: &out) { text, marks in
                Block.paragraph(text: text, marks: marks, align: alignOf(el))
            }
        }
    }

    private static func hasBlockChildren(_ el: HTMLNode) -> Bool {
        el.elementChildren().contains { child in
            let t = (child.tag ?? "").lowercased()
            return blockTags.contains(t) || ["img", "audio", "li"].contains(t)
        }
    }

    private static func parseContent(_ el: HTMLNode, into out: inout [Block],
                                     make: (String, [Mark]) -> Block) {
        let flow = Flow()
        let align = alignOf(el)
        var emitted = false
        var pending: [Block] = []

        func onMedia(_ child: HTMLNode) {
            if flow.hasText {
                let (t, m) = flow.take()
                pending.append(Block.paragraph(text: t, marks: m, align: align))
                emitted = true
            }
            let block: Block? = (child.tag ?? "").lowercased() == "img"
                ? imageBlock(child) : audioBlock(child)
            if let block = block {
                pending.append(block)
                emitted = true
            }
        }

        for child in el.children {
            walk(child, Style(), flow, onMedia)
        }

        out.append(contentsOf: pending)

        if flow.hasText {
            let (t, m) = flow.take()
            out.append(make(t, m))
        } else if !emitted {
            out.append(make("", []))
        }
    }

    private static func parseList(_ el: HTMLNode, into out: inout [Block]) {
        let ordered = (el.tag ?? "") == "ol"
        var listItems: [BlockItem] = []
        var checkItems: [BlockItem] = []
        var anyCheckbox = el.hasClass("checklist")

        for li in el.elementChildren() {
            if (li.tag ?? "").lowercased() != "li" { continue }
            let input = li.elementChildren().first {
                ($0.tag ?? "").lowercased() == "input" &&
                    ($0.attr("type").isEmpty || $0.attr("type").lowercased() == "checkbox")
            }
            let flow = Flow()
            for child in li.children {
                if case .element = child, (child.tag ?? "").lowercased() == "input" { continue }
                walk(child, Style(), flow, nil)
            }
            let (text, marks) = flow.take()
            if input != nil {
                let done = (input?.hasAttr("checked") ?? false) || li.hasClass("is-done")
                checkItems.append(BlockItem(text: text, done: done, marks: marks))
                anyCheckbox = true
            } else {
                listItems.append(BlockItem(text: text, marks: marks))
            }
        }

        if anyCheckbox && !checkItems.isEmpty {
            out.append(Block.checklist(items: checkItems))
        } else if !listItems.isEmpty {
            out.append(ordered ? Block.numberedList(items: listItems) : Block.bulletList(items: listItems))
        } else if anyCheckbox && checkItems.isEmpty {
            out.append(Block.checklist(items: [BlockItem()]))
        }
    }

    private static func walk(_ node: HTMLNode, _ style: Style, _ flow: Flow,
                             _ onMedia: ((HTMLNode) -> Void)?) {
        switch node {
        case .text(let text):
            flow.append(text, style)
        case .element:
            let tag = (node.tag ?? "").lowercased()
            switch true {
            case tag == "script" || tag == "style" || tag == "template":
                return
            case tag == "img" || tag == "audio":
                onMedia?(node)
            case tag == "br":
                flow.append("\n", style)
            case tag == "input":
                return
            default:
                let next = styleFor(style, tag, node)
                for child in node.children { walk(child, next, flow, onMedia) }
            }
        }
    }

    private static func styleFor(_ base: Style, _ tag: String, _ el: HTMLNode) -> Style {
        var s = base
        switch tag {
        case "strong", "b": s.bold = true
        case "em", "i": s.italic = true
        case "u", "ins": s.underline = true
        case "s", "del", "strike": s.strike = true
        case "mark": if s.highlight == nil { s.highlight = "#fef08a" }
        case "a":
            let href = el.attr("href").trimmingCharacters(in: .whitespacesAndNewlines)
            if href.hasPrefix("http://") || href.hasPrefix("https://") ||
                href.hasPrefix("mailto:") || href.hasPrefix("tel:") || href == "#" {
                s.link = href
            }
        default: break
        }
        let styleAttr = el.attr("style").lowercased()
        if !styleAttr.isEmpty {
            if let m = firstMatch(colorRe, styleAttr) {
                if m != "transparent" { s.color = normalizeHex(m) }
            }
            if let m = firstMatch(bgColorRe, styleAttr) {
                if m != "transparent" { s.highlight = normalizeHex(m) }
            }
            if styleAttr.contains("font-weight: bold") || styleAttr.contains("font-weight:700") {
                s.bold = true
            }
            if styleAttr.contains("font-style: italic") { s.italic = true }
            if styleAttr.contains("text-decoration: underline") { s.underline = true }
            if styleAttr.contains("line-through") { s.strike = true }
        }
        return s
    }

    private static func alignOf(_ el: HTMLNode) -> Int {
        let style = el.attr("style").lowercased()
        if style.contains("text-align: center") || style.contains("text-align:center") { return 1 }
        if style.contains("text-align: right") || style.contains("text-align:right") { return 2 }
        return 0
    }

    private static func normalizeHex(_ v: String) -> String {
        let clean = (v.hasPrefix("#") ? String(v.dropFirst()) : v).lowercased()
        switch clean.count {
        case 3: return "#" + clean.map { "\($0)\($0)" }.joined()
        case 6, 8: return "#" + clean.prefix(6)
        default: return v
        }
    }

    private static func imageBlock(_ el: HTMLNode) -> Block? {
        let src = el.attr("src").trimmingCharacters(in: .whitespacesAndNewlines)
        if !safeSrc(src, kind: "image") { return nil }
        let style = el.attr("style")
        let pct = firstMatch(widthRe, style).flatMap { Int($0) } ?? 100
        return Block.image(src: src, alt: el.attr("alt"),
                           widthPct: min(100, max(25, pct)), drawing: el.hasClass("note-drawing"))
    }

    private static func audioBlock(_ el: HTMLNode) -> Block? {
        var src = el.attr("src").trimmingCharacters(in: .whitespacesAndNewlines)
        if src.isEmpty {
            src = el.selectFirst("source")?.attr("src").trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        if !safeSrc(src, kind: "audio") { return nil }
        return Block.audio(src: src)
    }

    private static func tableBlock(_ el: HTMLNode) -> Block? {
        let rows: [[String]] = el.select("tr").map { tr in
            tr.elementChildren()
                .filter { ["td", "th"].contains(($0.tag ?? "").lowercased()) }
                .map { $0.normalizedText }
        }.filter { !$0.isEmpty }
        if rows.isEmpty { return nil }
        let header = el.selectFirst("tr")?.elementChildren()
            .contains { ($0.tag ?? "").lowercased() == "th" } ?? false
        return Block.table(rows: rows, header: header)
    }

    private static func safeSrc(_ src: String, kind: String) -> Bool {
        if src.isEmpty { return false }
        if src.hasPrefix("http://") || src.hasPrefix("https://") { return true }
        if src.hasPrefix(MediaStore.prefix) { return true }
        let re = kind == "image" ? dataImageRe : dataAudioRe
        return matches(re, src)
    }

    /* ----------------------------------------------------------
       Blocks → HTML
       ---------------------------------------------------------- */

    static func serialize(_ blocks: [Block]) -> String {
        blocks.map(serializeBlock).joined()
    }

    private static func serializeBlock(_ b: Block) -> String {
        switch b.kind {
        case .paragraph:
            return b.text.isEmpty ? "<p><br></p>" : "<p\(alignAttr(b.align))>\(inline(b.text, b.marks))</p>"
        case .heading(let level):
            let lvl = min(3, max(1, level))
            return "<h\(lvl)\(alignAttr(b.align))>\(inline(b.text, b.marks))</h\(lvl)>"
        case .quote:
            return "<blockquote>\(inline(b.text, b.marks))</blockquote>"
        case .code:
            return "<pre><code>\(escape(b.text))</code></pre>"
        case .checklist:
            var out = "<ul class=\"checklist\">"
            for item in b.items {
                out += "<li class=\"check-item"
                if item.done { out += " is-done" }
                out += "\"><input type=\"checkbox\""
                if item.done { out += " checked" }
                out += ">"
                out += inline(item.text, item.marks)
                out += "</li>"
            }
            return out + "</ul>"
        case .bulletList:
            return "<ul>" + b.items.map { "<li>\(inline($0.text, $0.marks))</li>" }.joined() + "</ul>"
        case .numberedList:
            return "<ol>" + b.items.map { "<li>\(inline($0.text, $0.marks))</li>" }.joined() + "</ol>"
        case .divider:
            return "<hr>"
        case .image:
            var out = "<img class=\"note-image"
            if b.drawing { out += " note-drawing" }
            out += "\" src=\"\(escapeAttr(b.src))\""
            out += " alt=\"\(escapeAttr(b.alt.isEmpty ? "Gambar catatan" : b.alt))\""
            out += " style=\"max-width:100%;width:\(min(100, max(25, b.widthPct)))%\">"
            return out
        case .audio:
            return "<audio controls preload=\"metadata\" src=\"\(escapeAttr(b.src))\"></audio>"
        case .table:
            var out = "<table class=\"note-table\"><tbody>"
            for (i, row) in b.rows.enumerated() {
                out += "<tr>"
                for cell in row {
                    let tag = (b.header && i == 0) ? "th" : "td"
                    out += "<\(tag)>\(escape(cell))</\(tag)>"
                }
                out += "</tr>"
            }
            return out + "</tbody></table>"
        }
    }

    private static func alignAttr(_ align: Int) -> String {
        switch align {
        case 1: return " style=\"text-align:center\""
        case 2: return " style=\"text-align:right\""
        default: return ""
        }
    }

    private static func openTag(_ m: Mark) -> String {
        switch m.type {
        case .bold: return "<strong>"
        case .italic: return "<em>"
        case .underline: return "<u>"
        case .strike: return "<s>"
        case .highlight: return "<span style=\"background-color:\(m.value ?? "#fef08a")\">"
        case .color: return "<span style=\"color:\(m.value ?? "#111827")\">"
        case .link: return "<a href=\"\(escapeAttr(m.value ?? "#"))\" target=\"_blank\" rel=\"noopener noreferrer nofollow\">"
        }
    }

    private static func closeTag(_ m: Mark) -> String {
        switch m.type {
        case .bold: return "</strong>"
        case .italic: return "</em>"
        case .underline: return "</u>"
        case .strike: return "</s>"
        case .highlight, .color: return "</span>"
        case .link: return "</a>"
        }
    }

    /// Compose text + style marks into inline HTML.
    static func inline(_ text: String, _ marks: [Mark]) -> String {
        let chars = Array(text)
        var valid: [Mark] = []
        for original in marks {
            guard original.end > original.start, original.start >= 0,
                  original.start <= chars.count else { continue }
            var m = original
            m.end = min(m.end, chars.count)
            valid.append(m)
        }
        valid.sort { a, b in
            if a.start == b.start { return a.end > b.end }
            return a.start < b.start
        }
        if valid.isEmpty {
            return escape(text).replacingOccurrences(of: "\n", with: "<br>")
        }

        var sb = ""
        var open: [Mark] = []
        var i = 0
        var idx = 0
        while i <= chars.count {
            var changed = true
            while changed {
                changed = false
                for j in stride(from: open.count - 1, through: 0, by: -1) where j >= 0 {
                    if open[j].end <= i {
                        sb += closeTag(open[j])
                        open.remove(at: j)
                        changed = true
                    }
                }
            }
            if i == chars.count { break }
            while idx < valid.count && valid[idx].start == i {
                let m = valid[idx]
                if !open.contains(where: { $0.type == m.type && $0.value == m.value && $0.end >= m.end }) {
                    sb += openTag(m)
                    open.append(m)
                }
                idx += 1
            }
            let c = chars[i]
            if c == "\n" { sb += "<br>" } else { appendEscaped(&sb, c) }
            i += 1
        }
        for j in stride(from: open.count - 1, through: 0, by: -1) where j >= 0 {
            sb += closeTag(open[j])
        }
        return sb
    }

    private static func appendEscaped(_ sb: inout String, _ c: Character) {
        switch c {
        case "&": sb += "&amp;"
        case "<": sb += "&lt;"
        case ">": sb += "&gt;"
        case "\"": sb += "&quot;"
        default: sb.append(c)
        }
    }

    static func escape(_ s: String) -> String {
        var out = ""
        for c in s { appendEscaped(&out, c) }
        return out
    }

    private static func escapeAttr(_ s: String) -> String {
        escape(s).replacingOccurrences(of: "'", with: "&#39;")
    }

    /* ----------------------------------------------------------
       HTML → plain text (preview, search, word count)
       ---------------------------------------------------------- */

    static func htmlToText(_ html: String) -> String {
        if html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "" }
        let doc = HTMLParser.parseFragment(html)
        var sb = ""

        func walk(_ node: HTMLNode) {
            switch node {
            case .text(let text):
                sb += text
            case .element:
                let tag = (node.tag ?? "").lowercased()
                switch true {
                case tag == "script" || tag == "style" || tag == "template":
                    return
                case tag == "br":
                    sb += "\n"
                case tag == "hr":
                    sb += "\n---\n"
                case tag == "img":
                    let alt = node.attr("alt")
                    sb += alt.isEmpty ? "[Gambar]" : alt
                case tag == "input":
                    sb += node.hasAttr("checked") ? "☑" : "☐"
                case tag == "li":
                    sb += "\n• "
                    for child in node.children { walk(child) }
                case blockTags.contains(tag) || ["td", "th", "tr"].contains(tag):
                    for child in node.children { walk(child) }
                    sb += "\n"
                default:
                    for child in node.children { walk(child) }
                }
            }
        }

        for child in doc.children { walk(child) }
        return tidyText(sb)
    }

    /// Plain text directly from editor blocks (used when saving).
    static func blocksToText(_ blocks: [Block]) -> String {
        var sb = ""
        for (index, block) in blocks.enumerated() {
            if index > 0 { sb += "\n" }
            switch block.kind {
            case .paragraph, .heading, .quote, .code:
                sb += block.text
            case .checklist:
                for (i, item) in block.items.enumerated() {
                    if i > 0 { sb += "\n" }
                    sb += item.done ? "☑ " : "☐ "
                    sb += item.text
                }
            case .bulletList:
                for (i, item) in block.items.enumerated() {
                    if i > 0 { sb += "\n" }
                    sb += "• " + item.text
                }
            case .numberedList:
                for (i, item) in block.items.enumerated() {
                    if i > 0 { sb += "\n" }
                    sb += "\(i + 1). " + item.text
                }
            case .divider:
                sb += "\n---\n"
            case .image:
                sb += block.alt.isEmpty ? "[Gambar]" : block.alt
            case .audio:
                sb += "[Rekaman audio]"
            case .table:
                for (r, row) in block.rows.enumerated() {
                    if r > 0 { sb += "\n" }
                    sb += row.joined(separator: "\t")
                }
            }
        }
        return tidyText(sb)
    }

    /// One pass: collapse spaces/tabs, cap blank lines, trim.
    private static func tidyText(_ raw: String) -> String {
        var sb = ""
        var spaces = 0
        var newlines = 0
        for c in raw {
            if c == "\n" {
                newlines += 1
                spaces = 0
            } else if c == " " || c == "\t" || c == "\r" {
                if newlines == 0 { spaces += 1 }
            } else {
                if !sb.isEmpty {
                    sb += String(repeating: "\n", count: min(newlines, 2))
                    if newlines == 0 && spaces > 0 { sb += " " }
                }
                newlines = 0
                spaces = 0
                sb.append(c)
            }
        }
        return sb
    }

    /* ----------------------------------------------------------
       Detectors & extractors (same as utils.js)
       ---------------------------------------------------------- */

    static func hasChecklist(_ html: String) -> Bool { matches(checkboxRe, html) }
    static func hasImage(_ html: String) -> Bool { matches(imgRe, html) }
    static func hasAudio(_ html: String) -> Bool { matches(audioRe, html) }
    static func hasLink(_ html: String) -> Bool { matches(linkRe, html) }
    static func hasTable(_ html: String) -> Bool { matches(tableRe, html) }

    static func firstImageSrc(_ html: String) -> String {
        HTMLParser.parseFragment(html).selectFirst("img")?.attr("src") ?? ""
    }

    static func countChecklist(_ html: String) -> (Int, Int) {
        let doc = HTMLParser.parseFragment(html)
        let inputs = doc.select("input").filter { $0.attr("type").lowercased() == "checkbox" }
        let done = inputs.filter { $0.hasAttr("checked") }.count
        return (inputs.count, done)
    }

    static func extractHashtags(_ text: String) -> [String] {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return [] }
        let ns = text as NSString
        let results = hashRe.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var seen = Set<String>()
        var out: [String] = []
        for r in results where r.numberOfRanges > 1 {
            let tag = ns.substring(with: r.range(at: 1)).lowercased()
            if seen.insert(tag).inserted { out.append(tag) }
        }
        return out
    }

    static func noteTags(_ note: Note) -> [String] {
        let direct = note.tags
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .map { $0.hasPrefix("#") ? String($0.dropFirst()) : $0 }
            .map { $0.lowercased() }
            .filter { !$0.isEmpty }
        let source = note.plainText.isEmpty ? htmlToText(note.content) : note.plainText
        var seen = Set<String>()
        var out: [String] = []
        for tag in direct + extractHashtags(source) where seen.insert(tag).inserted {
            out.append(tag)
        }
        return Array(out.prefix(30))
    }

    static func notePreview(_ note: Note, max: Int = 180) -> String {
        let plain = note.plainText.isEmpty ? htmlToText(note.content) : note.plainText
        let collapsed = plain.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if collapsed.isEmpty { return hasImage(note.content) ? "Gambar" : "" }
        return String(collapsed.prefix(max))
    }

    static func countWords(_ text: String) -> Int {
        var count = 0
        var inWord = false
        for c in text {
            if c.isWhitespace {
                inWord = false
            } else if !inWord {
                count += 1
                inWord = true
            }
        }
        return count
    }

    /// Sanitize any HTML into our codec's output.
    static func clean(_ html: String) -> String {
        serialize(parse(html))
    }

    /* ----------------------------------------------------------
       Regex helpers
       ---------------------------------------------------------- */

    private static func matches(_ re: NSRegularExpression, _ text: String) -> Bool {
        re.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }

    private static func firstMatch(_ re: NSRegularExpression, _ text: String) -> String? {
        let ns = text as NSString
        guard let m = re.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges > 1 else { return nil }
        return ns.substring(with: m.range(at: 1))
    }
}
