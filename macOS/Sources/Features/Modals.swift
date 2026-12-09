import SwiftUI
import AppKit

/* ============================================================
   All modal sheets (port of Android Modals.kt)
   ============================================================ */

struct ModalHost: View {
    @ObservedObject var env: AppEnvironment
    var modal: Modal

    var body: some View {
        switch modal {
        case .confirm(let data):
            ConfirmModal(env: env, data: data)
        case .pageMenu:
            PageMenuModal(env: env)
        case .sortSheet:
            SortSheetModal(env: env)
        case .noteMenu(let noteId, let fromEditor):
            NoteMenuModal(env: env, noteId: noteId, fromEditor: fromEditor)
        case .moveToFolder(let noteIds):
            MoveToFolderModal(env: env, noteIds: noteIds)
        case .folderForm(let categoryId):
            FolderFormModal(env: env, categoryId: categoryId)
        case .folderMenu(let categoryId):
            FolderMenuModal(env: env, categoryId: categoryId)
        case .noteStyle(let noteId):
            NoteStyleModal(env: env, noteId: noteId)
        case .noteInfo(let noteId):
            NoteInfoModal(env: env, noteId: noteId)
        case .versions(let noteId):
            VersionsModal(env: env, noteId: noteId)
        case .versionPreview(let noteId, let revisionId):
            VersionPreviewModal(env: env, noteId: noteId, revisionId: revisionId)
        case .searchTips:
            SearchTipsModal(env: env)
        case .about:
            AboutModal(env: env)
        case .importMode(let summary, let fileName):
            ImportModeModal(env: env, summary: summary, fileName: fileName)
        case .updateInfo:
            UpdateInfoModal(env: env)
        case .loginMerge(let uid, let localCount):
            LoginMergeModal(env: env, uid: uid, localCount: localCount)
        case .devicePairing:
            DevicePairingModal(env: env)
        }
    }
}

/* ============================================================
   Shared rows
   ============================================================ */

struct MenuItemRow: View {
    var icon: String
    var label: String
    var sub: String?
    var danger = false
    var action: () -> Void
    @Environment(\.catatan) private var c

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 13))
                    .foregroundStyle(danger ? c.danger : c.accentStrong)
                    .frame(width: 32, height: 32)
                    .background(RoundedRectangle(cornerRadius: 9).fill(danger ? c.dangerSoft : c.accentSofter))
                VStack(alignment: .leading, spacing: 1) {
                    Text(label)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(danger ? c.danger : c.text)
                    if let sub = sub {
                        Text(sub).font(.system(size: 10)).foregroundStyle(c.text3)
                            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .contentShape(RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(.plain)
    }
}

struct RadioRow: View {
    var selected: Bool
    var label: String
    var sub: String
    var action: () -> Void
    @Environment(\.catatan) private var c

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14))
                    .foregroundStyle(selected ? c.accentStrong : c.text3)
                VStack(alignment: .leading, spacing: 1) {
                    Text(label).font(.system(size: 12.5, weight: .medium)).foregroundStyle(c.text)
                    Text(sub).font(.system(size: 10)).foregroundStyle(c.text3)
                }
                Spacer()
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct FolderPickRow: View {
    var icon: String
    var color: String?
    var label: String
    var sub: String?
    var checked: Bool
    var action: () -> Void
    @Environment(\.catatan) private var c

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 13))
                    .foregroundStyle(color.map { parseHex($0) } ?? c.text2)
                    .frame(width: 32, height: 32)
                    .background(RoundedRectangle(cornerRadius: 9)
                        .fill(color.map { parseHex($0).opacity(0.16) } ?? c.surface2))
                VStack(alignment: .leading, spacing: 1) {
                    Text(label).font(.system(size: 12.5, weight: .medium)).foregroundStyle(c.text)
                    if let sub = sub { Text(sub).font(.system(size: 10)).foregroundStyle(c.text3) }
                }
                Spacer()
                if checked {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13)).foregroundStyle(c.accentStrong)
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

func copyToClipboard(_ text: String) {
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    pasteboard.setString(text, forType: .string)
}

func shareText(_ text: String, subject: String) {
    guard let view = NSApp.keyWindow?.contentView else {
        copyToClipboard(text)
        return
    }
    let picker = NSSharingServicePicker(items: [text])
    picker.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    _ = subject
}

/* ============================================================
   1. Confirmation
   ============================================================ */

struct ConfirmModal: View {
    @ObservedObject var env: AppEnvironment
    var data: ConfirmData

