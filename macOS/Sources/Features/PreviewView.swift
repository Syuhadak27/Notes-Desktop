import SwiftUI

/* ============================================================
   Read-only preview (port of Android PreviewScreen.kt)
   ============================================================ */

struct PreviewView: View {
    var noteId: String
    @ObservedObject var env: AppEnvironment
    @Environment(\.catatan) private var c

    private var note: Note? { env.repo.store.notes.first { $0.id == noteId } }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                AppIconButton(icon: "chevron.left", label: "Kembali") { env.pop() }
                VStack(alignment: .leading, spacing: 1) {
                    Text("Pratinjau catatan").font(.system(size: 18, weight: .bold)).foregroundStyle(c.text)
                    Text("Hanya baca · di sampah").font(.system(size: 11)).foregroundStyle(c.text3)
                }
                Spacer()
                AppIconButton(icon: "ellipsis", label: "Menu catatan") {
                    env.openModal(.noteMenu(noteId: noteId, fromEditor: false))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            AppDivider()

            if let note = note {
                noteBody(note)
                HStack(spacing: 8) {
                    AppButton(text: "Pulihkan", type: .primary, block: true) {
                        env.restoreNotes([note.id]); env.pop()
                    }
                    AppButton(text: "Hapus permanen", type: .dangerGhost, icon: "trash", block: true) {
                        env.deletePermanently([note.id])
                    }
                }
                .padding(12)
            } else {
                Spacer()
                Text("Catatan tidak ditemukan.").font(.system(size: 12)).foregroundStyle(c.text3)
                Spacer()
            }
        }
        .background(c.bg)
    }

    private func noteBody(_ note: Note) -> some View {
        let store = env.repo.store
        let folder = note.categoryId.flatMap { id in store.categories.first { $0.id == id } }
        let blocks = HtmlCodec.parse(note.content)
        let checks = HtmlCodec.countChecklist(note.content)
        let font = note.font ?? store.settings.editorFont

        return ScrollView {
            ZStack(alignment: .topLeading) {
                if let color = note.color {
                    parseHex(color).opacity(0.12)
                }
                PaperBackground(paper: note.paper, tint: c.text3.opacity(c.isDark ? 0.28 : 0.22))

                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 6) {
                        if let folder = folder {
                            HStack(spacing: 4) {
                                Image(systemName: FolderIcons.symbol(folder.icon)).font(.system(size: 9))
                                    .foregroundStyle(parseHex(folder.color))
                                Text(folder.name).font(.system(size: 10)).foregroundStyle(c.text)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(parseHex(folder.color).opacity(0.15)))
                        }
                        Text("Di sampah")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(c.danger)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(c.dangerSoft))
                    }

                    Text(note.title.isEmpty ? "Tanpa judul" : note.title)
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(c.text)
                        .padding(.top, 10)

                    Text("Dibuat \(fmtDateTime(note.createdAt))")
                        .font(.system(size: 10.5)).foregroundStyle(c.text3).padding(.top, 6)
                    if let deletedAt = note.deletedAt {
                        Text("Dihapus \(fmtDateTime(deletedAt))")
                            .font(.system(size: 10.5)).foregroundStyle(c.text3)
                    }
                    if checks.0 > 0 {
                        Text("\(checks.1)/\(checks.0) tugas selesai · \(note.wordCount) kata")
                            .font(.system(size: 10.5)).foregroundStyle(c.text3).padding(.top, 1)
                    }

                    AppDivider().padding(.vertical, 12)

                    ForEach(blocks) { block in
                        StaticBlockView(block: block, fontName: font).padding(.bottom, 2)
                    }

                    Text("Terakhir diubah \(relativeTime(note.updatedAt))")
                        .font(.system(size: 10)).foregroundStyle(c.text3)
                        .padding(.top, 14)
                        .padding(.bottom, 26)
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
            }
        }
    }
}

/* ============================================================
   Static block renderer (preview / version preview)
   ============================================================ */

struct StaticBlockView: View {
    var block: Block
    var fontName: String = "sans"
    @Environment(\.catatan) private var c

