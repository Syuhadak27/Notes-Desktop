import SwiftUI
import AppKit

/* ============================================================
   Root window: native sidebar + detail, toast overlay, sheets.
   ============================================================ */

final class PresentationAnchorHolder {
    static let shared = PresentationAnchorHolder()
    weak var window: NSWindow?

    /// Window to anchor OAuth sheets on: the captured host window when
    /// available, otherwise whatever AppKit reports as active.
    var resolved: NSWindow? {
        window ?? NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp.windows.first(where: { $0.isVisible })
    }
}

/// Captures the NSWindow hosting this SwiftUI hierarchy. `onAppear` runs
/// before SwiftUI registers the window in NSApp, so it can be nil there.
private struct WindowAccessor: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { PresentationAnchorHolder.shared.window = view.window }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { PresentationAnchorHolder.shared.window = nsView.window }
    }
}

struct RootView: View {
    @EnvironmentObject var env: AppEnvironment
    @Environment(\.catatan) private var c

    var body: some View {
        NavigationSplitView {
            SidebarView(env: env)
                .navigationSplitViewColumnWidth(min: 200, ideal: 232, max: 300)
        } detail: {
            DetailRouter(env: env)
                .frame(minWidth: 560, minHeight: 460)
        }
        .frame(minWidth: 860, minHeight: 560)
        .background(WindowAccessor())
        .sheet(item: $env.modal) { modal in
            ModalHost(env: env, modal: modal)
                .environment(\.catatan, c)
        }
        .overlay(alignment: .top) {
            if let toast = env.toast {
                ToastView(data: toast)
                    .padding(.top, 10)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.2), value: env.toast?.id)
    }
}

struct DetailRouter: View {
    @ObservedObject var env: AppEnvironment

    var body: some View {
        switch env.screen {
        case .editor(let id):
            EditorView(noteId: id, env: env)
        case .preview(let id):
            PreviewView(noteId: id, env: env)
        case .search:
            SearchView(env: env)
        case .settings:
            SettingsView(env: env)
        case .folders:
            FoldersView(env: env)
        default:
            CollectionView(env: env)
        }
    }
}

/* ============================================================
   Sidebar (port of the Android drawer)
   ============================================================ */

struct SidebarView: View {
    @ObservedObject var env: AppEnvironment
    @Environment(\.catatan) private var c

    private var store: Store { env.repo.store }
    private var notes: [Note] { store.notes }
    private var activeCount: Int { notes.filter { !$0.isDeleted && !$0.isArchived }.count }
    private var favCount: Int { notes.filter { $0.isFavorite && !$0.isDeleted && !$0.isArchived }.count }
    private var archCount: Int { notes.filter { $0.isArchived && !$0.isDeleted }.count }
    private var trashCount: Int { notes.filter { $0.isDeleted }.count }
    private var folderCounts: [String: Int] { Query.folderCounts(notes) }
    private var tagCounts: [(String, Int)] {
        Array(Query.allTags(notes).sorted { $0.1 > $1.1 }.prefix(10))
    }
    private var storage: (Int64, Int64) { env.storageInfo() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                brand
                    .padding(.bottom, 10)

                Button {
                    env.newNote()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(c.accentFg)
                            .frame(width: 24, height: 24)
                            .background(RoundedRectangle(cornerRadius: 7).fill(c.accent))
                        Text("Catatan Baru").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(c.text)
                        Spacer()
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 10).fill(c.surface))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(c.border, lineWidth: 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.bottom, 6)

                SectionLabel(text: "Perpustakaan")
                SidebarRow(icon: "note.text", label: "Semua Catatan", count: activeCount,
                           active: env.sidebar == .notes) { env.selectSidebar(.notes) }
                SidebarRow(icon: "star", label: "Favorit", count: favCount,
                           active: env.sidebar == .favorites) { env.selectSidebar(.favorites) }
                if archCount > 0 {
                    SidebarRow(icon: "archivebox", label: "Arsip", count: archCount,
                               active: env.sidebar == .archive) { env.selectSidebar(.archive) }
                }
                if trashCount > 0 {
                    SidebarRow(icon: "trash", label: "Sampah", count: trashCount,
                               active: env.sidebar == .trash) { env.selectSidebar(.trash) }
                }