    var body: some View {
        AppModal(title: data.title, onClose: { env.closeModal() },
                 footer: {
            ModalFooterButtons(confirmText: data.confirmText, onConfirm: {
                env.closeModal()
                data.action()
            }, onCancel: { env.closeModal() },
               confirmType: data.danger ? .danger : .primary)
        }) {
            if let message = data.message, !message.isEmpty {
                Text(message).font(.system(size: 12.5)).foregroundStyle(Color.secondary)
                    .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/* ============================================================
   1b. Login merge
   ============================================================ */

struct LoginMergeModal: View {
    @ObservedObject var env: AppEnvironment
    var uid: String
    var localCount: Int
    @Environment(\.catatan) private var c

    var body: some View {
        AppModal(icon: "person.fill", title: "Gabungkan catatan lokal?",
                 subtitle: "Akun Google sudah terhubung",
                 onClose: {
            env.finishLogin(uid: uid, mergeLocal: false)
        }, footer: {
            HStack(spacing: 7) {
                Spacer()
                AppButton(text: "Mulai dari cloud", type: .ghost) {
                    env.finishLogin(uid: uid, mergeLocal: false)
                }
                AppButton(text: "Gabungkan", type: .primary) {
                    env.finishLogin(uid: uid, mergeLocal: true)
                }
            }
        }) {
            Text(localCount > 0
                 ? "Perangkat ini punya \(localCount) catatan yang belum terhubung ke akun. Pilih “Gabungkan” untuk mengunggahnya ke akun ini, atau “Mulai dari cloud” untuk memakai data akun saja. Catatan lokal tetap tersimpan di perangkat dan bisa dipakai lagi setelah keluar akun."
                 : "Data lokal perangkat ini akan digabungkan ke akun Google-mu. Pilih “Mulai dari cloud” jika ingin memakai data akun saja.")
                .font(.system(size: 12.5)).foregroundStyle(c.text2)
                .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/* ============================================================
   2. Page menu
   ============================================================ */

struct PageMenuModal: View {
    @ObservedObject var env: AppEnvironment

    var body: some View {
        AppModal(icon: "line.3.horizontal", title: "Menu halaman",
                 onClose: { env.closeModal() },
                 footer: {
            AppButton(text: "Batal", type: .ghost, block: true) { env.closeModal() }
        }) {
            switch env.screen {
            case .settings:
                MenuItemRow(icon: "arrow.down.circle", label: "Ekspor backup") {
                    env.closeModal(); env.exportBackup()
                }
                MenuItemRow(icon: "arrow.up.circle", label: "Impor backup") { env.importBackup() }
                AppDivider().padding(.vertical, 4)
                MenuItemRow(icon: "info.circle", label: "Tentang aplikasi") { env.openModal(.about) }
            case .folders:
                MenuItemRow(icon: "folder.badge.plus", label: "Folder baru") {
                    env.openModal(.folderForm(categoryId: nil))
                }
                MenuItemRow(icon: "plus", label: "Catatan baru") {
                    env.closeModal(); env.newNote()
                }
                MenuItemRow(icon: "arrow.up.arrow.down", label: "Urutkan & tampilan") {
                    env.openModal(.sortSheet)
                }
                AppDivider().padding(.vertical, 4)
                MenuItemRow(icon: "arrow.down.circle", label: "Ekspor backup") {
                    env.closeModal(); env.exportBackup()
                }
            default:
                if !env.selectionMode {
                    MenuItemRow(icon: "checkmark.circle", label: "Pilih catatan") {
                        env.closeModal(); env.enterSelectionFromToolbar()
                    }
                }
                MenuItemRow(icon: "arrow.up.arrow.down", label: "Urutkan & tampilan") { env.openModal(.sortSheet) }
                MenuItemRow(icon: "square.grid.2x2",
                            label: env.settings.viewMode == "list" ? "Ubah ke tampilan grid" : "Ubah ke tampilan daftar") {
                    env.closeModal()
                    env.updateSettings { s in
                        var copy = s; copy.viewMode = s.viewMode == "list" ? "grid" : "list"; return copy
                    }
                }
                MenuItemRow(icon: "plus", label: "Catatan baru") { env.closeModal(); env.newNote() }
                MenuItemRow(icon: "folder.badge.plus", label: "Folder baru") {
                    env.openModal(.folderForm(categoryId: nil))
                }
                AppDivider().padding(.vertical, 4)
                MenuItemRow(icon: "arrow.down.circle", label: "Ekspor backup") {
                    env.closeModal(); env.exportBackup()
                }
                MenuItemRow(icon: "printer", label: "Cetak / simpan PDF") {
                    env.closeModal()
                    if let note = currentPrintableNote {
                        printNote(note, categories: env.repo.store.categories)
                    } else {
                        env.showToast("Buka catatan untuk mencetaknya", kind: "info")
                    }
                }
                if env.screen == .trash {
                    AppDivider().padding(.vertical, 4)
                    MenuItemRow(icon: "trash.slash", label: "Kosongkan sampah", danger: true) {
                        env.closeModal(); env.emptyTrash()
                    }
                }
            }
        }
    }

    private var currentPrintableNote: Note? {
        switch env.screen {
        case .editor(let id), .preview(let id): return env.repo.note(id)
        default: return nil
        }
    }
}

/* ============================================================
   3. Sort & view
   ============================================================ */

struct SortSheetModal: View {
    @ObservedObject var env: AppEnvironment
    @State private var sort = ""
    @State private var view = ""
    @State private var grouped = true

    var body: some View {
        AppModal(icon: "arrow.up.arrow.down", title: "Urutkan & tampilan",
                 onClose: { env.closeModal() },
                 footer: {
            ModalFooterButtons(confirmText: "Terapkan", onConfirm: {
                env.updateSettings { s in
                    var copy = s
                    copy.sortBy = sort; copy.viewMode = view; copy.groupByDate = grouped
                    return copy
                }
                env.closeModal()
            }, onCancel: { env.closeModal() })
        }) {
            SectionLabel(text: "Urutkan berdasarkan")
            ForEach(sortOptions.indices, id: \.self) { i in
                let option = sortOptions[i]
                RadioRow(selected: sort == option.0, label: option.1, sub: option.2) { sort = option.0 }
            }
            AppDivider().padding(.vertical, 6)
            Text("Tampilan").font(.system(size: 12.5, weight: .medium)).padding(.horizontal, 7)
            SegmentedControl(options: [("list", "Daftar"), ("grid", "Grid")], value: view) { view = $0 }
                .padding(.horizontal, 7)
            SwitchRow(title: "Kelompokkan per tanggal", subtitle: "Hari ini, kemarin, dan seterusnya",
                      checked: grouped) { grouped = $0 }
        }
        .onAppear {
            sort = env.settings.sortBy
            view = env.settings.viewMode
            grouped = env.settings.groupByDate
        }
    }
}

/* ============================================================
   4. Note menu
   ============================================================ */

struct NoteMenuModal: View {
    @ObservedObject var env: AppEnvironment
    var noteId: String
    var fromEditor: Bool
    @Environment(\.catatan) private var c

    private var note: Note? { env.repo.note(noteId) }

    var body: some View {
        if let note = note {
            let store = env.repo.store
            let category = note.categoryId.flatMap { id in store.categories.first { $0.id == id } }
            let tags = HtmlCodec.noteTags(note)
            let subtitle = !note.title.isEmpty ? note.title
                : (!tags.isEmpty ? tags.map { "#\($0)" }.joined(separator: " ") : "Tanpa judul")

            AppModal(icon: note.isDeleted ? "trash" : "note.text",
                     title: "Opsi catatan", subtitle: subtitle,
                     onClose: { env.closeModal() },
                     footer: {
                AppButton(text: "Batal", type: .ghost, block: true) { env.closeModal() }
            }) {
                if note.isDeleted {
                    MenuItemRow(icon: "arrow.uturn.backward", label: "Pulihkan catatan",
                                sub: "Kembalikan ke daftar catatan") {
                        env.closeModal(); env.restoreNotes([note.id])
                    }
                    MenuItemRow(icon: "doc.on.doc", label: "Salin teks", sub: "Salin judul dan isi catatan") {
                        copyToClipboard(noteText(note)); env.showToast("Teks catatan disalin"); env.closeModal()
                    }
                    AppDivider().padding(.vertical, 4)
                    MenuItemRow(icon: "trash", label: "Hapus permanen",
                                sub: "Tidak dapat dikembalikan", danger: true) {
                        env.runAfterSheet { env.deletePermanently([note.id]) }
                    }
                } else {
                    if !fromEditor {
                        MenuItemRow(icon: "pencil", label: "Buka catatan") {
                            env.closeModal(); env.openNote(note)
                        }
                    }
                    MenuItemRow(icon: "pin", label: note.isPinned ? "Lepas sematan" : "Sematkan di atas") {
                        env.closeModal(); env.togglePin([note.id], value: !note.isPinned)
                    }
                    MenuItemRow(icon: "star", label: note.isFavorite ? "Hapus dari favorit" : "Tambahkan ke favorit") {
                        env.closeModal(); env.toggleFavorite([note.id], value: !note.isFavorite)
                    }
                    MenuItemRow(icon: "archivebox", label: note.isArchived ? "Keluarkan dari arsip" : "Arsipkan") {
                        env.closeModal(); env.toggleArchive([note.id], value: !note.isArchived)
                    }
                    MenuItemRow(icon: note.isLocked ? "lock.open" : "lock",
                                label: note.isLocked ? "Buka kunci catatan" : "Kunci catatan",
                                sub: "Catatan hanya bisa dibaca saat dikunci") {
                        env.closeModal()
                        env.repo.setNoteFlags([note.id], now: nowMs()) { n in
                            var copy = n; copy.isLocked = !note.isLocked; return copy
                        }
                        env.showToast(note.isLocked ? "Kunci catatan dilepas" : "Catatan dikunci")
                    }
                    MenuItemRow(icon: "folder", label: "Pindahkan ke folder",
                                sub: category?.name ?? "Tanpa folder") {
                        env.openModal(.moveToFolder(noteIds: [note.id]))
                    }
                    AppDivider().padding(.vertical, 4)
                    MenuItemRow(icon: "paintpalette", label: "Ganti tampilan", sub: "Warna, kertas, dan huruf") {
                        env.openModal(.noteStyle(noteId: note.id))
                    }
                    MenuItemRow(icon: "clock.arrow.circlepath", label: "Riwayat versi",
                                sub: "Lihat perubahan sebelumnya") {
                        env.openModal(.versions(noteId: note.id))
                    }
                    MenuItemRow(icon: "doc.on.doc", label: "Buat salinan") {
                        env.closeModal()
                        env.repo.duplicateNote(note.id, now: nowMs())
                        env.showToast("Salinan catatan dibuat")
                    }
                    MenuItemRow(icon: "doc.on.doc", label: "Salin teks", sub: "Salin judul dan isi catatan") {
                        copyToClipboard(noteText(note)); env.showToast("Teks catatan disalin"); env.closeModal()
                    }
                    MenuItemRow(icon: "square.and.arrow.up", label: "Bagikan") {
                        env.closeModal()
                        shareText(noteText(note), subject: note.title.isEmpty ? "Catatan" : note.title)
                    }
                    MenuItemRow(icon: "doc.text", label: "Ekspor Markdown") {
                        env.closeModal()
                        var exported = note
                        exported.content = MediaStore.shared.exportContent(note.content)
                        env.exportMarkdown(Backup.toMarkdown([exported], store.categories))
                    }
                    MenuItemRow(icon: "info.circle", label: "Info catatan") { env.openModal(.noteInfo(noteId: note.id)) }
                    AppDivider().padding(.vertical, 4)
                    MenuItemRow(icon: "trash", label: "Pindahkan ke sampah", danger: true) {
                        env.runAfterSheet { env.trashNotes([note.id]) }
                    }
                }
            }
        }
    }

    private func noteText(_ note: Note) -> String {
        var out = ""
        if !note.title.isEmpty { out += note.title + "\n\n" }
        out += note.plainText.isEmpty ? HtmlCodec.htmlToText(note.content) : note.plainText
        return out
    }
}

/* ============================================================
   5. Move to folder
   ============================================================ */

struct MoveToFolderModal: View {
    @ObservedObject var env: AppEnvironment
    var noteIds: [String]

    var body: some View {
        let store = env.repo.store
        let notes = store.notes.filter { noteIds.contains($0.id) }
        let distinct = Set(notes.map { $0.categoryId ?? "" })
        let currentId: String? = distinct.count == 1 ? (distinct.first?.isEmpty == true ? nil : distinct.first) : nil
        let noneChecked = distinct.count == 1 && distinct.first == ""
        let counts = Query.folderCounts(store.notes)
        let title = noteIds.count == 1 ? "Pindahkan ke folder" : "Pindahkan \(noteIds.count) catatan"

        AppModal(icon: "folder", title: title, onClose: { env.closeModal() },
                 footer: {
            AppButton(text: "Batal", type: .ghost, block: true) { env.closeModal() }
        }) {
            FolderPickRow(icon: "folder", color: nil, label: "Tanpa folder", sub: nil,
                          checked: noneChecked) {
                env.closeModal(); env.moveToFolder(noteIds, folderId: nil)
            }
            ForEach(store.categories) { category in
                FolderPickRow(icon: FolderIcons.symbol(category.icon), color: category.color,
                              label: category.name, sub: "\(counts[category.id] ?? 0) catatan",
                              checked: category.id == currentId) {
                    env.closeModal(); env.moveToFolder(noteIds, folderId: category.id)
                }
            }
        }
    }
}

/* ============================================================
   6. Folder form
   ============================================================ */

struct FolderFormModal: View {
    @ObservedObject var env: AppEnvironment
    var categoryId: String?
    @Environment(\.catatan) private var c

    @State private var name = ""
    @State private var color = folderColors.first ?? "#5b7cfa"
    @State private var iconName = "folder"
    @State private var showError = false
    @State private var initialized = false

    private var existing: Category? {
        categoryId.flatMap { id in env.repo.store.categories.first { $0.id == id } }
    }
    private var editing: Bool { existing != nil }

    var body: some View {
        AppModal(icon: "folder.badge.plus", title: editing ? "Ubah folder" : "Folder baru",
                 onClose: { env.closeModal() },
                 footer: {
            ModalFooterButtons(confirmText: editing ? "Simpan perubahan" : "Buat folder",
                               onConfirm: save, onCancel: { env.closeModal() })
        }) {
            HStack(spacing: 10) {
                Image(systemName: FolderIcons.symbol(iconName))
                    .font(.system(size: 20))
                    .foregroundStyle(parseHex(color))
                    .frame(width: 46, height: 46)
                    .background(RoundedRectangle(cornerRadius: 13).fill(parseHex(color).opacity(0.16)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(name.trimmed.isEmpty ? "Folder baru" : name.trimmed)
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(c.text).lineLimit(1)
                    Text("Tampilan folder").font(.system(size: 10.5)).foregroundStyle(c.text3)
                }
                Spacer()
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 13).fill(c.surface2))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(c.border, lineWidth: 1))
            .padding(.bottom, 4)

            Text("Nama folder").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(c.text2)
            TextField("Contoh: Kuliah, Ide, Pekerjaan", text: $name)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10).fill(c.surface2))
                .overlay(RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(showError && name.trimmed.isEmpty ? c.danger : c.border, lineWidth: 1))
                .onChange(of: name) { _ in showError = false }
            if showError && name.trimmed.isEmpty {
                Text("Nama folder belum diisi.").font(.system(size: 10.5)).foregroundStyle(c.danger)
            }

            Text("Warna").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(c.text2).padding(.top, 4)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 8) {
                ForEach(folderColors, id: \.self) { hex in
                    let active = hex == color
                    ZStack {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(active ? parseHex(hex).opacity(0.18) : c.surface2)
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(active ? parseHex(hex) : c.border, lineWidth: active ? 2 : 1)
                        RoundedRectangle(cornerRadius: 6).fill(parseHex(hex)).frame(width: 20, height: 20)
                    }
                    .frame(height: 36)
                    .contentShape(Rectangle())
                    .onTapGesture { color = hex }
                }
            }

            Text("Ikon").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(c.text2).padding(.top, 4)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 8) {
                ForEach(folderIconKeys, id: \.self) { key in
                    let active = key == iconName
                    Image(systemName: FolderIcons.symbol(key))
                        .font(.system(size: 15))
                        .foregroundStyle(active ? c.accentStrong : c.text2)
                        .frame(maxWidth: .infinity)
                        .frame(height: 38)
                        .background(RoundedRectangle(cornerRadius: 9).fill(active ? c.accentSoft : c.surface2))
                        .overlay(RoundedRectangle(cornerRadius: 9)
                            .strokeBorder(active ? c.accent : c.border, lineWidth: 1))
                        .contentShape(Rectangle())
                        .onTapGesture { iconName = key }
                }
            }
        }
        .onAppear {
            guard !initialized else { return }
            initialized = true
            if let existing = existing {
                name = existing.name
                color = existing.color
                iconName = existing.icon
            }
        }
    }

    private func save() {
        let clean = name.trimmed
        if clean.isEmpty {
            showError = true
            return
        }
        if let existing = existing {
            env.updateFolder(Category(id: existing.id, name: clean, color: color, icon: iconName,
                                      createdAt: existing.createdAt, updatedAt: existing.updatedAt))
        } else {
            env.createFolder(name: clean, color: color, icon: iconName)
        }
        env.closeModal()
    }
}

/* ============================================================
   7. Folder menu
   ============================================================ */

struct FolderMenuModal: View {
    @ObservedObject var env: AppEnvironment
    var categoryId: String

    var body: some View {
        if let category = env.repo.store.categories.first(where: { $0.id == categoryId }) {
            let count = Query.folderCounts(env.repo.store.notes)[category.id] ?? 0
            AppModal(icon: FolderIcons.symbol(category.icon), title: "Opsi folder",
                     subtitle: category.name, onClose: { env.closeModal() },
                     footer: {
                AppButton(text: "Batal", type: .ghost, block: true) { env.closeModal() }
            }) {
                MenuItemRow(icon: "plus", label: "Catatan baru di folder ini") {
                    env.closeModal(); env.newNote(categoryId: category.id)
                }
                MenuItemRow(icon: "pencil", label: "Ubah nama & tampilan") {
                    env.openModal(.folderForm(categoryId: category.id))
                }
                MenuItemRow(icon: "doc.on.doc", label: "Salin nama folder") {
                    copyToClipboard(category.name)
                    env.closeModal()
                    env.showToast("Nama folder disalin")
                }
                AppDivider().padding(.vertical, 4)
                MenuItemRow(icon: "trash", label: "Hapus folder",
                            sub: count > 0 ? "\(count) catatan tidak ikut terhapus" : "Folder kosong",
                            danger: true) {
                    env.runAfterSheet { env.deleteFolder(category) }
                }
            }
        }
    }
}

/* ============================================================
   8. Note style
   ============================================================ */

struct NoteStyleModal: View {
    @ObservedObject var env: AppEnvironment
    var noteId: String
    @Environment(\.catatan) private var c

    @State private var color: String?
    @State private var paper = "blank"
    @State private var font = "sans"
    @State private var initialized = false

    var body: some View {
        let note = env.repo.store.notes.first { $0.id == noteId }
        AppModal(icon: "paintpalette", title: "Tampilan catatan",
                 onClose: { env.closeModal() },
                 footer: {
            ModalFooterButtons(confirmText: "Terapkan", onConfirm: {
                if let note = note {
                    var updated = note
                    updated.color = color
                    updated.paper = paper
                    updated.font = font
                    env.repo.upsertNote(updated)
                    env.showToast("Tampilan catatan diperbarui")
                }
                env.closeModal()
            }, onCancel: { env.closeModal() })
        }) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 13).fill(color.map { parseHex($0) } ?? c.surface)
                PaperBackground(paper: paper, tint: c.text3.opacity(0.25))
                    .clipShape(RoundedRectangle(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Contoh judul catatan").font(editorFont(font, size: 13)).bold().foregroundStyle(c.text)
                    Text("Ini pratinjau tampilan catatanmu.").font(editorFont(font, size: 11.5)).foregroundStyle(c.text2)
                    Text("Tulis, atur, dan baca dengan nyaman.").font(editorFont(font, size: 10.5)).foregroundStyle(c.text3)
                }
                .padding(12)
            }
            .frame(height: 110)
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(c.border, lineWidth: 1))

            SectionLabel(text: "Warna kertas")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 8) {
                ForEach(paperColorOptions.indices, id: \.self) { i in
                    let hex = paperColorOptions[i]
                    let active = hex == color
                    ZStack {
                        RoundedRectangle(cornerRadius: 9).fill(active ? c.accentSoft : c.surface2)
                        RoundedRectangle(cornerRadius: 9).strokeBorder(active ? c.accent : c.border, lineWidth: 1)
                        if let hex = hex {
                            RoundedRectangle(cornerRadius: 6).fill(parseHex(hex)).frame(width: 20, height: 20)
                        } else {
                            Image(systemName: "xmark").font(.system(size: 9)).foregroundStyle(active ? c.accentStrong : c.text3)
                        }
                    }
                    .frame(height: 34)
                    .contentShape(Rectangle())
                    .onTapGesture { color = hex }
                }
            }

