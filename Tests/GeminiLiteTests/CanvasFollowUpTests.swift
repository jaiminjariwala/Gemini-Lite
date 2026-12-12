import XCTest
import Foundation
import GeminiLiteCore
@testable import GeminiLite

private final class FollowUpProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var requests = [URL: Int]()
    static func count(_ url: URL) -> Int { lock.withLock { requests[url, default: 0] } }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let status = request.url!.path.contains("fail") ? 401 : 200
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        let reply = "{\"text\":\"Updated proposal\",\"diagram\":null,\"diagrams\":[],\"weatherRequest\":null}"
        var content = reply
        if request.url!.path.contains("design") {
            var graph = Architecture.example; graph.title = "Revised selection"
            let url = request.url!
            let attempt = Self.lock.withLock {
                Self.requests[url, default: 0] += 1
                return Self.requests[url]!
            }
            if url.path.contains("broken") || (url.path.contains("repair") && attempt == 1) {
                graph.edges[0].target = "missing-node"
            }
            let diagram = try! JSONSerialization.jsonObject(with: JSONEncoder().encode(graph))
            let payload = try! JSONSerialization.data(withJSONObject: ["text": "Revised selection", "diagram": diagram, "diagrams": [], "weatherRequest": NSNull()])
            content = String(decoding: payload, as: UTF8.self)
        }
        let data = try! JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": content]]]])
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
    func testAreaPreviewSurvivesSendAndReloadWithoutEnteringTheModelPrompt() async throws {
        let store = store()
        var region = selection
        region.area = [10, 20, 200, 100]
        region.previewPNG = "data:image/png;base64,ZmFrZQ=="
        store.askAboutCanvas(region, prompt: "Remove this", revision: store.canvasRevision)
        try await finished(store)
        let saved = try JSONEncoder().encode(store.turns)
        let restored = try JSONDecoder().decode([ChatTurn].self, from: saved)
        let target = try XCTUnwrap(restored.last(where: { $0.role == "user" })?.canvasSelection)
        XCTAssertEqual(target, region)
        XCTAssertFalse(target.referenceText.contains("base64"))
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
    func testInvalidDiagramRetriesOnceAndOnlyAppliesValidResult() async throws {
        for route in ["repair", "broken"] {
            let store = store()
            store.graph = .example
            let url = URL(string: "https://example.invalid/design/\(route)/\(UUID())")!
            store.connection.endpoint = url.absoluteString
            store.askAboutCanvas(selection, prompt: "Add a queue", revision: store.canvasRevision)
            try await finished(store)
            XCTAssertEqual(FollowUpProtocol.count(url), 2)
            assertMainDraft(store)
            if route == "repair" {
                XCTAssertNil(store.error)
                XCTAssertEqual(store.graph.title, "Revised selection")
            } else {
                XCTAssertNotNil(store.error)
                XCTAssertEqual(store.graph, .example)
            }
        }
    }

    func testSelectionOpensRevisedViewInsteadOfLeavingOldCanvasVisible() async throws {
        let store = store()
        store.graph = .example
        store.connection.endpoint = "https://example.invalid/design"
        store.askAboutCanvas(selection, prompt: "Repair the layout", revision: store.canvasRevision)
        try await finished(store)
        for _ in 0..<100 {
            if store.graph.title == "Revised selection" { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(store.graph.title, "Revised selection")
        XCTAssertNotNil(store.activeProposalID)
        XCTAssertNotNil(store.turns.last?.diagramArtifacts.first)
        assertMainDraft(store)
    }
    func testSelectionDoesNotSwitchAwayFromCanvasChangedDuringReply() async throws {
        let store = store()
        store.graph = .example
        let originalTitle = store.graph.title
        store.connection.endpoint = "https://example.invalid/design"
        store.canvasFlusher = { store.canvasRevision += 1; return nil }
        store.askAboutCanvas(selection, prompt: "Repair the layout", revision: store.canvasRevision)
        try await finished(store)
        XCTAssertEqual(store.graph.title, originalTitle)
        XCTAssertNotNil(store.turns.last?.diagramArtifacts.first)
    }
    func testCloudSwitchStaysInCurrentComparisonAndRestoresCanvas() async throws {
        let store = store()
        func artifact(_ provider: String) throws -> DiagramArtifact {
            var graph = Architecture.example
            graph.title = provider
            let json = """
            {"provider":"\(provider)","comparisonID":"deployment","rationale":"Example choice","recommended":false}
            """
            graph.cloudVariant = try JSONDecoder().decode(CloudDiagramVariant.self, from: Data(json.utf8))
            return DiagramArtifact(diagram: graph)
        }
        let google = try artifact("gcp"), aws = try artifact("aws"), azure = try artifact("azure")
        var comparison = ChatTurn(role: "assistant", text: "Comparison")
        comparison.diagrams = [google, aws]
        var unrelated = ChatTurn(role: "assistant", text: "A different comparison with the same model-generated ID")
        unrelated.diagrams = [azure]
        store.turns = [comparison, unrelated]

        store.openDiagram(google.diagram, proposalID: google.id)
        for _ in 0..<100 where store.activeProposalID != google.id { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(store.canvasCloudVariants.map(\.id), [google.id, aws.id])
        let googleRevision = store.canvasRevision
        let savedScene = try ExcalidrawScene(json: #"{"elements":[]}"#)
        store.receiveScene(savedScene, revision: googleRevision)

        store.switchCloudVariant(to: azure.id, revision: googleRevision)
        store.switchCloudVariant(to: aws.id, revision: googleRevision - 1)
        XCTAssertEqual(store.activeProposalID, google.id)
        store.switchCloudVariant(to: aws.id, revision: googleRevision)
        for _ in 0..<100 where store.activeProposalID != aws.id { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(store.activeProposalID, aws.id)

        store.switchCloudVariant(to: google.id, revision: store.canvasRevision)
        for _ in 0..<100 where store.activeProposalID != google.id { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(store.canvasScene, savedScene)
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
