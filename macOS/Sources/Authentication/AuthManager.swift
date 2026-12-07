import Foundation
import AppKit
import AuthenticationServices
import CryptoKit
import Network
import Security
import Combine

/* ============================================================
   AuthManager — Google OAuth (PKCE, loopback) + Firebase Auth
   via REST, since the Firebase Apple SDK is not vendored.

   Mirrors Android AuthManager semantics:
   - never a gate: the app is fully usable signed out
   - uid scopes the local store and media directory
   - pendingUid survives restarts until the merge dialog is answered
   ============================================================ */

struct AccountUser: Equatable {
    var uid: String
    var email: String
    var displayName: String?
}

struct AuthConfiguration {
    var googleClientID: String = ""
    var googleClientSecret: String = ""
    var firebaseAPIKey: String = ""
    var firebaseDatabaseURL: String = "https://mynotes-30b82-default-rtdb.asia-southeast1.firebasedatabase.app"

    var isConfigured: Bool {
        !googleClientID.isEmpty && !firebaseAPIKey.isEmpty
    }

    static func load(bundle: Bundle = .main, defaults: UserDefaults = .standard) -> AuthConfiguration {
        func value(_ key: String) -> String {
            if let override = defaults.string(forKey: "config.\(key)"), !override.isEmpty { return override }
            return (bundle.object(forInfoDictionaryKey: key) as? String) ?? ""
        }
        return AuthConfiguration(
            googleClientID: value("GoogleOAuthClientID"),
            googleClientSecret: value("GoogleOAuthClientSecret"),
            firebaseAPIKey: value("FirebaseAPIKey"),
            firebaseDatabaseURL: value("FirebaseDatabaseURL").isEmpty
                ? "https://mynotes-30b82-default-rtdb.asia-southeast1.firebasedatabase.app"
                : value("FirebaseDatabaseURL")
        )
    }
}

enum AuthError: Error, LocalizedError {
    case notConfigured
    case cancelled
    /// Refresh token genuinely revoked/expired — safe to discard.
    case invalidSession
    case message(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Masuk Google belum dikonfigurasi. Isi GoogleOAuthClientID dan FirebaseAPIKey di Info.plist atau Pengaturan."
        case .cancelled:
            return "Masuk Google dibatalkan."
        case .invalidSession:
            return "Sesi akun tidak valid. Silakan masuk lagi dengan Google."
        case .message(let m):
            return m
        }
    }
}

final class AuthManager: NSObject, ObservableObject {
    @Published private(set) var user: AccountUser?
    @Published private(set) var isSigningIn = false

    /// Read-only publisher of auth changes (keeps `user` private(set)).
    var userPublisher: AnyPublisher<AccountUser?, Never> { $user.eraseToAnyPublisher() }

    private let configuration: AuthConfiguration
    private let session: URLSession
    private var webSession: ASWebAuthenticationSession?
    private var loopback: LoopbackServer?

    private enum Keys {
        static let refreshToken = "firebase-refresh-token"
        static let pendingUid = "pending_uid"
        static let email = "account-email"
        static let name = "account-name"
    }

    private let defaults: UserDefaults

    var currentUid: String? { user?.uid }
    var isSignedIn: Bool { user != nil }
    var isConfigured: Bool { configuration.isConfigured }
    var config: AuthConfiguration { configuration }

    /// uid waiting for the user's decision (merge local data or not).
    var pendingUid: String? {
        get { defaults.string(forKey: Keys.pendingUid) }
        set {
            if let value = newValue { defaults.set(value, forKey: Keys.pendingUid) }
            else { defaults.removeObject(forKey: Keys.pendingUid) }
        }
    }

    init(configuration: AuthConfiguration = .load(), defaults: UserDefaults = .standard) {
        self.configuration = configuration
        self.defaults = defaults
        self.session = URLSession.shared
        super.init()
    }