            SectionLabel(text: "Jenis kertas")
            SegmentedControl(options: [("blank", "Polos"), ("lines", "Garis"),
                                       ("grid", "Kotak"), ("dots", "Titik")],
                             value: paper) { paper = $0 }
            SectionLabel(text: "Huruf")
            SegmentedControl(options: [("sans", "Sans"), ("serif", "Serif"), ("mono", "Mono")],
                             value: font) { font = $0 }
        }
        .onAppear {
            guard !initialized else { return }
            initialized = true
            if let note = env.repo.store.notes.first(where: { $0.id == noteId }) {
                color = note.color
                paper = note.paper
                font = note.font ?? env.settings.editorFont
            }
        }
    }

    private var paperColorOptions: [String?] { [nil] + paperColors }
}

/* ============================================================
   9. Note info
   ============================================================ */

struct NoteInfoModal: View {
    @ObservedObject var env: AppEnvironment
    var noteId: String
    @Environment(\.catatan) private var c

    var body: some View {
        if let note = env.repo.store.notes.first(where: { $0.id == noteId }) {
            let store = env.repo.store
            let category = note.categoryId.flatMap { id in store.categories.first { $0.id == id } }
            let tags = HtmlCodec.noteTags(note)
            let plain = note.plainText.isEmpty ? HtmlCodec.htmlToText(note.content) : note.plainText
            let words = note.wordCount > 0 ? note.wordCount : HtmlCodec.countWords(plain)
            let images = countMatches(note.content, "<img[\\s>]")
            let audios = countMatches(note.content, "<audio[\\s>]")
            let rows: [(String, String)] = [
                ("Dibuat", fmtDateTime(note.createdAt)),
                ("Diperbarui", fmtDateTime(note.updatedAt)),
                ("Folder", category?.name ?? "Tanpa folder"),
                ("Tag", tags.isEmpty ? "—" : tags.map { "#\($0)" }.joined(separator: ", ")),
                ("Jumlah kata", "\(words) kata"),
                ("Karakter", "\(plain.count) karakter"),
                ("Media", "\(images) gambar · \(audios) rekaman"),
                ("ID catatan", note.id)
            ]

            AppModal(icon: "info.circle", title: "Info catatan",
                     subtitle: note.title.isEmpty ? "Tanpa judul" : note.title,
                     onClose: { env.closeModal() },
                     footer: {
                AppButton(text: "Tutup", type: .ghost, block: true) { env.closeModal() }
            }) {
                ForEach(rows.indices, id: \.self) { i in
                    if i > 0 { AppDivider() }
                    HStack(alignment: .top) {
                        Text(rows[i].0).font(.system(size: 11)).foregroundStyle(c.text3)
                            .frame(width: 100, alignment: .leading)
                        Text(rows[i].1).font(.system(size: 11.5, weight: .medium)).foregroundStyle(c.text)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .multilineTextAlignment(.trailing)
                    }
                    .padding(.vertical, 6)
                }
            }
        }
    }

