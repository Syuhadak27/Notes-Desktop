import SwiftUI

/* ============================================================
   Settings screen (port of Android SettingsScreen.kt)
   ============================================================ */

struct SettingsView: View {
    @ObservedObject var env: AppEnvironment
    @Environment(\.catatan) private var c

    @State private var storageTick = 0

    private var store: Store { env.repo.store }
    private var settings: AppSettings { store.settings }
    private var user: AccountUser? { env.auth.user }
    private var syncState: SyncManager.SyncState { env.sync.state }

    private var syncStatus: String {
        switch syncState {
        case .syncing: return "Sedang sinkronisasi…"
        case .success(let at): return "Terakhir sinkronisasi: \(fmtDateTime(at))"
        case .error(let message): return "Sinkronisasi gagal: \(message)"
        case .idle:
            return env.autoSync ? "Sinkronisasi otomatis aktif" : "Sinkronisasi manual"
        }
    }

    private var storage: (Int64, Int64) { env.storageInfo() }

    private var themeLabel: String {
        switch settings.theme {
        case "light": return "Terang"
        case "dark": return "Gelap"
        default: return "Sistem"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: "Pengaturan", subtitle: "Sesuaikan pengalaman menulismu",
                         showMenu: true, env: env) {
                AppIconButton(icon: "magnifyingglass", label: "Cari") { env.push(.search) }
                AppIconButton(icon: "ellipsis", label: "Menu halaman") { env.openModal(.pageMenu) }
            }
            AppDivider()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    accountSection
                    appearanceSection
                    editorSection
                    behaviorSection
                    dataSection
                    appSection

                    HStack(spacing: 10) {
                        Image(systemName: "note.text")
                            .font(.system(size: 16))
                            .foregroundStyle(c.accentStrong)
                            .frame(width: 38, height: 38)
                            .background(RoundedRectangle(cornerRadius: 11).fill(c.accentSoft))
                            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(c.border, lineWidth: 1))
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Catatan \(appVersion)")
                                .font(.system(size: 13, weight: .bold)).foregroundStyle(c.text)
                            Text("Dibuat untuk tulisanmu. Semua data milikmu.")
                                .font(.system(size: 10.5)).foregroundStyle(c.text3)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 22)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 24)
            }
        }
        .background(c.bg)
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
    }

    /* --- 0. Account & sync --- */

    private var accountSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionLabel(text: "Akun & sinkronisasi")
            SettingsCard {
                if let user = user {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 9) {
                            Image(systemName: "person.fill")
                                .font(.system(size: 14))
                                .foregroundStyle(c.accentStrong)
                                .frame(width: 34, height: 34)
                                .background(Circle().fill(c.accentSoft))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(user.email).font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(c.text).lineLimit(1)
                                Text("Terhubung · data per akun dipisah")
                                    .font(.system(size: 10.5)).foregroundStyle(c.text3)
                            }
                        }
                        Text(syncStatus)
                            .font(.system(size: 10.5))
                            .foregroundStyle(isSyncError ? c.danger : c.text3)
                        HStack(spacing: 7) {
                            AppButton(text: "Sinkronkan sekarang", type: .primary, icon: "arrow.clockwise",
                                      small: true, enabled: syncState != .syncing) { env.syncNow() }
                            AppButton(text: "Keluar akun", type: .ghost, small: true) { env.signOut() }
                        }
                        TextActionButton(text: "Hapus data cloud akun ini") {
                            env.confirm("Hapus data cloud?",
                                        message: "Semua catatan, folder, dan riwayat akun ini di cloud akan dihapus. Salinan akun di perangkat ini juga dihapus, lalu kamu keluar dari akun. Data mode lokal tetap aman.",
                                        confirmText: "Hapus data cloud", danger: true) {
                                env.deleteCloudData()
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    SwitchRow(title: "Sinkronisasi otomatis",
                              subtitle: "Saat aplikasi dibuka dan setelah catatan berubah",
                              checked: env.autoSync) { env.updateAutoSync($0) }
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Pindai QR dari browser HP untuk masuk Google dan menyinkronkan catatan antarperangkat. Tanpa akun pun aplikasi tetap bisa dipakai penuh.")
                            .font(.system(size: 10.5)).foregroundStyle(c.text3)
                            .fixedSize(horizontal: false, vertical: true)
                        AppButton(text: "Hubungkan dengan HP", type: .primary, icon: "qrcode",
                                  block: true) { env.startDevicePairing() }
                        if !env.auth.isPairingConfigured {
                            Text("Pairing belum dikonfigurasi: isi FirebaseAPIKey dan FirebaseDatabaseURL di Info.plist (lihat docs/FIREBASE_CONFIG_MACOS.md).")
                                .font(.system(size: 9.5)).foregroundStyle(c.text3)
                                .fixedSize(horizontal: false, vertical: true)
                        } else if env.auth.isConfigured {
                            TextActionButton(text: "atau masuk langsung dengan Google di Mac ini",
                                             action: { env.signInWithGoogle() })
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                }
            }
        }
    }

    private var isSyncError: Bool {
        if case .error = syncState { return true }
        return false
    }

    /* --- 1. Appearance --- */

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionLabel(text: "Tampilan")
            SettingsCard {
                SegmentedRow(title: "Tema", subtitle: "Saat ini: \(themeLabel)",
                             options: [("light", "Terang"), ("dark", "Gelap"), ("system", "Sistem")],
                             value: settings.theme) { value in
                    env.updateSettings { s in var copy = s; copy.theme = value; return copy }
                }
                AccentSwatches(value: settings.accent) { value in
                    env.updateSettings { s in var copy = s; copy.accent = value; return copy }
                }
                SegmentedRow(title: "Tampilan daftar", subtitle: "Baris ringkas atau kartu",
                             options: [("list", "Daftar"), ("grid", "Grid")],
                             value: settings.viewMode) { value in
                    env.updateSettings { s in var copy = s; copy.viewMode = value; return copy }
                }
                SwitchRow(title: "Kelompokkan per tanggal", subtitle: "Hari ini, kemarin, dan seterusnya",
                          checked: settings.groupByDate) { value in
                    env.updateSettings { s in var copy = s; copy.groupByDate = value; return copy }
                }
            }
        }
    }

    /* --- 2. Editor --- */

    private var editorSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionLabel(text: "Editor")
            SettingsCard {
                SliderRow(title: "Ukuran teks editor", subtitle: "Nyaman untuk membaca dan menulis",
                          value: settings.fontSize, range: 14...24, suffix: "px") { value in
                    env.updateSettings { s in var copy = s; copy.fontSize = value; return copy }
                }
                SegmentedRow(title: "Jenis huruf", subtitle: "Huruf bawaan untuk catatan baru",
                             options: [("sans", "Sans"), ("serif", "Serif"), ("mono", "Mono")],
                             value: settings.editorFont) { value in
                    env.updateSettings { s in var copy = s; copy.editorFont = value; return copy }
                }
                SwitchRow(title: "Pindahkan tugas selesai ke bawah", subtitle: "Saat checklist dicentang",
                          checked: settings.moveChecked) { value in
                    env.updateSettings { s in var copy = s; copy.moveChecked = value; return copy }
                }
                SwitchRow(title: "Periksa ejaan", subtitle: "Garis bawah pada kata yang salah",
                          checked: settings.spellcheck) { value in
                    env.updateSettings { s in var copy = s; copy.spellcheck = value; return copy }
                }
                SwitchRow(title: "Enter buat blok baru", subtitle: "Tekan Enter untuk memisah paragraf, bukan baris baru",
                          checked: settings.enterCreatesBlock) { value in
                    env.updateSettings { s in var copy = s; copy.enterCreatesBlock = value; return copy }
                }
            }
        }
    }

    /* --- 3. Behavior --- */

    private var behaviorSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionLabel(text: "Perilaku")
            SettingsCard {
                SwitchRow(title: "Getaran halus", subtitle: "Tidak tersedia di macOS (nilai tetap disimpan)",
                          checked: settings.haptics) { value in
                    env.updateSettings { s in var copy = s; copy.haptics = value; return copy }
                }
                SwitchRow(title: "Geser untuk tindakan", subtitle: "Di macOS diganti menu klik kanan",
                          checked: settings.swipeActions) { value in
                    env.updateSettings { s in var copy = s; copy.swipeActions = value; return copy }
                }
                SwitchRow(title: "Konfirmasi sebelum menghapus", subtitle: "Mencegah terhapus tanpa sengaja",
                          checked: settings.confirmDelete) { value in
                    env.updateSettings { s in var copy = s; copy.confirmDelete = value; return copy }
                }
                SwitchRow(title: "Bersihkan sampah otomatis", subtitle: "Hapus permanen setelah 30 hari",
                          checked: settings.autoPurgeTrash) { value in
                    env.updateSettings { s in var copy = s; copy.autoPurgeTrash = value; return copy }
                }
            }
        }
    }

    /* --- 4. Data & backup --- */

    private var dataSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionLabel(text: "Data & cadangan")
            SettingsCard {
                StorageCard(used: storage.0, total: storage.1,
                            noteCount: store.notes.count, folderCount: store.categories.count,
                            onRefresh: { storageTick += 1 })
                    .id(storageTick)
                LinkRow(title: "Ekspor backup JSON",
                        subtitle: "Semua catatan, folder, pengaturan, dan riwayat",
                        icon: "arrow.down.circle") { env.exportBackup() }
                LinkRow(title: "Ekspor Markdown", subtitle: "File .md yang bisa dibuka di aplikasi lain",
                        icon: "doc.text") {
                    env.exportMarkdown(Backup.toMarkdown(env.repo.exportableStore().notes, store.categories))
                }
                LinkRow(title: "Impor backup", subtitle: "Gabungkan atau ganti data di perangkat ini",
                        icon: "arrow.up.circle") { env.importBackup() }
                LinkRow(title: "Impor data Android", subtitle: "Baca catatan-store.json dari perangkat Android",
                        icon: "arrow.left.arrow.right") { env.importAndroidStore() }
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "info.circle").font(.system(size: 11)).foregroundStyle(c.text3)
                    Text("Terakhir backup: \(settings.lastBackupAt > 0 ? fmtDateTime(settings.lastBackupAt) : "Belum pernah")" +
                         (user != nil ? ". Catatan tersinkron dengan akun \(user?.email ?? "")."
                          : ". Data hanya tersimpan di perangkat ini."))
                        .font(.system(size: 10.5)).foregroundStyle(c.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
            }
        }
    }

    /* --- 5. App --- */

    private var appSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionLabel(text: "Aplikasi")
            SettingsCard {
                LinkRow(title: "Tentang Catatan", subtitle: "Versi \(appVersion) · offline-first",
                        icon: "info.circle") { env.openModal(.about) }
                LinkRow(title: "Periksa pembaruan", subtitle: "Cari versi terbaru aplikasi",
                        icon: "arrow.clockwise") { env.checkForUpdate(manual: true) }
                LinkRow(title: "Atur ulang tampilan", subtitle: "Kembalikan pengaturan ke bawaan",
                        icon: "arrow.counterclockwise") {
                    env.confirm("Atur ulang tampilan?",
                                message: "Semua pengaturan akan dikembalikan ke bawaan. Catatan dan folder tidak akan terpengaruh.",
                                confirmText: "Atur ulang", danger: false) {
                        env.repo.resetSettings()
                        env.showToast("Pengaturan diatur ulang")
                    }
                }
                LinkRow(title: "Hapus semua data", subtitle: "Catatan, folder, sampah, dan pengaturan",
                        icon: "trash", danger: true) {
                    env.confirm("Hapus semua data?",
                                message: "Catatan, folder, sampah, riwayat versi, dan pengaturan akan dihapus dari perangkat ini. Tindakan ini tidak dapat dibatalkan.",
                                confirmText: "Hapus semua data", danger: true) {
                        env.repo.clearEverything()
                        env.resetTo(.notes)
                        env.showToast("Semua data dihapus")
                    }
                }
            }
        }
    }
}

