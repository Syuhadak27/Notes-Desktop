import SwiftUI

/* ============================================================
   Collection screens: notes · favorites · archive · trash ·
   folder · tag (port of Android CollectionScreen.kt)
   ============================================================ */

private let pageSize = 60

struct ScreenHeader<Trailing: View>: View {
    var title: String
    var subtitle: String?
    var showBack = false
    var showMenu = true
    @ObservedObject var env: AppEnvironment
    @ViewBuilder var trailing: () -> Trailing
    @Environment(\.catatan) private var c

    var body: some View {
        HStack(spacing: 6) {
            if showBack {
                AppIconButton(icon: "chevron.left", label: "Kembali") { env.pop() }
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(c.text)
                    .lineLimit(1)
                if let subtitle = subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(c.text3)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }
}

struct CollectionView: View {
    @ObservedObject var env: AppEnvironment
    @Environment(\.catatan) private var c

    @State private var quickFilter = "all"
    @State private var limit = pageSize

    private var store: Store { env.repo.store }
    private var settings: AppSettings { store.settings }
    private var screen: Screen { env.screen }

    private var view: String {
        switch screen {
        case .favorites: return "favorites"
        case .archive: return "archive"
        case .trash: return "trash"
        case .folder: return "folder"
        case .tag: return "tag"
        default: return "notes"
        }
    }
    private var folderId: String? {
        if case .folder(let id) = screen { return id }
        return nil
    }
    private var tag: String? {
        if case .tag(let t) = screen { return t }
        return nil
    }
    private var isTrash: Bool { view == "trash" }
    private var folder: Category? {
        guard let id = folderId else { return nil }
        return store.categories.first { $0.id == id }
    }

    private var base: [Note] { Query.baseNotes(store.notes, view: view, folderId: folderId, tag: tag) }
    private var quickCounts: [String: Int] { Query.quickCounts(base) }
    private var filtered: [Note] { Query.applyQuickFilter(base, quick: quickFilter) }
    private var sorted: [Note] { Query.sortNotes(filtered, sortBy: settings.sortBy, trashView: isTrash) }
    private var shown: [Note] { Array(sorted.prefix(limit)) }
    private var groups: [(String, [Note])] { Query.groupNotes(shown, groupByDate: settings.groupByDate, trashView: isTrash) }

    private var barTitle: String {
        switch screen {
        case .notes: return "Semua Catatan"
        case .favorites: return "Favorit"
        case .archive: return "Arsip"
        case .trash: return "Sampah"
        case .folder: return folder?.name ?? "Folder"
        case .tag: return "#\(tag ?? "")"
        default: return "Catatan"
        }
    }
    private var barSubtitle: String {
        let n = base.count
        switch screen {
        case .notes: return "\(n) catatan"
        case .favorites: return "\(n) catatan favorit"
        case .archive: return "\(n) catatan diarsipkan"
        case .trash: return "\(n) catatan di sampah"
        case .folder: return "\(n) catatan"
        default: return "\(n) catatan"
        }
    }
    private var backView: Bool {
        if case .folder = screen { return true }
        if case .tag = screen { return true }
        return false
    }

    var body: some View {
        VStack(spacing: 0) {
            if env.selectionMode {
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(env.selected.count) dipilih")
                            .font(.system(size: 18, weight: .bold)).foregroundStyle(c.text)
                        Text("Pilih tindakan di bawah")
                            .font(.system(size: 11)).foregroundStyle(c.text3)
                    }
                    Spacer()
                    AppIconButton(icon: "checkmark.circle", label: "Semua") {
                        env.selectAll(sorted.map { $0.id })
                    }
                    TextActionButton(text: "Batal") { env.exitSelection() }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            } else {
                ScreenHeader(title: barTitle, subtitle: barSubtitle,
                             showBack: backView, env: env) {
                    AppIconButton(icon: "magnifyingglass", label: "Cari") { env.push(.search) }
                    AppIconButton(icon: "ellipsis", label: "Menu halaman") { env.openModal(.pageMenu) }
                }
            }

            if !env.selectionMode {
                AppDivider()
            }

            ZStack(alignment: .bottom) {
                Group {
                    if base.isEmpty {
                        EmptyCollectionView(view: view, folderName: folder?.name, tag: tag, env: env)
                    } else if shown.isEmpty {
                        FilterEmptyView(quickFilter: quickFilter) {
                            quickFilter = "all"; limit = pageSize
                        }
                    } else {
                        VStack(spacing: 0) {
                            if isTrash { TrashBanner(env: env) }
                            if !isTrash && !env.selectionMode {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 7) {
                                        QuickChip(label: "Semua", count: quickCounts["all"] ?? 0, active: quickFilter == "all") {
                                            quickFilter = "all"; limit = pageSize
                                        }
                                        QuickChip(label: "Checklist", count: quickCounts["checklist"] ?? 0, active: quickFilter == "checklist") {
                                            quickFilter = "checklist"; limit = pageSize
                                        }
                                        QuickChip(label: "Gambar", count: quickCounts["image"] ?? 0, active: quickFilter == "image") {
                                            quickFilter = "image"; limit = pageSize
                                        }
                                        QuickChip(label: "Rekaman", count: quickCounts["audio"] ?? 0, active: quickFilter == "audio") {
                                            quickFilter = "audio"; limit = pageSize
                                        }
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                }
                            }
                            if view == "folder", let folder = folder {
                                FolderBanner(folder: folder, count: base.count)
                            }
                            notesList
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if env.selectionMode {
                    SelectionBar(env: env, isTrash: isTrash)
                        .padding(10)
                }
            }
        }
        .background(c.bg)
        .onChange(of: screen) { _ in
            quickFilter = "all"
            limit = pageSize
        }
    }

    private var categoryMap: [String: Category] {
        Dictionary(uniqueKeysWithValues: store.categories.map { ($0.id, $0) })
    }

    @ViewBuilder private var notesList: some View {
        if settings.viewMode == "grid" {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(groups.indices, id: \.self) { gi in
                        let group = groups[gi]
                        GroupHeader(label: group.0, count: group.1.count)
                        let pairs = stride(from: 0, to: group.1.count, by: 2).map { start in
                            Array(group.1[start..<min(start + 2, group.1.count)])
                        }
                        ForEach(pairs.indices, id: \.self) { pi in
                            let pair = pairs[pi]
                            HStack(spacing: 9) {
                                ForEach(pair) { note in
                                    let cat = note.categoryId.flatMap { categoryMap[$0] }
                                    NoteGridCard(note: note, folderName: cat?.name, folderColor: cat?.color,
                                                 isTrash: isTrash, env: env)
                                }
                                if pair.count == 1 { Color.clear.frame(maxWidth: .infinity) }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    loadMore
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 24)
            }
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(groups.indices, id: \.self) { gi in
                        let group = groups[gi]
                        GroupHeader(label: group.0, count: group.1.count)
                        ForEach(group.1) { note in
                            let cat = note.categoryId.flatMap { categoryMap[$0] }
                            NoteRow(note: note, folderName: cat?.name, folderColor: cat?.color,
                                    isTrash: isTrash, env: env)
                                .padding(.vertical, 2)
                        }
                    }
                    loadMore
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 24)
            }
        }
    }

    @ViewBuilder private var loadMore: some View {
        if limit < sorted.count {
            AppButton(text: "Muat \(sorted.count - limit) catatan lagi", type: .ghost, small: true) {
                limit += pageSize
            }
            .padding(.top, 12)
        }
    }
}

struct QuickChip: View {
    var label: String
    var count: Int
    var active: Bool
    var action: () -> Void

    var body: some View {
        Pill(label: label, count: count, active: active, onClick: action)
    }
}

struct TrashBanner: View {
    @ObservedObject var env: AppEnvironment
    @Environment(\.catatan) private var c

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "trash")
                .font(.system(size: 15))
                .foregroundStyle(c.danger)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 10).fill(c.dangerSoft))
            VStack(alignment: .leading, spacing: 1) {
                Text("Catatan di sampah").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(c.text)
                Text("Otomatis dihapus permanen setelah 30 hari. Kamu masih bisa memulihkannya.")
                    .font(.system(size: 10.5)).foregroundStyle(c.text3)
            }
            Spacer()
            AppButton(text: "Kosongkan", type: .ghost, small: true) { env.emptyTrash() }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 13).fill(c.surface))
        .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(c.border, lineWidth: 1))
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }
}