    private func countMatches(_ text: String, _ pattern: String) -> Int {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return 0 }
        return re.numberOfMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length))
    }
}

/* ============================================================
   10. Versions
   ============================================================ */

struct VersionsModal: View {
    @ObservedObject var env: AppEnvironment
    var noteId: String
    @Environment(\.catatan) private var c
    @State private var pendingRestore: Revision?

    var body: some View {
        if let note = env.repo.note(noteId) {
            let revisions = env.repo.revisionsFor(noteId)
            AppModal(icon: "clock.arrow.circlepath", title: "Riwayat versi",
                     subtitle: note.title.isEmpty ? "Tanpa judul" : note.title,
                     onClose: { env.closeModal() },
                     footer: {
                AppButton(text: "Tutup", type: .ghost, block: true) { env.closeModal() }
            }) {
                HStack(spacing: 9) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 14))
                        .foregroundStyle(c.accentStrong)
                        .frame(width: 32, height: 32)
                        .background(RoundedRectangle(cornerRadius: 9).fill(c.accentSoft))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Versi saat ini").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(c.text)
                        Text("\(fmtDateTime(note.updatedAt)) · \(note.wordCount) kata")
                            .font(.system(size: 10)).foregroundStyle(c.text3)
                    }
                    Spacer()
                    Text("Aktif").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(c.accentStrong)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Capsule().fill(c.accentSoft))
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 12).fill(c.accentSofter))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(c.accent.opacity(0.28), lineWidth: 1))

                if revisions.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "clock.arrow.circlepath").font(.system(size: 22)).foregroundStyle(c.text3)
                        Text("Belum ada versi lama.").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(c.text2)
                        Text("Versi otomatis dibuat saat kamu mengedit.")
                            .font(.system(size: 11)).foregroundStyle(c.text3)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 22)
                } else {
                    ForEach(revisions) { revision in
                        HStack(spacing: 8) {
                            Image(systemName: "clock.arrow.circlepath").font(.system(size: 12))
                                .foregroundStyle(c.text2)
                                .frame(width: 28, height: 28)
                                .background(RoundedRectangle(cornerRadius: 8).fill(c.surface3))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(revision.title.isEmpty ? "Tanpa judul" : revision.title)
                                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(c.text)
                                    .lineLimit(1)
                                Text("\(fmtDateTime(revision.createdAt)) · \(revision.wordCount) kata")
                                    .font(.system(size: 10)).foregroundStyle(c.text3)
                            }
                            Spacer()
                            TextActionButton(text: "Lihat") {
                                env.openModal(.versionPreview(noteId: noteId, revisionId: revision.id))
                            }
                            TextActionButton(text: "Pulihkan", accent: true) { pendingRestore = revision }
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 12).fill(c.surface2))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(c.border, lineWidth: 1))
                    }
                }
            }
            .alert("Pulihkan versi ini?", isPresented: Binding(
                get: { pendingRestore != nil },
                set: { if !$0 { pendingRestore = nil } }
            )) {
                Button("Batal", role: .cancel) { pendingRestore = nil }
                Button("Pulihkan versi") {
                    if let revision = pendingRestore {
                        restoreRevision(env: env, noteId: noteId, revision: revision)
                    }
                    pendingRestore = nil
                }
            } message: {
                Text("Isi catatan saat ini akan disimpan sebagai versi lama sebelum diganti.")
            }
        }
    }
}

