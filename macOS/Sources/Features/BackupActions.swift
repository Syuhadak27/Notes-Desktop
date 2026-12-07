import SwiftUI
import AppKit
import UniformTypeIdentifiers

/* ============================================================
   Backup file actions (NSSavePanel / NSOpenPanel)
   Port of Android rememberBackupActions.
   ============================================================ */

extension AppEnvironment {

    func exportBackup() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = Backup.fileName()
        panel.canCreateDirectories = true
        if let type = UTType(filenameExtension: "json") { panel.allowedContentTypes = [type] }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let text = try Backup.encode(Backup.build(repo.exportableStore()))
            try text.write(to: url, atomically: true, encoding: .utf8)
            repo.updateSettings { s in
                var copy = s; copy.lastBackupAt = nowMs(); return copy
            }
            showToast("Backup berhasil dibuat")
        } catch {
            showToast("Gagal membuat backup: \(error.localizedDescription)", kind: "error", duration: 5)
        }
    }

    func exportMarkdown(_ text: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = Backup.markdownFileName()
        panel.canCreateDirectories = true
        if let type = UTType(filenameExtension: "md") { panel.allowedContentTypes = [type] }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            showToast("File Markdown dibuat")
        } catch {
            showToast("Gagal menulis file: \(error.localizedDescription)", kind: "error", duration: 5)
        }
    }

    func importBackup() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if let type = UTType(filenameExtension: "json") { panel.allowedContentTypes = [type] }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            let size = (attributes[.size] as? Int64) ?? 0
            if size > 100 * 1024 * 1024 {
                throw BackupError.message("Ukuran file terlalu besar (maksimal 100 MB).")
            }
            let data = try Data(contentsOf: url)
            guard let text = String(data: data, encoding: .utf8) else {
                throw BackupError.message("File tidak dapat dibaca.")
            }
            let file = try Backup.decode(text)
            openModal(.importMode(summary: Backup.summarize(file), fileName: url.lastPathComponent))
        } catch {
            showToast(error.localizedDescription, kind: "error", duration: 5)
        }
    }

    /// Import a raw Android store file (catatan-store.json).
    func importAndroidStore() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if let type = UTType(filenameExtension: "json") { panel.allowedContentTypes = [type] }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            try repo.importAndroidStore(mainJSON: data)
            showToast("Data Android diimpor: \(repo.store.notes.count) catatan")
        } catch {
            showToast("Gagal mengimpor data Android: \(error.localizedDescription)", kind: "error", duration: 5)
        }
    }
}
