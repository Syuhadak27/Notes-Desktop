import SwiftUI
import AppKit

/// Entry point of the macOS app.
public struct MyNoteApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var env: AppEnvironment

    public init() {
        let repo = Repository()
        let configuration = AuthConfiguration.load()
        let auth = AuthManager(configuration: configuration)
        let databaseURL = URL(string: configuration.firebaseDatabaseURL)
            ?? URL(string: "https://mynotes-30b82-default-rtdb.asia-southeast1.firebasedatabase.app")!
        let sync = SyncManager(repo: repo, auth: auth, databaseURL: databaseURL)
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MyNote", isDirectory: true)
        MediaStore.shared.configure(base: base, scopeDirName: repo.mediaDirName)
        _env = StateObject(wrappedValue: AppEnvironment(repo: repo, auth: auth, sync: sync))
    }

    public var body: some Scene {
        WindowGroup {
            ThemeProvider(theme: env.settings.theme, accent: env.settings.accent) {
                RootView()
                    .environmentObject(env)
            }
        }
        .defaultSize(width: 1180, height: 760)
        .commands {
            AppCommands(env: env)
        }
    }
}
