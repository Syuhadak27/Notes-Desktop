import Foundation

/* ============================================================
   A small, tolerant HTML fragment parser.
   Mirrors the subset of Jsoup behavior that HtmlCodec relies on:
   element tree, attributes, text nodes, entities, implicit closes.
   ============================================================ */

indirect enum HTMLNode: Equatable {
    case element(tag: String, attrs: [String: String], children: [HTMLNode])
    case text(String)

    var tag: String? {
        if case .element(let tag, _, _) = self { return tag }
        return nil
    }

    var attrs: [String: String] {
        if case .element(_, let attrs, _) = self { return attrs }
        return [:]
    }

    var children: [HTMLNode] {
        if case .element(_, _, let children) = self { return children }
        return []
    }

    var textValue: String {
        switch self {
        case .text(let s): return s
        case .element(_, _, let children): return children.map { $0.textValue }.joined()
        }
    }

    /// Jsoup Element.text(): whitespace-normalized combined text.
    var normalizedText: String {
        textValue.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func hasAttr(_ name: String) -> Bool { attrs[name] != nil }
    func attr(_ name: String) -> String { attrs[name] ?? "" }
    func hasClass(_ name: String) -> Bool {
        attr("class").split(separator: " ").contains { $0 == Substring(name) }
    }

    /// All descendant elements with the given tag (like Jsoup select).
    func select(_ tag: String) -> [HTMLNode] {
        var out: [HTMLNode] = []
        func walk(_ node: HTMLNode) {
            for child in node.children {
                if child.tag?.lowercased() == tag { out.append(child) }
                walk(child)
            }
        }
        walk(self)
        return out
    }

    func selectFirst(_ tag: String) -> HTMLNode? { select(tag).first }

    func elementChildren() -> [HTMLNode] {
        children.filter { if case .element = $0 { return true }; return false }
    }
}

enum HTMLParser {

    private static let voidTags: Set<String> = [
        "br", "img", "input", "hr", "meta", "link", "source", "area", "base", "col",
        "embed", "param", "track", "wbr"
    ]

    private static let blockTags: Set<String> = [
        "p", "div", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "pre",
        "ul", "ol", "table", "figure", "section", "article", "figcaption", "hr"
    ]

    private final class Builder {
        let tag: String
        let attrs: [String: String]
        var children: [HTMLNode] = []
        init(tag: String, attrs: [String: String]) { self.tag = tag; self.attrs = attrs }
        func node() -> HTMLNode { .element(tag: tag, attrs: attrs, children: children) }
    }

    static func parseFragment(_ html: String) -> HTMLNode {
        let root = Builder(tag: "#root", attrs: [:])
        var stack: [Builder] = []

        func append(_ node: HTMLNode) {
            if let top = stack.last { top.children.append(node) } else { root.children.append(node) }
        }
        func closeTop() {
            guard let top = stack.popLast() else { return }
            append(top.node())
        }
        func close(through tag: String) {
            guard let idx = stack.lastIndex(where: { $0.tag == tag }) else { return }
            while stack.count > idx { closeTop() }
        }

        var i = html.startIndex
        let end = html.endIndex

        func ensureImplicitCloses(_ tag: String) {
            guard stack.last != nil else { return }
            if tag == "li" {
                if let idx = stack.lastIndex(where: { $0.tag == "ul" || $0.tag == "ol" || $0.tag == "menu" }) {
                    if stack.count - 1 > idx && stack[(idx + 1)...].contains(where: { $0.tag == "li" }) {
                        while stack.count - 1 > idx { closeTop() }
                    }
                } else {
                    while let t = stack.last?.tag, t == "li" || t == "p" { closeTop() }
                }
            } else if tag == "tr" {
                while let t = stack.last?.tag, t == "tr" || t == "td" || t == "th" { closeTop() }
            } else if tag == "td" || tag == "th" {
                while let t = stack.last?.tag, t == "td" || t == "th" { closeTop() }
            } else if blockTags.contains(tag) {
                while let t = stack.last?.tag, t == "p" || t == "li" || t == "h1" || t == "h2" || t == "h3" || t == "h4" || t == "h5" || t == "h6" {
                    closeTop()
                }
            }
        }

        while i < end {
            let ch = html[i]
            if ch == "<" {
                let next = html.index(after: i)
                if next < end, html[next] == "!" {
                    // comment or doctype
                    if html[next...].hasPrefix("!--") {
                        if let range = html.range(of: "-->", range: next..<end) {
                            i = range.upperBound
                            continue
                        }
                        i = end
                        continue
                    } else if let close = html[next...].firstIndex(of: ">") {
                        i = html.index(after: close)
                        continue
                    }
                }
                if next < end, html[next] == "/" {
                    // closing tag
                    var j = html.index(after: next)
                    var name = ""
                    while j < end, html[j].isLetter || html[j].isNumber {
                        name.append(html[j]); j = html.index(after: j)
                    }
                    if let close = html[j...].firstIndex(of: ">") { i = html.index(after: close) } else { i = end }
                    let lowered = name.lowercased()
                    if !lowered.isEmpty, stack.contains(where: { $0.tag == lowered }) {
                        close(through: lowered)
                    }
                    continue
                }
                // opening tag
                var j = next
                var name = ""
                while j < end, html[j].isLetter || html[j].isNumber {
                    name.append(html[j]); j = html.index(after: j)
                }
                if name.isEmpty {
                    // stray '<' → text
                    append(.text("<"))
                    i = next
                    continue
                }
                // attributes
                var attrs: [String: String] = [:]
                var selfClosing = false
                while j < end, html[j] != ">" {
                    if html[j].isWhitespace { j = html.index(after: j); continue }
                    if html[j] == "/" {
                        selfClosing = true
                        j = html.index(after: j)
                        continue
                    }
                    var attrName = ""
                    while j < end, !html[j].isWhitespace, html[j] != "=", html[j] != ">", html[j] != "/" {
                        attrName.append(html[j].lowercased()); j = html.index(after: j)
                    }
                    while j < end, html[j].isWhitespace { j = html.index(after: j) }
                    var value = ""
                    if j < end, html[j] == "=" {
                        j = html.index(after: j)
                        while j < end, html[j].isWhitespace { j = html.index(after: j) }
                        if j < end, html[j] == "\"" || html[j] == "'" {
                            let quote = html[j]
                            j = html.index(after: j)
                            while j < end, html[j] != quote {
                                value.append(html[j]); j = html.index(after: j)
                            }
                            if j < end { j = html.index(after: j) }
                        } else {
                            while j < end, !html[j].isWhitespace, html[j] != ">" {
                                value.append(html[j]); j = html.index(after: j)
                            }
                        }
                    }
                    if !attrName.isEmpty { attrs[attrName] = decodeEntities(value) }
                }
                if j < end { j = html.index(after: j) } // skip '>'
                i = j

                let tag = name.lowercased()
                if tag == "script" || tag == "style" {
                    // skip raw content up to closing tag
                    if let range = html.range(of: "</\(tag)", options: .caseInsensitive, range: i..<end) {
                        if let close = html[range.lowerBound...].firstIndex(of: ">") {
                            i = html.index(after: close)
                        } else { i = end }
                    } else { i = end }
                    continue
                }
                ensureImplicitCloses(tag)
                let builder = Builder(tag: tag, attrs: attrs)
                if voidTags.contains(tag) || selfClosing {
                    append(builder.node())
                } else {
                    stack.append(builder)
                }
                continue
            }

            // text run
            var j = i
            var text = ""
            while j < end, html[j] != "<" {
                text.append(html[j]); j = html.index(after: j)
            }
            append(.text(decodeEntities(text)))
            i = j
        }

        while !stack.isEmpty { closeTop() }
        return .element(tag: "#root", attrs: [:], children: root.children)
    }

    static func decodeEntities(_ input: String) -> String {
        guard input.contains("&") else { return input }
        let named: [String: String] = [
            "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}",
            "mdash": "\u{2014}", "ndash": "\u{2013}", "hellip": "\u{2026}", "rsquo": "\u{2019}",
            "lsquo": "\u{2018}", "ldquo": "\u{201C}", "rdquo": "\u{201D}", "copy": "\u{00A9}",
            "middot": "\u{00B7}", "bull": "\u{2022}", "times": "\u{00D7}", "laquo": "\u{00AB}",
            "raquo": "\u{00BB}", "deg": "\u{00B0}", "euro": "\u{20AC}", "pound": "\u{00A3}",
            "yen": "\u{00A5}", "cent": "\u{00A2}", "sect": "\u{00A7}", "para": "\u{00B6}",
            "agrave": "\u{00E0}", "aacute": "\u{00E1}", "eacute": "\u{00E9}", "egrave": "\u{00E8}"
        ]
        var out = ""
        var i = input.startIndex
        while i < input.endIndex {
            let ch = input[i]
            if ch == "&", let semi = input[i...].firstIndex(of: ";"),
               input.distance(from: i, to: semi) <= 12 {
                let body = String(input[input.index(after: i)..<semi])
                var decoded: String? = nil
                if body.hasPrefix("#x") || body.hasPrefix("#X") {
                    if let code = UInt32(body.dropFirst(2), radix: 16), let scalar = Unicode.Scalar(code) {
                        decoded = String(scalar)
                    }
                } else if body.hasPrefix("#") {
                    if let code = UInt32(body.dropFirst()), let scalar = Unicode.Scalar(code) {
                        decoded = String(scalar)
                    }
                } else {
                    decoded = named[body.lowercased()]
                }
                if let decoded = decoded {
                    out.append(decoded)
                    i = input.index(after: semi)
                    continue
                }
            }
            out.append(ch)
            i = input.index(after: i)
        }
        return out
    }
}
