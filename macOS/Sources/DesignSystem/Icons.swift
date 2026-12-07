import Foundation

/// Maps the stored Android folder icon keys to SF Symbols.
enum FolderIcons {
    static func symbol(_ name: String) -> String {
        switch name {
        case "folderOpen": return "folder"
        case "note": return "note.text"
        case "notes": return "doc.text"
        case "star": return "star"
        case "tag": return "tag"
        case "home": return "doc.richtext"
        case "archive": return "archivebox"
        case "image": return "photo"
        case "calendar": return "calendar"
        case "clock": return "clock"
        case "sparkles": return "sparkles"
        default: return "folder"
        }
    }

    static let keys = ["folder", "folderOpen", "note", "notes", "star", "tag",
                       "home", "archive", "image", "calendar", "clock", "sparkles"]
}