func restoreRevision(env: AppEnvironment, noteId: String, revision: Revision) {
    guard let current = env.repo.note(noteId) else { return }
    if !current.title.isEmpty || !current.content.isEmpty {
        env.saveRevision(current)
    }
    let plain = HtmlCodec.htmlToText(revision.content)
    let now = nowMs()
    var updated = current
    updated.title = revision.title
    updated.content = revision.content
    updated.plainText = plain
    updated.wordCount = HtmlCodec.countWords(plain)
    updated.updatedAt = now
    updated.revAt = now
    env.repo.upsertNote(updated)
    env.reloadEditor()
    env.closeModal()
    env.showToast("Versi lama dipulihkan")
}

/* ============================================================
   11. Version preview
   ============================================================ */

struct VersionPreviewModal: View {
    @ObservedObject var env: AppEnvironment
    var noteId: String
    var revisionId: String
    @State private var confirmRestore = false

    var body: some View {
        if let revision = env.repo.store.revisions.first(where: { $0.id == revisionId }) {
            let words = revision.wordCount > 0 ? revision.wordCount
                : HtmlCodec.countWords(revision.plainText.isEmpty ? HtmlCodec.htmlToText(revision.content) : revision.plainText)
            let blocks = HtmlCodec.parse(revision.content)

            AppModal(icon: "clock.arrow.circlepath",
                     title: revision.title.isEmpty ? "Tanpa judul" : revision.title,
                     subtitle: "\(fmtDateTime(revision.createdAt)) · \(words) kata",
                     onClose: { env.closeModal() },
                     footer: {
                HStack(spacing: 7) {
                    Spacer()
                    AppButton(text: "Tutup", type: .ghost) { env.closeModal() }
                    AppButton(text: "Pulihkan versi ini", type: .primary, icon: "arrow.uturn.backward") {
                        confirmRestore = true
                    }
                }
            }) {
                if revision.content.isEmpty {
                    Text("Versi ini tidak memiliki isi.").font(.system(size: 12)).foregroundStyle(.secondary)
                } else {
                    ForEach(blocks) { block in
                        StaticBlockView(block: block)
                    }
                }
            }
            .alert("Pulihkan versi ini?", isPresented: $confirmRestore) {
                Button("Batal", role: .cancel) {}
                Button("Pulihkan versi") {
                    restoreRevision(env: env, noteId: noteId, revision: revision)
                }
            } message: {
                Text("Isi catatan saat ini akan disimpan sebagai versi lama sebelum diganti.")
            }
        }
    }
}

