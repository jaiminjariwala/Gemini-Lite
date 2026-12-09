import XCTest
import Foundation
import GeminiLiteCore
@testable import GeminiLite

private final class FollowUpProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let status = request.url!.path.contains("fail") ? 401 : 200
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        let reply = "{\"text\":\"Updated proposal\",\"diagram\":null,\"diagrams\":[],\"weatherRequest\":null}"
        let data = try! JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": reply]]]])
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@MainActor final class CanvasFollowUpTests: XCTestCase {
    private func store(failing: Bool = false) -> WorkspaceStore {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FollowUpProtocol.self]
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("workspace.json")
        let result = WorkspaceStore(saveURL: url, restoreCredentials: false, session: URLSession(configuration: config))
        result.connection = CloudConnection(endpoint: "https://example.invalid/" + (failing ? "fail" : "success"), model: "test")
        result.sessionToken = "fake-test-token"
        result.draft = "Keep this main draft"
        result.attachments = [ChatAttachment(name: "notes.txt", text: "Unsent main attachment")]
        return result
    }
    private var selection: CanvasSelection { CanvasSelection(elementIDs: ["button"], summary: "Selected Add to bag button") }
    private func finished(_ store: WorkspaceStore) async throws {
        for _ in 0..<200 {
            if !store.isSending { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Request did not finish")
    }
    private func assertMainDraft(_ store: WorkspaceStore) {
        XCTAssertEqual(store.draft, "Keep this main draft")
        XCTAssertEqual(store.attachments.map(\.label.name), ["notes.txt"])
        XCTAssertNil(store.canvasSelection)
    }
    func testSelectionSuccessPreservesMainDraftAndAttachments() async throws {
        let store = store()
        store.askAboutCanvas(selection, prompt: "Rename to Add to cart", revision: store.canvasRevision)
        XCTAssertTrue(store.isSending)
        assertMainDraft(store)
        XCTAssertEqual(store.turns.last?.text, "Rename to Add to cart")
        XCTAssertEqual(store.turns.last?.canvasSelection, selection)
        XCTAssertTrue(store.turns.last?.attachments?.isEmpty ?? false)
        try await finished(store)
        assertMainDraft(store)
        XCTAssertNil(store.error)
        XCTAssertEqual(store.turns.last?.role, "assistant")
    }
    func testSelectionFailureNeverReplacesMainDraft() async throws {
        let store = store(failing: true)
        store.askAboutCanvas(selection, prompt: "Rename to Add to cart", revision: store.canvasRevision)
        try await finished(store)
        assertMainDraft(store)
        XCTAssertNotNil(store.error)
        XCTAssertTrue(store.turns.isEmpty)
    }
    func testSelectionCancellationPreservesDraftEditedDuringRequest() async throws {
        let store = store()
        store.canvasFlusher = { try await Task.sleep(for: .seconds(5)); return nil }
        store.askAboutCanvas(selection, prompt: "Rename to Add to cart", revision: store.canvasRevision)
        store.draft = "Edited main draft while asking"
        store.cancel()
        try await finished(store)
        XCTAssertEqual(store.draft, "Edited main draft while asking")
        XCTAssertEqual(store.attachments.map(\.label.name), ["notes.txt"])
        XCTAssertNil(store.canvasSelection)
        XCTAssertTrue(store.turns.isEmpty)
    }
    func testMainComposerFailureStillRestoresItsOwnInput() async throws {
        let store = store(failing: true)
        store.send()
        XCTAssertTrue(store.draft.isEmpty)
        XCTAssertTrue(store.attachments.isEmpty)
        try await finished(store)
        assertMainDraft(store)
    }
}