    /// Restore a previous session from the Keychain refresh token.
    @MainActor
    func restoreSession() async {
        guard let refresh = Keychain.read(account: Keys.refreshToken), !refresh.isEmpty else { return }
        do {
            let tokens = try await refreshTokens(refresh)
            Keychain.save(tokens.refreshToken, account: Keys.refreshToken)
            user = AccountUser(uid: tokens.uid,
                               email: defaults.string(forKey: Keys.email) ?? "Akun Google",
                               displayName: defaults.string(forKey: Keys.name))
        } catch AuthError.invalidSession {
            // Token really is revoked: drop it so the next launch starts clean.
            Keychain.delete(account: Keys.refreshToken)
        } catch {
            // Transient failure (offline, server error): keep the refresh token
            // so a network hiccup does not silently sign the user out forever.
        }
    }

    @MainActor
    func signIn() async throws {
        guard configuration.isConfigured else { throw AuthError.notConfigured }
        guard !isSigningIn else { throw AuthError.message("Proses masuk Google sudah berjalan") }
        guard PresentationAnchorHolder.shared.resolved != nil else {
            throw AuthError.message("Jendela aplikasi tidak tersedia")
        }
        isSigningIn = true
        defer { isSigningIn = false }

        let server = try LoopbackServer()
        loopback = server
        try server.start()
        defer {
            server.stop()
            loopback = nil
        }

        let redirectURI = "http://127.0.0.1:\(server.port)\(LoopbackServer.callbackPath)"
        let verifier = try Self.pkceVerifier()
        let challenge = Self.pkceChallenge(verifier)
        let stateValue = UUID().uuidString
        let gate = OnceGate()

        var components = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: configuration.googleClientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: "openid email profile"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: stateValue),
            URLQueryItem(name: "prompt", value: "select_account")
        ]
        guard let url = components.url else { throw AuthError.message("URL OAuth tidak valid") }

        let callback: URL = try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: "http") { callbackURL, error in
                if let error = error {
                    let ns = error as NSError
                    if ns.code == ASWebAuthenticationSessionError.canceledLogin.rawValue {
                        // With a loopback redirect, the browser can report a
                        // cancellation at the same moment it delivers the code
                        // to the local server. Give that callback a short grace
                        // period before treating the flow as cancelled.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            guard gate.claim() else { return }
                            continuation.resume(throwing: AuthError.cancelled)
                        }
                    } else {
                        guard gate.claim() else { return }
                        continuation.resume(throwing: AuthError.message(error.localizedDescription))
                    }
                    return
                }
                guard gate.claim() else { return }
                guard let callbackURL = callbackURL else {
                    continuation.resume(throwing: AuthError.cancelled)
                    return
                }
                continuation.resume(returning: callbackURL)
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.webSession = session
            server.onQuery = { url in
                guard gate.claim() else { return }
                continuation.resume(returning: url)
            }
            if !session.start(), gate.claim() {
                continuation.resume(throwing: AuthError.message("Tidak dapat membuka jendela masuk Google"))
            }
        }

        webSession = nil
        guard let comps = URLComponents(url: callback, resolvingAgainstBaseURL: false) else {
            throw AuthError.message("Callback OAuth tidak valid")
        }
        let items = comps.queryItems ?? []

        if let denied = items.first(where: { $0.name == "error" })?.value {
            if denied == "access_denied" { throw AuthError.cancelled }
            throw AuthError.message("Google menolak akses: \(denied)")
        }
        // Only accept the exact loopback redirect we registered for this attempt.
        guard comps.scheme == "http", comps.host == "127.0.0.1",
              comps.port == Int(server.port),
              comps.path == LoopbackServer.callbackPath else {
            throw AuthError.message("Callback OAuth tidak dikenali")
        }
        guard let returnedState = items.first(where: { $0.name == "state" })?.value,
              returnedState == stateValue else {
            throw AuthError.message("State OAuth tidak cocok")
        }
        guard let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty else {
            throw AuthError.message("Kode OAuth tidak diterima")
        }

        let idToken = try await exchangeGoogleCode(code: code, verifier: verifier, redirectURI: redirectURI)
        let tokens = try await signInToFirebase(googleIdToken: idToken)
        Keychain.save(tokens.refreshToken, account: Keys.refreshToken)
        defaults.set(tokens.email, forKey: Keys.email)
        user = AccountUser(uid: tokens.uid, email: tokens.email, displayName: nil)
    }

    func signOut() {
        pendingUid = nil
        Keychain.delete(account: Keys.refreshToken)
        user = nil
    }

    /// Valid Firebase ID token for Realtime Database REST calls.
    func validIDToken() async throws -> String {
        if let refresh = Keychain.read(account: Keys.refreshToken), !refresh.isEmpty {
            do {
                let tokens = try await refreshTokens(refresh)
                Keychain.save(tokens.refreshToken, account: Keys.refreshToken)
                return tokens.idToken
            } catch AuthError.invalidSession {
                Keychain.delete(account: Keys.refreshToken)
                throw AuthError.invalidSession
            }
        }
        throw AuthError.message("Belum masuk dengan Google")
    }

    /* ----------------------------------------------------------
       Network
       ---------------------------------------------------------- */

    private struct FirebaseTokens {
        var idToken: String
        var refreshToken: String
        var uid: String
        var email: String
    }

    private func exchangeGoogleCode(code: String, verifier: String, redirectURI: String) async throws -> String {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var params: [String: String] = [
            "client_id": configuration.googleClientID,
            "code": code,
            "code_verifier": verifier,
            "grant_type": "authorization_code",
            "redirect_uri": redirectURI
        ]
        if !configuration.googleClientSecret.isEmpty {
            params["client_secret"] = configuration.googleClientSecret
        }
        request.httpBody = Self.formEncode(params).data(using: .utf8)

        let (data, response) = try await session.data(for: request)
        try Self.ensureSuccess(response, data, fallback: "Gagal menukar kode Google")
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let idToken = obj["id_token"] as? String else {
            throw AuthError.message("Google tidak mengembalikan ID token")
        }
        return idToken
    }

    private func signInToFirebase(googleIdToken: String) async throws -> FirebaseTokens {
        let url = URL(string: "https://identitytoolkit.googleapis.com/v1/accounts:signInWithIdp?key=\(configuration.firebaseAPIKey)")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let postBody = "id_token=\(googleIdToken)&providerId=google.com"
        let payload: [String: Any] = [
            "postBody": postBody,
            "requestUri": "http://localhost",
            "returnIdpCredential": true,
            "returnSecureToken": true
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await session.data(for: request)
        try Self.ensureSuccess(response, data, fallback: "Gagal masuk ke Firebase")
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let idToken = obj["idToken"] as? String,
              let refresh = obj["refreshToken"] as? String,
              let uid = obj["localId"] as? String else {
            throw AuthError.message("Respons Firebase tidak valid")
        }
        return FirebaseTokens(idToken: idToken, refreshToken: refresh, uid: uid,
                              email: (obj["email"] as? String) ?? "Akun Google")
    }

    private func refreshTokens(_ refreshToken: String) async throws -> FirebaseTokens {
        let url = URL(string: "https://securetoken.googleapis.com/v1/token?key=\(configuration.firebaseAPIKey)")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = "grant_type=refresh_token&refresh_token=\(Self.percentEscape(refreshToken))"
            .data(using: .utf8)

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode == 400,
           let body = String(data: data, encoding: .utf8),
           body.contains("invalid_grant") || body.contains("INVALID_REFRESH_TOKEN") ||
            body.contains("TOKEN_EXPIRED") {
            throw AuthError.invalidSession
        }
        try Self.ensureSuccess(response, data, fallback: "Sesi akun kedaluwarsa")
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let idToken = obj["id_token"] as? String,
              let newRefresh = obj["refresh_token"] as? String,
              let uid = obj["user_id"] as? String else {
            throw AuthError.message("Gagal memperbarui sesi akun")
        }
        return FirebaseTokens(idToken: idToken, refreshToken: newRefresh, uid: uid,
                              email: defaults.string(forKey: Keys.email) ?? "Akun Google")
    }

    /* ----------------------------------------------------------
       Helpers
       ---------------------------------------------------------- */

    private static func ensureSuccess(_ response: URLResponse, _ data: Data, fallback: String) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200..<300).contains(http.statusCode) else {
            var message = fallback
            if let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                if let err = obj["error"] as? [String: Any], let detail = err["message"] as? String {
                    message = "\(fallback): \(detail)"
                } else if let desc = obj["error_description"] as? String {
                    message = "\(fallback): \(desc)"
                }
            }
            throw AuthError.message(message)
        }
    }

    private static func formEncode(_ params: [String: String]) -> String {
        params.map { key, value in
            "\(percentEscape(key))=\(percentEscape(value))"
        }.joined(separator: "&")
    }

    private static func percentEscape(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private static func pkceVerifier() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            throw AuthError.message("Gagal membuat kunci PKCE")
        }
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func pkceChallenge(_ verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

extension AuthManager: ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        // signIn() verifies an anchor exists before starting, and the session
        // calls this on the main thread; WindowAccessor keeps the holder set.
        PresentationAnchorHolder.shared.resolved ?? NSWindow()
    }
}