/* ============================================================
   12. Search tips
   ============================================================ */

struct SearchTipsModal: View {
    @ObservedObject var env: AppEnvironment
    @Environment(\.catatan) private var c

    private let tips: [(String, String, String)] = [
        ("#tag", "Cari catatan dengan tag tertentu.", "#kuliah"),
        ("\"frasa persis\"", "Cari frasa persis dengan tanda kutip.", "\"ide proyek\""),
        ("is:pinned|favorite|archived|trash|locked", "Saring catatan berdasarkan status.", "is:pinned"),
        ("has:image|checklist|link|table|audio", "Catatan yang punya jenis isi tertentu.", "has:image"),
        ("before:YYYY-MM-DD", "Catatan sebelum tanggal tertentu.", "before:2026-01-01"),
        ("after:YYYY-MM-DD", "Catatan setelah tanggal tertentu.", "after:2026-06-01"),
        ("kata1 kata2", "Semua kata harus cocok (AND).", "resep ayam")
    ]

    var body: some View {
        AppModal(icon: "sparkles", title: "Tips pencarian",
                 subtitle: "Temukan catatan lebih cepat dengan operator.",
                 onClose: { env.closeModal() },
                 footer: {
            AppButton(text: "Mengerti", type: .ghost, block: true) { env.closeModal() }
        }) {
            ForEach(tips.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: 5) {
                    Text(tips[i].0)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(c.accentStrong)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 6).fill(c.accentSoft))
                    Text(tips[i].1).font(.system(size: 12)).foregroundStyle(c.text)
                    Text("Contoh: \(tips[i].2)").font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(c.text3)
                }
                .padding(.bottom, 8)
            }
        }
    }
}

