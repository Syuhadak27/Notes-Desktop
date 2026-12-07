import Foundation
import Combine

/* ============================================================
   SyncManager — Firebase Realtime Database over its REST API.
   Same data contract as Android SyncManager.kt:

     /users/{uid}/notes/{id}       -> Note JSON as a string
     /users/{uid}/categories/{id}  -> Category JSON as a string
     /users/{uid}/revisions/{id}   -> Revision JSON as a string
     /users/{uid}/settings        -> AppSettings JSON as a string

   Conflicts are resolved per item: newest updatedAt/createdAt wins,
   remote wins ties. Tombstones delete cloud keys. No media sync
   (same as Android). Rules keep each uid isolated.
   ============================================================ */

/// Pure merge logic, testable without the network.
enum SyncMerge {

    static func dropTombstoned<T>(_ map: [String: T], tombstones: [Tombstone], kind: String) -> [String: T] {
        guard !tombstones.isEmpty else { return map }
        let dead = Set(tombstones.filter { $0.kind == kind }.map { $0.id })
        return map.filter { !dead.contains($0.key) }
    }

    static func mergeById<T>(local: [T], remote: [T],
                             id: (T) -> String, time: (T) -> Int64) -> [T] {
        var order: [String] = []
        var values: [String: T] = [:]
        for item in remote {
            let key = id(item)
            if values[key] == nil { order.append(key) }
            values[key] = item
        }
        for item in local {
            let key = id(item)
            if let existing = values[key] {
                // Remote wins on equal timestamps so both devices converge.
                if time(item) > time(existing) { values[key] = item }
            } else {
                order.append(key)
                values[key] = item
            }
        }
        return order.compactMap { values[$0] }
    }

    static func mergeSettings(local: AppSettings, remote: AppSettings?) -> AppSettings {
        guard let remote = remote else { return local }
        return remote.settingsUpdatedAt > local.settingsUpdatedAt ? remote : local
    }
}

final class SyncManager: ObservableObject {
    enum SyncState: Equatable {
        case idle
        case syncing
        case success(Int64)
        case error(String)
    }

    @Published private(set) var state: SyncState = .idle

    private let repo: Repository
    private let auth: AuthManager
    private let session: URLSession
    private let defaults: UserDefaults
    private var running = false

    var databaseURL: URL

