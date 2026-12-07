import AppKit
import SwiftUI
import Combine

/* ============================================================
   App delegate: activation, termination flush, window anchor.
   ============================================================ */

extension Notification.Name {
    static let appWillTerminate = Notification.Name("mynote.appWillTerminate")
    static let editorBold = Notification.Name("mynote.editorBold")
    static let editorItalic = Notification.Name("mynote.editorItalic")
    static let editorUnderline = Notification.Name("mynote.editorUnderline")
    static let editorStrike = Notification.Name("mynote.editorStrike")
    static let editorFind = Notification.Name("mynote.editorFind")
    static let editorSave = Notification.Name("mynote.editorSave")
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        NotificationCenter.default.post(name: .appWillTerminate, object: nil)
    }
}
