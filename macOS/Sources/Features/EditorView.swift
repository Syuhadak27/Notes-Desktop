import SwiftUI
import AppKit
import UniformTypeIdentifiers
import Combine

/* ============================================================
   Note editor (port of Android EditorScreen.kt)
   Block-based editing backed by NSTextView, HTML as canonical
   content, autosave with the same 650 ms debounce, revisions
   every 4 minutes, max 24 per note.
   ============================================================ */

private let saveDebounceMs: UInt64 = 650_000_000
private let revisionIntervalMs: Int64 = 4 * 60 * 1000

/* --- Undo patch (same idea as Android BlockPatch) --- */

struct BlockPatch {
    var start: Int
    var removed: [Block]
    var added: [Block]

    var isEmpty: Bool { removed.isEmpty && added.isEmpty }

    func forward(_ list: [Block]) -> [Block] {
        var copy = list
        copy.replaceSubrange(start..<(start + removed.count), with: added)
        return copy
    }

    func backward(_ list: [Block]) -> [Block] {
        var copy = list
        copy.replaceSubrange(start..<(start + added.count), with: removed)
        return copy
    }
}

func diffPatch(_ old: [Block], _ new: [Block]) -> BlockPatch {
    var start = 0
    while start < old.count && start < new.count && old[start] == new[start] { start += 1 }
    var oldEnd = old.count
    var newEnd = new.count
    while oldEnd > start && newEnd > start && old[oldEnd - 1] == new[newEnd - 1] {
        oldEnd -= 1
        newEnd -= 1
    }
    return BlockPatch(start: start, removed: Array(old[start..<oldEnd]), added: Array(new[start..<newEnd]))
}

/// Adjust marks after a text edit (port of shiftMarks).
func shiftMarks(_ marks: [Mark], old: String, new: String) -> [Mark] {
    let oldChars = Array(old), newChars = Array(new)
    var prefix = 0
    while prefix < oldChars.count && prefix < newChars.count && oldChars[prefix] == newChars[prefix] { prefix += 1 }
    var suffix = 0
    while suffix < oldChars.count - prefix && suffix < newChars.count - prefix &&
        oldChars[oldChars.count - 1 - suffix] == newChars[newChars.count - 1 - suffix] { suffix += 1 }
    let delta = newChars.count - oldChars.count
    let oldEditEnd = oldChars.count - suffix
    let newEditEnd = newChars.count - suffix
    return marks.compactMap { m -> Mark? in
        var m = m
        if m.end <= prefix { return m }
        if m.start >= oldEditEnd { m.start += delta; m.end += delta; return m }
        if m.start >= prefix && m.end <= oldEditEnd { return nil }
        if m.start < prefix && m.end > oldEditEnd {
            m.end = max(prefix, m.end + delta)
            return m
        }
        if m.start < prefix { m.end = prefix; return m }
        m.start = newEditEnd
        m.end = max(newEditEnd, m.end + delta)
        return m
    }.filter { $0.end > $0.start && $0.start >= 0 && $0.end <= newChars.count }
}

extension Block {
    var isMediaBlock: Bool {
        switch kind {
        case .image, .audio, .table: return true
        default: return false
        }
    }
    var textValue: String? {
        switch kind {
        case .paragraph, .heading, .quote, .code: return text
        default: return nil
        }
    }
    var marksValue: [Mark]? {
        switch kind {
        case .paragraph, .heading, .quote: return marks
        default: return nil
        }
    }
    var styleLabel: String {
        switch kind {
        case .heading(let level):
            return level == 1 ? "Judul" : level == 2 ? "Subjudul" : "Heading"
        case .quote: return "Kutipan"
        case .code: return "Monospace"
        default: return "Teks Biasa"
        }
    }
}

/* --- Editor sheets --- */

private enum EditorSheet: Identifiable {
    case style
    case color
    case link
    case more
    case table
    case imageOptions(Int)
    case drawing
    case audio
    case blockMenu(String)

    var id: String {
        switch self {
        case .style: return "style"
        case .color: return "color"
        case .link: return "link"
        case .more: return "more"
        case .table: return "table"
        case .imageOptions(let i): return "image-\(i)"
        case .drawing: return "drawing"
        case .audio: return "audio"
        case .blockMenu(let id): return "blockMenu-\(id)"
        }
    }
}

struct EditorView: View {
    var noteId: String
    @ObservedObject var env: AppEnvironment
    @Environment(\.catatan) private var c

    @State private var title = ""
    @State private var blocks: [Block] = []
    @State private var tags: [String] = []
    @State private var tagInput = ""
    @State private var saveStatus = "saved"
    @State private var focusMode = false

    @State private var focusedBlockId: String?
    @State private var focusedItemId: String?
    @State private var selection = NSRange(location: 0, length: 0)
    @State private var pendingSelection: NSRange?

    @State private var undoStack: [BlockPatch] = []
    @State private var redoStack: [BlockPatch] = []

    @State private var sheet: EditorSheet?
    @State private var linkURL = ""
    @State private var linkLabel = ""
    @State private var tableRows = "3"
    @State private var tableCols = "3"
    @State private var tableHeader = true
    @State private var imageWidth = 100.0
    @State private var imageAlt = ""

    @State private var findOpen = false
    @State private var findQuery = ""
    @State private var findIndex = 0

    @State private var loaded = false
    @State private var saveTask: Task<Void, Never>?

    private var store: Store { env.repo.store }
    private var settings: AppSettings { store.settings }
    private var note: Note? { store.notes.first { $0.id == noteId } }
    private var folder: Category? {
        guard let id = note?.categoryId else { return nil }
        return store.categories.first { $0.id == id }
    }
    private var locked: Bool { note?.isLocked ?? false }
    private var fontName: String { note?.font ?? settings.editorFont }
    private var fontSize: CGFloat { CGFloat(settings.fontSize) }

    private var plainText: String { HtmlCodec.blocksToText(blocks) }
    private var wordCount: Int { HtmlCodec.countWords(plainText) }
    private var readMinutes: Int { max(1, wordCount / 200) }