    var autoSync: Bool {
        get { defaults.object(forKey: "auto_sync") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "auto_sync") }
    }

    init(repo: Repository, auth: AuthManager, databaseURL: URL,
         session: URLSession = .shared, defaults: UserDefaults = .standard) {
        self.repo = repo
        self.auth = auth
        self.databaseURL = databaseURL
        self.session = session
        self.defaults = defaults
    }

    func stop() { state = .idle }

    /* ----------------------------------------------------------
       Sync
       ---------------------------------------------------------- */

    /// Pull cloud data, merge with local, push newer items.
    @MainActor
    func syncNow() async -> Result<Void, Error> {
        guard let uid = auth.currentUid else {
            return .failure(AuthError.message("Belum masuk dengan Google"))
        }
        if running { return .success(()) }
        running = true
        defer { running = false }
        state = .syncing
        do {
            try await syncData(uid)
            state = .success(nowMs())
            return .success(())
        } catch {
            state = .error(error.localizedDescription)
            return .failure(error)
        }
    }

    /// Delete this account's cloud copy.
    @MainActor
    func deleteRemoteData() async -> Result<Void, Error> {
        guard let uid = auth.currentUid else {
            return .failure(AuthError.message("Belum masuk dengan Google"))
        }
        do {
            let token = try await auth.validIDToken()
            _ = try await request(method: "DELETE", path: "/users/\(uid)", token: token)
            state = .idle
            return .success(())
        } catch {
            state = .error(error.localizedDescription)
            return .failure(error)
        }
    }

    @MainActor
    private func syncData(_ uid: String) async throws {
        let token = try await auth.validIDToken()
        let raw = try await request(method: "GET", path: "/users/\(uid)", token: token)
        let snapshot = (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any] ?? [:]

        let local = repo.store
        let tombstones = local.tombstones

        let remoteNotes = SyncMerge.dropTombstoned(
            decodeChildren(snapshot["notes"], as: Note.self), tombstones: tombstones, kind: "note")
        let remoteCategories = SyncMerge.dropTombstoned(
            decodeChildren(snapshot["categories"], as: Category.self), tombstones: tombstones, kind: "category")
        let remoteRevisions = SyncMerge.dropTombstoned(
            decodeChildren(snapshot["revisions"], as: Revision.self), tombstones: tombstones, kind: "revision")

        var remoteSettings: AppSettings?
        if let settingsRaw = snapshot["settings"] as? String,
           let data = settingsRaw.data(using: .utf8) {
            remoteSettings = try? repo.jsonDecoder.decode(AppSettings.self, from: data)
        }

        let mergedNotes = SyncMerge.mergeById(local: local.notes, remote: Array(remoteNotes.values),
                                             id: { $0.id }, time: { $0.updatedAt })
        let mergedCategories = SyncMerge.mergeById(local: local.categories, remote: Array(remoteCategories.values),
                                                  id: { $0.id }, time: { $0.updatedAt })
        let mergedRevisions = SyncMerge.mergeById(local: local.revisions, remote: Array(remoteRevisions.values),
                                                 id: { $0.id }, time: { $0.createdAt })
        let mergedSettings = SyncMerge.mergeSettings(local: local.settings, remote: remoteSettings)

        let merged = Store(notes: mergedNotes, categories: mergedCategories,
                           revisions: mergedRevisions, settings: mergedSettings,
                           tombstones: tombstones)
        if merged != local { repo.replaceAll(merged) }

        // Push only items that differ from the cloud (local wins or missing).
        var updates: [String: Any] = [:]
        for item in mergedNotes where remoteNotes[item.id] != item {
            if let json = encode(item) { updates["notes/\(item.id)"] = json }
        }
        for item in mergedCategories where remoteCategories[item.id] != item {
            if let json = encode(item) { updates["categories/\(item.id)"] = json }
        }
        for item in mergedRevisions where remoteRevisions[item.id] != item {
            if let json = encode(item) { updates["revisions/\(item.id)"] = json }
        }
        if remoteSettings != mergedSettings, let json = encode(mergedSettings) {
            updates["settings"] = json
        }
        for t in tombstones {
            let root: String
            switch t.kind {
            case "note": root = "notes"
            case "category": root = "categories"
            case "revision": root = "revisions"
            default: continue
            }
            updates["\(root)/\(t.id)"] = NSNull()
        }

        if !updates.isEmpty {
            let body = try JSONSerialization.data(withJSONObject: updates)
            _ = try await request(method: "PATCH", path: "/users/\(uid)", token: token, body: body)
        }
        if !tombstones.isEmpty { repo.clearTombstones(tombstones) }
    }

    /* ----------------------------------------------------------
       Helpers
       ---------------------------------------------------------- */

    private func decodeChildren<T: Decodable>(_ raw: Any?, as type: T.Type) -> [String: T] {
        var out: [String: T] = [:]
        guard let dict = raw as? [String: Any] else { return out }
        for (key, value) in dict {
            guard let text = value as? String, let data = text.data(using: .utf8),
                  let item = try? repo.jsonDecoder.decode(T.self, from: data) else { continue }
            out[key] = item
        }
        return out
    }

    private func encode<T: Encodable>(_ item: T) -> String? {
        guard let data = try? repo.jsonEncoder.encode(item) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func request(method: String, path: String, token: String, body: Data? = nil) async throws -> Data {
        guard var components = URLComponents(url: databaseURL, resolvingAgainstBaseURL: false) else {
            throw AuthError.message("URL database tidak valid")
        }
        var basePath = components.path
        if basePath.hasSuffix("/") { basePath.removeLast() }
        components.path = basePath + path + ".json"
        components.queryItems = [URLQueryItem(name: "auth", value: token)]
        guard let url = components.url else {
            throw AuthError.message("URL database tidak valid")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            let message = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw AuthError.message("Database: \(message)")
        }
        return data
    }
}
