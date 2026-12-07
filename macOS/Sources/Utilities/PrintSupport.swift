import AppKit

/* ============================================================
   Print / save PDF support for a note (macOS native).
   ============================================================ */

func printNote(_ note: Note, categories: [Category]) {
    let width: CGFloat = 540
    let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 700))
    textView.isEditable = false
    textView.isRichText = true
    textView.drawsBackground = true
    textView.backgroundColor = .white

    let output = NSMutableAttributedString()
    let dark = NSColor.black

    func append(_ text: String, size: CGFloat, bold: Bool = false, italic: Bool = false,
                mono: Bool = false, color: NSColor = .black, spacing: CGFloat = 2) {
        var font: NSFont = mono
            ? NSFont.monospacedSystemFont(ofSize: size, weight: bold ? .bold : .regular)
            : NSFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
        if italic {
            font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
        }
        let style = NSMutableParagraphStyle()
        style.paragraphSpacing = spacing
        output.append(NSAttributedString(string: text + "\n", attributes: [
            .font: font, .foregroundColor: color, .paragraphStyle: style
        ]))
    }

    append(note.title.isEmpty ? "Tanpa judul" : note.title, size: 24, bold: true, spacing: 6)

    var meta: [String] = []
    if let id = note.categoryId, let folder = categories.first(where: { $0.id == id }) {
        meta.append("Folder: \(folder.name)")
    }
    let tags = HtmlCodec.noteTags(note)
    if !tags.isEmpty { meta.append("Tag: " + tags.map { "#\($0)" }.joined(separator: ", ")) }
    meta.append("Dibuat: \(fmtDateTime(note.createdAt))")
    meta.append("Diperbarui: \(fmtDateTime(note.updatedAt))")
    append(meta.joined(separator: " · "), size: 10, color: .gray, spacing: 12)

    for block in HtmlCodec.parse(note.content) {
        switch block.kind {
        case .paragraph:
            append(block.text, size: 13, spacing: 5)
        case .heading(let level):
            append(block.text, size: level == 1 ? 19 : level == 2 ? 16 : 14, bold: true, spacing: 6)
        case .quote:
            append("“\(block.text)”", size: 13, italic: true, color: .darkGray, spacing: 6)
        case .code:
            append(block.text, size: 11.5, mono: true, color: dark, spacing: 6)
        case .checklist:
            for item in block.items {
                append((item.done ? "☑ " : "☐ ") + item.text, size: 13, spacing: 2)
            }
        case .bulletList:
            for item in block.items { append("• " + item.text, size: 13, spacing: 2) }
        case .numberedList:
            for (i, item) in block.items.enumerated() { append("\(i + 1). " + item.text, size: 13, spacing: 2) }
        case .divider:
            append("────────────────────────", size: 10, color: .lightGray, spacing: 6)
        case .image:
            append("[Gambar: \(block.alt.isEmpty ? "tanpa deskripsi" : block.alt)]", size: 11, color: .gray, spacing: 4)
        case .audio:
            append("[Rekaman audio]", size: 11, color: .gray, spacing: 4)
        case .table:
            for row in block.rows {
                append(row.joined(separator: "  |  "), size: 11, mono: true, spacing: 1)
            }
        }
    }

    textView.textStorage?.setAttributedString(output)

    let info = NSPrintInfo.shared.copy() as? NSPrintInfo ?? NSPrintInfo()
    info.horizontalPagination = .fit
    info.verticalPagination = .automatic
    info.topMargin = 40
    info.bottomMargin = 40
    info.leftMargin = 40
    info.rightMargin = 40
    info.isHorizontallyCentered = false
    info.isVerticallyCentered = false

    let operation = NSPrintOperation(view: textView, printInfo: info)
    operation.showsPrintPanel = true
    operation.showsProgressPanel = true
    operation.run()
}