                HStack {
                    SectionLabel(text: "Folder")
                    Spacer()
                    AppIconButton(icon: "folder.badge.plus", label: "Folder baru", size: 24) {
                        env.openModal(.folderForm(categoryId: nil))
                    }
                }
                if store.categories.isEmpty {
                    TextActionButton(text: "Buat folder pertama", accent: true) {
                        env.openModal(.folderForm(categoryId: nil))
                    }
                } else {
                    ForEach(store.categories) { cat in
                        SidebarFolderRow(folder: cat, count: folderCounts[cat.id] ?? 0,
                                         active: env.sidebar == .folder(cat.id),
                                         action: { env.selectSidebar(.folder(cat.id)) },
                                         onNewNote: { env.newNote(categoryId: cat.id) },
                                         onEdit: { env.openModal(.folderForm(categoryId: cat.id)) })
                    }
                    SidebarRow(icon: "square.grid.2x2", label: "Kelola folder", count: nil,
                               active: env.sidebar == .folders) { env.selectSidebar(.folders) }
                }

                if !tagCounts.isEmpty {
                    SectionLabel(text: "Tag")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 5)], alignment: .leading, spacing: 5) {
                        ForEach(tagCounts.indices, id: \.self) { i in
                            let tag = tagCounts[i].0
                            let count = tagCounts[i].1
                            HStack(spacing: 4) {
                                Text("#\(tag)").font(.system(size: 10)).foregroundStyle(c.text2).lineLimit(1)
                                Text("\(count)").font(.system(size: 9, weight: .semibold)).foregroundStyle(c.text3)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(c.surface))
                            .overlay(Capsule().strokeBorder(c.border, lineWidth: 1))
                            .contentShape(Capsule())
                            .onTapGesture { env.selectSidebar(.tag(tag)) }
                        }
                    }
                    .padding(.horizontal, 4)
                }

                AppDivider().padding(.vertical, 6)
                SidebarRow(icon: "gearshape", label: "Pengaturan", count: nil,
                           active: env.sidebar == .settings) { env.selectSidebar(.settings) }

                VStack(spacing: 4) {
                    HStack {
                        Text("Penyimpanan").font(.system(size: 9.5, weight: .bold)).kerning(0.6)
                            .foregroundStyle(c.text3)
                        Spacer()
                        Text(formatBytes(storage.0)).font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(c.text3)
                    }
                    ThinProgress(progress: storage.1 > 0 ? Double(storage.0) / Double(storage.1) : 0)
                }
                .padding(.horizontal, 4)
                .padding(.top, 8)
                .padding(.bottom, 12)
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
        }
        .background(c.sidebar)
    }

    private var brand: some View {
        HStack(spacing: 9) {
            Image(systemName: "note.text")
                .font(.system(size: 15))
                .foregroundStyle(c.accentFg)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 10).fill(c.accent))
            VStack(alignment: .leading, spacing: 0) {
                Text("Catatan").font(.system(size: 15, weight: .bold)).foregroundStyle(c.text)
                Text("Offline · Milikmu").font(.system(size: 9.5)).foregroundStyle(c.text3)
            }
            Spacer()
        }
        .padding(.horizontal, 2)
    }
}

struct SidebarRow: View {
    var icon: String
    var label: String
    var count: Int?
    var active: Bool
    var action: () -> Void
    @Environment(\.catatan) private var c

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: icon).font(.system(size: 13))
                .foregroundStyle(active ? c.accentStrong : c.text2)
                .frame(width: 20)
            Text(label).font(.system(size: 12.5, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? c.accentStrong : c.text).lineLimit(1)
            Spacer(minLength: 4)
            if let count = count {
                Text("\(count)").font(.system(size: 10)).foregroundStyle(c.text3)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 9).fill(active ? c.accentSoft : .clear))
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
    }
}

struct SidebarFolderRow: View {
    var folder: Category
    var count: Int
    var active: Bool
    var action: () -> Void
    var onNewNote: () -> Void
    var onEdit: () -> Void
    @Environment(\.catatan) private var c

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: FolderIcons.symbol(folder.icon))
                .font(.system(size: 11))
                .foregroundStyle(parseHex(folder.color))
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 6).fill(parseHex(folder.color).opacity(0.18)))
            Text(folder.name).font(.system(size: 12, weight: .medium))
                .foregroundStyle(active ? c.accentStrong : c.text).lineLimit(1)
            Spacer(minLength: 4)
            Text("\(count)").font(.system(size: 10)).foregroundStyle(c.text3)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 9).fill(active ? c.accentSoft : .clear))
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        .contextMenu {
            Button("Buka folder") { action() }
            Button("Catatan baru di folder ini") { onNewNote() }
            Button("Ubah folder") { onEdit() }
        }
    }
}
