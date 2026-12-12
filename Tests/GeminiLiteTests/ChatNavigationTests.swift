import Foundation
import XCTest
import GeminiLiteCore
@testable import GeminiLite

@MainActor final class ChatNavigationTests: XCTestCase {
    func testWorkspaceButtonFollowsCurrentChatContent() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = WorkspaceStore(saveURL: folder.appendingPathComponent("workspace.json"), restoreCredentials: false, startLiveUpdates: false)
        let weather = Conversation(title: "Weather", turns: [.init(role: "user", text: "Weather today?")])
        let diagram = ChatTurn(role: "assistant", text: "Design", diagram: .example)
        let design = Conversation(title: "Design", turns: [diagram])
        store.conversations = [weather, design]
        store.openChat(weather.id)
        XCTAssertFalse(store.hasWorkspaceContent)
        store.showWorkspace()
        XCTAssertFalse(store.workspaceVisible)
        store.openChat(design.id)
        XCTAssertTrue(store.hasWorkspaceContent)
        store.showWorkspace()
        await Task.yield()
        XCTAssertTrue(store.workspaceVisible)
        XCTAssertEqual(store.activeProposalID, diagram.id)
        store.openChat(weather.id)
        XCTAssertFalse(store.workspaceVisible)
        XCTAssertFalse(store.hasWorkspaceContent)
    }

    func testRapidSwitchesKeepEditsAndPersistTheLastSelection() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("workspace.json")
        let store = WorkspaceStore(saveURL: url, restoreCredentials: false, startLiveUpdates: false)
        let first = Conversation(title: "First", turns: [.init(role: "user", text: "First prompt")])
        let second = Conversation(title: "Second", turns: [.init(role: "user", text: "Second prompt")])
        store.conversations = [first, second]
        store.activeID = first.id
        store.turns = first.turns
        store.turns.append(.init(role: "assistant", text: "New response"))
        store.graph.title = "Updated graph"

        store.openChat(second.id)
        XCTAssertEqual(store.activeID, second.id)
        XCTAssertEqual(store.turns.map(\.text), ["Second prompt"])
        let presentation = store.chatPresentationID
        store.openChat(second.id)
        XCTAssertEqual(store.chatPresentationID, presentation)
        store.openChat(first.id)
        XCTAssertEqual(store.turns.map(\.text), ["First prompt", "New response"])
        XCTAssertEqual(store.graph.title, "Updated graph")
        store.openChat(second.id)

        func saved() throws -> SavedWorkspace { try JSONDecoder().decode(SavedWorkspace.self, from: Data(contentsOf: url)) }
        for _ in 0..<100 {
            if (try? saved().activeID) == second.id { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let result = try saved()
        XCTAssertEqual(result.activeID, second.id)
        XCTAssertEqual(result.conversations.first?.turns.map(\.text), ["First prompt", "New response"])
        XCTAssertEqual(result.conversations.first?.graph.title, "Updated graph")

        store.openChat(first.id)
        store.persist()
        XCTAssertEqual(try saved().activeID, first.id)
    }
}
