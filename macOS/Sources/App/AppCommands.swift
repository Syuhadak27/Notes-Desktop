import SwiftUI

/* ============================================================
   Menu bar commands (native macOS equivalent of the app bars)
   ============================================================ */

struct AppCommands: Commands {
    @ObservedObject var env: AppEnvironment

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Catatan Baru") { env.newNote() }
                .keyboardShortcut("n", modifiers: .command)
            Button("Folder Baru") { env.openModal(.folderForm(categoryId: nil)) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
        }

        CommandGroup(after: .saveItem) {
            Button("Simpan Sekarang") {
                NotificationCenter.default.post(name: .editorSave, object: nil)
                env.repo.flushNow()
            }
            .keyboardShortcut("s", modifiers: .command)
            Divider()
            Button("Ekspor Backup…") { env.exportBackup() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
            Button("Impor Backup…") { env.importBackup() }
                .keyboardShortcut("i", modifiers: [.command, .shift])
            Button("Ekspor Markdown…") {
                env.exportMarkdown(Backup.toMarkdown(env.repo.exportableStore().notes,
                                                    env.repo.store.categories))
            }
            Divider()
            Button("Cetak…") {
                if let note = currentNote {
                    printNote(note, categories: env.repo.store.categories)
                } else {
                    env.showToast("Buka catatan untuk mencetaknya", kind: "info")
                }
            }
            .keyboardShortcut("p", modifiers: .command)
        }

        CommandGroup(replacing: .appSettings) {
            Button("Pengaturan…") { env.selectSidebar(.settings) }
                .keyboardShortcut(",", modifiers: .command)
        }

        CommandMenu("Catatan") {
            Button("Cari") {
                if case .editor = env.screen {
                    NotificationCenter.default.post(name: .editorFind, object: nil)
                } else {
                    env.push(.search)
                }
            }
            .keyboardShortcut("f", modifiers: .command)
            Divider()
            Button("Sematkan / Lepas") { actOnNote { note in
                env.togglePin([note.id], value: !note.isPinned)
            } }
            .keyboardShortcut("p", modifiers: [.command, .shift])
            Button("Favorit") { actOnNote { note in
                env.toggleFavorite([note.id], value: !note.isFavorite)
            } }
            .keyboardShortcut("d", modifiers: .command)
            Button("Arsipkan") { actOnNote { note in
                env.toggleArchive([note.id], value: !note.isArchived)
            } }
            Divider()
            Button("Pindahkan ke Folder…") {
                if let note = currentNote { env.openModal(.moveToFolder(noteIds: [note.id])) }
            }
            Button("Duplikat") {
                if let note = currentNote {
                    env.repo.duplicateNote(note.id, now: nowMs())
                    env.showToast("Salinan catatan dibuat")
                }
            }
            Divider()
            Button("Pindahkan ke Sampah") {
                if let note = currentNote { env.trashNotes([note.id]) }
            }
        }

        CommandMenu("Format") {
            Button("Tebal") { NotificationCenter.default.post(name: .editorBold, object: nil) }
                .keyboardShortcut("b", modifiers: .command)
            Button("Miring") { NotificationCenter.default.post(name: .editorItalic, object: nil) }
                .keyboardShortcut("i", modifiers: .command)
            Button("Garis Bawah") { NotificationCenter.default.post(name: .editorUnderline, object: nil) }
                .keyboardShortcut("u", modifiers: .command)
            Button("Coret") { NotificationCenter.default.post(name: .editorStrike, object: nil) }
                .keyboardShortcut("x", modifiers: [.command, .shift])
        }

        CommandGroup(after: .sidebar) {
            Button("Tampilan Daftar") {
                env.updateSettings { s in var copy = s; copy.viewMode = "list"; return copy }
            }
            Button("Tampilan Grid") {
                env.updateSettings { s in var copy = s; copy.viewMode = "grid"; return copy }
            }
            Button(env.settings.groupByDate ? "Jangan Kelompokkan Tanggal" : "Kelompokkan per Tanggal") {
                env.updateSettings { s in var copy = s; copy.groupByDate.toggle(); return copy }
            }
        }
    }

    private var currentNote: Note? {
        switch env.screen {
        case .editor(let id), .preview(let id):
            return env.repo.note(id)
        default:
            if env.selected.count == 1, let id = env.selected.first {
                return env.repo.note(id)
            }
            return nil
        }
    }

    private func actOnNote(_ action: (Note) -> Void) {
        guard let note = currentNote else {
            env.showToast("Pilih satu catatan dulu", kind: "info")
            return
        }
        action(note)
    }
}
