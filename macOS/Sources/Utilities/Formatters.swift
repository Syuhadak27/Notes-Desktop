import Foundation

/* ============================================================
   Format utilities — locale id-ID, same as Android util/Format.kt
   ============================================================ */

let DAY_MS: Int64 = 86_400_000

func uid() -> String {
    UUID().uuidString
}

private let idLocale = Locale(identifier: "id_ID")

private func dateFormatter(_ pattern: String) -> DateFormatter {
    let f = DateFormatter()
    f.locale = idLocale
    f.dateFormat = pattern
    return f
}

private func date(_ ts: Int64) -> Date {
    Date(timeIntervalSince1970: TimeInterval(ts) / 1000)
}

func fmtDate(_ ts: Int64) -> String {
    dateFormatter("dd MMM yyyy").string(from: date(ts))
}

func fmtDateLong(_ ts: Int64) -> String {
    dateFormatter("EEEE, d MMMM yyyy").string(from: date(ts))
}

func fmtTime(_ ts: Int64) -> String {
    dateFormatter("HH.mm").string(from: date(ts))
}

func fmtDateTime(_ ts: Int64) -> String {
    "\(fmtDate(ts)) · \(fmtTime(ts))"
}

func relativeTime(_ ts: Int64) -> String {
    if ts <= 0 { return "Baru saja" }
    let diff = Int64(Date().timeIntervalSince1970 * 1000) - ts
    if diff < 60_000 { return "Baru saja" }
    if diff < 3_600_000 { return "\(diff / 60_000) mnt lalu" }
    if diff < 86_400_000 { return "\(diff / 3_600_000) jam lalu" }
    let days = Int(diff / DAY_MS)
    if days == 1 { return "Kemarin" }
    if days < 7 { return "\(days) hari lalu" }
    if days < 30 { return "\(days / 7) mgg lalu" }
    return fmtDate(ts)
}

/// Compact time label for a note row.
func noteTimeLabel(_ ts: Int64) -> String {
    if ts <= 0 { return "" }
    let now = date(Int64(Date().timeIntervalSince1970 * 1000))
    let then = date(ts)
    let cal = Calendar.current
    if cal.isDate(then, inSameDayAs: now) { return fmtTime(ts) }
    if let yesterday = cal.date(byAdding: .day, value: -1, to: now),
       cal.isDate(then, inSameDayAs: yesterday) { return "Kemarin" }
    if cal.component(.year, from: then) == cal.component(.year, from: now) {
        return dateFormatter("d MMM").string(from: then)
    }
    return fmtDate(ts)
}

/// Date group label: Hari ini, Kemarin, 7 hari terakhir, …
func dateGroupLabel(_ ts: Int64?) -> String {
    guard let ts = ts, ts > 0 else { return "Lebih lama" }
    let now = Date()
    let then = date(ts)
    let days = Int((Int64(now.timeIntervalSince1970 * 1000) - ts) / DAY_MS)
    let cal = Calendar.current
    if cal.isDate(then, inSameDayAs: now) { return "Hari ini" }
    if days <= 1 { return "Kemarin" }
    if days < 7 { return "7 hari terakhir" }
    if days < 30 { return "30 hari terakhir" }
    if cal.component(.year, from: then) == cal.component(.year, from: now) {
        return dateFormatter("MMMM").string(from: then)
    }
    return dateFormatter("MMMM yyyy").string(from: then)
}

/// Days left in trash (max 30).
func trashDaysLeft(_ deletedAt: Int64?, days: Int = 30) -> Int {
    guard let deletedAt = deletedAt, deletedAt > 0 else { return days }
    let elapsed = Int((Int64(Date().timeIntervalSince1970 * 1000) - deletedAt) / DAY_MS)
    return max(0, days - elapsed)
}

func formatBytes(_ bytes: Int64) -> String {
    if bytes <= 0 { return "0 B" }
    let units = ["B", "KB", "MB", "GB", "TB"]
    var value = Double(bytes)
    var unit = 0
    while value >= 1024 && unit < units.count - 1 {
        value /= 1024
        unit += 1
    }
    let text = (value >= 10 || unit == 0)
        ? String(format: "%.0f", value) : String(format: "%.1f", value)
    return "\(text) \(units[unit])"
}

/// Audio duration → MM:SS
func formatDuration(_ seconds: Int) -> String {
    String(format: "%02d:%02d", seconds / 60, seconds % 60)
}

/* --- Colors --- */

func hexToRgb(_ hex: String) -> (Int, Int, Int) {
    let clean = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
    func fallback() -> (Int, Int, Int) { (99, 102, 241) }
    if clean.count == 6 || clean.count == 3 {
        let full = clean.count == 3 ? clean.map { "\($0)\($0)" }.joined() : clean
        guard let r = Int(full.prefix(2), radix: 16),
              let g = Int(full.dropFirst(2).prefix(2), radix: 16),
              let b = Int(full.dropFirst(4).prefix(2), radix: 16) else { return fallback() }
        return (r, g, b)
    }
    return fallback()
}

/// #rrggbb → darker by percent.
func darkenHex(_ hex: String, percent: Int = 10) -> String {
    let (r, g, b) = hexToRgb(hex)
    let f = 1 - Double(percent) / 100.0
    func c(_ v: Int) -> Int { min(255, max(0, Int(Double(v) * f))) }
    return String(format: "#%02x%02x%02x", c(r), c(g), c(b))
}

/// Text contrast on a color: light or dark.
func contrastColor(_ hex: String) -> String {
    let (r, g, b) = hexToRgb(hex)
    let lum = (0.299 * Double(r) + 0.587 * Double(g) + 0.114 * Double(b)) / 255.0
    return lum > 0.62 ? "#111827" : "#ffffff"
}

func clamp(_ value: Int, _ minV: Int, _ maxV: Int) -> Int {
    max(minV, min(maxV, value))
}

func sanitizeFilename(_ name: String, fallback: String = "catatan") -> String {
    var cleaned = name.replacingOccurrences(of: "[\\\\/:*?\"<>|]", with: "-", options: .regularExpression)
    cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    cleaned = cleaned.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    let cut = String(cleaned.prefix(80)).trimmingCharacters(in: .whitespacesAndNewlines)
    return cut.isEmpty ? fallback : cut
}

func nowMs() -> Int64 {
    Int64(Date().timeIntervalSince1970 * 1000)
}