/* ============================================================
   13. About
   ============================================================ */

struct AboutModal: View {
    @ObservedObject var env: AppEnvironment
    @Environment(\.catatan) private var c

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
    }

    var body: some View {
        AppModal(icon: "info.circle", title: "Tentang Catatan",
                 onClose: { env.closeModal() },
                 footer: {
            AppButton(text: "Tutup", type: .ghost, block: true) { env.closeModal() }
        }) {
            HStack(spacing: 12) {
                Image(systemName: "note.text")
                    .font(.system(size: 26))
                    .foregroundStyle(.white)
                    .frame(width: 60, height: 60)
                    .background(RoundedRectangle(cornerRadius: 16)
                        .fill(LinearGradient(colors: [parseHex("#5b8cff"), parseHex("#6d5dfc")],
                                            startPoint: .topLeading, endPoint: .bottomTrailing)))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Catatan").font(.system(size: 17, weight: .bold)).foregroundStyle(c.text)
                    Text("Versi \(version) · offline-first").font(.system(size: 10.5)).foregroundStyle(c.text3)
                }
                Spacer()
            }
            Text("Catatan adalah aplikasi menulis pribadi yang cepat, tenang, dan sepenuhnya offline.")
                .font(.system(size: 12)).foregroundStyle(c.text2).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 4)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                aboutFeature("harddrive", "Lokal", "Data tersimpan di perangkat")
                aboutFeature("wifi.slash", "Offline", "Bekerja tanpa internet")
                aboutFeature("arrow.down.circle", "Bisa diekspor", "JSON & Markdown")
                aboutFeature("paintpalette", "Personal", "Tanpa akun, tanpa server")
            }
        }
    }

    private func aboutFeature(_ icon: String, _ title: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 10)).foregroundStyle(c.accentStrong)
                Text(title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(c.text).lineLimit(1)
            }
            Text(sub).font(.system(size: 10)).foregroundStyle(c.text3).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 12).fill(c.surface2))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(c.border, lineWidth: 1))
    }
}