struct FolderBanner: View {
    var folder: Category
    var count: Int
    @Environment(\.catatan) private var c

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: FolderIcons.symbol(folder.icon))
                .font(.system(size: 17))
                .foregroundStyle(parseHex(folder.color))
                .frame(width: 38, height: 38)
                .background(RoundedRectangle(cornerRadius: 10).fill(parseHex(folder.color).opacity(0.18)))
            VStack(alignment: .leading, spacing: 1) {
                Text(folder.name).font(.system(size: 14, weight: .bold)).foregroundStyle(c.text).lineLimit(1)
                Text("\(count) catatan").font(.system(size: 10.5)).foregroundStyle(c.text3)
            }
            Spacer()
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 16).fill(c.accentSofter))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(c.border, lineWidth: 1))
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
    }
}

struct EmptyCollectionView: View {
    var view: String
    var folderName: String?
    var tag: String?
    @ObservedObject var env: AppEnvironment

    var body: some View {
        ScrollView {
            VStack {
                Spacer(minLength: 24)
                switch view {
                case "favorites":
                    EmptyState(icon: "star", title: "Belum ada favorit",
                               text: "Tandai catatan penting sebagai favorit agar mudah ditemukan lagi.",
                               actionText: "Jelajahi catatan", onAction: { env.resetTo(.notes) })
                case "archive":
                    EmptyState(icon: "archivebox", title: "Arsip kosong",
                               text: "Catatan yang kamu arsipkan akan tersimpan rapi di sini.",
                               actionText: "Kembali ke catatan", onAction: { env.resetTo(.notes) })
                case "trash":
                    EmptyState(icon: "trash", title: "Sampah kosong",
                               text: "Catatan yang dihapus akan muncul di sini selama 30 hari sebelum dibersihkan otomatis.",
                               actionText: "Kembali ke catatan", onAction: { env.resetTo(.notes) })
                case "folder":
                    EmptyState(icon: "folder", title: "Folder \(folderName ?? "") masih kosong",
                               text: "Mulai tulis catatan pertama di folder ini.",
                               actionText: "Catatan Baru", onAction: {
                        if case .folder(let id) = env.screen { env.newNote(categoryId: id) }
                    })
                case "tag":
                    EmptyState(icon: "tag", title: "Tidak ada catatan",
                               text: "Belum ada catatan dengan tag #\(tag ?? "").",
                               actionText: "Lihat semua catatan", onAction: { env.resetTo(.notes) })
                default:
                    EmptyState(icon: "note.text", title: "Belum ada catatan",
                               text: "Tulis ide, pengingat, atau hal penting lainnya. Semua tersimpan di perangkatmu.",
                               actionText: "Buat Catatan", onAction: { env.newNote() })
                }
            }
        }
    }
}