    var body: some View {
        switch block.kind {
        case .paragraph:
            Text(marked(block.text, block.marks))
                .font(editorFont(fontName, size: 14))
                .lineSpacing(3)
                .foregroundStyle(c.text)
                .frame(maxWidth: .infinity, alignment: alignFor(block.align))
                .padding(.vertical, 3)
        case .heading(let level):
            Text(marked(block.text, block.marks))
                .font(.system(size: level == 1 ? 20 : level == 2 ? 17 : 15, weight: .bold))
                .foregroundStyle(c.text)
                .frame(maxWidth: .infinity, alignment: alignFor(block.align))
                .padding(.top, 8)
                .padding(.bottom, 2)
        case .quote:
            Text(marked(block.text, block.marks))
                .font(editorFont(fontName, size: 13.5))
                .italic()
                .foregroundStyle(c.text2)
                .padding(.horizontal, 11)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 9).fill(c.accentSofter))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(c.accentSoft, lineWidth: 1))
                .padding(.vertical, 4)
        case .code:
            Text(block.text)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(c.text)
                .padding(11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 9).fill(c.surface2))
                .padding(.vertical, 4)
        case .checklist:
            VStack(alignment: .leading, spacing: 5) {
                ForEach(block.items) { item in
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 12))
                            .foregroundStyle(item.done ? c.accentStrong : c.borderStrong)
                            .padding(.top, 2)
                        Text(marked(item.text, item.marks))
                            .font(editorFont(fontName, size: 13.5))
                            .strikethrough(item.done)
                            .foregroundStyle(item.done ? c.text3 : c.text)
                    }
                }
            }
            .padding(.vertical, 3)
        case .bulletList:
            VStack(alignment: .leading, spacing: 5) {
                ForEach(block.items) { item in
                    HStack(alignment: .top, spacing: 7) {
                        Text("•").font(.system(size: 13.5)).foregroundStyle(c.accentStrong)
                        Text(marked(item.text, item.marks)).font(editorFont(fontName, size: 13.5)).foregroundStyle(c.text)
                    }
                }
            }
            .padding(.vertical, 3)
        case .numberedList:
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(block.items.indices), id: \.self) { index in
                    let item = block.items[index]
                    HStack(alignment: .top, spacing: 7) {
                        Text("\(index + 1).").font(.system(size: 13)).foregroundStyle(c.accentStrong)
                        Text(marked(item.text, item.marks)).font(editorFont(fontName, size: 13.5)).foregroundStyle(c.text)
                    }
                }
            }
            .padding(.vertical, 3)
        case .divider:
            AppDivider().padding(.vertical, 8)
        case .image:
            VStack(alignment: .leading, spacing: 3) {
                MediaImageView(src: block.src, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .frame(maxHeight: 420)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                if !block.alt.isEmpty {
                    Text(block.alt).font(.system(size: 10)).foregroundStyle(c.text3)
                }
            }
            .padding(.vertical, 4)
        case .audio:
            AudioPlayerRow(src: block.src)
                .padding(.vertical, 3)
        case .table:
            VStack(spacing: 0) {
                ForEach(block.rows.indices, id: \.self) { r in
                    HStack(spacing: 0) {
                        ForEach(block.rows[r].indices, id: \.self) { col in
                            Text(block.rows[r][col])
                                .font(.system(size: 11, weight: block.header && r == 0 ? .bold : .regular))
                                .foregroundStyle(block.header && r == 0 ? c.text : c.text2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(6)
                                .background(block.header && r == 0 ? c.surface2 : .clear)
                        }
                    }
                    if r < block.rows.count - 1 { AppDivider() }
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(c.border, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .padding(.vertical, 5)
        }
    }

    private func marked(_ text: String, _ marks: [Mark]) -> AttributedString {
        markedAttributedString(text, marks: marks, baseColor: c.text, accentColor: c.accentStrong)
    }

    private func alignFor(_ align: Int) -> Alignment {
        switch align {
        case 1: return .center
        case 2: return .trailing
        default: return .leading
        }
    }
}
