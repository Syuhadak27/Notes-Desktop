import Foundation

/* ============================================================
   Shared palette constants (same values as the Android app)
   ============================================================ */

let folderColors = [
    "#5b7cfa", "#8b5cf6", "#ec4899", "#ef4444", "#f97316",
    "#f59e0b", "#10b981", "#06b6d4", "#64748b", "#0ea5e9"
]

let folderIconKeys = [
    "folder", "folderOpen", "note", "notes", "star", "tag",
    "home", "archive", "image", "calendar", "clock", "sparkles"
]

let paperColors = [
    "#fde68a", "#fbcfe8", "#bfdbfe", "#bbf7d0",
    "#ddd6fe", "#fed7aa", "#fecaca", "#e2e8f0"
]

let sortOptions: [(String, String, String)] = [
    ("updatedAt", "Terakhir diperbarui", "Terbaru di atas"),
    ("createdAt", "Terbaru dibuat", "Berdasarkan tanggal dibuat"),
    ("title", "Judul A–Z", "Urut abjad"),
    ("oldest", "Paling lama", "Terlama di atas")
]

let textColors: [String?] = [
    nil, "#111827", "#ef4444", "#f97316", "#ca8a04", "#16a34a",
    "#2563eb", "#7c3aed", "#db2777", "#64748b"
]

let highlightColors: [String?] = [
    nil, "#fef08a", "#bbf7d0", "#bfdbfe", "#fbcfe8", "#fed7aa", "#ddd6fe"
]