/* ============================================================
   14. Import mode
   ============================================================ */

struct ImportModeModal: View {
    @ObservedObject var env: AppEnvironment
    var summary: BackupSummary
    var fileName: String
    @Environment(\.catatan) private var c
    @State private var confirmReplace = false

    var body: some View {
        AppModal(icon: "arrow.up.circle", title: "Impor backup", subtitle: fileName,
                 onClose: { env.closeModal() },
                 footer: {
            AppButton(text: "Batal", type: .ghost, block: true) { env.closeModal() }
        }) {
            HStack(spacing: 8) {
                let counts = [(summary.total, "catatan"), (summary.favorites, "favorit"),
                              (summary.categories, "folder"), (summary.revisions, "versi")]
                ForEach(counts.indices, id: \.self) { i in
                    VStack(spacing: 0) {
                        Text("\(counts[i].0)").font(.system(size: 16, weight: .bold)).foregroundStyle(c.accentStrong)
                        Text(counts[i].1).font(.system(size: 10)).foregroundStyle(c.text3)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 11).fill(c.surface2))
                    .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(c.border, lineWidth: 1))
                }
            }

            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "info.circle").font(.system(size: 13)).foregroundStyle(c.danger)
                Text("Data saat ini akan diganti sepenuhnya jika memilih \"Ganti semua\". Pastikan kamu sudah membuat backup.")
                    .font(.system(size: 10.5)).foregroundStyle(c.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(9)
            .background(RoundedRectangle(cornerRadius: 11).fill(c.dangerSoft))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(c.danger.opacity(0.32), lineWidth: 1))

            MenuItemRow(icon: "doc.on.doc", label: "Gabungkan") {
                env.closeModal()
                env.applyImport(summary, mode: "merge")
            }
            Text("Tambahkan catatan dari file. Catatan dengan ID sama akan diperbarui.")
                .font(.system(size: 10)).foregroundStyle(c.text3)
                .padding(.leading, 44)
            MenuItemRow(icon: "arrow.clockwise", label: "Ganti semua", danger: true) {
                confirmReplace = true
            }
            Text("Hapus data saat ini lalu pulihkan isi backup.")
                .font(.system(size: 10)).foregroundStyle(c.text3)
                .padding(.leading, 44)

            Text("File backup berisi \(summary.total) catatan, \(summary.archived) diarsipkan, dan \(summary.trash) di sampah.")
                .font(.system(size: 10.5)).foregroundStyle(c.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .alert("Ganti semua data?", isPresented: $confirmReplace) {
            Button("Batal", role: .cancel) {}
            Button("Ya, ganti semua", role: .destructive) {
                env.closeModal()
                env.applyImport(summary, mode: "replace")
            }
        } message: {
            Text("Seluruh catatan, folder, pengaturan, dan riwayat versi di perangkat ini akan diganti dengan isi backup.")
        }
    }
}

/* ============================================================
   15. Update info
   ============================================================ */

struct UpdateInfoModal: View {
    @ObservedObject var env: AppEnvironment
    @Environment(\.catatan) private var c

    var body: some View {
        if let info = env.updateInfo {
            let releaseDate: String = {
                guard !info.publishedAt.isEmpty,
                      let date = ISO8601DateFormatter().date(from: info.publishedAt) else { return "—" }
                return fmtDate(Int64(date.timeIntervalSince1970 * 1000))
            }()
            AppModal(icon: "arrow.down.circle", title: "Pembaruan tersedia",
                     subtitle: "Versi \(info.version) sudah tersedia",
                     onClose: { env.closeModal() },
                     footer: {
                ModalFooterButtons(confirmText: "Unduh", onConfirm: {
                    env.startUpdate()
                    env.closeModal()
                }, cancelText: "Nanti", onCancel: { env.closeModal() })
            }) {
                releaseRow("Tanggal rilis", releaseDate)
                AppDivider()
                releaseRow("Catatan rilis", info.notes.trimmed.isEmpty ? "Tidak ada catatan rilis." : info.notes.trimmed)
                AppDivider()
                releaseRow("Berkas", info.assetName ?? "Buka halaman rilis")
                if let progress = env.downloadProgress {
                    ThinProgress(progress: progress, large: true).padding(.top, 10)
                    Text("\(Int(progress * 100))%").font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(c.accentStrong)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
    }

    private func releaseRow(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 10, weight: .semibold)).foregroundStyle(c.text3)
            Text(value).font(.system(size: 12)).foregroundStyle(c.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 6)
    }
}