/// Resumes a continuation exactly once.
final class OnceGate {
    private let lock = NSLock()
    private var used = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if used { return false }
        used = true
        return true
    }
}

/* ============================================================
   Loopback HTTP server for the OAuth redirect
   ============================================================ */

final class LoopbackServer {
    static let callbackPath = "/oauth2callback"

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "mynote.oauth.loopback")
    private(set) var port: UInt16 = 0
    var onQuery: ((URL) -> Void)?

    init() throws {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        // Bind to the loopback interface only: never expose the OAuth code
        // listener to the local network.
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)
        let listener = try NWListener(using: parameters)
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection)
        }
    }

    func start() throws {
        let semaphore = DispatchSemaphore(value: 0)
        let lock = NSLock()
        var startError: Error?
        listener?.stateUpdateHandler = { state in
            switch state {
            case .ready:
                semaphore.signal()
            case .failed(let error):
                lock.lock()
                startError = error
                lock.unlock()
                semaphore.signal()
            default:
                break
            }
        }
        listener?.start(queue: queue)
        _ = semaphore.wait(timeout: .now() + 10)
        lock.lock()
        let failure = startError
        lock.unlock()
        if let failure = failure { throw failure }
        port = listener?.port?.rawValue ?? 0
        guard port != 0 else { throw AuthError.message("Tidak dapat membuka port OAuth") }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, _, _ in
            guard let self = self, let data = data,
                  let request = String(data: data, encoding: .utf8),
                  let firstLine = request.components(separatedBy: "\r\n").first
            else {
                connection.cancel()
                return
            }
            let parts = firstLine.components(separatedBy: " ")
            guard parts.count >= 2, parts[0] == "GET" else {
                Self.respond(connection, status: "400 Bad Request", body: "Permintaan tidak valid")
                return
            }
            let target = parts[1]
            guard target == Self.callbackPath || target.hasPrefix(Self.callbackPath + "?") else {
                Self.respond(connection, status: "404 Not Found", body: "Halaman tidak ditemukan")
                return
            }
            guard let url = URL(string: "http://127.0.0.1:\(self.port)\(target)") else {
                connection.cancel()
                return
            }
            Self.respond(
                connection,
                status: "200 OK",
                body: "<html><body style=\"font-family:-apple-system;padding:40px\"><h2>Masuk berhasil</h2><p>Kembali ke aplikasi MyNote…</p></body></html>"
            )
            self.onQuery?(url)
        }
    }

    private static func respond(_ connection: NWConnection, status: String, body: String) {
        let response = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
        connection.send(content: response.data(using: .utf8), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}
