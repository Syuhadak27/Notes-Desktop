import SwiftUI
import AppKit

/* ============================================================
   Note rows and cards (port of Android NoteItems.kt)
   ============================================================ */

private let imageCache = NSCache<NSString, NSImage>()

func loadMediaImage(_ src: String) -> NSImage? {
    if src.isEmpty { return nil }
    if let cached = imageCache.object(forKey: src as NSString) { return cached }
    var image: NSImage?
    if src.hasPrefix(MediaStore.prefix) {
        if let url = MediaStore.shared.fileFor(src) {
            image = NSImage(contentsOf: url)
        }
    } else if src.hasPrefix("data:"), let comma = src.firstIndex(of: ",") {
        let payload = String(src[src.index(after: comma)...])
        if let data = Data(base64Encoded: payload, options: [.ignoreUnknownCharacters]) {
            image = NSImage(data: data)
        }
    } else if src.hasPrefix("http"), let url = URL(string: src) {
        image = NSImage(contentsOf: url)
    } else if let url = URL(string: src) {
        image = NSImage(contentsOf: url)
    }
    if let image = image {
        imageCache.setObject(image, forKey: src as NSString)
    }
    return image
}

struct MediaImageView: View {
    var src: String
    var contentMode: ContentMode = .fill

    var body: some View {
        Group {
            if let image = loadMediaImage(src) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: contentMode)
            } else {
                ZStack {
                    Color.secondary.opacity(0.12)
                    Image(systemName: "photo").foregroundStyle(.secondary)
                }
            }
        }
        .clipped()
    }
}

/// Highlight matched words (port of Android highlight()).
func highlighted(_ text: String, query: String, color: Color) -> AttributedString {
    let words = query.split(whereSeparator: { $0.isWhitespace })
        .map(String.init)
        .filter { $0.count > 1 && !$0.contains(":") && !$0.hasPrefix("#") }
    guard !words.isEmpty else { return AttributedString(text) }
    let ns = text as NSString
    let lower = text.lowercased() as NSString
    var found: [NSRange] = []
    for word in words {
        let lw = word.lowercased()
        var search = NSRange(location: 0, length: lower.length)
        while true {
            let r = lower.range(of: lw, options: [], range: search)
            if r.location == NSNotFound { break }
            found.append(r)
            let next = r.location + max(r.length, 1)
            if next >= lower.length { break }
            search = NSRange(location: next, length: lower.length - next)
        }
    }
    guard !found.isEmpty else { return AttributedString(text) }
    found.sort { $0.location < $1.location }
    var merged: [NSRange] = []
    for r in found {
        if let last = merged.last, r.location <= last.location + last.length {
            merged[merged.count - 1] = NSRange(location: last.location,
                                              length: max(last.length, r.location + r.length - last.location))
        } else {
            merged.append(r)
        }
    }
    var out = AttributedString()
    var cursor = 0
    for r in merged {
        if r.location > cursor {
            out.append(AttributedString(ns.substring(with: NSRange(location: cursor, length: r.location - cursor))))
        }
        var part = AttributedString(ns.substring(with: r))
        part.backgroundColor = color
        out.append(part)
        cursor = r.location + r.length
    }
    if cursor < ns.length {
        out.append(AttributedString(ns.substring(from: cursor)))
    }
    return out
}

/// Shared context menu for a note.
struct NoteContextMenu: View {
    var note: Note
    @ObservedObject var env: AppEnvironment

    var body: some View {
        Button("Buka catatan") { env.openNote(note) }
        Button(note.isPinned ? "Lepas sematan" : "Sematkan") {
            env.togglePin([note.id], value: !note.isPinned)
        }
        Button(note.isFavorite ? "Hapus dari favorit" : "Tambahkan ke favorit") {
            env.toggleFavorite([note.id], value: !note.isFavorite)
        }
        Button(note.isArchived ? "Keluarkan dari arsip" : "Arsipkan") {
            env.toggleArchive([note.id], value: !note.isArchived)
        }
        Divider()
        Button("Pindahkan ke folder") { env.openModal(.moveToFolder(noteIds: [note.id])) }
        Button(note.isLocked ? "Buka kunci" : "Kunci catatan") {
            env.repo.setNoteFlags([note.id], now: nowMs()) { n in
                var copy = n; copy.isLocked = !note.isLocked; return copy
            }
        }
        Button("Buat salinan") { env.repo.duplicateNote(note.id, now: nowMs()) }
        Button("Pilih") { env.enterSelection(note.id) }
        Divider()
        if note.isDeleted {
            Button("Pulihkan") { env.restoreNotes([note.id]) }
            Button("Hapus permanen", role: .destructive) { env.deletePermanently([note.id]) }
        } else {
            Button("Pindahkan ke sampah", role: .destructive) { env.trashNotes([note.id]) }
        }
    }
}