    private var focusedIndex: Int? {
        guard let id = focusedBlockId else { return nil }
        return blocks.firstIndex { $0.id == id }
    }

    /* ---------------- Body ---------------- */

    var body: some View {
        Group {
            if note == nil {
                Color.clear.onAppear { env.pop() }
            } else {
                VStack(spacing: 0) {
                    header
                    if findOpen { findBar }
                    if locked { lockedBanner }
                    content
                    if !focusMode { toolbar }
                }
                .background(c.bg)
                .onAppear(perform: loadIfNeeded)
                .onChange(of: env.editorReloadKey) { _ in reloadFromStore() }
                .onChange(of: blocks) { _ in scheduleSave() }
                .onChange(of: title) { _ in scheduleSave() }
                .onChange(of: tags) { _ in scheduleSave() }
                .onDisappear { persist() }
                .onReceive(NotificationCenter.default.publisher(for: .editorBold)) { _ in applyMark(.bold) }
                .onReceive(NotificationCenter.default.publisher(for: .editorItalic)) { _ in applyMark(.italic) }
                .onReceive(NotificationCenter.default.publisher(for: .editorUnderline)) { _ in applyMark(.underline) }
                .onReceive(NotificationCenter.default.publisher(for: .editorStrike)) { _ in applyMark(.strike) }
                .onReceive(NotificationCenter.default.publisher(for: .editorFind)) { _ in findOpen = true }
                .onReceive(NotificationCenter.default.publisher(for: .editorSave)) { _ in persist() }
                .sheet(item: $sheet) { sheet in sheetView(sheet) }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            AppIconButton(icon: "chevron.left", label: "Kembali") { leave() }
            VStack(alignment: .leading, spacing: 2) {
                Text("CATATAN").font(.system(size: 9, weight: .bold)).kerning(0.8).foregroundStyle(c.text3)
                HStack(spacing: 5) {
                    Circle()
                        .fill(saveStatus == "saving" ? c.warn : (saveStatus == "error" ? c.danger : c.success))
                        .frame(width: 6, height: 6)
                    Text(saveStatus == "saving" ? "Menyimpan…" : (saveStatus == "error" ? "Gagal menyimpan" : "Tersimpan"))
                        .font(.system(size: 10)).foregroundStyle(c.text3)
                }
            }
            Spacer()
            AppIconButton(icon: "magnifyingglass", label: "Cari dalam catatan", active: findOpen) {
                findOpen.toggle()
                if !findOpen { findQuery = "" }
            }
            AppIconButton(icon: "scope", label: "Fokus", active: focusMode) { focusMode.toggle() }
            AppIconButton(icon: "pin", label: "Sematkan", active: note?.isPinned ?? false) {
                if let note = note { env.togglePin([note.id], value: !note.isPinned) }
            }
            AppIconButton(icon: "star", label: "Favorit", active: note?.isFavorite ?? false) {
                if let note = note { env.toggleFavorite([note.id], value: !note.isFavorite) }
            }
            AppIconButton(icon: "ellipsis", label: "Menu catatan") {
                env.openModal(.noteMenu(noteId: noteId, fromEditor: true))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    private var findBar: some View {
        HStack(spacing: 6) {
            TextField("Cari dalam catatan…", text: $findQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .padding(.horizontal, 9)
                .frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 8).fill(c.surface))
                .onChange(of: findQuery) { _ in findIndex = 0 }
            Text(findMatches.isEmpty ? "0/0" : "\(findIndex + 1)/\(findMatches.count)")
                .font(.system(size: 10.5)).foregroundStyle(c.text3)
            AppIconButton(icon: "chevron.up", label: "Sebelumnya", size: 28) { moveFind(-1) }
            AppIconButton(icon: "chevron.down", label: "Berikutnya", size: 28) { moveFind(1) }
            AppIconButton(icon: "xmark", label: "Tutup", size: 28) {
                findOpen = false; findQuery = ""
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(c.surface2)
    }

    private var lockedBanner: some View {
        HStack(spacing: 6) {
            Image(systemName: "lock.fill").font(.system(size: 10)).foregroundStyle(c.accentStrong)
            Text("Catatan dikunci · hanya baca").font(.system(size: 10.5)).foregroundStyle(c.accentStrong)
            Spacer()
            TextActionButton(text: "Buka kunci") {
                env.repo.setNoteFlags([noteId], now: nowMs()) { n in
                    var copy = n; copy.isLocked = false; return copy
                }
                env.showToast("Kunci catatan dilepas")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 5)
        .background(c.accentSofter)
    }

    /* ---------------- Content ---------------- */

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            metaRow
            tagsRow
            paper
            footer
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 2)
    }

    private var metaRow: some View {
        HStack {
            Button {
                env.openModal(.moveToFolder(noteIds: [noteId]))
            } label: {
                HStack(spacing: 5) {
                    Circle().fill(folder.map { parseHex($0.color) } ?? c.text3).frame(width: 7, height: 7)
                    Text(folder?.name ?? "Tanpa folder").font(.system(size: 10.5)).foregroundStyle(c.text2).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 8)).foregroundStyle(c.text3)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Capsule().fill(c.surface))
                .overlay(Capsule().strokeBorder(c.border, lineWidth: 1))
            }
            .buttonStyle(.plain)

            Spacer()
            Image(systemName: "clock").font(.system(size: 9)).foregroundStyle(c.text3)
            Text(relativeTime(note?.updatedAt ?? 0)).font(.system(size: 10)).foregroundStyle(c.text3)
        }
        .padding(.top, 4)
    }

    private var tagsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                ForEach(tags, id: \.self) { tag in
                    HStack(spacing: 3) {
                        Text("#\(tag)").font(.system(size: 10)).foregroundStyle(c.accentStrong)
                        if !locked {
                            Button { tags.removeAll { $0 == tag } } label: {
                                Image(systemName: "xmark").font(.system(size: 7, weight: .bold))
                                    .foregroundStyle(c.accentStrong)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(c.accentSofter))
                }
                if !locked {
                    TextField("+ Tambah tag", text: $tagInput)
                        .textFieldStyle(.plain)
                        .font(.system(size: 10.5))
                        .frame(width: 96)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(c.surface))
                        .overlay(Capsule().strokeBorder(c.border, lineWidth: 1))
                        .onSubmit { addTag(tagInput) }
                }
            }
            .padding(.vertical, 6)
        }
    }

