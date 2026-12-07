import Foundation

/* ============================================================
   Media storage (images/recordings) as files in
   Application Support/<scope>/media. Note HTML only keeps a
   `catatan-media:<file name>` pointer so JSON stays small.
   On backup export the pointer is turned back into a data URL,
   exactly like Android MediaStore.kt.
   ============================================================ */

final class MediaStore {

    static let shared = MediaStore()
    static let prefix = "catatan-media:"

    private let queue = DispatchQueue(label: "mynote.media")
    private var directory: URL?

    private let safeName = try! NSRegularExpression(pattern: "^[A-Za-z0-9._-]+$")

    func configure(base: URL, scopeDirName: String) {
        queue.sync {
            let dir = base.appendingPathComponent(scopeDirName.isEmpty ? "media" : scopeDirName,
                                                  isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            directory = dir
        }
    }

    private func dir() -> URL? { directory }

    /* ----------------------------------------------------------
       File access (used by sync / backup)
       ---------------------------------------------------------- */

    func listNames() -> [String] {
        queue.sync {
            guard let d = dir() else { return [] }
            let files = (try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? []
            return files.filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
                .map { $0.lastPathComponent }
        }
    }

    func fileNamed(_ name: String) -> URL? {
        guard isSafeName(name), let d = dir() else { return nil }
        let url = d.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    @discardableResult
    func saveBytes(name: String, data: Data) -> URL? {
        guard isSafeName(name), let d = dir() else { return nil }
        let url = d.appendingPathComponent(name)
        do { try data.write(to: url); return url } catch { return nil }
    }

    func clearAll() {
        queue.sync {
            guard let d = dir() else { return }
            let files = (try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? []
            for f in files { try? FileManager.default.removeItem(at: f) }
        }
    }

    /// Copy media from another scope folder (e.g. local → account on login).
    func copyAllFrom(_ sourceDirName: String) {
        queue.sync {
            guard let d = dir() else { return }
            let base = d.deletingLastPathComponent()
            let src = base.appendingPathComponent(sourceDirName, isDirectory: true)
            let files = (try? FileManager.default.contentsOfDirectory(at: src, includingPropertiesForKeys: nil)) ?? []
            for f in files where isSafeName(f.lastPathComponent) {
                if let data = try? Data(contentsOf: f) {
                    try? data.write(to: d.appendingPathComponent(f.lastPathComponent))
                }
            }
        }
    }

    /* ----------------------------------------------------------
       Data URL ↔ local pointer
       ---------------------------------------------------------- */

    /// Save a data URL, return the local pointer.
    func save(_ dataUrl: String) -> String {
        guard let comma = dataUrl.firstIndex(of: ",") else { return dataUrl }
        let meta = dataUrl[..<comma].lowercased()
        let payload = String(dataUrl[dataUrl.index(after: comma)...])
        guard let bytes = Data(base64Encoded: payload, options: [.ignoreUnknownCharacters]) else {
            return dataUrl
        }
        let ext: String
        if meta.contains("image/png") { ext = "png" }
        else if meta.contains("image/") { ext = "jpg" }
        else if meta.contains("audio/mp4") || meta.contains("audio/mpeg") { ext = "m4a" }
        else if meta.contains("audio/") { ext = "aac" }
        else { ext = "bin" }
        let name = "m-\(nowMs())-\(Int.random(in: 0..<1_000_000)).\(ext)"
        guard saveBytes(name: name, data: bytes) != nil else { return dataUrl }
        return Self.prefix + name
    }

    func fileFor(_ src: String) -> URL? {
        guard src.hasPrefix(Self.prefix) else { return nil }
        return fileNamed(String(src.dropFirst(Self.prefix.count)))
    }

    func resolve(_ src: String) -> String {
        fileFor(src)?.path ?? src
    }

    /// Local pointer → data URL (for backup).
    func toDataUrl(_ src: String) -> String? {
        guard let file = fileFor(src) else { return nil }
        let mime: String
        switch file.pathExtension.lowercased() {
        case "png": mime = "image/png"
        case "jpg", "jpeg": mime = "image/jpeg"
        case "m4a": mime = "audio/mp4"
        case "aac": mime = "audio/aac"
        default: mime = "application/octet-stream"
        }
        guard let data = try? Data(contentsOf: file) else { return nil }
        return "data:\(mime);base64,\(data.base64EncodedString())"
    }

    /// Replace every src in HTML: local → data URL (export).
    func exportContent(_ content: String) -> String {
        replaceSources(content) { src in
            src.hasPrefix(Self.prefix) ? (self.toDataUrl(src) ?? src) : src
        }
    }

    /// Replace every data URL in HTML → local file (import).
    func importContent(_ content: String) -> String {
        replaceSources(content) { src in
            (src.hasPrefix("data:image/") || src.hasPrefix("data:audio/")) ? self.save(src) : src
        }
    }

    private let srcRe = try! NSRegularExpression(pattern: "(src=[\"'])([^\"']+)([\"'])")

    private func replaceSources(_ content: String, transform: (String) -> String) -> String {
        let ns = content as NSString
        let matches = srcRe.matches(in: content, range: NSRange(location: 0, length: ns.length))
        var out = content
        for m in matches.reversed() {
            guard m.numberOfRanges == 4 else { continue }
            let full = m.range(at: 0)
            let prefix = ns.substring(with: m.range(at: 1))
            let src = ns.substring(with: m.range(at: 2))
            let suffix = ns.substring(with: m.range(at: 3))
            let replacement = prefix + transform(src) + suffix
            if let range = Range(full, in: out) {
                out.replaceSubrange(range, with: replacement)
            }
        }
        return out
    }

    /// Delete media no note/revision references any more.
    func prune(notes: [Note], revisions: [Revision] = []) {
        var used = Set<String>()
        let ref = try! NSRegularExpression(pattern: "\(NSRegularExpression.escapedPattern(for: Self.prefix))([A-Za-z0-9._-]+)")
        let contents = notes.map { $0.content } + revisions.map { $0.content }
        for html in contents {
            let ns = html as NSString
            for m in ref.matches(in: html, range: NSRange(location: 0, length: ns.length)) where m.numberOfRanges > 1 {
                used.insert(ns.substring(with: m.range(at: 1)))
            }
        }
        queue.sync {
            guard let d = dir() else { return }
            let files = (try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? []
            for f in files where !used.contains(f.lastPathComponent) {
                try? FileManager.default.removeItem(at: f)
            }
        }
    }

    private func isSafeName(_ name: String) -> Bool {
        let ns = name as NSString
        return safeName.firstMatch(in: name, range: NSRange(location: 0, length: ns.length)) != nil
    }
}
