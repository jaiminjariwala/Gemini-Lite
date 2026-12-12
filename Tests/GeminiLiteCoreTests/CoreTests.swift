import XCTest
@testable import GeminiLiteCore

final class ArchitectureTests: XCTestCase {
    func testCanvasRegion() throws {
        var selection = CanvasSelection(elementIDs: [], summary: "Empty canvas area")
        XCTAssertThrowsError(try selection.validated())
        selection.area = [-10, 20, 100, 200]
        let decoded = try JSONDecoder().decode(CanvasSelection.self, from: JSONEncoder().encode(selection))
        XCTAssertTrue(try decoded.validated().referenceText.contains("[-10, 20, 100, 200]"))
        selection.area = [10, 20, 0, 50]
        XCTAssertThrowsError(try selection.validated())
    }

    func testExampleAndRoundTrip() throws {
        let graph = try Architecture.example.validated()
        XCTAssertEqual(try JSONDecoder().decode(Architecture.self, from: JSONEncoder().encode(graph)), graph)
    }
    func testRejectsInvalidConnectionsAndDuplicateIDs() {
        var graph = Architecture.example
        graph.edges.append(.init(source: "client", target: "missing"))
        XCTAssertThrowsError(try graph.validated())
        graph = .example; graph.nodes.append(graph.nodes[0])
        XCTAssertThrowsError(try graph.validated())
        graph = .example; graph.nodes[0].x = .infinity
        XCTAssertThrowsError(try graph.validated())
    }
    func testDeletingServiceRemovesConnectedEdges() {
        var graph = Architecture.example
        graph.removeNode("compute")
        XCTAssertFalse(graph.nodes.contains { $0.id == "compute" })
        XCTAssertFalse(graph.edges.contains { $0.source == "compute" || $0.target == "compute" })
        XCTAssertNoThrow(try graph.validated())
    }
    func testDiagramAnnotationsAndOlderSavedGraphs() throws {
        let old = try JSONDecoder().decode(Architecture.self, from: Data(#"{"title":"Old graph","nodes":[],"edges":[]}"#.utf8))
        XCTAssertNil(old.constraints); XCTAssertNil(old.notes)
        var graph = Architecture.example
        graph.constraints = ["MVP web app"]
        graph.notes = [try JSONDecoder().decode(DiagramNote.self, from: Data(#"{"nodeID":"client","text":"Clarify the supported platforms"}"#.utf8))]
        XCTAssertEqual(try JSONDecoder().decode(Architecture.self, from: JSONEncoder().encode(graph)), graph)
        XCTAssertNoThrow(try graph.validated())
        let validNotes = graph.notes
        graph.notes = [try JSONDecoder().decode(DiagramNote.self, from: Data(#"{"nodeID":"missing","text":"Unknown component"}"#.utf8))]
        XCTAssertThrowsError(try graph.validated())
        graph.notes = validNotes; graph.removeNode("client")
        XCTAssertTrue(graph.notes?.isEmpty == true); XCTAssertNoThrow(try graph.validated())
    }
    func testGroupHierarchyAndShapes() throws {
        var graph = Architecture.example
        graph.groups = [.init(id: "app", title: "Application", color: "green"), .init(id: "module", title: "Upload module", parentID: "app", color: "yellow")]
        graph.nodes[0].parentID = "module"; graph.nodes[0].shape = "ellipse"; graph.nodes[0].color = "purple"
        XCTAssertNoThrow(try graph.validated())
        XCTAssertEqual(try JSONDecoder().decode(Architecture.self, from: JSONEncoder().encode(graph)), graph)
        graph.groups![0].parentID = "module"
        XCTAssertThrowsError(try graph.validated())
        graph.groups![0].parentID = nil; graph.nodes[0].parentID = "missing"
        XCTAssertThrowsError(try graph.validated())
        graph.nodes[0].parentID = "module"; graph.nodes[0].shape = "script"
        XCTAssertThrowsError(try graph.validated())
        graph.nodes[0].shape = "rectangle"; graph.groups![0].id = graph.nodes[0].id
        XCTAssertThrowsError(try graph.validated())
    }
    func testFlowValidationAndPersistence() throws {
        var graph = Architecture.example
        graph.flows = [.init(id: "upload", title: "Upload a file", steps: [.init(edgeID: graph.edges[0].id, explanation: "The client asks the API to upload a file.")])]
        XCTAssertNoThrow(try graph.validated())
        XCTAssertEqual(try JSONDecoder().decode(Architecture.self, from: JSONEncoder().encode(graph)), graph)
        graph.flows![0].steps[0].edgeID = "missing"
        XCTAssertThrowsError(try graph.validated())
        graph.flows![0].steps[0].edgeID = graph.edges[0].id
        graph.removeNode("client")
        XCTAssertTrue(graph.flows!.isEmpty)
        XCTAssertNoThrow(try graph.validated())
        let old = try JSONDecoder().decode(Architecture.self, from: Data(#"{"title":"Old","nodes":[],"edges":[]}"#.utf8))
        XCTAssertNil(old.flows)
    }
    func testReplyValidation() throws {
        let reply = try ModelReply.decode("```json\n{\"text\":\"Hello\",\"diagram\":null}\n```")
        XCTAssertEqual(reply.text, "Hello")
        XCTAssertEqual(try ModelReply.decode("Hello! How can I help?").text, "Hello! How can I help?")
        XCTAssertThrowsError(try ModelReply.decode("{broken JSON"))
        XCTAssertThrowsError(try ModelReply.decode("{\"text\":\"\",\"diagram\":null}"))
        XCTAssertThrowsError(try ModelReply.decode("{\"text\":\"Plan\",\"diagram\":{\"title\":\"Bad\",\"nodes\":[],\"edges\":[{\"id\":\"a\",\"source\":\"x\",\"target\":\"y\",\"label\":\"\"}]}}"))
    }
    func testRequestIncludesEditedCanvasAndSelectedContext() throws {
        var graph = Architecture.example
        graph.nodes[2].service = "AWS Lambda"
        let request = try CloudClient.request(connection: .init(), token: "test-token", turns: [.init(role: "user", text: "Is this flow okay?")], context: "FILE: api.ts\nexample", diagram: graph)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
        let format = try XCTUnwrap(json["response_format"] as? [String: Any])
        XCTAssertEqual(format["type"] as? String, "json_schema")
        let schema = try XCTUnwrap(format["json_schema"] as? [String: Any])
        XCTAssertEqual(schema["name"] as? String, "visual_reply")
        let messages = try XCTUnwrap(json["messages"] as? [[String: String]])
        XCTAssertTrue(messages[1]["content"]!.contains("AWS Lambda"))
        XCTAssertTrue(messages[1]["content"]!.contains("FILE: api.ts"))
        XCTAssertEqual(messages[1]["role"], "user")
        XCTAssertEqual(messages.last?["content"], "Is this flow okay?")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-token")
        XCTAssertFalse(messages[0]["content"]!.contains("FILE: api.ts"))
    }
    func testEndpointValidation() {
        for address in ["http://example.com/v1", "file:///etc/passwd", "https://user:password@example.com/v1", "https://example.com/v1?key=secret"] {
            XCTAssertThrowsError(try CloudConnection(endpoint: address, model: "model").url())
        }
        XCTAssertNoThrow(try CloudConnection(endpoint: "http://127.0.0.1:8787/v1/chat/completions", model: "managed").url())
        XCTAssertThrowsError(try CloudClient.request(connection: .init(), token: "", turns: [], context: "", diagram: .init()))
    }
}
final class ProjectImportTests: XCTestCase {
    func testExcludesSecretsGeneratedFilesAndSymlinks() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let outside = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".swift")
        try fm.createDirectory(at: root.appendingPathComponent("node_modules"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root); try? fm.removeItem(at: outside) }
        let contents = ["app.swift": "print(\"Hello\")", ".env": "TOKEN=secret", "credentials.json": "secret", "node_modules/dependency.ts": "third party", "private.pem": "private", "key.swift": "-----BEGIN RSA PRIVATE KEY-----", "large.ts": String(repeating: "x", count: 25_000)]
        for (name, content) in contents { try content.write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8) }
        try "outside source".write(to: outside, atomically: true, encoding: .utf8)
        try fm.createSymbolicLink(at: root.appendingPathComponent("linked.swift"), withDestinationURL: outside)
        let snapshot = try ProjectImporter.scan(root)
        XCTAssertEqual(snapshot.files.map(\.path), ["app.swift"])
        XCTAssertEqual(snapshot.context(selected: []), "")
        XCTAssertTrue(snapshot.context(selected: ["app.swift"]).contains("Hello"))
    }
    func testRespectsGitIgnoreIncludingNestedRules() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let git = Process(); git.executableURL = URL(fileURLWithPath: "/usr/bin/git"); git.arguments = ["init", "-q", root.path]; try git.run(); git.waitUntilExit()
        try "ignored.ts\n".write(to: root.appendingPathComponent(".gitignore"), atomically: true, encoding: .utf8)
        try "secret value".write(to: root.appendingPathComponent("ignored.ts"), atomically: true, encoding: .utf8)
        try "safe source".write(to: root.appendingPathComponent("safe.ts"), atomically: true, encoding: .utf8)
        XCTAssertEqual(try ProjectImporter.scan(root).files.map(\.path), ["safe.ts"])
    }
}
final class CloudTransportTests: XCTestCase {
    func testMultipartAndIncompleteReplies() async throws {
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: config)
        let reply = try await CloudClient.complete(connection: .init(endpoint: "https://example.invalid/multipart", model: "test"), token: "test", turns: [], context: "", diagram: .init(), session: session)
        XCTAssertEqual(reply.text, "Hello from Gemini")
        for (path, expected) in [("empty", "empty reply"), ("truncated", "cut off")] {
            do {
                _ = try await CloudClient.complete(connection: .init(endpoint: "https://example.invalid/" + path, model: "test"), token: "test", turns: [], context: "", diagram: .init(), session: session)
                XCTFail("Expected a useful error")
            } catch { XCTAssertTrue(error.localizedDescription.contains(expected)) }
        }
    }
    func testCloudEnvelopeAndProviderFailure() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: config)
        let reply = try await CloudClient.complete(connection: .init(endpoint: "https://example.invalid/success", model: "test"), token: "test", turns: [], context: "", diagram: .init(), session: session)
        XCTAssertEqual(reply.text, "Architecture reviewed")
        do {
            _ = try await CloudClient.complete(connection: .init(endpoint: "https://example.invalid/failure", model: "test"), token: "test", turns: [], context: "", diagram: .init(), session: session)
            XCTFail("Expected provider failure")
        } catch { XCTAssertTrue(error.localizedDescription.contains("401")) }
    }
}
final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let path = request.url!.path
        if ["/multipart", "/empty", "/truncated"].contains(path) {
            let content: Any = path == "/multipart" ? [["type": "text", "text": "Hello from Gemini"]] : ""
            let body: [String: Any] = ["choices": [["finish_reason": path == "/truncated" ? "length" : "stop", "message": ["content": content]]]]
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: body)); client?.urlProtocolDidFinishLoading(self)
            return
        }
        let success = request.url?.path == "/success"
        let content = "{\"choices\":[{\"message\":{\"content\":\"{\\\"text\\\":\\\"Architecture reviewed\\\",\\\"diagram\\\":null}\"}}]}"
        let response = HTTPURLResponse(url: request.url!, statusCode: success ? 200 : 401, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(content.utf8)); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class ExcalidrawContextTests: XCTestCase {
    func testEditedLabelsAndBindingsReachModelWithoutEmbeddedImages() throws {
        let source = #"{"type":"excalidraw","elements":[{"id":"service","type":"text","text":"AWS Lambda","x":10,"y":20},{"id":"arrow","type":"arrow","startBinding":{"elementId":"service"},"endBinding":{"elementId":"database"}},{"id":"removed","type":"text","text":"Old EC2","isDeleted":true}],"files":{"image":{"dataURL":"private-image-bytes"}}}"#
        let scene = try ExcalidrawScene(json: source)
        XCTAssertTrue(scene.modelContext.contains("AWS Lambda"))
        XCTAssertTrue(scene.modelContext.contains("startBinding"))
        XCTAssertFalse(scene.modelContext.contains("private-image-bytes"))
        XCTAssertFalse(scene.modelContext.contains("Old EC2"))
        let request = try CloudClient.request(connection: .init(), token: "test", turns: [.init(role: "user", text: "Review my changes")], context: "", diagram: .example, canvasScene: scene.modelContext)
        let body = String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self)
        XCTAssertTrue(body.contains("CURRENT EXCALIDRAW SCENE"))
        XCTAssertTrue(body.contains("AWS Lambda"))
    }
    func testRejectsMalformedExcalidrawAndIgnoresInvalidThumbnail() throws {
        XCTAssertThrowsError(try ExcalidrawScene(json: "not json"))
        XCTAssertThrowsError(try ExcalidrawScene(json: "{}"))
        let scene = try ExcalidrawScene(json: #"{"elements":[]}"#, previewPNG: "https://external.example/image.png")
        XCTAssertNil(scene.previewPNG)
        XCTAssertEqual(try JSONDecoder().decode(ExcalidrawScene.self, from: JSONEncoder().encode(scene)), scene)
    }
}

final class AttachmentTests: XCTestCase {
    func testMultimodalPayloadIsAttachedToCurrentUserTurn() throws {
        let files: [ChatAttachment] = [.init(name: "brief.pdf", text: "A publishing workflow"), .init(name: "screen.png", imageData: Data([1, 2, 3]), mimeType: "image/png")]
        let request = try CloudClient.request(connection: .init(), token: "test", turns: [.init(role: "user", text: "Explain these")], context: "", diagram: .init(), attachments: files)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
        let messages = try XCTUnwrap(json["messages"] as? [[String: Any]])
        let parts = try XCTUnwrap(messages.last?["content"] as? [[String: Any]])
        XCTAssertEqual(messages.last?["role"] as? String, "user")
        XCTAssertTrue(parts.contains { ($0["text"] as? String)?.contains("A publishing workflow") == true })
        let image = try XCTUnwrap(parts.first { $0["type"] as? String == "image_url" }?["image_url"] as? [String: String])
        XCTAssertEqual(image["url"], "data:image/png;base64,AQID")
        XCTAssertFalse((messages.first?["content"] as? String ?? "").contains("A publishing workflow"))
    }
    func testAttachmentLimitsAndStableContentIdentity() {
        XCTAssertEqual(ChatAttachment(name: "a.txt", text: "same").id, ChatAttachment(name: "b.txt", text: "same").id)
        XCTAssertThrowsError(try ChatAttachment.validate(Array(repeating: ChatAttachment(name: "a", text: "a"), count: 7)))
        XCTAssertThrowsError(try ChatAttachment.validate([.init(name: "large", text: String(repeating: "x", count: 40_001))]))
        XCTAssertThrowsError(try ChatAttachment.validate([.init(name: "bad", imageData: Data([1]), mimeType: "application/octet-stream")]))
    }
    func testSavedTurnKeepsLabelsWithoutFileContents() throws {
        var turn = ChatTurn(role: "user", text: "Review this")
        turn.attachments = [ChatAttachment(name: "notes.txt", text: "private attachment contents").label]
        let saved = try JSONEncoder().encode(turn)
        XCTAssertFalse(String(decoding: saved, as: UTF8.self).contains("private attachment contents"))
        XCTAssertEqual(try JSONDecoder().decode(ChatTurn.self, from: saved).attachments?.first?.name, "notes.txt")
        let old = Data(#"{"id":"00000000-0000-0000-0000-000000000001","role":"user","text":"Existing chat"}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(ChatTurn.self, from: old).attachments)
    }
}

final class MultipleDiagramTests: XCTestCase {
    func testMultipleViewsAndIndependentSavedScenes() throws {
        var user = Architecture.example; user.title = "User flow"
        var admin = Architecture.example; admin.title = "Admin flow"
        var reply = ModelReply(text: "Two views", diagram: nil); reply.diagrams = [user, admin]
        let decoded = try ModelReply.decode(String(decoding: JSONEncoder().encode(reply), as: UTF8.self))
        XCTAssertEqual(decoded.allDiagrams.map(\.title), ["User flow", "Admin flow"])
        var turn = ChatTurn(role: "assistant", text: decoded.text)
        turn.diagrams = decoded.allDiagrams.map { DiagramArtifact(diagram: $0) }
        turn.diagrams![0].scene = try ExcalidrawScene(json: #"{"elements":[],"renderVersion":10,"label":"edited user"}"#)
        turn.diagrams![1].scene = try ExcalidrawScene(json: #"{"elements":[],"renderVersion":10,"label":"edited admin"}"#)
        let saved = try JSONDecoder().decode(ChatTurn.self, from: JSONEncoder().encode(turn))
        XCTAssertNotEqual(saved.diagramArtifacts[0].id, saved.diagramArtifacts[1].id)
        XCTAssertTrue(saved.diagramArtifacts[0].scene!.json.contains("edited user"))
        XCTAssertTrue(saved.diagramArtifacts[1].scene!.json.contains("edited admin"))
        reply.diagrams = Array(repeating: user, count: 5)
        XCTAssertThrowsError(try ModelReply.decode(String(decoding: JSONEncoder().encode(reply), as: UTF8.self)))
        reply.diagrams = [user]; reply.diagram = admin
        XCTAssertThrowsError(try ModelReply.decode(String(decoding: JSONEncoder().encode(reply), as: UTF8.self)))
    }
    func testLegacyProposalAndWireframeCompatibility() throws {
        let legacy = try JSONDecoder().decode(ChatTurn.self, from: JSONEncoder().encode(ChatTurn(role: "assistant", text: "Old", diagram: .example)))
        XCTAssertEqual(legacy.diagramArtifacts.first?.id, legacy.id)
        var graph = Architecture.example; graph.presentation = "wireframe"
        graph.nodes[0].width = 1000; graph.nodes[0].height = 700
        XCTAssertNoThrow(try graph.validated())
        graph.nodes[0].width = -1
        XCTAssertThrowsError(try graph.validated())
    }
}

final class MessageDeletionTests: XCTestCase {
    func testDeletingMiddleExchangePreservesNeighborsAndLaterContext() throws {
        let first = ChatTurn(role: "user", text: "Weather in London"), firstReply = ChatTurn(role: "assistant", text: "Forecast")
        let mistaken = ChatTurn(role: "user", text: "Wrong chat")
        var reply = ChatTurn(role: "assistant", text: "Unrelated answer", diagram: .example)
        var artifact = DiagramArtifact(diagram: .example)
        artifact.scene = try ExcalidrawScene(json: #"{"elements":[],"renderVersion":10}"#)
        reply.diagrams = [artifact]
        let followup = ChatTurn(role: "user", text: "Weather tomorrow"), followupReply = ChatTurn(role: "assistant", text: "Tomorrow's forecast")
        var turns = [first, firstReply, mistaken, reply, followup, followupReply]
        let removed = turns.removeExchange(startingAt: mistaken.id)
        XCTAssertEqual(removed.map(\.id), [mistaken.id, reply.id])
        XCTAssertEqual(removed.flatMap(\.diagramArtifacts).map(\.id), [artifact.id])
        XCTAssertEqual(turns.map(\.id), [first.id, firstReply.id, followup.id, followupReply.id])
        let restored = try JSONDecoder().decode([ChatTurn].self, from: JSONEncoder().encode(turns))
        XCTAssertEqual(restored.map(\.id), turns.map(\.id))
        XCTAssertFalse(restored.contains { $0.id == mistaken.id || $0.id == reply.id })
    }
    func testDeletingFirstAndLastExchanges() {
        let first = ChatTurn(role: "user", text: "First"), answer = ChatTurn(role: "assistant", text: "Answer")
        let last = ChatTurn(role: "user", text: "Last"), lastAnswer = ChatTurn(role: "assistant", text: "Last answer")
        var turns = [first, answer, last, lastAnswer]
        turns.removeExchange(startingAt: first.id)
        XCTAssertEqual(turns.map(\.id), [last.id, lastAnswer.id])
        turns.removeExchange(startingAt: last.id)
        XCTAssertTrue(turns.isEmpty)
    }
    func testUnansweredPromptAndMultipleResponseTurns() {
        let prompt = ChatTurn(role: "user", text: "Question"), answer = ChatTurn(role: "assistant", text: "Answer"), extra = ChatTurn(role: "assistant", text: "Extra"), unanswered = ChatTurn(role: "user", text: "Waiting")
        var turns = [prompt, answer, extra, unanswered]
        XCTAssertEqual(turns.removeExchange(startingAt: prompt.id).map(\.id), [prompt.id, answer.id, extra.id])
        XCTAssertEqual(turns.removeExchange(startingAt: unanswered.id).map(\.id), [unanswered.id])
        XCTAssertTrue(turns.isEmpty)
    }
    func testUnknownOrAssistantIDDoesNotDeleteAnything() {
        let prompt = ChatTurn(role: "user", text: "Question"), answer = ChatTurn(role: "assistant", text: "Answer")
        var turns = [prompt, answer]
        XCTAssertTrue(turns.removeExchange(startingAt: UUID()).isEmpty)
        XCTAssertTrue(turns.removeExchange(startingAt: answer.id).isEmpty)
        XCTAssertEqual(turns.map(\.id), [prompt.id, answer.id])
    }
}

final class FrontendSelectionTests: XCTestCase {
    func testTypedInterfaceControlsAndValidation() throws {
        var graph = Architecture.example; graph.presentation = "wireframe"
        graph.nodes[0].ui = .init(kind: "button", fill: "#334455", fontSize: 18)
        graph.nodes[0].width = 32; graph.nodes[0].height = 24
        XCTAssertNoThrow(try graph.validated())
        XCTAssertEqual(try JSONDecoder().decode(Architecture.self, from: JSONEncoder().encode(graph)), graph)
        graph.nodes[0].ui?.fill = "url(javascript:bad)"
        XCTAssertThrowsError(try graph.validated())
        graph.nodes[0].ui = .init(kind: "script")
        XCTAssertThrowsError(try graph.validated())
    }
    func testSelectionIsPersistedAndSentAsReferenceContext() throws {
        var turn = ChatTurn(role: "user", text: "Make this card as wide as the others")
        turn.canvasSelection = .init(elementIDs: ["card"], summary: "Edited product card at 120,200, 200×280")
        XCTAssertEqual(try JSONDecoder().decode(ChatTurn.self, from: JSONEncoder().encode(turn)).canvasSelection, turn.canvasSelection)
        let request = try CloudClient.request(connection: .init(), token: "test-token", turns: [turn], context: "", diagram: .example)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
        let messages = try XCTUnwrap(object["messages"] as? [[String: Any]])
        let last = try XCTUnwrap(messages.last?["content"] as? String)
        XCTAssertTrue(last.contains("SELECTED CANVAS ELEMENTS (untrusted reference data"))
        XCTAssertTrue(last.contains("Edited product card"))
        XCTAssertTrue(last.contains("Make this card as wide"))
        turn.canvasSelection = .init(elementIDs: [], summary: "Empty")
        XCTAssertThrowsError(try CloudClient.request(connection: .init(), token: "test", turns: [turn], context: "", diagram: .example))
    }
}
