# Android → macOS Parity Audit

Source of truth: `ANDROID/app/src/main/java/com/catatan/app/` (13,363 lines of Kotlin, fully read).
Target: native macOS app in `macOS/`, Swift + SwiftUI + AppKit, deployment target macOS 13.0.

Legend for **Status**: `DONE` = implemented and tested on macOS · `PARTIAL` = implemented with a documented limitation · `N/A` = platform-specific Android feature replaced by its macOS equivalent.

---

## 1. Application shell & navigation

| # | Android behavior | Android source | macOS implementation | Data compatibility | Test coverage | Status |
|---|---|---|---|---|---|---|
| 1.1 | Stack navigation (`Notes → Editor → …`), back handling | `ui/AppState.kt` (`stack`, `push`, `pop`, `resetTo`) | `AppEnvironment` navigation path + `NavigationSplitView`; editor opens as a detail view; Esc/⌘[ goes back | none | Unit: NavigationTests | DONE |
| 1.2 | Drawer with library, folders, tags, storage | `ui/MainScaffold.kt` `DrawerPanel` | Native sidebar: All Notes, Favorites, Archive, Trash, Folders, Tags, Settings + storage bar | none | UI smoke | DONE |
| 1.3 | Bottom tab bar | `ui/CollectionScreen.kt` `TabBar` | Replaced by sidebar (macOS convention) | none | — | N/A |
| 1.4 | FAB "new note" | `ui/CollectionScreen.kt` `Fab` | Toolbar `+` button, ⌘N | none | UI smoke | DONE |
| 1.5 | Android back button | `MainScaffold` BackHandler | Esc / ⌘[ / navigation back button | none | — | N/A |
| 1.6 | Toast host | `ui/Components.kt` `ToastHost` | macOS overlay toast (same success/info/error kinds) | none | manual | DONE |
| 1.7 | Bottom sheets / dialogs | `ui/Components.kt` `AppModal`, `ui/Modals.kt` | Native sheets/popovers with the same content structure | none | UI smoke | DONE |
| 1.8 | Page menu | `ui/Modals.kt` `PageMenuModal` | Toolbar "⋯" menu + File menu items | none | manual | DONE |
| 1.9 | Long press → multi select | `ui/NoteItems.kt` | Right-click context menu + ⌘-click selection mode; selection bar actions | none | manual | DONE |

## 2. Notes

| # | Android behavior | Android source | macOS implementation | Data compatibility | Test coverage | Status |
|---|---|---|---|---|---|---|
| 2.1 | Create note (empty notes discarded on leave) | `Repo.createNote`, `EditorScreen.leave` | `Repository.createNote`; same empty-note discard rule | `Note` fields identical | RepoTests | DONE |
| 2.2 | Edit / autosave (650 ms debounce) + save on close | `EditorScreen` `SAVE_DEBOUNCE_MS`, `persist()` | Same debounce, saves on close, crash-safe SQLite write | HTML stays canonical | EditorTests | DONE |
| 2.3 | Pin / favorite / archive / trash / restore / delete permanently | `Repo.trashNotes`, `restoreNotes`, `setNoteFlags`, `deleteNotesPermanently` | Ported 1:1 in `Repository` | tombstones on permanent delete | RepoTests | DONE |
| 2.4 | Lock note (read-only until unlocked) | `Note.isLocked`, `EditorScreen` | Same banner + read-only editor | `isLocked` preserved | manual | DONE |
| 2.5 | Note colors & paper styles (blank/lines/grid/dots) | `ui/Modals.kt` `NoteStyleModal`, `Components.paperBackground` | Same palette, native paper rendering | `color`, `paper` preserved | manual | DONE |
| 2.6 | Duplicate note ("(salinan)") | `Repo.duplicateNote` | Ported | identical fields | RepoTests | DONE |
| 2.7 | List & grid view, group by date, sort modes, paging (60/page) | `ui/CollectionScreen.kt`, `data/Query.kt` | Same list/grid, grouping, 4 sort modes, incremental paging | none | QueryTests | DONE |
| 2.8 | Quick filters (all/checklist/image/audio) | `Query.quickCounts` | Same chips and counts | none | QueryTests | DONE |
| 2.9 | Swipe actions (pin right / delete left) | `ui/NoteItems.kt` `SwipeableNote` | Replaced by right-click menu + toolbar actions; the `swipeActions` setting is preserved but has no gesture equivalent | `swipeActions` still round-trips in backups | manual | N/A |
| 2.10 | Trash auto-purge after 30 days | `Repo.purgeExpiredTrash` | Ported; runs at launch when enabled | same rule (`deletedAt` + 30d) | RepoTests | DONE |
| 2.11 | Word count / reading time | `HtmlCodec.countWords`, editor footer | Same counter and `max(1, words/200)` estimate | `wordCount` preserved | CodecTests | DONE |

## 3. Folders (categories)

| # | Android behavior | Android source | macOS implementation | Data compatibility | Test coverage | Status |
|---|---|---|---|---|---|---|
| 3.1 | Create / rename / recolor / re-icon folder | `Modal.FolderForm`, `Repo.upsertCategory` | Native folder sheet with the same 10 colors and 12 icon keys | `Category` identical, icon keys mapped to SF Symbols | RepoTests | DONE |
| 3.2 | Delete folder (notes kept, become folderless) | `Repo.deleteCategory` | Ported + confirmation | tombstone `category` | RepoTests | DONE |
| 3.3 | Move notes between folders | `Modal.MoveToFolder` | Same picker sheet, multi-select aware | `categoryId` preserved | manual | DONE |
| 3.4 | Folder counts, folder banner, manage-folder grid | `FoldersScreen.kt`, `Query.folderCounts` | Native grid + sidebar counts | none | QueryTests | DONE |

## 4. Rich text editor

| # | Android behavior | Android source | macOS implementation | Data compatibility | Test coverage | Status |
|---|---|---|---|---|---|---|
| 4.1 | Block model: paragraph, h1–h3, quote, code, checklist, bullet/numbered list, divider, image, audio, table | `data/Blocks.kt` | `Block` enum ported 1:1 | internal only; HTML is canonical | CodecTests | DONE |
| 4.2 | HTML ↔ blocks codec + sanitizer | `data/HtmlCodec.kt` | `HtmlCodec.swift` with a tolerant native HTML parser; same tag/attribute handling | backups readable both ways | CodecTests + Android fixtures | DONE |
| 4.3 | Inline marks: bold, italic, underline, strike, highlight, color, link | `Mark`, `MarkType` | Same mark model + native toolbar | same HTML tags/styles | CodecTests | DONE |
| 4.4 | Alignment left/center/right | `Block.Paragraph.align` | Same via `style="text-align:…"` | same HTML | CodecTests | DONE |
| 4.5 | Undo / redo (block patches, 40 deep) | `EditorScreen` `BlockPatch` | `UndoManager` for text + block undo stack | none | manual | DONE |
| 4.6 | Find in note (match count, next/prev) | `EditorScreen` `findMatches` | ⌘F find bar with match cycling and highlight | none | manual | DONE |
| 4.7 | Block menu: duplicate / move up / move down / delete | `EditorScreen` block menu | Context menu on block handle | none | manual | DONE |
| 4.8 | "Enter creates block" setting | `AppSettings.enterCreatesBlock` | Same behavior toggle | preserved in settings | manual | DONE |
| 4.9 | Move checked items down | `AppSettings.moveChecked` | Same on checklist toggle | preserved | manual | DONE |
| 4.10 | Table insert (rows 1–12, cols 1–8, header row) and cell editing | `EditorScreen` table dialog | Same dialog + editable cells | same `<table>` HTML | CodecTests | DONE |
| 4.11 | Image insert (multiple), JPEG re-encode ≤1600px, width %, alt text | `EditorScreen` `compressImage`, image options | NSOpenPanel multi-select, 1600 px cap, same fields | media stored as `catatan-media:` pointers | MediaTests | DONE |
| 4.12 | Drawing canvas (pen/marker/eraser, 8 colors, 4 sizes, undo, clear, PNG 1000×700 white) | `ui/DrawingModal.kt` | Native `DrawingCanvas` (mouse/trackpad/tablet), same tools and output | PNG data URL → media file, `note-drawing` class | manual | DONE |
| 4.13 | Audio record (max 10 min, m4a/AAC), playback, re-record | `ui/AudioModal.kt` | AVAudioRecorder/AVAudioPlayer, mic permission, same limit | `data:audio/mp4` → media file | manual | DONE |
| 4.14 | Paper backgrounds in editor | `paperBackground` | Native paper drawing behind editor | `paper` preserved | manual | DONE |
| 4.15 | Fonts sans/serif/mono + font size 14–24 | `fontFamilyOf`, `AppSettings.fontSize` | Same mapping to system fonts | preserved | manual | DONE |
| 4.16 | Focus mode | `EditorScreen` focusMode | Toolbar toggle hiding chrome | none | manual | DONE |
| 4.17 | Spellcheck setting | `AppSettings.spellcheck` | `NSTextView` continuous spell checking where applicable | preserved | manual | PARTIAL (SwiftUI fields: system spell check) |

## 5. Search

| # | Android behavior | Android source | macOS implementation | Data compatibility | Test coverage | Status |
|---|---|---|---|---|---|---|
| 5.1 | Query language: `"phrase"`, `#tag`, `is:`, `has:`, `before:`, `after:` | `data/Query.kt` `parse` | Ported exactly | none | QueryTests | DONE |
| 5.2 | Search across title, plain text, tags, folder name | `Query.search` | Ported | uses `plainText` | QueryTests | DONE |
| 5.3 | UI filters favorite/checklist/image/audio/archived + folder picker | `ui/SearchScreen.kt` | Same filter chips and folder picker | none | QueryTests | DONE |
| 5.4 | Recent searches (max 8, clearable) | `Repo.pushRecentSearch` | Ported | `recentSearches` preserved | RepoTests | DONE |
| 5.5 | Search tips modal | `Modal.SearchTips` | Same content | none | manual | DONE |
| 5.6 | Highlight matches in results | `NoteItems.highlight` | AttributedString highlight | none | manual | DONE |

## 6. Preview & revisions

| # | Android behavior | Android source | macOS implementation | Data compatibility | Test coverage | Status |
|---|---|---|---|---|---|---|
| 6.1 | Read-only preview of trashed notes + restore / delete permanent | `ui/PreviewScreen.kt` | Native preview with the same block renderer | none | manual | DONE |
| 6.2 | Auto-revision every 4 min (max 24/note) | `EditorScreen` `REVISION_INTERVAL_MS`, `Repo.pruneRevisions` | Ported | `Revision` identical | RepoTests | DONE |
| 6.3 | Version history: list, preview, restore (current saved first) | `Modal.Versions`, `VersionPreview`, `restoreRevision` | Same flow | revisions file/store preserved | RepoTests | DONE |

## 7. Backup & export

| # | Android behavior | Android source | macOS implementation | Data compatibility | Test coverage | Status |
|---|---|---|---|---|---|---|
| 7.1 | JSON backup v2 (`app`, `version`, `appVersion`, `exportedAt`, `counts`, `data`) | `data/Backup.kt` `build/encode` | Same schema, pretty-printed | Android can read macOS backups | BackupTests + fixtures | DONE |
| 7.2 | Import validation with Indonesian error messages, HTML sanitize, normalize notes | `Backup.decode` | Same validation order and messages | Android backups import cleanly | BackupTests | DONE |
| 7.3 | Import summary + merge/replace modes | `Backup.summarize/toStore` | Same summary fields and modes | tombstones on replace | BackupTests | DONE |
| 7.4 | Media in backups (data URLs) | `MediaStore.exportContent/importContent` | Same conversion | media pointers ↔ data URLs | MediaTests | DONE |
| 7.5 | Markdown export | `Backup.toMarkdown/htmlToMarkdown` | Ported | same output structure | BackupTests | DONE |
| 7.6 | Import size limit 100 MB | `Modals.readLimitedText` | Same limit | none | BackupTests | DONE |

## 8. Settings (AppSettings)

| # | Android behavior | Android source | macOS implementation | Data compatibility | Test coverage | Status |
|---|---|---|---|---|---|---|
| 8.1 | theme light/dark/system | `AppSettings.theme` | Same + native appearance | preserved | SettingsTests | DONE |
| 8.2 | accent color (8 presets) | `SettingsScreen` `ACCENT_COLORS` | Same presets | preserved | manual | DONE |
| 8.3 | viewMode list/grid, sortBy, groupByDate | `AppSettings` | Same | preserved | QueryTests | DONE |
| 8.4 | fontSize, editorFont | `AppSettings` | Same | preserved | manual | DONE |
| 8.5 | haptics | `AppSettings.haptics` | No haptics on Mac; value preserved and shown as unavailable | preserved | manual | N/A |
| 8.6 | confirmDelete, swipeActions, autoPurgeTrash, moveChecked, spellcheck, enterCreatesBlock | `AppSettings` | Same settings; swipe actions unavailable (context menus) | preserved | manual | DONE |
| 8.7 | lastBackupAt, recentSearches, settingsUpdatedAt | `AppSettings` | Same fields, timestamp used for sync conflict resolution | preserved | BackupTests | DONE |
| 8.8 | Storage usage card | `SettingsScreen` `StorageCard` | FileManager usage of Application Support | none | manual | DONE |
| 8.9 | Reset settings / delete all data | `Repo.resetSettings/clearEverything` | Same, with confirmation | none | RepoTests | DONE |

## 9. Authentication & cloud sync

| # | Android behavior | Android source | macOS implementation | Data compatibility | Test coverage | Status |
|---|---|---|---|---|---|---|
| 9.1 | Local mode without account | `AuthManager` | Same: app is fully usable signed out | same account-scoped store keys | manual | DONE |
| 9.2 | Google sign-in | `AuthManager.signIn` (Credential Manager) | macOS primary: QR device pairing — phone browser confirms account and writes a one-time Google ID token to `/pairing/{code}`, macOS exchanges it via `signInWithIdp` REST into its own Keychain session (Android app unchanged; browser claim page is a separate next step). Fallback: OAuth 2.0 (PKCE, loopback). | Firebase UID used for scope | manual | PARTIAL (pairing needs published RTDB rules + browser claim page) |
| 9.3 | Sign-out, per-account data separation, pending merge decision | `AppState.handleAuthUser/finishLogin` | Same scope switching + merge dialog | `catatan-store-<uid>.json` naming kept in export model | manual | DONE |
| 9.4 | Firebase Realtime Database sync at `/users/{uid}` | `SyncManager.kt` | REST implementation of the same paths/format (`notes/{id}` JSON strings, settings JSON, tombstones delete keys); same per-item merge with newest timestamp wins | identical cloud schema | SyncTests (merge logic) | PARTIAL (REST instead of Firebase SDK; same contract) |
| 9.5 | Auto sync 4 s after changes, on resume; manual sync; status | `AppState.init`, `SyncManager.state` | Same debounce and status model | none | manual | DONE |
| 9.6 | Delete remote data | `SyncManager.deleteRemoteData` | Same REST DELETE + local clear | none | manual | DONE |

## 10. Updates

| # | Android behavior | Android source | macOS implementation | Data compatibility | Test coverage | Status |
|---|---|---|---|---|---|---|
| 10.1 | GitHub Releases APK check/download/install | `update/Updater.kt` | macOS cannot install APKs. Update check points to GitHub releases; macOS artifacts are ZIP/DMG (no auto-install). Documented limitation. | none | manual | N/A |

## 11. Platform substitutions

| Android | macOS equivalent |
|---|---|
| Bottom navigation | Sidebar |
| FAB | Toolbar New Note (⌘N) |
| Back button | Toolbar back / Esc / ⌘[ |
| Bottom sheet | Sheet / popover |
| Long press | Right-click context menu |
| Swipe actions | Context menu actions |
| File picker intents | NSOpenPanel / NSSavePanel |
| Share sheet | NSSharingServicePicker |
| APK updater | Release notes only (ZIP/DMG) |
| Credential Manager | ASWebAuthenticationSession OAuth |
| Firebase Android SDK | Firebase REST (RTDB + Auth) with identical data contract |
| Haptics | Not applicable (value preserved) |

## 12. Known limitations (documented, not silent)

1. **Google Sign-In / Firebase**: the Firebase Apple SDK and Google Sign-In SDK are not vendored in this repository. The macOS app implements the same OAuth + Firebase REST flow, configurable with the project's Google OAuth client ID and Firebase Web API key. Without those values the account section explains it is not configured. No fake login is ever shown.
2. **Media sync**: as on Android, media files are NOT synced through Realtime Database; only JSON backup moves them. Identical behavior.
3. **Swipe gestures/haptics**: touch-only; replaced by context menus. Settings round-trip unchanged.
4. **APK updater**: not applicable; macOS builds are distributed as ZIP/DMG.
5. **Spellcheck**: macOS uses the system spell checker in text fields; per-field control is partial in SwiftUI.
