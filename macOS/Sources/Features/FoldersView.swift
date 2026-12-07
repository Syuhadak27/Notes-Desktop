import SwiftUI

/* ============================================================
   Folder management screen (port of Android FoldersScreen.kt)
   ============================================================ */

struct FoldersView: View {
    @ObservedObject var env: AppEnvironment
    @Environment(\.catatan) private var c

    private var store: Store { env.repo.store }
    private var folders: [Category] { store.categories }
    private var counts: [String: Int] { Query.folderCounts(store.notes) }
    private var withoutFolder: Int {
        store.notes.filter { !$0.isDeleted && !$0.isArchived && $0.categoryId == nil }.count
    }

    private let columns = [GridItem(.adaptive(minimum: 200), spacing: 9)]

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: "Folder",
                         subtitle: "\(folders.count) folder · \(counts.values.reduce(0, +)) catatan terorganisir",
                         showMenu: true, env: env) {
                AppIconButton(icon: "magnifyingglass", label: "Cari") { env.push(.search) }
                AppIconButton(icon: "plus", label: "Folder baru") { env.openModal(.folderForm(categoryId: nil)) }
                AppIconButton(icon: "ellipsis", label: "Menu halaman") { env.openModal(.pageMenu) }
            }
            AppDivider()

            if folders.isEmpty {
                ScrollView {
                    EmptyState(icon: "folder", title: "Belum ada folder",
                               text: "Kelompokkan catatan berdasarkan pekerjaan, ide, atau topik favoritmu.",
                               actionText: "Buat Folder",
                               onAction: { env.openModal(.folderForm(categoryId: nil)) })
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Semua folder").font(.system(size: 19, weight: .bold)).foregroundStyle(c.text)
                            Text("\(folders.count) folder · \(counts.values.reduce(0, +)) catatan terorganisir")
                                .font(.system(size: 11)).foregroundStyle(c.text3)
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                        .padding(.bottom, 4)

                        LazyVGrid(columns: columns, spacing: 9) {
                            ForEach(folders) { folder in
                                FolderCard(folder: folder, count: counts[folder.id] ?? 0,
                                           onOpen: { env.push(.folder(folder.id)) },
                                           onMenu: { env.openModal(.folderMenu(categoryId: folder.id)) })
                            }
                            NewFolderCard { env.openModal(.folderForm(categoryId: nil)) }
                        }
                        .padding(12)

                        if withoutFolder > 0 {
                            Text("\(withoutFolder) catatan belum masuk folder. Kamu bisa memindahkannya lewat menu catatan.")
                                .font(.system(size: 11))
                                .foregroundStyle(c.text3)
                                .padding(.horizontal, 16)
                                .padding(.bottom, 12)
                        }
                    }
                }
            }
        }
        .background(c.bg)
    }
}

struct FolderCard: View {
    var folder: Category
    var count: Int
    var onOpen: () -> Void
    var onMenu: () -> Void
    @Environment(\.catatan) private var c

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Image(systemName: FolderIcons.symbol(folder.icon))
                    .font(.system(size: 16))
                    .foregroundStyle(parseHex(folder.color))
                    .frame(width: 38, height: 38)
                    .background(RoundedRectangle(cornerRadius: 10).fill(parseHex(folder.color).opacity(0.18)))
                Spacer()
                AppIconButton(icon: "ellipsis", label: "Menu folder", size: 26, action: onMenu)
            }
            Spacer().frame(height: 9)
            Text(folder.name).font(.system(size: 13, weight: .semibold))
                .foregroundStyle(c.text).lineLimit(1)
            Text("\(count) catatan").font(.system(size: 10.5)).foregroundStyle(c.text3)
                .padding(.top, 1)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(c.surface))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(c.border, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .onTapGesture(perform: onOpen)
        .contextMenu {
            Button("Buka folder") { onOpen() }
            Button("Ubah folder") { onMenu() }
        }
    }
}

struct NewFolderCard: View {
    var onClick: () -> Void
    @Environment(\.catatan) private var c

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "folder.badge.plus")
                .font(.system(size: 17))
                .foregroundStyle(c.accentStrong)
                .frame(width: 38, height: 38)
                .background(RoundedRectangle(cornerRadius: 10).fill(c.accentSoft))
            Text("Folder Baru").font(.system(size: 12, weight: .semibold)).foregroundStyle(c.accentStrong)
        }
        .frame(maxWidth: .infinity, minHeight: 116)
        .background(RoundedRectangle(cornerRadius: 14).fill(c.surface2.opacity(0.5)))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(c.border, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .onTapGesture(perform: onClick)
    }
}
