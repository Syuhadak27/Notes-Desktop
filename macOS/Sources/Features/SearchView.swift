import SwiftUI

/* ============================================================
   Search screen (port of Android SearchScreen.kt + Query.kt)
   ============================================================ */

struct SearchView: View {
    @ObservedObject var env: AppEnvironment
    @Environment(\.catatan) private var c

    @State private var query = ""
    @State private var debounced = ""
    @State private var filters = UiFilters()
    @State private var folderId: String?
    @State private var showFolderPicker = false
    @FocusState private var focused: Bool

    private var store: Store { env.repo.store }
    private var categories: [Category] { store.categories }
    private var folderMap: [String: Category] {
        Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
    }
    private var hasInput: Bool { !query.isEmpty || !filters.isEmpty || folderId != nil }
    private var recent: [String] { store.settings.recentSearches }

    private var results: [Note] {
        guard hasInput else { return [] }
        return Array(Query.search(store.notes, rawQuery: debounced, ui: filters,
                                  folderId: folderId, categories: categories).prefix(200))
    }

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            AppDivider()

            if !hasInput {
                idleContent
            } else {
                resultsContent
            }
        }
        .background(c.bg)
        .onAppear { focused = true }
        .onChange(of: query) { value in
            if value.isEmpty { debounced = "" }
            else {
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 180_000_000)
                    if query == value { debounced = value }
                }
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
                if !term.isEmpty && term == value { env.repo.pushRecentSearch(term) }
            }
        }
        .sheet(isPresented: $showFolderPicker) {
            FolderPickerSheet(categories: categories, selected: $folderId, onClose: { showFolderPicker = false })
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            AppIconButton(icon: "chevron.left", label: "Kembali") { env.pop() }
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(c.text3)
                TextField("Cari catatan, tag, isi…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused($focused)
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(c.text2)
                            .frame(width: 18, height: 18)
                            .background(Circle().fill(c.surface3))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(RoundedRectangle(cornerRadius: 10).fill(c.surface2))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(c.border, lineWidth: 1))
            TextActionButton(text: "Batal") { env.pop() }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
    }

    private var idleContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(spacing: 0) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 27))
                        .foregroundStyle(c.accentStrong)
                        .frame(width: 66, height: 66)
                        .background(RoundedRectangle(cornerRadius: 20).fill(c.accentSofter))
                        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(c.border, lineWidth: 1))
                    Text("Cari apa pun").font(.system(size: 17, weight: .bold)).foregroundStyle(c.text)
                        .padding(.top, 12)
                    Text("Cari judul, isi catatan, tag, atau folder. Gunakan operator untuk pencarian lebih presisi.")
                        .font(.system(size: 12)).foregroundStyle(c.text3)
                        .multilineTextAlignment(.center).frame(maxWidth: 420)
                        .padding(.top, 5)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 22)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        Pill(label: "Favorit", active: filters.favorite) { filters.favorite.toggle() }
                        Pill(label: "Checklist", active: filters.checklist) { filters.checklist.toggle() }
                        Pill(label: "Gambar", active: filters.image) { filters.image.toggle() }
                        Pill(label: "Rekaman", active: filters.audio) { filters.audio.toggle() }
                        Pill(label: "Arsip", active: filters.archived) { filters.archived.toggle() }
                    }
                }
                .padding(.top, 16)

                if !recent.isEmpty {
                    HStack {
                        SectionLabel(text: "Pencarian terakhir")
                        Spacer()
                        TextActionButton(text: "Hapus") { env.repo.clearRecentSearches() }
                    }
                    .padding(.top, 8)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            ForEach(recent, id: \.self) { term in
                                HStack(spacing: 5) {
                                    Image(systemName: "clock").font(.system(size: 10)).foregroundStyle(c.text3)
                                    Text(term).font(.system(size: 11)).foregroundStyle(c.text2).lineLimit(1)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(c.surface))
                                .overlay(Capsule().strokeBorder(c.border, lineWidth: 1))
                                .contentShape(Capsule())
                                .onTapGesture { query = term }
                            }
                        }
                    }
                }

                HStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 14))
                        .foregroundStyle(c.accentStrong)
                        .frame(width: 32, height: 32)
                        .background(RoundedRectangle(cornerRadius: 8).fill(c.accentSoft))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Tips pencarian").font(.system(size: 13, weight: .semibold)).foregroundStyle(c.text)
                        Text("Gunakan #tag, is:favorite, has:checklist, before:2026-01-01")
                            .font(.system(size: 10.5)).foregroundStyle(c.text3).lineLimit(2)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(c.text3)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 13).fill(c.surface))
                .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(c.border, lineWidth: 1))
                .padding(.top, 18)
                .contentShape(Rectangle())
                .onTapGesture { env.openModal(.searchTips) }

                Spacer().frame(height: 30)
            }
            .padding(.horizontal, 14)
        }
    }

    private var resultsContent: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    Pill(label: "Semua", active: filters.isEmpty && folderId == nil, leadingIcon: "magnifyingglass") {
                        filters = UiFilters(); folderId = nil
                    }
                    Pill(label: "Favorit", active: filters.favorite, leadingIcon: "star") { filters.favorite.toggle() }
                    Pill(label: "Checklist", active: filters.checklist, leadingIcon: "checklist") { filters.checklist.toggle() }
                    Pill(label: "Gambar", active: filters.image, leadingIcon: "photo") { filters.image.toggle() }
                    Pill(label: "Rekaman", active: filters.audio, leadingIcon: "mic") { filters.audio.toggle() }
                    Pill(label: "Arsip", active: filters.archived, leadingIcon: "archivebox") { filters.archived.toggle() }
                    Pill(label: folderId != nil ? (folderMap[folderId ?? ""]?.name ?? "Folder") : "Folder",
                         active: folderId != nil, leadingIcon: "folder") { showFolderPicker = true }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)

            HStack {
                Text("\(results.count) hasil" + (query.isEmpty ? "" : " untuk “\(query)”"))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(c.text2)
                    .lineLimit(1)
                Spacer()
                if !filters.isEmpty || folderId != nil {
                    TextActionButton(text: "Hapus filter", accent: true) {
                        filters = UiFilters(); folderId = nil
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 3)

            if results.isEmpty {
                ScrollView {
                    EmptyState(icon: "magnifyingglass", title: "Tidak ditemukan",
                               text: "Coba kata kunci lain, periksa ejaan, atau gunakan filter yang lebih luas.",
                               actionText: "Hapus pencarian", onAction: {
                        query = ""; filters = UiFilters(); folderId = nil
                    })
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        GroupHeader(label: "Hasil pencarian", count: results.count)
                        ForEach(results) { note in
                            let cat = note.categoryId.flatMap { folderMap[$0] }
                            NoteRow(note: note, folderName: cat?.name, folderColor: cat?.color,
                                    query: query, isTrash: note.isDeleted, env: env)
                                .padding(.vertical, 2)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 24)
                }
            }
        }
    }
}

struct FolderPickerSheet: View {
    var categories: [Category]
    @Binding var selected: String?
    var onClose: () -> Void
    @Environment(\.catatan) private var c

    var body: some View {
        VStack(spacing: 0) {
            AppModal(icon: "folder", title: "Cari di folder",
                     subtitle: "Pilih folder untuk mempersempit hasil", onClose: onClose) {
                PickerRow(label: "Semua folder", selected: selected == nil) {
                    selected = nil; onClose()
                }
                ForEach(categories) { cat in
                    PickerRow(label: cat.name, selected: selected == cat.id) {
                        selected = cat.id; onClose()
                    }
                }
            }
        }
        .frame(width: 560)
    }
}

struct PickerRow: View {
    var label: String
    var selected: Bool
    var onClick: () -> Void
    @Environment(\.catatan) private var c

    var body: some View {
        HStack {
            Text(label)
                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? c.accentStrong : c.text)
            Spacer()
            if selected { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(c.accentStrong) }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 10).fill(selected ? c.accentSoft : .clear))
        .contentShape(Rectangle())
        .onTapGesture(perform: onClick)
    }
}
