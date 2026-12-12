import XCTest
import GeminiLiteCore
@testable import GeminiLite

@MainActor final class AccountRestoreTests: XCTestCase {
    func testRestore() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let saved = try JSONDecoder().decode(AccountSession.self, from: Data(#"{"session_token":"test","expires_at":"2099-01-01T00:00:00Z","user":{"id":"google_test","name":"Test"}}"#.utf8))
        for _ in 0..<2 {
            let store = NativeAccountStore(defaults: defaults, read: { _ in saved }, refresh: { _,_ in throw URLError(.timedOut) })
            store.cancel()
            await store.restoration?.value
            XCTAssertEqual(store.user, saved.user)
        }
        let revoked = NativeAccountStore(defaults: defaults, read: { _ in saved }, refresh: { _,_ in throw AccountError.signedOut })
        await revoked.restoration?.value
        XCTAssertNil(revoked.user)
        let next = NativeAccountStore(defaults: defaults, read: { _ in XCTFail(); return saved })
        XCTAssertNil(next.restoration)
    }
}
