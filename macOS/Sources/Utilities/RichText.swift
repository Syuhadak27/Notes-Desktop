import SwiftUI
import Foundation

/* ============================================================
   Rich text helpers shared by preview and static renderers
   ============================================================ */

func markedAttributedString(_ text: String, marks: [Mark],
                            baseColor: Color, accentColor: Color) -> AttributedString {
    let ns = text as NSString
    var points = Set<Int>([0, ns.length])
    for m in marks {
        points.insert(max(0, min(m.start, ns.length)))
        points.insert(max(0, min(m.end, ns.length)))
    }
    let sorted = points.sorted()
    var out = AttributedString()
    for i in 0..<max(0, sorted.count - 1) {
        let s = sorted[i], e = sorted[i + 1]
        if e <= s { continue }
        var part = AttributedString(ns.substring(with: NSRange(location: s, length: e - s)))
        part.foregroundColor = baseColor
        for m in marks where m.start <= s && m.end >= e {
            switch m.type {
            case .bold:
                part.inlinePresentationIntent = .stronglyEmphasized
            case .italic:
                part.inlinePresentationIntent = .emphasized
            case .underline:
                part.underlineStyle = .single
            case .strike:
                part.strikethroughStyle = .single
            case .color:
                if let hex = m.value { part.foregroundColor = parseHex(hex) }
            case .highlight:
                if let hex = m.value { part.backgroundColor = parseHex(hex) }
            case .link:
                part.foregroundColor = accentColor
                part.underlineStyle = .single
                if let value = m.value, let url = URL(string: value) { part.link = url }
            }
        }
        out.append(part)
    }
    return out
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
