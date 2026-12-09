import Foundation
import SwiftUI
import Combine
import AppKit

/* ============================================================
   Navigation, transient UI and shared actions
   (port of Android ui/AppState.kt)
   ============================================================ */

enum Screen: Equatable, Hashable {
    case notes, favorites, archive, trash, folders, settings, search
    case folder(String)
    case tag(String)
    case editor(String)
    case preview(String)

    var route: String {
        switch self {
        case .notes: return "notes"
        case .favorites: return "favorites"
        case .archive: return "archive"
        case .trash: return "trash"
        case .folders: return "folders"
        case .settings: return "settings"
        case .search: return "search"
        case .folder(let id): return "folder/\(id)"
        case .tag(let tag): return "tag/\(tag)"
        case .editor(let id): return "note/\(id)"
        case .preview(let id): return "preview/\(id)"
        }
    }
}

enum SidebarItem: Hashable {
    case notes, favorites, archive, trash, folders, settings
    case folder(String)
    case tag(String)
}

struct ConfirmData {
    var id: Int64
    var title: String
    var message: String?
    var confirmText: String
    var danger: Bool
    var action: () -> Void
}

enum Modal: Identifiable {
    case confirm(ConfirmData)
    case pageMenu
    case sortSheet
    case noteMenu(noteId: String, fromEditor: Bool)
    case moveToFolder(noteIds: [String])
    case folderForm(categoryId: String?)
    case folderMenu(categoryId: String)
    case noteStyle(noteId: String)
    case noteInfo(noteId: String)
    case versions(noteId: String)
    case versionPreview(noteId: String, revisionId: String)
    case searchTips
    case about
    case importMode(summary: BackupSummary, fileName: String)
    case updateInfo
    case loginMerge(uid: String, localCount: Int)
    case devicePairing

    var id: String {
        switch self {
        case .confirm(let d): return "confirm-\(d.id)"
        case .pageMenu: return "pageMenu"
        case .sortSheet: return "sortSheet"
        case .noteMenu(let id, let fromEditor): return "noteMenu-\(id)-\(fromEditor)"
        case .moveToFolder(let ids): return "move-\(ids.joined(separator: ","))"
        case .folderForm(let id): return "folderForm-\(id ?? "new")"
        case .folderMenu(let id): return "folderMenu-\(id)"
        case .noteStyle(let id): return "noteStyle-\(id)"
        case .noteInfo(let id): return "noteInfo-\(id)"
        case .versions(let id): return "versions-\(id)"
        case .versionPreview(let note, let rev): return "versionPreview-\(note)-\(rev)"
        case .searchTips: return "searchTips"
        case .about: return "about"
        case .importMode(let summary, _): return "import-\(summary.exportedAt)-\(summary.total)"
        case .updateInfo: return "updateInfo"
        case .loginMerge(let uid, _): return "loginMerge-\(uid)"
        case .devicePairing: return "devicePairing"
        }
    }
}

struct UpdateInfo: Equatable {
    var version: String
    var tagName: String
    var notes: String
    var assetURL: String?
    var assetName: String?
    var publishedAt: String
    var releasePage: String
}

final class AppEnvironment: ObservableObject {

    let repo: Repository
    let auth: AuthManager
    let sync: SyncManager
    let media: MediaStore

    // --- Navigation ---
    @Published private(set) var stack: [Screen] = [.notes]
    var screen: Screen { stack.last ?? .notes }

    @Published var sidebar: SidebarItem? = .notes

    // --- Transient ---
    @Published var selectionMode = false
    @Published private(set) var selected: Set<String> = []
    @Published private(set) var selectionFromToolbar = false

    @Published private(set) var toast: ToastData?
    private var toastSeq: Int64 = 0
    private var toastTask: Task<Void, Never>?

    @Published var modal: Modal?

    /// Bumped when the note is changed from outside the editor (e.g. restore version).
    @Published private(set) var editorReloadKey = 0

    // --- Auth / sync ---
    @Published private(set) var autoSync: Bool
    private var cancellables = Set<AnyCancellable>()
    private var bootstrapped = false

    // --- Updates ---
    @Published private(set) var updateInfo: UpdateInfo?
    @Published private(set) var updateBanner = false
    @Published private(set) var checkingUpdate = false
    @Published private(set) var downloadProgress: Double?

    // --- Confirm sequence ---
    private var confirmSeq: Int64 = 0