struct MiniBadge: View {
    var icon: String
    var label: String
    var bg: Color
    var fg: Color

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: 8, weight: .medium))
            .foregroundStyle(fg)
            .frame(width: 17, height: 17)
            .background(RoundedRectangle(cornerRadius: 5).fill(bg))
            .help(label)
    }
}

/* ============================================================
   List row
   ============================================================ */

struct NoteRow: View {
    var note: Note
    var folderName: String?
    var folderColor: String?
    var query: String = ""
    var isTrash: Bool
    @ObservedObject var env: AppEnvironment
    @Environment(\.catatan) private var c

    private var preview: String { HtmlCodec.notePreview(note, max: 260) }
    private var title: String { note.title.isEmpty ? "Tanpa judul" : note.title }
    private var checks: (Int, Int) { HtmlCodec.countChecklist(note.content) }
    private var allTags: [String] { HtmlCodec.noteTags(note) }
    private var hasImage: Bool { HtmlCodec.hasImage(note.content) }
    private var timeLabel: String {
        isTrash ? relativeTime(note.deletedAt ?? note.updatedAt) : noteTimeLabel(note.updatedAt)
    }
    private var daysLeft: Int { isTrash ? trashDaysLeft(note.deletedAt) : -1 }
    private var isSelected: Bool { env.selected.contains(note.id) }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            if env.selectionMode {
                ZStack {
                    Circle()
                        .fill(isSelected ? c.accent : c.surface3)
                        .overlay(Circle().strokeBorder(isSelected ? c.accent : c.borderStrong, lineWidth: 1.5))
                    if isSelected {
                        Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                    }
                }
                .frame(width: 20, height: 20)
                .padding(.top, 2)
                .padding(.trailing, 9)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(highlighted(title, query: query, color: c.accent.opacity(0.24)))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(note.title.isEmpty ? c.text3 : c.text)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    HStack(spacing: 3) {
                        if note.isPinned { MiniBadge(icon: "pin.fill", label: "Disematkan", bg: c.accentSoft, fg: c.accentStrong) }
                        if note.isFavorite { MiniBadge(icon: "star.fill", label: "Favorit", bg: Color(hex: 0xF5B428).opacity(0.16), fg: Color(hex: 0xC78A0A)) }
                        if note.isLocked { MiniBadge(icon: "lock.fill", label: "Dikunci", bg: c.accentSofter, fg: c.accentStrong) }
                        if HtmlCodec.hasAudio(note.content) { MiniBadge(icon: "mic.fill", label: "Rekaman", bg: c.surface3, fg: c.text2) }
                    }
                }

                if !preview.isEmpty {
                    Text(highlighted(preview, query: query, color: c.accent.opacity(0.24)))
                        .font(.system(size: 12))
                        .foregroundStyle(c.text2)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }

                HStack(spacing: 7) {
                    if let folderName = folderName {
                        Circle().fill(folderColor.map { parseHex($0) } ?? c.accent).frame(width: 6, height: 6)
                        Text(folderName).font(.system(size: 10)).foregroundStyle(c.text3).lineLimit(1)
                    }
                    ForEach(Array(allTags.prefix(2)), id: \.self) { tag in
                        Text("#\(tag)").font(.system(size: 10)).foregroundStyle(c.text3).lineLimit(1)
                    }
                    if allTags.count > 2 {
                        Text("+\(allTags.count - 2)").font(.system(size: 10)).foregroundStyle(c.text3)
                    }
                    if checks.0 > 0 {
                        Image(systemName: "checkmark.circle").font(.system(size: 9)).foregroundStyle(c.text3)
                        Text("\(checks.1)/\(checks.0)").font(.system(size: 10)).foregroundStyle(c.text3)
                    }
                    if hasImage {
                        Image(systemName: "photo").font(.system(size: 9)).foregroundStyle(c.text3)
                        Text("Gambar").font(.system(size: 10)).foregroundStyle(c.text3)
                    }
                    if isTrash {
                        Text("\(daysLeft) hari lagi")
                            .font(.system(size: 10))
                            .foregroundStyle(daysLeft <= 3 ? c.danger : c.text3)
                    }
                }
            }

            if hasImage {
                MediaImageView(src: HtmlCodec.firstImageSrc(note.content))
                    .frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(c.border, lineWidth: 1))
                    .padding(.leading, 8)
            }

            VStack(alignment: .trailing, spacing: 2) {
                Text(timeLabel).font(.system(size: 10)).foregroundStyle(c.text3).lineLimit(1)
                Button {
                    env.openModal(.noteMenu(noteId: note.id, fromEditor: false))
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(c.text2)
                        .frame(width: 26, height: 26)
                        .background(RoundedRectangle(cornerRadius: 7).fill(c.surface2))
                }
                .buttonStyle(.plain)
                .help("Menu catatan")
            }
            .padding(.leading, 6)
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(isSelected ? c.accentSoft : c.surface))
        .overlay(RoundedRectangle(cornerRadius: 14)
            .strokeBorder(isSelected ? c.accent.opacity(0.55) : c.border, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .onTapGesture {
            if env.selectionMode { env.toggleSelect(note.id) } else { env.openNote(note) }
        }
        .contextMenu {
            NoteContextMenu(note: note, env: env)
        }
    }
}

