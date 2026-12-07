import SwiftUI
import Combine
import GeminiLiteCore

private actor AccountVault {
    static let shared = AccountVault()
    private var revision: [String: Int] = [:]
    private let service = "dev.codexlite.native.account"
    func begin(_ key: String) -> Int { revision[key, default: 0] += 1; return revision[key]! }
    func read(_ key: String, interactive: Bool) -> AccountSession? {
        let value = Credentials.read(host: key, allowInteraction: interactive, service: service)
        guard let data = value.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(AccountSession.self, from: data).validated()
    }
    func save(_ session: AccountSession, key: String, revision expected: Int) throws -> Bool {
        guard revision[key] == expected else { return false }
        let value = String(decoding: try JSONEncoder().encode(session), as: UTF8.self)
        try Credentials.write(value, host: key, service: service)
        return true
    }
    func invalidate(_ key: String, revision expected: Int) {
        guard revision[key] == expected else { return }
        revision[key, default: 0] += 1
        try? Credentials.write("", host: key, service: service)
    }
    func clear(_ key: String) throws {
        revision[key, default: 0] += 1
        try Credentials.write("", host: key, service: service)
    }
}
@MainActor final class NativeAccountStore: ObservableObject {
    @Published private(set) var user: AccountUser?
    @Published private(set) var busy = false
    @Published private(set) var status = ""
    @Published var error: String?
    @Published var showAccount = false
    @Published private(set) var backendAddress = UserDefaults.standard.string(forKey: "native.accountBackend") ?? "https://codex-lite-backend.onrender.com"
    private var task: Task<Void, Never>?
    private var attempt = UUID()
    private var browserURL: URL?
    private var session: AccountSession?
    var waitingInBrowser: Bool { browserURL != nil && busy }
    var displayName: String { user?.displayName ?? "Sign in" }
    init() {
        if UserDefaults.standard.bool(forKey: "native.accountSaved") {
            restoreSavedSignIn(interactive: false)
        }
    }
    func restoreSavedSignIn(interactive: Bool = true) {
        guard !busy else { return }
        let id = UUID(); attempt = id; error = nil; busy = true; status = "Loading saved sign-in…"
        task = Task {
            defer { if attempt == id { busy = false; status = "" } }
            do {
                let backend = try AccountBackend(backendAddress)
                guard let saved = await AccountVault.shared.read(backend.key, interactive: interactive) else { throw AccountError.invalidSession }
                try Task.checkCancellation()
                let profile = try await AccountClient.profile(backend: backend, token: saved.sessionToken)
                try Task.checkCancellation()
                guard attempt == id else { return }
                session = saved; user = profile
            } catch is CancellationError {} catch { if attempt == id && interactive { self.error = error.localizedDescription } }
        }
    }
    func signIn(_ provider: AccountProvider) {
        guard !busy else { return }
        let id = UUID(); attempt = id; busy = true; error = nil; status = "Opening \(provider.title)…"
        task = Task {
            var activeBackend: AccountBackend?
            var activeRevision: Int?
            defer { if attempt == id { busy = false; browserURL = nil; status = "" } }
            do {
                let backend = try AccountBackend(backendAddress)
                let revision = await AccountVault.shared.begin(backend.key)
                activeBackend = backend; activeRevision = revision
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
                        UserDefaults.standard.set(true, forKey: "native.accountSaved")
                        return
                    }
                }
                throw AccountError.timeout
            } catch is CancellationError {} catch { if attempt == id { self.error = error.localizedDescription } }
            if Task.isCancelled, let backend = activeBackend, let revision = activeRevision {
                await AccountVault.shared.invalidate(backend.key, revision: revision)
            }
        }
    }
    func reopenBrowser() { if let browserURL { NSWorkspace.shared.open(browserURL) } }
    func cancel() {
        attempt = UUID(); task?.cancel(); task = nil; browserURL = nil; busy = false; status = ""
    }
    func signOut() {
        cancel(); user = nil; session = nil; error = nil
        UserDefaults.standard.set(false, forKey: "native.accountSaved")
        guard let backend = try? AccountBackend(backendAddress) else { return }
        busy = true
        task = Task {
            defer { busy = false }
            do { try await AccountVault.shared.clear(backend.key) } catch { self.error = "Could not remove the saved session: \(error.localizedDescription)" }
        }
    }
    func setBackend(_ address: String) {
        guard !busy, user == nil else { return }
        do {
            let backend = try AccountBackend(address)
            backendAddress = backend.key; UserDefaults.standard.set(backendAddress, forKey: "native.accountBackend"); error = nil
        } catch { self.error = error.localizedDescription }
    }
}