    init(repo: Repository, auth: AuthManager, sync: SyncManager,
         media: MediaStore = .shared, autoStart: Bool = true) {
        self.repo = repo
        self.auth = auth
        self.sync = sync
        self.media = media
        self.autoSync = sync.autoSync
        if autoStart {
            configureObservers()
            Task { await bootstrap() }
        }
    }

    private func configureObservers() {
        // Re-publish nested object changes so views observing AppEnvironment refresh.
        repo.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        auth.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        sync.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .appWillTerminate)
            .sink { [weak self] _ in self?.repo.flushNow() }
            .store(in: &cancellables)

        // Auto sync a few seconds after the store changes.
        repo.storePublisher
            .dropFirst()
            .debounce(for: .seconds(4), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                guard let self = self else { return }
                if self.auth.isSignedIn && self.autoSync && self.auth.pendingUid == nil {
                    Task { await self.performSync(manual: false) }
                }
            }
            .store(in: &cancellables)
    }

    private func bootstrap() async {
        await auth.restoreSession()
        await MainActor.run {
            if let uid = auth.currentUid, auth.pendingUid == nil, repo.scope == "local" {
                // Cold start with a saved session: silently use the account scope,
                // exactly like Android CatatanApp.onCreate.
                repo.switchScope(uid)
                media.configure(base: mediaBaseURL, scopeDirName: repo.mediaDirName)
            }
            bootstrapped = true

            auth.userPublisher
                .dropFirst()
                .sink { [weak self] user in
                    guard let self = self, self.bootstrapped else { return }
                    self.handleAuthUser(user?.uid)
                }
                .store(in: &cancellables)

            repo.purgeExpiredTrash()
        }
    }

    private var mediaBaseURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MyNote", isDirectory: true)
    }

    /* --- Navigation --- */

    func push(_ target: Screen) {
        if stack.last == target { return }
        closeTransient()
        stack.append(target)
    }

    func replaceTop(_ target: Screen) {
        closeTransient()
        if stack.isEmpty { stack = [target] } else { stack[stack.count - 1] = target }
    }

    func resetTo(_ target: Screen) {
        closeTransient()
        stack = [target]
    }

    func pop() {
        if stack.count > 1 { stack.removeLast() }
        closeTransient()
    }

    /* --- Sidebar --- */

    func selectSidebar(_ item: SidebarItem?) {
        sidebar = item
        guard let item = item else { return }
        switch item {
        case .notes: resetTo(.notes)
        case .favorites: resetTo(.favorites)
        case .archive: resetTo(.archive)
        case .trash: resetTo(.trash)
        case .folders: resetTo(.folders)
        case .settings: resetTo(.settings)
        case .folder(let id): resetTo(.folder(id))
        case .tag(let tag): resetTo(.tag(tag))
        }
    }

    /* --- Selection --- */

    func closeTransient() {
        if selectionMode { exitSelection() }
    }

    func enterSelection(_ id: String? = nil) {
        selectionMode = true
        selected = id.map { Set([$0]) } ?? []
    }

    func enterSelectionFromToolbar() {
        selectionFromToolbar = true
        selectionMode = true
        selected = []
    }

    func toggleSelect(_ id: String) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
        if selected.isEmpty && selectionMode && !selectionFromToolbar { exitSelection() }
    }

    func selectAll(_ ids: [String]) { selected = Set(ids) }

    func exitSelection() {
        selectionMode = false
        selected = []
        selectionFromToolbar = false
    }

    /* --- Toast --- */

    func showToast(_ text: String, kind: String = "success", duration: Double = 3) {
        toastSeq += 1
        let data = ToastData(id: toastSeq, text: text, kind: kind, duration: duration)
        toast = data
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            if self?.toast?.id == data.id { self?.toast = nil }
        }
    }

    func dismissToast() {
        toastTask?.cancel()
        toast = nil
    }

    /* --- Modal --- */

    func openModal(_ m: Modal) { modal = m }
    func closeModal() { modal = nil }

    /// Close the current sheet, then run an action that may present another one.
    func runAfterSheet(_ action: @escaping () -> Void) {
        modal = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: action)
    }

    func reloadEditor() { editorReloadKey += 1 }

    func confirm(_ title: String, message: String? = nil, confirmText: String = "Hapus",
                 danger: Bool = true, action: @escaping () -> Void) {
        confirmSeq += 1
        modal = .confirm(ConfirmData(id: confirmSeq, title: title, message: message,
                                     confirmText: confirmText, danger: danger, action: action))
    }

    /* --- Settings --- */

    var settings: AppSettings { repo.store.settings }

    func updateSettings(_ block: (AppSettings) -> AppSettings) {
        repo.updateSettings(block)
    }

    /* --- Note actions --- */

    @discardableResult
    func newNote(categoryId: String? = nil) -> String {
        let note = repo.createNote(categoryId: categoryId, editorFont: repo.store.settings.editorFont)
        push(.editor(note.id))
        return note.id
    }

    func openNote(_ note: Note) {
        if note.isDeleted { push(.preview(note.id)) } else { push(.editor(note.id)) }
    }

    func trashNotes(_ ids: [String]) {
        if ids.isEmpty { return }
        let doIt = { [weak self] in
            guard let self = self else { return }
            self.repo.trashNotes(ids, now: nowMs())
            self.exitSelection()
            self.showToast(ids.count == 1 ? "Catatan dipindahkan ke sampah"
                                         : "\(ids.count) catatan dipindahkan ke sampah")
        }
        if settings.confirmDelete {
            let title = ids.count == 1 ? "Pindahkan ke sampah?" : "Hapus \(ids.count) catatan?"
            confirm(title,
                    message: "Catatan akan dipindahkan ke sampah dan dihapus permanen setelah 30 hari.",
                    confirmText: "Pindahkan ke sampah", danger: true, action: doIt)
        } else {
            doIt()
        }
    }

    func restoreNotes(_ ids: [String]) {
        if ids.isEmpty { return }
        repo.restoreNotes(ids, now: nowMs())
        exitSelection()
        showToast(ids.count == 1 ? "Catatan dipulihkan" : "\(ids.count) catatan dipulihkan")
    }

    func deletePermanently(_ ids: [String]) {
        if ids.isEmpty { return }
        confirm(ids.count == 1 ? "Hapus permanen?" : "Hapus permanen \(ids.count) catatan?",
                message: "Tindakan ini tidak dapat dibatalkan. Catatan dan riwayat versinya akan dihapus dari perangkat.",
                confirmText: "Hapus permanen", danger: true) { [weak self] in
            guard let self = self else { return }
            self.repo.deleteNotesPermanently(ids)
            self.exitSelection()
            self.showToast(ids.count == 1 ? "Catatan dihapus permanen" : "\(ids.count) catatan dihapus permanen")
        }
    }

    func togglePin(_ ids: [String], value: Bool) {
        repo.setNoteFlags(ids, now: nowMs()) { note in
            var n = note; n.isPinned = value; return n
        }
        exitSelection()
    }

    func toggleFavorite(_ ids: [String], value: Bool) {
        repo.setNoteFlags(ids, now: nowMs()) { note in
            var n = note; n.isFavorite = value; return n
        }
        exitSelection()
    }

    func toggleArchive(_ ids: [String], value: Bool) {
        repo.setNoteFlags(ids, now: nowMs()) { note in
            var n = note; n.isArchived = value; return n
        }
        exitSelection()
        showToast(ids.count == 1 ? "Catatan diperbarui" : "\(ids.count) catatan diperbarui")
    }

    func moveToFolder(_ ids: [String], folderId: String?) {
        repo.setNoteFlags(ids, now: nowMs()) { note in
            var n = note; n.categoryId = folderId; return n
        }
        exitSelection()
        showToast(ids.count == 1 ? "Catatan dipindahkan" : "\(ids.count) catatan dipindahkan")
    }

    func emptyTrash() {
        let count = repo.store.notes.filter { $0.isDeleted }.count
        if count == 0 {
            showToast("Sampah sudah kosong.", kind: "info")
            return
        }
        confirm("Kosongkan sampah?",
                message: "Semua \(count) catatan di sampah akan dihapus permanen beserta riwayat versinya.",
                confirmText: "Kosongkan sampah", danger: true) { [weak self] in
            self?.repo.emptyTrash()
            self?.showToast("Sampah dikosongkan")
        }
    }

    /* --- Folders --- */

    func createFolder(name: String, color: String, icon: String) {
        let now = nowMs()
        repo.upsertCategory(Category(id: uid(), name: name, color: color, icon: icon,
                                     createdAt: now, updatedAt: now))
        showToast("Folder “\(name)” dibuat")
    }

    func updateFolder(_ category: Category) {
        var c = category
        c.updatedAt = nowMs()
        repo.upsertCategory(c)
        showToast("Folder diperbarui")
    }

    func deleteFolder(_ category: Category) {
        let count = repo.store.notes.filter { $0.categoryId == category.id }.count
        let message = count > 0
            ? "Folder “\(category.name)” akan dihapus. \(count) catatan di dalamnya tetap aman dan menjadi tanpa folder."
            : "Folder “\(category.name)” akan dihapus."
        confirm("Hapus folder?", message: message, confirmText: "Hapus folder", danger: true) { [weak self] in
            guard let self = self else { return }
            self.repo.deleteCategory(category.id)
            if case .folder(let id) = self.screen, id == category.id { self.pop() }
            self.showToast("Folder dihapus. Catatan tetap aman.")
        }
    }

    /* --- Revisions --- */

    func saveRevision(_ note: Note) {
        repo.addRevision(Revision(id: uid(), noteId: note.id, title: note.title,
                                  content: note.content, plainText: note.plainText,
                                  wordCount: note.wordCount, createdAt: nowMs()))
        repo.pruneRevisions(note.id, keep: 24)
    }

    /* --- Backup import --- */

    func applyImport(_ summary: BackupSummary, mode: String) {
        var parsed = Backup.toStore(summary.file, mode: mode, existing: repo.store)
        parsed.notes = parsed.notes.map { note in
            var n = note
            n.content = media.importContent(note.content)
            return n
        }
        if mode == "replace" { repo.replaceAll(parsed) } else { repo.mergeAll(parsed) }
        repo.purgeExpiredTrash()
        exitSelection()
        resetTo(.notes)
        showToast("Impor selesai: \(summary.total) catatan", duration: 4)
    }

    /* --- Auth & sync --- */

    private func handleAuthUser(_ uid: String?) {
        let desired = uid ?? "local"
        if repo.scope == desired { return }

        guard let uid = uid else {
            auth.pendingUid = nil
            repo.switchScope("local")
            media.configure(base: mediaBaseURL, scopeDirName: repo.mediaDirName)
            sync.stop()
            showToast("Keluar dari akun. Data lokal kembali dipakai.", kind: "info")
            return
        }

        let hasLocalData = repo.scope == "local" &&
            (!repo.store.notes.isEmpty || !repo.store.categories.isEmpty || !repo.store.revisions.isEmpty)

        if hasLocalData {
            if auth.pendingUid == nil { auth.pendingUid = uid }
            openModal(.loginMerge(uid: uid, localCount: repo.store.notes.count))
        } else {
            auth.pendingUid = nil
            finishLogin(uid: uid, mergeLocal: false, silent: true)
        }
    }

    func finishLogin(uid: String, mergeLocal: Bool, silent: Bool = false) {
        let localStore: Store? = (mergeLocal && repo.scope == "local") ? repo.store : nil
        let localMediaDir = localStore != nil ? repo.mediaDirName : nil

        repo.switchScope(uid)
        media.configure(base: mediaBaseURL, scopeDirName: repo.mediaDirName)
        if let localStore = localStore {
            repo.mergeAll(localStore)
            if let localMediaDir = localMediaDir { media.copyAllFrom(localMediaDir) }
        }
        auth.pendingUid = nil
        closeModal()
        if !silent {
            showToast(mergeLocal ? "Data lokal digabungkan ke akun" : "Data akun dimuat")
        }
        Task { @MainActor in
            let result = await sync.syncNow()
            if case .failure(let error) = result {
                showToast("Sinkronisasi gagal: \(error.localizedDescription)", kind: "error", duration: 5)
            }
        }
    }

    /// Buka QR pairing: HP Android yang sudah masuk Google mengonfirmasi.
    func startDevicePairing() {
        guard !auth.isSignedIn else { return }
        guard auth.isPairingConfigured else {
            showToast("Pairing belum dikonfigurasi: isi FirebaseAPIKey dan FirebaseDatabaseURL (lihat docs/FIREBASE_CONFIG_MACOS.md).", kind: "error", duration: 5)
            return
        }
        openModal(.devicePairing)
    }

    func signInWithGoogle() {
        guard !auth.isSignedIn && !auth.isSigningIn else { return }
        Task {
            do {
                try await auth.signIn()
            } catch AuthError.cancelled {
                // The user closed the Google window — not an error worth a toast.
            } catch {
                await MainActor.run {
                    showToast("Masuk Google gagal: \(error.localizedDescription)", kind: "error", duration: 5)
                }
            }
        }
    }

    func signOut() {
        guard auth.isSignedIn else { return }
        repo.flushNow()
        auth.signOut()   // observer moves scope back to local
    }

    func syncNow(manual: Bool = true) {
        guard auth.isSignedIn else {
            if manual { showToast("Masuk dengan Google dulu untuk sinkronisasi", kind: "info") }
            return
        }
        Task { await performSync(manual: manual) }
    }

    private func performSync(manual: Bool) async {
        let result = await sync.syncNow()
        await MainActor.run {
            switch result {
            case .success:
                if manual { showToast("Sinkronisasi selesai") }
            case .failure(let error):
                showToast("Sinkronisasi gagal: \(error.localizedDescription)", kind: "error", duration: 5)
            }
        }
    }

    func onAppResume() {
        if auth.isSignedIn && autoSync && auth.pendingUid == nil {
            syncNow(manual: false)
        }
    }

    func updateAutoSync(_ value: Bool) {
        autoSync = value
        sync.autoSync = value
        if value { onAppResume() }
    }

    func deleteCloudData() {
        Task {
            let result = await sync.deleteRemoteData()
            await MainActor.run {
                switch result {
                case .success:
                    repo.clearEverything()
                    auth.signOut()
                    showToast("Data cloud akun ini dihapus")
                case .failure(let error):
                    showToast("Gagal menghapus: \(error.localizedDescription)", kind: "error", duration: 5)
                }
            }
        }
    }

    /* --- Storage --- */

    func storageInfo() -> (Int64, Int64) { repo.storageUsage() }

    /* --- Updates (GitHub Releases, macOS assets) --- */

    private static let releasesAPI = "https://api.github.com/repos/Syuhadak27/MyNote/releases/latest"
    private static let releasesPage = "https://github.com/Syuhadak27/MyNote/releases"

    func checkForUpdate(manual: Bool) {
        if checkingUpdate { return }
        checkingUpdate = true
        Task { @MainActor in
            defer { checkingUpdate = false }
            var request = URLRequest(url: URL(string: Self.releasesAPI)!)
            request.setValue("Catatan-Updater", forHTTPHeaderField: "User-Agent")
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            do {
                let (data, _) = try await URLSession.shared.data(for: request)
                guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    if manual { showToast("Gagal memeriksa pembaruan.", kind: "error", duration: 5) }
                    return
                }
                if (obj["draft"] as? Bool) == true { return }
                let tag = (obj["tag_name"] as? String) ?? ""
                let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
                let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
                guard isNewer(version, than: current) else {
                    if manual { showToast("Kamu sudah memakai versi terbaru.") }
                    return
                }
                let assets = (obj["assets"] as? [[String: Any]]) ?? []
                let macAsset = assets.first { asset in
                    let name = (asset["name"] as? String)?.lowercased() ?? ""
                    return name.hasSuffix(".zip") || name.hasSuffix(".dmg")
                }
                updateInfo = UpdateInfo(
                    version: version,
                    tagName: tag,
                    notes: (obj["body"] as? String) ?? "",
                    assetURL: macAsset?["browser_download_url"] as? String,
                    assetName: macAsset?["name"] as? String,
                    publishedAt: (obj["published_at"] as? String) ?? "",
                    releasePage: (obj["html_url"] as? String) ?? Self.releasesPage
                )
                updateBanner = true
                if manual { showToast("Pembaruan tersedia.") }
            } catch {
                if manual { showToast("Gagal memeriksa pembaruan.", kind: "error", duration: 5) }
            }
        }
    }

    private func isNewer(_ candidate: String, than current: String) -> Bool {
        func parts(_ v: String) -> [Int] {
            v.replacingOccurrences(of: "v", with: "")
                .trimmingCharacters(in: .whitespaces)
                .split(whereSeparator: { ".+-".contains($0) })
                .map { Int($0) ?? 0 }
        }
        let a = parts(candidate), b = parts(current)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    func dismissUpdateBanner() { updateBanner = false }

    func startUpdate() {
        guard let info = updateInfo else { return }
        if let assetURL = info.assetURL, let url = URL(string: assetURL) {
            if downloadProgress != nil { return }
            downloadProgress = 0
            showToast("Mengunduh pembaruan…", kind: "info", duration: 2.5)
            Task { @MainActor in
                defer { downloadProgress = nil }
                do {
                    let (temp, _) = try await URLSession.shared.download(from: url)
                    let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
                    let target = downloads.appendingPathComponent(info.assetName ?? "MyNote.zip")
                    try? FileManager.default.removeItem(at: target)
                    try FileManager.default.moveItem(at: temp, to: target)
                    updateBanner = false
                    NSWorkspace.shared.activateFileViewerSelecting([target])
                    showToast("Pembaruan diunduh ke Downloads")
                } catch {
                    showToast("Gagal mengunduh pembaruan.", kind: "error", duration: 5)
                }
            }
        } else {
            NSWorkspace.shared.open(URL(string: info.releasePage) ?? URL(string: Self.releasesPage)!)
        }
    }
}