/* ============================================================
   Grid card
   ============================================================ */

struct NoteGridCard: View {
    var note: Note
    var folderName: String?
    var folderColor: String?
    var query: String = ""
    var isTrash: Bool
    @ObservedObject var env: AppEnvironment
    @Environment(\.catatan) private var c

    private var preview: String { HtmlCodec.notePreview(note, max: 200) }
    private var title: String { note.title.isEmpty ? "Tanpa judul" : note.title }
    private var checks: (Int, Int) { HtmlCodec.countChecklist(note.content) }
    private var tags: [String] { Array(HtmlCodec.noteTags(note).prefix(2)) }
    private var hasImage: Bool { HtmlCodec.hasImage(note.content) }
    private var timeLabel: String {
        isTrash ? relativeTime(note.deletedAt ?? note.updatedAt) : noteTimeLabel(note.updatedAt)
    }
    private var isSelected: Bool { env.selected.contains(note.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top, spacing: 4) {
                if env.selectionMode {
                    ZStack {
                        Circle().fill(isSelected ? c.accent : c.surface3)
                            .overlay(Circle().strokeBorder(isSelected ? c.accent : c.borderStrong, lineWidth: 1.5))
                        if isSelected {
                            Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.white)
                        }
                    }
                    .frame(width: 17, height: 17)
                    .padding(.top, 3)
                }
                Text(highlighted(title, query: query, color: c.accent.opacity(0.24)))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(note.title.isEmpty ? c.text3 : c.text)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 3) {
                    if note.isPinned { MiniBadge(icon: "pin.fill", label: "Disematkan", bg: c.accentSoft, fg: c.accentStrong) }
                    if note.isFavorite { MiniBadge(icon: "star.fill", label: "Favorit", bg: Color(hex: 0xF5B428).opacity(0.16), fg: Color(hex: 0xC78A0A)) }
                    if note.isLocked { MiniBadge(icon: "lock.fill", label: "Dikunci", bg: c.accentSofter, fg: c.accentStrong) }
                }
            }

            Text(highlighted(preview, query: query, color: c.accent.opacity(0.24)))
                .font(.system(size: 11.5))
                .foregroundStyle(c.text2)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)

            if hasImage {
                MediaImageView(src: HtmlCodec.firstImageSrc(note.content))
                    .frame(height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }

            Spacer(minLength: 2)

            HStack(spacing: 5) {
                Text(timeLabel).font(.system(size: 9.5)).foregroundStyle(c.text3).lineLimit(1)
                if let folderName = folderName {
                    Circle().fill(folderColor.map { parseHex($0) } ?? c.accent).frame(width: 5, height: 5)
                    Text(folderName).font(.system(size: 9.5)).foregroundStyle(c.text3).lineLimit(1)
                }
                if checks.0 > 0 {
                    Text("\(checks.1)/\(checks.0)").font(.system(size: 9.5)).foregroundStyle(c.text3)
                }
                Spacer()
                Button {
                    env.openModal(.noteMenu(noteId: note.id, fromEditor: false))
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(c.text2)
                        .frame(width: 22, height: 22)
                        .background(RoundedRectangle(cornerRadius: 6).fill(c.surface2))
                }
                .buttonStyle(.plain)
            }

            if !tags.isEmpty {
                HStack(spacing: 4) {
                    ForEach(tags, id: \.self) { t in
                        Text("#\(t)")
                            .font(.system(size: 9))
                            .foregroundStyle(c.text3)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(RoundedRectangle(cornerRadius: 4).fill(c.surface2))
                    }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 140, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14).fill(isSelected ? c.accentSoft : c.surface))
        .overlay(RoundedRectangle(cornerRadius: 14)
            .strokeBorder(isSelected ? c.accent.opacity(0.55) : c.border, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .onTapGesture {
            if env.selectionMode { env.toggleSelect(note.id) } else { env.openNote(note) }
        }
        .contextMenu {
            NoteContextMenu(note: note, env: env)
        }
    }
}

struct GroupHeader: View {
    var label: String
    var count: Int
    @Environment(\.catatan) private var c

    var body: some View {
        HStack(spacing: 6) {
            Text(label).font(.system(size: 11, weight: .bold)).foregroundStyle(c.text2)
            Text("\(count)")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(c.text3)
                .padding(.horizontal, 5)
                .frame(height: 17)
                .background(Capsule().fill(c.surface3))
            Spacer()
        }
        .padding(.horizontal, 3)
        .padding(.top, 12)
        .padding(.bottom, 5)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}
