import SwiftUI
import Combine
import GeminiLiteCore

private actor AccountVault {
    static let shared = AccountVault()
    private var revision: [String: Int] = [:]
    func begin(_ key: String) -> Int { revision[key, default: 0] += 1; return revision[key]! }
    func read(_ key: String) -> AccountSession? {
        let value = Credentials.readAccount(host: key)
        guard value != "{}", let data = value.data(using: .utf8) else { return nil }
        do { return try JSONDecoder().decode(AccountSession.self, from: data).validated() }
        catch {
            if !value.isEmpty { NSLog("Account restore rejected invalid or expired session") }
            return nil
        }
    }
    func save(_ session: AccountSession, key: String, revision expected: Int) throws -> Bool {
        guard revision[key] == expected else { return false }
        let value = String(decoding: try JSONEncoder().encode(session), as: UTF8.self)
        try Credentials.writeAccount(value, host: key)
        return true
    }
    func clear(_ key: String) throws {
        revision[key, default: 0] += 1
        // Remove the token and prevent fallback to an older shared login.
        try Credentials.writeAccount("{}", host: key)
    }
}
@MainActor final class NativeAccountStore: ObservableObject {
    @Published private(set) var user: AccountUser?
    @Published private(set) var busy = false
    @Published private(set) var status = ""
    @Published var error: String?
    @Published var showAccount = false
    private let backendAddress = UserDefaults.standard.string(forKey: "native.accountBackend") ?? "https://codex-lite-backend.onrender.com"
    private var task: Task<Void, Never>?
    private var attempt = UUID()
    private var browserURL: URL?
    private var session: AccountSession?
    var waitingInBrowser: Bool { browserURL != nil && busy }
    var displayName: String { user?.displayName ?? "Sign in" }
    private let defaults: UserDefaults
    private var signingIn = false
    private(set) var restoration: Task<Void, Never>?

    init(defaults: UserDefaults = .standard,
         read: (@MainActor (String) async -> AccountSession?)? = nil,
         refresh: @escaping (AccountBackend, String) async throws -> AccountUser = {
             try await AccountClient.profile(backend: $0, token: $1)
         }) {
        self.defaults = defaults
        guard !CommandLine.arguments.contains("--preview"),
              defaults.object(forKey: "native.accountSaved") as? Bool != false,
              let backend = try? AccountBackend(backendAddress) else { return }
        let id = attempt
        restoration = Task {
            let cached: AccountSession?
            if let read { cached = await read(backend.key) }
            else { cached = await AccountVault.shared.read(backend.key) }
            guard let cached, attempt == id,
                  let saved = try? cached.validated() else { return }
            // Local display only. Authenticated requests still require the server.
            session = saved
            user = saved.user
            do {
                let profile = try await refresh(backend, saved.sessionToken)
                guard attempt == id else { return }
                guard profile.id == saved.user.id, (try? saved.validated()) != nil else {
                    throw AccountError.signedOut
                }
                user = profile
            } catch AccountError.signedOut {
                guard attempt == id else { return }
                session = nil
                user = nil
                defaults.set(false, forKey: "native.accountSaved")
            } catch {
                // A network failure is not a revocation.
                if attempt == id, (try? saved.validated()) == nil {
                    session = nil
                    user = nil
                }
            }
        }
    }
    func signIn(_ provider: AccountProvider) {
        guard !busy, user == nil else { return }
        restoration?.cancel()
        signingIn = true
        let id = UUID(); attempt = id; busy = true; error = nil; status = "Opening \(provider.title)…"
        task = Task {
            defer { if attempt == id { busy = false; signingIn = false; browserURL = nil; status = "" } }
            do {
                let backend = try AccountBackend(backendAddress)
                let revision = await AccountVault.shared.begin(backend.key)
                let handoff = try await AccountClient.start(provider, backend: backend)
                try Task.checkCancellation()
                guard attempt == id else { return }
                let url = try handoff.browserURL(for: provider)
                guard NSWorkspace.shared.open(url) else { throw AccountError.invalidHandoff }
                browserURL = url; status = "Finish signing in with \(provider.title) in your browser."
                let deadline = Date().addingTimeInterval(600)
                while Date() < deadline {
                    try await Task.sleep(for: .milliseconds(1500))
                    try Task.checkCancellation()
                    if let result = try await AccountClient.poll(provider, handoff: handoff, backend: backend) {
                        try Task.checkCancellation()
                        guard attempt == id else { return }
                        status = "Saving your sign-in in Keychain…"
                        guard try await AccountVault.shared.save(result, key: backend.key, revision: revision) else { throw CancellationError() }
                        try Task.checkCancellation()
                        guard attempt == id else { return }
                        session = result; user = result.user
                        defaults.set(true, forKey: "native.accountSaved")
                        return
                    }
                }
                throw AccountError.timeout
            } catch is CancellationError {} catch { if attempt == id { self.error = error.localizedDescription } }
        }
    }
    func reopenBrowser() { if let browserURL { NSWorkspace.shared.open(browserURL) } }
    func cancel() {
        guard signingIn else { return }
        signingIn = false
        attempt = UUID(); task?.cancel(); task = nil; browserURL = nil; busy = false; status = ""
    }
    func signOut() {
        restoration?.cancel()
        attempt = UUID()
        cancel(); user = nil; session = nil; error = nil
        defaults.set(false, forKey: "native.accountSaved")
        guard let backend = try? AccountBackend(backendAddress) else { return }
        busy = true
        task = Task {
            defer { busy = false }
            do { try await AccountVault.shared.clear(backend.key) } catch { self.error = "Could not remove the saved session: \(error.localizedDescription)" }
        }
    }
}