struct FilterEmptyView: View {
    var quickFilter: String
    var onShowAll: () -> Void

    var body: some View {
        ScrollView {
            switch quickFilter {
            case "checklist":
                EmptyState(icon: "checklist", title: "Tidak ada checklist",
                           text: "Belum ada catatan yang memuat checklist. Tambahkan checklist lewat editor catatan.",
                           actionText: "Tampilkan semua", onAction: onShowAll)
            case "image":
                EmptyState(icon: "photo", title: "Tidak ada gambar",
                           text: "Catatan dengan gambar akan muncul di sini.",
                           actionText: "Tampilkan semua", onAction: onShowAll)
            case "audio":
                EmptyState(icon: "mic", title: "Belum ada rekaman",
                           text: "Rekam suara langsung dari editor catatan.",
                           actionText: "Tampilkan semua", onAction: onShowAll)
            default:
                EmptyState(icon: "note.text", title: "Tidak ada catatan",
                           text: "Belum ada catatan pada filter ini.",
                           actionText: "Tampilkan semua", onAction: onShowAll)
            }
        }
    }
}

struct SelectionBar: View {
    @ObservedObject var env: AppEnvironment
    var isTrash: Bool
    @Environment(\.catatan) private var c

    private var ids: [String] { Array(env.selected) }
    private var notes: [Note] { env.repo.store.notes.filter { ids.contains($0.id) } }

    var body: some View {
        HStack(spacing: 2) {
            Text("\(ids.count)")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(c.accentStrong)
                .padding(.horizontal, 9)
                .frame(height: 26)
                .background(Capsule().fill(c.accentSoft))
                .padding(.trailing, 4)

            if isTrash {
                SelAction(icon: "arrow.uturn.backward", label: "Pulihkan") { env.restoreNotes(ids) }
                SelAction(icon: "trash", label: "Hapus", danger: true) { env.deletePermanently(ids) }
            } else {
                let allPinned = !notes.isEmpty && notes.allSatisfy { $0.isPinned }
                let allFav = !notes.isEmpty && notes.allSatisfy { $0.isFavorite }
                let allArchived = !notes.isEmpty && notes.allSatisfy { $0.isArchived }
                SelAction(icon: "pin", label: "Pin") { env.togglePin(ids, value: !allPinned) }
                SelAction(icon: "star", label: "Favorit") { env.toggleFavorite(ids, value: !allFav) }
                SelAction(icon: "archivebox", label: "Arsip") { env.toggleArchive(ids, value: !allArchived) }
                SelAction(icon: "folder", label: "Pindah") { env.openModal(.moveToFolder(noteIds: ids)) }
                SelAction(icon: "trash", label: "Hapus", danger: true) { env.trashNotes(ids) }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 15).fill(c.surface))
        .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(c.border, lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 3)
    }
}

struct SelAction: View {
    var icon: String
    var label: String
    var danger = false
    var action: () -> Void
    @Environment(\.catatan) private var c

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: icon).font(.system(size: 13))
                Text(label).font(.system(size: 8.5, weight: .medium)).lineLimit(1)
            }
            .foregroundStyle(danger ? c.danger : c.text2)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