/* ============================================================
   Settings building blocks
   ============================================================ */

struct SettingsCard<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @Environment(\.catatan) private var c

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content() }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 14).fill(c.surface))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(c.border, lineWidth: 1))
    }
}

struct AccentSwatches: View {
    var value: String
    var onChange: (String) -> Void
    @Environment(\.catatan) private var c

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Warna aksen").font(.system(size: 13, weight: .medium)).foregroundStyle(c.text)
            Text("Warna tombol dan sorotan").font(.system(size: 11)).foregroundStyle(c.text3)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 9) {
                    ForEach(accentColors, id: \.self) { hex in
                        let active = hex.caseInsensitiveCompare(value) == .orderedSame
                        ZStack {
                            Circle().fill(parseHex(hex))
                            Circle().strokeBorder(active ? c.text : c.border, lineWidth: active ? 2 : 1)
                            if active {
                                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .frame(width: 26, height: 26)
                        .contentShape(Circle())
                        .onTapGesture { onChange(hex) }
                    }
                }
                .padding(.vertical, 3)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }
}

struct StorageCard: View {
    var used: Int64
    var total: Int64
    var noteCount: Int
    var folderCount: Int
    var onRefresh: () -> Void
    @Environment(\.catatan) private var c

    private var tenths: Int64 { total > 0 ? used * 1000 / total : 0 }
    private var percentText: String { "\(tenths / 10).\(tenths % 10)" }
    private var progress: Double { total > 0 ? Double(used) / Double(total) : 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Penyimpanan lokal").font(.system(size: 13, weight: .medium)).foregroundStyle(c.text)
                    Text("\(percentText)% dari total penyimpanan (\(formatBytes(total)))")
                        .font(.system(size: 11)).foregroundStyle(c.text3)
                }
                Spacer()
                Text(formatBytes(used)).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(c.accentStrong)
            }
            ThinProgress(progress: progress)
            HStack {
                Text("\(noteCount) catatan · \(folderCount) folder")
                    .font(.system(size: 11)).foregroundStyle(c.text3)
                Spacer()
                TextActionButton(text: "Segarkan", action: onRefresh)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}