    private func addTag(_ raw: String) {
        if locked { return }
        var tag = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if tag.hasPrefix("#") { tag.removeFirst() }
        tag = tag.replacingOccurrences(of: "\\s+", with: "-", options: .regularExpression)
        if tag.isEmpty { return }
        let valid = tag.range(of: "^[\\p{L}\\p{N}_-]{1,30}$", options: .regularExpression) != nil
        if !valid {
            env.showToast("Tag hanya boleh berisi huruf, angka, garis bawah, atau tanda hubung.", kind: "error")
            return
        }
        if !tags.contains(tag) {
            tags.append(tag)
            env.showToast("Tag #\(tag) ditambahkan", duration: 1.5)
        }
        tagInput = ""
    }

    private var paper: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 18).fill(c.surface)
            if let color = note?.color {
                RoundedRectangle(cornerRadius: 18).fill(parseHex(color).opacity(0.12))
            }
            PaperBackground(paper: note?.paper ?? "blank",
                            tint: c.text3.opacity(c.isDark ? 0.28 : 0.22))
                .clipShape(RoundedRectangle(cornerRadius: 18))
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        TextField("Judul catatan", text: $title)
                            .textFieldStyle(.plain)
                            .font(.system(size: 25, weight: .bold))
                            .foregroundStyle(c.text)
                            .disabled(locked)
                            .id("title")

                        ForEach(Array(blocks.indices), id: \.self) { index in
                            blockView(index: index)
                                .id(blocks[index].id)
                        }

                        Color.clear.frame(height: 56)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if !locked {
                                    let b = Block.paragraph()
                                    insertBlocks([b])
                                    focusedBlockId = b.id
                                }
                            }
                        if focusMode { Color.clear.frame(height: 60) }
                    }
                    .padding(16)
                }
                .onChange(of: findIndex) { _ in
                    if let match = findMatches[safe: findIndex] {
                        withAnimation { proxy.scrollTo(blocks[match.block].id, anchor: .center) }
                    }
                }
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(c.border, lineWidth: 1))
        .frame(maxHeight: .infinity)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("\(wordCount) kata · \(plainText.count) karakter · \(readMinutes) mnt baca")
                    .font(.system(size: 10)).foregroundStyle(c.text3)
                Spacer()
                TextActionButton(text: "Info", accent: true) { env.openModal(.noteInfo(noteId: noteId)) }
            }
            Text(fmtDateTime(note?.updatedAt ?? 0)).font(.system(size: 10)).foregroundStyle(c.text3)
        }
        .padding(.top, 6)
        .padding(.horizontal, 2)
    }

    /* ---------------- Block rendering ---------------- */

    @ViewBuilder
    private func blockView(index: Int) -> some View {
        let block = blocks[index]
        switch block.kind {
        case .paragraph, .heading, .quote, .code:
            textBlockView(block: block, index: index)
        case .checklist:
            checklistView(block: block, index: index)
        case .bulletList, .numberedList:
            listView(block: block, index: index)
        case .divider:
            HStack {
                Rectangle().fill(c.borderStrong).frame(height: 1)
                AppIconButton(icon: "trash", label: "Hapus garis", size: 22) { deleteBlock(index) }
            }
            .padding(.vertical, 8)
        case .image:
            imageView(block: block, index: index)
        case .audio:
            AudioPlayerRow(src: block.src, onDelete: { deleteBlock(index) })
                .padding(.vertical, 3)
        case .table:
            tableView(block: block, index: index)
        }
    }

    private func baseFontSize(_ block: Block) -> CGFloat {
        switch block.kind {
        case .heading(let level): return fontSize + (level == 1 ? 8 : level == 2 ? 4 : 1)
        default: return fontSize
        }
    }

    @ViewBuilder
    private func textBlockView(block: Block, index: Int) -> some View {
        let isHeading: Bool = { if case .heading(_) = block.kind { return true }; return false }()
        let isQuote: Bool = block.kind == .quote
        let isCode: Bool = block.kind == .code
        let align: Int = block.align

        HStack(alignment: .top, spacing: 2) {
            RichTextBlockView(
                text: block.text,
                marks: block.marks,
                fontName: fontName,
                fontSize: baseFontSize(block),
                bold: isHeading,
                italic: isQuote,
                monospaced: isCode,
                baseColor: c.text,
                accentColor: c.accentStrong,
                isEditable: !locked,
                spellcheck: settings.spellcheck,
                shouldFocus: focusedBlockId == block.id,
                pendingSelection: focusedBlockId == block.id ? pendingSelection : nil,
                onFocus: { focusedBlockId = block.id; focusedItemId = nil },
                onTextChange: { newText in
                    guard !locked else { return }
                    var b = blocks[index]
                    let old = b.text
                    b.text = newText
                    b.marks = shiftMarks(b.marks, old: old, new: newText)
                    replaceBlock(index, b)
                },
                onSelectionChange: { range in
                    selection = range
                    pendingSelection = nil
                    focusedBlockId = block.id
                },
                onEnter: enterHandler(block: block, index: index),
                onEmptyBackspace: {
                    if blocks.count > 1, block.text.isEmpty, block.kind == .paragraph {
                        deleteBlock(index)
                    }
                }
            )
            .frame(maxWidth: .infinity, alignment: alignmentFor(align))
            .padding(isCode || isQuote ? 9 : 0)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isCode ? c.surface2 : (isQuote ? c.accentSofter : .clear))
            )
            .padding(.vertical, isCode || isQuote ? 3 : 1)

            if focusedBlockId == block.id && !locked {
                AppIconButton(icon: "ellipsis", label: "Menu blok", size: 20) {
                    sheet = .blockMenu(block.id)
                }
            }
        }
        .contextMenu {
            blockContextMenu(block: block, index: index)
        }
    }

    private func enterHandler(block: Block, index: Int) -> (() -> Void)? {
        if block.textValue != nil {
            return settings.enterCreatesBlock ? { splitBlock(index: index) } : nil
        }
        return nil
    }

    private func splitBlock(index: Int) {
        guard !locked, index < blocks.count else { return }
        let block = blocks[index]
        let ns = block.text as NSString
        let caret = min(max(0, selection.location), ns.length)
        let head = ns.substring(to: caret)
        let tail = ns.substring(from: caret)
        var first = block
        first.text = head
        first.marks = shiftMarks(block.marks, old: block.text, new: head)
        let newBlock = Block.paragraph(text: tail, marks: shiftMarks(block.marks, old: block.text, new: tail))
        var next = blocks
        next[index] = first
        next.insert(newBlock, at: index + 1)
        commitBlocks(next)
        focusedBlockId = newBlock.id
        selection = NSRange(location: 0, length: 0)
        pendingSelection = NSRange(location: 0, length: 0)
    }

    private func checklistView(block: Block, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(block.items.indices), id: \.self) { itemIndex in
                let item = block.items[itemIndex]
                HStack(alignment: .top, spacing: 7) {
                    Button {
                        toggleCheck(index: index, itemIndex: itemIndex)
                    } label: {
                        ZStack {
                            Circle()
                                .fill(item.done ? c.accent : .clear)
                                .overlay(Circle().strokeBorder(item.done ? c.accent : c.borderStrong, lineWidth: 1.5))
                            if item.done {
                                Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)).foregroundStyle(c.accentFg)
                            }
                        }
                        .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 3)

                    RichTextBlockView(
                        text: item.text,
                        marks: item.marks,
                        fontName: fontName,
                        fontSize: fontSize,
                        baseColor: item.done ? c.text3 : c.text,
                        accentColor: c.accentStrong,
                        isEditable: !locked,
                        spellcheck: settings.spellcheck,
                        shouldFocus: focusedBlockId == block.id && focusedItemId == item.id,
                        onFocus: { focusedBlockId = block.id; focusedItemId = item.id },
                        onTextChange: { newText in
                            var b = blocks[index]
                            let old = b.items[itemIndex].text
                            b.items[itemIndex].text = newText
                            b.items[itemIndex].marks = shiftMarks(b.items[itemIndex].marks, old: old, new: newText)
                            commitBlocks(replacing(index, b))
                        },
                        onSelectionChange: { _ in focusedBlockId = block.id; focusedItemId = item.id },
                        onEnter: { addChecklistItem(index: index, after: itemIndex) },
                        onEmptyBackspace: {
                            if block.items.count > 1 {
                                var b = blocks[index]
                                b.items.remove(at: itemIndex)
                                commitBlocks(replacing(index, b))
                            }
                        }
                    )
                    .strikethroughStyle(item.done)
                }
            }
            TextActionButton(text: "+ Item", accent: true) {
                addChecklistItem(index: index, after: block.items.count - 1)
            }
        }
        .padding(.vertical, 2)
    }

    private func listView(block: Block, index: Int) -> some View {
        let numbered: Bool = block.kind == .numberedList
        return VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(block.items.indices), id: \.self) { itemIndex in
                let item = block.items[itemIndex]
                HStack(alignment: .top, spacing: 6) {
                    Text(numbered ? "\(itemIndex + 1)." : "•")
                        .font(.system(size: fontSize))
                        .foregroundStyle(c.accentStrong)
                        .frame(width: numbered ? 20 : 12, alignment: .leading)
                        .padding(.top, 2)
                    RichTextBlockView(
                        text: item.text,
                        marks: item.marks,
                        fontName: fontName,
                        fontSize: fontSize,
                        baseColor: c.text,
                        accentColor: c.accentStrong,
                        isEditable: !locked,
                        spellcheck: settings.spellcheck,
                        shouldFocus: focusedBlockId == block.id && focusedItemId == item.id,
                        onFocus: { focusedBlockId = block.id; focusedItemId = item.id },
                        onTextChange: { newText in
                            var b = blocks[index]
                            let old = b.items[itemIndex].text
                            b.items[itemIndex].text = newText
                            b.items[itemIndex].marks = shiftMarks(b.items[itemIndex].marks, old: old, new: newText)
                            commitBlocks(replacing(index, b))
                        },
                        onSelectionChange: { _ in focusedBlockId = block.id; focusedItemId = item.id },
                        onEnter: { addListItem(index: index, after: itemIndex) },
                        onEmptyBackspace: {
                            if block.items.count > 1 {
                                var b = blocks[index]
                                b.items.remove(at: itemIndex)
                                commitBlocks(replacing(index, b))
                            }
                        }
                    )
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func imageView(block: Block, index: Int) -> some View {
        let ratio: CGFloat = {
            if let img = loadMediaImage(block.src), img.size.width > 0 {
                return img.size.height / img.size.width
            }
            return 0.6
        }()
        return VStack(alignment: .leading, spacing: 2) {
            GeometryReader { geo in
                MediaImageView(src: block.src, contentMode: .fit)
                    .frame(width: geo.size.width * CGFloat(min(100, max(25, block.widthPct))) / 100)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        imageWidth = Double(block.widthPct)
                        imageAlt = block.alt
                        sheet = .imageOptions(index)
                    }
            }
            .aspectRatio(max(0.1, ratio), contentMode: .fit)
            if !block.alt.isEmpty {
                Text(block.alt).font(.system(size: 9.5)).foregroundStyle(c.text3)
            }
        }
        .padding(.vertical, 4)
        .contextMenu {
            Button("Opsi gambar") {
                imageWidth = Double(block.widthPct); imageAlt = block.alt; sheet = .imageOptions(index)
            }
            Button("Hapus gambar", role: .destructive) { deleteBlock(index) }
        }
    }

    private func tableView(block: Block, index: Int) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(block.rows.indices), id: \.self) { r in
                HStack(spacing: 0) {
                    ForEach(Array(block.rows[r].indices), id: \.self) { col in
                        TextField("", text: Binding(
                            get: { blocks[safe: index]?.rows[safe: r]?[safe: col] ?? "" },
                            set: { value in
                                guard index < blocks.count, r < blocks[index].rows.count, col < blocks[index].rows[r].count else { return }
                                var b = blocks[index]
                                b.rows[r][col] = value
                                commitBlocks(replacing(index, b))
                            }
                        ))
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5, weight: block.header && r == 0 ? .bold : .regular))
                        .padding(6)
                        .background(block.header && r == 0 ? c.surface2 : .clear)
                        .disabled(locked)
                    }
                }
                if r < block.rows.count - 1 { AppDivider() }
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(c.border, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .padding(.vertical, 5)
        .contextMenu {
            Button("Hapus tabel", role: .destructive) { deleteBlock(index) }
        }
    }

    @ViewBuilder
    private func blockContextMenu(block: Block, index: Int) -> some View {
        Button("Duplikat blok") { duplicateBlock(index: index) }
        Button("Pindah ke atas") { moveBlock(index: index, delta: -1) }
        Button("Pindah ke bawah") { moveBlock(index: index, delta: 1) }
        Divider()
        Button("Hapus blok", role: .destructive) { deleteBlock(index) }
    }

    /* ---------------- Toolbar ---------------- */

    private var toolbar: some View {
        VStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    AppIconButton(icon: "arrow.uturn.backward", label: "Urungkan", size: 32, enabled: !locked && !undoStack.isEmpty) { undo() }
                    AppIconButton(icon: "arrow.uturn.forward", label: "Ulangi", size: 32, enabled: !locked && !redoStack.isEmpty) { redo() }
                    Rectangle().fill(c.border).frame(width: 1, height: 18).padding(.horizontal, 3)
                    Button { sheet = .style } label: {
                        HStack(spacing: 3) {
                            Text(blocks[safe: focusedIndex ?? -1]?.styleLabel ?? "Teks Biasa")
                                .font(.system(size: 10.5))
                            Image(systemName: "chevron.down").font(.system(size: 7))
                        }
                        .foregroundStyle(c.accentStrong)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 8).fill(c.accentSofter))
                    }
                    .buttonStyle(.plain)
                    .disabled(locked)
                    Rectangle().fill(c.border).frame(width: 1, height: 18).padding(.horizontal, 3)
                    AppIconButton(icon: "bold", label: "Tebal", size: 32, enabled: !locked) { applyMark(.bold) }
                    AppIconButton(icon: "italic", label: "Miring", size: 32, enabled: !locked) { applyMark(.italic) }
                    AppIconButton(icon: "underline", label: "Garis bawah", size: 32, enabled: !locked) { applyMark(.underline) }
                    AppIconButton(icon: "strikethrough", label: "Coret", size: 32, enabled: !locked) { applyMark(.strike) }
                    AppIconButton(icon: "paintpalette", label: "Warna", size: 32, enabled: !locked) { sheet = .color }
                    AppIconButton(icon: "highlighter", label: "Sorotan", size: 32, enabled: !locked) { sheet = .color }
                    AppIconButton(icon: "xmark", label: "Bersihkan format", size: 32, enabled: !locked) { clearFormat() }
                }
                .padding(3)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    AppIconButton(icon: "checklist", label: "Checklist", size: 32, enabled: !locked) {
                        insertBlocks([Block.checklist()])
                    }
                    AppIconButton(icon: "list.bullet", label: "Daftar", size: 32, enabled: !locked) {
                        insertBlocks([Block.bulletList()])
                    }
                    AppIconButton(icon: "list.number", label: "Nomor", size: 32, enabled: !locked) {
                        insertBlocks([Block.numberedList()])
                    }
                    AppIconButton(icon: "link", label: "Tautan", size: 32, enabled: !locked) {
                        linkURL = ""; linkLabel = ""; sheet = .link
                    }
                    AppIconButton(icon: "photo", label: "Gambar", size: 32, enabled: !locked) { pickImages() }
                    AppIconButton(icon: "scribble", label: "Gambar tangan", size: 32, enabled: !locked) { sheet = .drawing }
                    AppIconButton(icon: "mic", label: "Rekam audio", size: 32, enabled: !locked) { sheet = .audio }
                    AppIconButton(icon: "tablecells", label: "Tabel", size: 32, enabled: !locked) { sheet = .table }
                    AppIconButton(icon: "text.quote", label: "Kutipan", size: 32, enabled: !locked) { insertBlocks([Block.quote()]) }
                    AppIconButton(icon: "chevron.left.forwardslash.chevron.right", label: "Kode", size: 32, enabled: !locked) {
                        insertBlocks([Block.code()])
                    }
                    AppIconButton(icon: "minus", label: "Garis", size: 32, enabled: !locked) { insertBlocks([Block.divider]) }
                    AppIconButton(icon: "ellipsis", label: "Alat lainnya", size: 32) { sheet = .more }
                }
                .padding(3)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(c.bg.opacity(0.94))
    }

    /* ---------------- Sheets ---------------- */

    @ViewBuilder
    private func sheetView(_ sheet: EditorSheet) -> some View {
        switch sheet {
        case .style:
            AppModal(icon: "textformat", title: "Gaya blok", subtitle: "Ubah jenis paragraf yang dipilih",
                     onClose: { self.sheet = nil }) {
                let styles = [("p", "Teks Biasa"), ("h1", "Judul"), ("h2", "Subjudul"),
                              ("h3", "Heading"), ("quote", "Kutipan"), ("code", "Monospace")]
                ForEach(styles.indices, id: \.self) { i in
                    TextActionButton(text: styles[i].1, accent: true) {
                        changeStyle(styles[i].0)
                        self.sheet = nil
                    }
                }
            }
        case .color:
            AppModal(icon: "paintpalette", title: "Warna & sorotan",
                     subtitle: "Terapkan pada teks yang dipilih", onClose: { self.sheet = nil }) {
                SectionLabel(text: "Warna teks")
                HStack(spacing: 8) {
                    ForEach(textColors.indices, id: \.self) { i in
                        swatch(textColors[i]) { applyMark(.color, value: textColors[i]); self.sheet = nil }
                    }
                }
                SectionLabel(text: "Sorotan")
                HStack(spacing: 8) {
                    ForEach(highlightColors.indices, id: \.self) { i in
                        swatch(highlightColors[i]) { applyMark(.highlight, value: highlightColors[i]); self.sheet = nil }
                    }
                }
                TextActionButton(text: "Hapus format") { clearFormat(); self.sheet = nil }
                    .padding(.top, 8)
            }
        case .link:
            AppModal(icon: "link", title: "Sisipkan tautan",
                     subtitle: "Tautan akan diterapkan pada teks pilihan",
                     onClose: { self.sheet = nil },
                     footer: {
                ModalFooterButtons(confirmText: "Sisipkan", onConfirm: {
                    if !linkURL.trimmed.isEmpty {
                        let hasSelection = selection.length > 0 && blocks[safe: focusedIndex ?? -1]?.textValue != nil
                        if hasSelection {
                            applyMark(.link, value: linkURL.trimmed)
                        } else {
                            let label = linkLabel.isEmpty ? linkURL.trimmed : linkLabel
                            insertBlocks([Block.paragraph(text: label,
                                                          marks: [Mark(0, label.count, .link, linkURL.trimmed)])])
                        }
                    }
                    self.sheet = nil
                }, onCancel: { self.sheet = nil })
            }) {
                fieldBox("Alamat tautan", text: $linkURL)
                fieldBox("Teks tampilan (opsional)", text: $linkLabel)
            }
        case .table:
            AppModal(icon: "tablecells", title: "Sisipkan tabel",
                     subtitle: "Tentukan ukuran tabel yang akan dibuat",
                     onClose: { self.sheet = nil },
                     footer: {
                ModalFooterButtons(confirmText: "Sisipkan tabel", onConfirm: {
                    let rows = min(12, max(1, Int(tableRows) ?? 3))
                    let cols = min(8, max(1, Int(tableCols) ?? 3))
                    insertBlocks([Block.table(rows: Array(repeating: Array(repeating: "", count: cols), count: rows),
                                              header: tableHeader)])
                    self.sheet = nil
                }, onCancel: { self.sheet = nil })
            }) {
                fieldBox("Baris (1-12)", text: $tableRows)
                fieldBox("Kolom (1-8)", text: $tableCols)
                SwitchRow(title: "Baris pertama sebagai judul kolom", checked: tableHeader) { tableHeader = $0 }
                Text("Gunakan Tab untuk pindah sel.").font(.system(size: 10)).foregroundStyle(c.text3)
            }
        case .more:
            AppModal(icon: "ellipsis", title: "Alat lainnya", subtitle: "Sisipkan konten ke catatan",
                     onClose: { self.sheet = nil }) {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    moreTool("photo", "Gambar") { pickImages(); return true }
                    moreTool("scribble", "Gambar tangan") { self.sheet = .drawing; return false }
                    moreTool("mic", "Rekam audio") { self.sheet = .audio; return false }
                    moreTool("tablecells", "Tabel") { self.sheet = .table; return false }
                    moreTool("text.quote", "Kutipan") { insertBlocks([Block.quote()]); return true }
                    moreTool("chevron.left.forwardslash.chevron.right", "Kode") { insertBlocks([Block.code()]); return true }
                    moreTool("minus", "Garis pemisah") { insertBlocks([Block.divider]); return true }
                    moreTool("text.alignleft", "Rata kiri") { setAlign(0); return true }
                    moreTool("text.aligncenter", "Rata tengah") { setAlign(1); return true }
                    moreTool("text.alignright", "Rata kanan") { setAlign(2); return true }
                    moreTool("xmark", "Bersihkan format") { clearFormat(); return true }
                    moreTool("trash", "Hapus blok") {
                        if let i = focusedIndex { deleteBlock(i) }
                        return true
                    }
                }
            }
        case .imageOptions(let index):
            if index < blocks.count, blocks[index].kind == .image {
                AppModal(icon: "photo", title: "Opsi gambar",
                         subtitle: "Atur tampilan gambar dalam catatan",
                         onClose: { self.sheet = nil },
                         footer: {
                    ModalFooterButtons(confirmText: "Terapkan", onConfirm: {
                        var b = blocks[index]
                        b.widthPct = Int(imageWidth)
                        b.alt = imageAlt.trimmed
                        replaceBlock(index, b)
                        self.sheet = nil
                    }, onCancel: { self.sheet = nil })
                }) {
                    Text("Ukuran gambar: \(Int(imageWidth))%")
                        .font(.system(size: 12)).foregroundStyle(c.text2)
                    Slider(value: $imageWidth, in: 25...100, step: 5).tint(c.accent)
                    fieldBox("Deskripsi gambar", text: $imageAlt)
                    TextActionButton(text: "Hapus gambar dari catatan") {
                        deleteBlock(index); self.sheet = nil
                    }
                }
            }
        case .drawing:
            DrawingCanvasView(onClose: { self.sheet = nil }, onInsert: { dataUrl in
                insertBlocks([Block.image(src: MediaStore.shared.save(dataUrl), drawing: true)])
                self.sheet = nil
            })
        case .audio:
            AudioRecorderView(onClose: { self.sheet = nil }, onInsert: { dataUrl in
                insertBlocks([Block.audio(src: MediaStore.shared.save(dataUrl))])
                self.sheet = nil
            })
        case .blockMenu(let id):
            if let index = blocks.firstIndex(where: { $0.id == id }) {
                AppModal(icon: "textformat", title: "Menu blok",
                         subtitle: "Atur paragraf yang sedang disunting", onClose: { self.sheet = nil }) {
                    TextActionButton(text: "Duplikat blok", accent: true) { duplicateBlock(index: index); self.sheet = nil }
                    TextActionButton(text: "Pindah ke atas") { moveBlock(index: index, delta: -1); self.sheet = nil }
                    TextActionButton(text: "Pindah ke bawah") { moveBlock(index: index, delta: 1); self.sheet = nil }
                    TextActionButton(text: "Hapus blok") { deleteBlock(index); self.sheet = nil }
                }
            }
        }
    }

    private func swatch(_ hex: String?, action: @escaping () -> Void) -> some View {
        ZStack {
            Circle().fill(hex.map { parseHex($0) } ?? c.surface3)
            Circle().strokeBorder(c.border, lineWidth: 1)
            if hex == nil {
                Image(systemName: "xmark").font(.system(size: 9)).foregroundStyle(c.text3)
            }
        }
        .frame(width: 27, height: 27)
        .contentShape(Circle())
        .onTapGesture(perform: action)
    }

    private func fieldBox(_ label: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 10.5)).foregroundStyle(c.text3)
            TextField("", text: text)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .padding(9)
                .background(RoundedRectangle(cornerRadius: 9).fill(c.surface2))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(c.border, lineWidth: 1))
        }
    }

    private func moreTool(_ icon: String, _ label: String, action: @escaping () -> Bool) -> some View {
        Button {
            if action() { sheet = nil }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: icon).font(.system(size: 12)).foregroundStyle(c.accentStrong)
                Text(label).font(.system(size: 11)).foregroundStyle(c.text).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(c.surface2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /* ---------------- Data operations ---------------- */

    private func loadIfNeeded() {
        guard !loaded, let note = note else { return }
        title = note.title
        blocks = HtmlCodec.parse(note.content)
        if blocks.isEmpty { blocks = [Block.paragraph()] }
        tags = note.tags
        loaded = true
    }

    private func reloadFromStore() {
        guard let note = note else { return }
        title = note.title
        blocks = HtmlCodec.parse(note.content)
        if blocks.isEmpty { blocks = [Block.paragraph()] }
        tags = note.tags
        undoStack = []
        redoStack = []
    }

    private func scheduleSave() {
        guard loaded else { return }
        saveStatus = "saving"
        saveTask?.cancel()
        saveTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: saveDebounceMs)
            if Task.isCancelled { return }
            persist()
        }
    }

    private func persist() {
        guard loaded, let current = env.repo.note(noteId) else { return }
        let now = nowMs()
        let content = HtmlCodec.serialize(blocks)
        let plain = HtmlCodec.blocksToText(blocks)
        let words = HtmlCodec.countWords(plain)
        var revAt = current.revAt
        if (!current.title.trimmed.isEmpty || !current.content.trimmed.isEmpty) &&
            now - revAt >= revisionIntervalMs {
            env.saveRevision(current)
            revAt = now
        }
        var updated = current
        updated.title = String(title.prefix(240))
        updated.content = content
        updated.plainText = plain
        updated.wordCount = words
        updated.tags = tags
        updated.updatedAt = now
        updated.revAt = revAt
        env.repo.upsertNote(updated)
        saveStatus = "saved"
    }

    private func leave() {
        persist()
        if let n = env.repo.note(noteId),
           n.title.trimmed.isEmpty && n.plainText.trimmed.isEmpty &&
            !blocks.contains(where: { $0.isMediaBlock }) {
            env.repo.deleteNotesPermanently([n.id])
            env.repo.deleteRevisions(n.id)
            env.showToast("Catatan kosong tidak disimpan.", kind: "info", duration: 2)
        }
        env.pop()
    }

    private func replacing(_ index: Int, _ block: Block) -> [Block] {
        var next = blocks
        if index < next.count { next[index] = block }
        return next
    }

    private func replaceBlock(_ index: Int, _ block: Block) {
        commitBlocks(replacing(index, block))
    }

    private func commitBlocks(_ next: [Block]) {
        if locked { return }
        let patch = diffPatch(blocks, next)
        if patch.isEmpty { return }
        undoStack.append(patch)
        if undoStack.count > 40 { undoStack.removeFirst() }
        redoStack = []
        blocks = next
        saveStatus = "saving"
    }

    private func undo() {
        guard let patch = undoStack.popLast() else { return }
        redoStack.append(patch)
        blocks = patch.backward(blocks)
    }

    private func redo() {
        guard let patch = redoStack.popLast() else { return }
        undoStack.append(patch)
        blocks = patch.forward(blocks)
    }

    private func insertBlocks(_ newBlocks: [Block]) {
        guard !locked, !newBlocks.isEmpty else { return }
        let at = focusedIndex.map { $0 + 1 } ?? blocks.count
        var next = blocks
        next.insert(contentsOf: newBlocks, at: at)
        commitBlocks(next)
        if let first = newBlocks.first {
            focusedBlockId = first.id
            focusedItemId = first.items.first?.id
        }
        selection = NSRange(location: 0, length: 0)
        pendingSelection = NSRange(location: 0, length: 0)
    }

    private func duplicateBlock(index: Int) {
        guard !locked, index < blocks.count else { return }
        if let clone = HtmlCodec.parse(HtmlCodec.serialize([blocks[index]])).first {
            var next = blocks
            next.insert(clone, at: index + 1)
            commitBlocks(next)
        }
    }

    private func moveBlock(index: Int, delta: Int) {
        guard !locked else { return }
        let target = index + delta
        guard target >= 0 && target < blocks.count else { return }
        var next = blocks
        let item = next.remove(at: index)
        next.insert(item, at: target)
        commitBlocks(next)
    }

    private func deleteBlock(_ index: Int) {
        guard index < blocks.count else { return }
        commitBlocks(blocks.enumerated().filter { $0.offset != index }.map { $0.element })
        focusedBlockId = nil
        focusedItemId = nil
    }

    private func addChecklistItem(index: Int, after itemIndex: Int) {
        guard !locked, index < blocks.count else { return }
        var b = blocks[index]
        let item = BlockItem()
        b.items.insert(item, at: min(b.items.count, itemIndex + 1))
        commitBlocks(replacing(index, b))
        focusedBlockId = b.id
        focusedItemId = item.id
    }

    private func addListItem(index: Int, after itemIndex: Int) {
        guard !locked, index < blocks.count else { return }
        var b = blocks[index]
        let item = BlockItem()
        b.items.insert(item, at: min(b.items.count, itemIndex + 1))
        commitBlocks(replacing(index, b))
        focusedBlockId = b.id
        focusedItemId = item.id
    }

    private func toggleCheck(index: Int, itemIndex: Int) {
        guard !locked, index < blocks.count else { return }
        var b = blocks[index]
        guard itemIndex < b.items.count else { return }
        let wasDone = b.items[itemIndex].done
        b.items[itemIndex].done = !wasDone
        if settings.moveChecked && !wasDone {
            let done = b.items.filter { $0.done }
            let pending = b.items.filter { !$0.done }
            b.items = pending + done
        }
        commitBlocks(replacing(index, b))
    }

    private func applyMark(_ type: MarkType, value: String? = nil) {
        guard let index = focusedIndex, index < blocks.count else { return }
        guard let text = blocks[index].textValue, let marks = blocks[index].marksValue else { return }
        let range: NSRange = selection.length > 0
            ? selection
            : NSRange(location: 0, length: (text as NSString).length)
        let s = min(max(0, range.location), (text as NSString).length)
        let e = min((text as NSString).length, s + max(0, range.length))
        if s >= e { return }
        let overlapping = marks.filter { $0.type == type && $0.end > s && $0.start < e }
        var next: [Mark]
        if !overlapping.isEmpty {
            next = marks.filter { !overlapping.contains($0) }
        } else {
            next = marks.filter { !($0.type == type && $0.end > s && $0.start < e) }
            next.append(Mark(s, e, type, value))
        }
        var b = blocks[index]
        b.marks = next
        replaceBlock(index, b)
    }

    private func clearFormat() {
        guard let index = focusedIndex, index < blocks.count else { return }
        var b = blocks[index]
        b.marks = []
        replaceBlock(index, b)
    }

    private func setAlign(_ align: Int) {
        guard let index = focusedIndex, index < blocks.count else { return }
        var b = blocks[index]
        switch b.kind {
        case .paragraph, .heading(_): b.align = align
        default: return
        }
        replaceBlock(index, b)
    }

    private func changeStyle(_ style: String) {
        guard let index = focusedIndex, index < blocks.count else { return }
        let b = blocks[index]
        let text = b.text
        let marks = b.marks
        var next = b
        switch style {
        case "h1": next.kind = .heading(1)
        case "h2": next.kind = .heading(2)
        case "h3": next.kind = .heading(3)
        case "quote": next.kind = .quote
        case "code": next.kind = .code; next.marks = []
        default: next.kind = .paragraph
        }
        next.text = text
        next.marks = marks
        replaceBlock(index, next)
    }

    private func pickImages() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK else { return }
        var inserted: [Block] = []
        for url in panel.urls {
            if let dataUrl = compressImage(url: url) {
                inserted.append(Block.image(src: MediaStore.shared.save(dataUrl)))
            }
        }
        if !inserted.isEmpty {
            env.showToast("Memproses \(inserted.count) gambar…", kind: "info", duration: 1.8)
            insertBlocks(inserted)
        }
    }

    private func compressImage(url: URL) -> String? {
        guard let data = try? Data(contentsOf: url), let image = NSImage(data: data) else { return nil }
        let maxSide: CGFloat = 1600
        var size = image.size
        if size.width <= 0 || size.height <= 0 { return nil }
        if size.width > maxSide || size.height > maxSide {
            let ratio = min(maxSide / size.width, maxSide / size.height)
            size = NSSize(width: max(1, size.width * ratio), height: max(1, size.height * ratio))
        }
        let resized = NSImage(size: size)
        resized.lockFocus()
        image.draw(in: NSRect(origin: .zero, size: size), from: .zero, operation: .copy, fraction: 1)
        resized.unlockFocus()
        guard let tiff = resized.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.86]) else { return nil }
        return "data:image/jpeg;base64," + jpeg.base64EncodedString()
    }

    private func alignmentFor(_ align: Int) -> Alignment {
        switch align {
        case 1: return .center
        case 2: return .trailing
        default: return .leading
        }
    }

    /* ---------------- Find ---------------- */

    private var findMatches: [(block: Int, at: Int)] {
        let needle = findQuery.trimmed
        guard findOpen, needle.count >= 2 else { return [] }
        var out: [(block: Int, at: Int)] = []
        for (i, block) in blocks.enumerated() {
            let text = block.textValue ?? block.items.map { $0.text }.joined(separator: "\n")
            let ns = text as NSString
            var from = 0
            while from < ns.length {
                let range = ns.range(of: needle, options: [.caseInsensitive],
                                     range: NSRange(location: from, length: ns.length - from))
                if range.location == NSNotFound { break }
                out.append((block: i, at: range.location))
                from = range.location + max(1, range.length)
            }
        }
        return out
    }

    private func moveFind(_ delta: Int) {
        let matches = findMatches
        guard !matches.isEmpty else { return }
        findIndex = (findIndex + delta + matches.count) % matches.count
        let match = matches[findIndex]
        guard match.block < blocks.count else { return }
        focusedBlockId = blocks[match.block].id
        pendingSelection = NSRange(location: match.at, length: findQuery.trimmed.count)
        selection = pendingSelection ?? NSRange(location: 0, length: 0)
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        index >= 0 && index < count ? self[index] : nil
    }
}

extension View {
    /// Applies a strikethrough to rich text block rows when a checklist item is done.
    func strikethroughStyle(_ enabled: Bool) -> some View {
        self.opacity(enabled ? 0.75 : 1)
    }
}
