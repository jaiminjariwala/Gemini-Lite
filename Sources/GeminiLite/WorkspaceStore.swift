import SwiftUI
import Foundation
import Combine
import Security
import LocalAuthentication
import GeminiLiteCore

struct Conversation: Codable, Identifiable {
    var id = UUID()
    var title: String = "New chat"
    var turns: [ChatTurn] = []
    var graph = Architecture()
    var activeProposalID: UUID?
    var canvasScene: ExcalidrawScene?
}
struct SavedWorkspace: Codable { var conversations: [Conversation]; var activeID: UUID?; var connection: CloudConnection }

enum Credentials {
    static func read(host: String, allowInteraction: Bool = false, service: String = "dev.codexlite.native.cloud") -> String {
        var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: host, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        if !allowInteraction {
            let authentication = LAContext(); authentication.interactionNotAllowed = true
            query[kSecUseAuthenticationContext as String] = authentication
        }
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return "" }
        return String(decoding: data, as: UTF8.self)
    }
    static func write(_ token: String, host: String, service: String = "dev.codexlite.native.cloud") throws {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: host]
        if token.isEmpty { SecItemDelete(query as CFDictionary); return }
        let data = Data(token.utf8)
        let result = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if result == errSecItemNotFound {
            var add = query; add[kSecValueData as String] = data; add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            let status = SecItemAdd(add as CFDictionary, nil)
            guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        } else if result != errSecSuccess { throw NSError(domain: NSOSStatusErrorDomain, code: Int(result)) }
    }
}
@MainActor final class WorkspaceStore: ObservableObject {
    @Published var conversations: [Conversation] = []
    @Published var activeID: UUID?
    @Published var turns: [ChatTurn] = []
    @Published private(set) var chatPresentationID = UUID()
    @Published var graph = Architecture()
    @Published private(set) var activeProposalID: UUID?
    @Published var canvasScene: ExcalidrawScene?
    @Published var canvasRevision = 0
    var canvasFlusher: (@MainActor () async throws -> ExcalidrawScene?)?
    @Published var connection = CloudConnection()
    @Published var sessionToken = ""
    @Published private(set) var isRestoringCredential = false
    private var credentialStartupTask: Task<Void, Never>?
    @Published var projectAttachedToComposer = false
    @Published var project: ProjectSnapshot?
    @Published var selectedFiles: Set<String> = []
    @Published var selectedFile: String?
    @Published var attachments: [ChatAttachment] = []
    @Published var draft = ""
    @Published var canvasSelection: CanvasSelection?
    @Published var error: String?
    @Published var isSending = false
    @Published var isImporting = false
    @Published var isReadingAttachments = false
    private var attachmentQueue: [(UUID?, URL)] = []
    private var pendingConnectionSend: (chatID: UUID?, draft: String, files: [String])?
    private var pendingCanvasSend: (chatID: UUID?, selection: CanvasSelection, prompt: String, revision: Int)?
    @Published var showSettings = false
    @Published var showProject = false
    @Published var pane: String = "Architecture"
    @Published var workspaceVisible = false
    private var requestTask: Task<Void, Never>?
    private var saveTask: Task<Void, Never>?
    private var diagramOpenRequest = UUID()
    private var didRestoreLaunchDraft = false
    private let saveURL: URL
    private let cloudSession: URLSession
    init(saveURL: URL? = nil, restoreCredentials: Bool = true, session: URLSession = .shared) {
        cloudSession = session
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("CodexLiteNative")
        self.saveURL = saveURL ?? folder.appendingPathComponent("workspace.json")
        if let data = try? Data(contentsOf: self.saveURL), let state = try? JSONDecoder().decode(SavedWorkspace.self, from: data) {
            conversations = state.conversations; connection = state.connection
            if let active = conversations.first(where: { $0.id == state.activeID }) ?? conversations.first { activeID = active.id; turns = active.turns; graph = active.graph; activeProposalID = active.activeProposalID; canvasScene = active.canvasScene }
        }
        if conversations.isEmpty { newChat() }
        if restoreCredentials { credentialStartupTask = Task { [weak self] in await self?.restoreSavedCredential() } }
        if CommandLine.arguments.contains("--connection") { showSettings = true }
        if CommandLine.arguments.contains("--preview") {
            // Explicit preview mode uses a local sample, never a simulated cloud response.
            graph = .example; turns = [.init(role: "assistant", text: "Example architecture · edit any service, connect nodes, or import your project to explore its deployment options.", diagram: .example)]
        }
    }
    func restoreSavedCredential(interactive: Bool = false) async {
        guard sessionToken.isEmpty, !host.isEmpty else { return }
        let savedHost = host
        isRestoringCredential = true
        defer { isRestoringCredential = false }
        let saved = await Task.detached { Credentials.read(host: savedHost, allowInteraction: interactive) }.value
        // A connection may have changed while macOS was unlocking Keychain.
        guard host == savedHost, sessionToken.isEmpty else { return }
        sessionToken = saved
    }
    func restoreLaunchDraft() {
        guard !didRestoreLaunchDraft else { return }
        didRestoreLaunchDraft = true
        if let index = CommandLine.arguments.firstIndex(of: "--open-project"), CommandLine.arguments.indices.contains(index + 1) {
            importProject(URL(fileURLWithPath: CommandLine.arguments[index + 1]), showReview: false)
        }
        guard let index = CommandLine.arguments.firstIndex(of: "--restore-draft"), CommandLine.arguments.indices.contains(index + 1) else { return }
        do {
            let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[index + 1]))
            guard data.count <= 200_000, let recovered = String(data: data, encoding: .utf8) else { return }
            if draft.isEmpty { draft = recovered }
        } catch { self.error = "Could not restore the saved draft: \(error.localizedDescription)" }
    }
    var host: String { (try? connection.url().host) ?? "" }
    var connected: Bool { !sessionToken.isEmpty }
    var chatHistory: [Conversation] {
        conversations.compactMap { saved in
            var chat = saved
            if chat.id == activeID { chat.turns = turns }
            guard let firstPrompt = chat.turns.first(where: { $0.role == "user" }) else { return nil }
            if chat.title == "New chat" { chat.title = String(firstPrompt.text.prefix(55)) }
            return chat
        }
    }
    var selectedSource: String { project?.context(selected: selectedFiles) ?? "" }
    func persist() {
        guard !CommandLine.arguments.contains("--preview") else { return }
        storeActiveDiagramScene()
        if let index = conversations.firstIndex(where: { $0.id == activeID }) { conversations[index].turns = turns; conversations[index].graph = graph; conversations[index].activeProposalID = activeProposalID; conversations[index].canvasScene = canvasScene }
        do {
            try FileManager.default.createDirectory(at: saveURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(SavedWorkspace(conversations: conversations, activeID: activeID, connection: connection))
            try data.write(to: saveURL, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: saveURL.path)
        } catch { self.error = "Could not save this workspace: \(error.localizedDescription)" }
    }
    func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { try? await Task.sleep(for: .milliseconds(350)); if !Task.isCancelled { persist() } }
    }
    func newChat() {
        guard !isSending else { return }
        workspaceVisible = false
        if activeID != nil, turns.isEmpty, draft.isEmpty, project == nil, attachments.isEmpty, graph.nodes.isEmpty { return }
        if activeID != nil { persist() }
        let chat = Conversation(); conversations.insert(chat, at: 0); activeID = chat.id; turns = []; graph = Architecture(); resetContext(); persist()
    }
    func openChat(_ chat: Conversation) {
        guard !isSending else { return }; persist(); activeID = chat.id; turns = chat.turns; graph = chat.graph; resetContext(); activeProposalID = chat.activeProposalID; canvasScene = chat.canvasScene; persist()
    }
    func deleteChat(_ id: UUID) {
        guard !isSending else { return }
        conversations.removeAll { $0.id == id }
        if activeID == id {
            if let first = conversations.first { activeID = first.id; turns = first.turns; graph = first.graph; resetContext(); activeProposalID = first.activeProposalID; canvasScene = first.canvasScene }
            else { activeID = nil; newChat() }
        }
        persist()
    }
    func deleteMessage(_ userTurnID: UUID) {
        guard !isSending else { return }
        let removed = turns.removeExchange(startingAt: userTurnID)
        guard !removed.isEmpty else { return }
        cancelPendingConnectionSend()
        // Invalidate a pending canvas switch so a removed response cannot reopen.
        diagramOpenRequest = UUID()
        let removedDiagrams = Set(removed.flatMap(\.diagramArtifacts).map(\.id))
        if let activeProposalID, removedDiagrams.contains(activeProposalID) {
            self.activeProposalID = nil; canvasScene = nil; graph = Architecture(); canvasRevision += 1
            if pane == "Architecture" { workspaceVisible = false }
        }
        if let index = conversations.firstIndex(where: { $0.id == activeID }) {
            conversations[index].title = turns.first(where: { $0.role == "user" }).map { String($0.text.prefix(55)) } ?? "New chat"
        }
        persist()
    }
    private func resetContext() { chatPresentationID = UUID(); workspaceVisible = false; cancelPendingConnectionSend(); canvasRevision += 1; canvasScene = nil; activeProposalID = nil; project = nil; projectAttachedToComposer = false; selectedFiles = []; selectedFile = nil; attachments = []; draft = ""; canvasSelection = nil }
    func apply(_ proposal: Architecture) {
        do { _ = try proposal.validated(); graph = proposal; canvasScene = nil; canvasRevision += 1; activeProposalID = nil; pane = "Architecture"; scheduleSave() } catch { self.error = error.localizedDescription }
    }
    private func storeActiveDiagramScene() {
        guard let id = activeProposalID, let scene = canvasScene else { return }
        for i in turns.indices {
            if let j = turns[i].diagrams?.firstIndex(where: { $0.id == id }) { turns[i].diagrams?[j].scene = scene; return }
            if turns[i].id == id, turns[i].diagram != nil { turns[i].diagramScene = scene; return }
        }
    }
    func openDiagram(_ diagram: Architecture, proposalID: UUID) {
        let request = UUID(), chatID = activeID
        diagramOpenRequest = request
        Task {
            if activeProposalID != proposalID {
                let revision = canvasRevision
                if let flush = canvasFlusher {
                    do {
                        let latest = try await flush()
                        guard diagramOpenRequest == request, activeID == chatID, canvasRevision == revision else { return }
                        if let latest { canvasScene = latest }
                    } catch { self.error = "Could not save the current canvas before switching: \(error.localizedDescription)"; return }
                }
                guard diagramOpenRequest == request, activeID == chatID else { return }
                storeActiveDiagramScene()
                let saved = turns.flatMap(\.diagramArtifacts).first { $0.id == proposalID }?.scene
                apply(diagram); activeProposalID = proposalID; canvasScene = saved
            }
            pane = "Architecture"; workspaceVisible = true; scheduleSave()
        }
    }
    func cacheThumbnail(_ png: String, proposalID: UUID) {
        guard png.hasPrefix("data:image/png;base64,"), png.utf8.count < 3_000_000 else { return }
        for i in turns.indices {
            if let j = turns[i].diagrams?.firstIndex(where: { $0.id == proposalID }) {
                guard turns[i].diagrams?[j].previewPNG != png || turns[i].diagrams?[j].previewStyleVersion != 12 else { return }
                turns[i].diagrams?[j].previewPNG = png; turns[i].diagrams?[j].previewStyleVersion = 12; scheduleSave(); return
            }
            if turns[i].id == proposalID {
                guard turns[i].previewPNG != png || turns[i].previewStyleVersion != 12 else { return }
                turns[i].previewPNG = png; turns[i].previewStyleVersion = 12; scheduleSave(); return
            }
        }
    }
    func receiveScene(_ scene: ExcalidrawScene, revision: Int) {
        guard revision == canvasRevision, canvasScene != scene else { return }
        canvasScene = scene; storeActiveDiagramScene(); scheduleSave()
    }
    func importFolder(showReview: Bool = true) {
        let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false
        panel.message = "Choose a project. Review the files before sending any code."
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        importProject(folder, showReview: showReview)
    }
    func importProject(_ folder: URL, showReview: Bool = true, attachToComposer: Bool = false) {
        guard !isSending, !isImporting else { return }
        isImporting = true
        let chatID = activeID
        Task {
            defer { isImporting = false }
            do {
                let snapshot = try await Task.detached(priority: .userInitiated) {
                    let access = folder.startAccessingSecurityScopedResource()
                    defer { if access { folder.stopAccessingSecurityScopedResource() } }
                    return try ProjectImporter.scan(folder)
                }.value
                guard activeID == chatID else { return }
                project = snapshot; selectedFiles = Set(snapshot.files.map(\.path)); selectedFile = snapshot.files.first?.path; showProject = showReview; projectAttachedToComposer = attachToComposer
                if !showReview { pane = "Files" }
                if !attachToComposer { workspaceVisible = true }
            } catch { self.error = error.localizedDescription }
        }
    }
    func chooseAttachments() {
        guard !isSending else { return }
        let panel = NSOpenPanel(); panel.canChooseFiles = true; panel.canChooseDirectories = true; panel.allowsMultipleSelection = true
        panel.message = "Choose files or a project folder. Review attachments before sending."
        if panel.runModal() == .OK { attach(panel.urls) }
    }
    func attach(_ urls: [URL]) {
        guard !isSending else { return }
        attachmentQueue += urls.map { (activeID, $0) }
        guard !isReadingAttachments else { return }
        isReadingAttachments = true
        Task {
            defer { isReadingAttachments = false }
            var problems: [String] = []
            while !attachmentQueue.isEmpty {
                let (chatID, url) = attachmentQueue.removeFirst()
                guard chatID == activeID else { continue }
                do {
                    let isDirectory = try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true
                    if isDirectory && !["pages", "key", "numbers", "rtfd"].contains(url.pathExtension.lowercased()) { importProject(url, showReview: false, attachToComposer: true); continue }
                    let file = try await Task.detached(priority: .userInitiated) { try AttachmentImporter.load(url) }.value
                    guard chatID == activeID else { continue }
                    var next = attachments.filter { $0.id != file.id }; next.append(file)
                    try ChatAttachment.validate(next); attachments = next
                } catch { problems.append(error.localizedDescription) }
            }
            if !problems.isEmpty { error = problems.joined(separator: "\n") }
        }
    }
    func removeAttachment(_ id: String) { attachments.removeAll { $0.id == id } }
    func cancelPendingConnectionSend() { pendingConnectionSend = nil; pendingCanvasSend = nil }
    func resumePendingConnectionSend() {
        let pending = pendingConnectionSend, canvas = pendingCanvasSend
        cancelPendingConnectionSend()
        guard !sessionToken.isEmpty else { return }
        Task { @MainActor in
            await Task.yield()
            if let canvas {
                guard activeID == canvas.chatID, canvasRevision == canvas.revision, !isSending else { return }
                askAboutCanvas(canvas.selection, prompt: canvas.prompt, revision: canvas.revision)
            } else if let pending {
                guard activeID == pending.chatID, draft == pending.draft,
                      attachments.map(\.id) == pending.files, !isSending else { return }
                send()
            }
        }
    }
    func askAboutCanvas(_ selection: CanvasSelection, prompt: String, revision: Int) {
        guard revision == canvasRevision, !isSending else { error = "The canvas changed or a reply is still running. Select the element again and retry."; return }
        let question = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, question.count <= 4000 else { return }
        let validated: CanvasSelection
        do { validated = try selection.validated() } catch { self.error = error.localizedDescription; return }
        guard !sessionToken.isEmpty else {
            pendingConnectionSend = nil
            pendingCanvasSend = (activeID, validated, question, revision)
            Task { [weak self] in
                guard let self else { return }
                await credentialStartupTask?.value
                if sessionToken.isEmpty { await restoreSavedCredential(interactive: true) }
                guard let pending = pendingCanvasSend, pending.chatID == activeID,
                      pending.revision == canvasRevision else { pendingCanvasSend = nil; return }
                if sessionToken.isEmpty { showSettings = true }
                else { resumePendingConnectionSend() }
            }
            return
        }
        cancelPendingConnectionSend()
        // Canvas follow-ups have their own input; main draft and files stay untouched.
        sendMessage(text: question, sentAttachments: [], sentSelection: validated, fromComposer: false)
    }
    func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (!text.isEmpty || !attachments.isEmpty), !isSending, !isReadingAttachments else { return }
        let token = sessionToken
        guard !token.isEmpty else {
            guard pendingConnectionSend == nil else { return }
            pendingConnectionSend = (activeID, draft, attachments.map(\.id))
            Task { [weak self] in
                guard let self else { return }
                await credentialStartupTask?.value
                if sessionToken.isEmpty { await restoreSavedCredential(interactive: true) }
                guard let pending = pendingConnectionSend else { return }
                guard pending.chatID == activeID, pending.draft == draft, pending.files == attachments.map(\.id) else { pendingConnectionSend = nil; return }
                if sessionToken.isEmpty { showSettings = true }
                else { resumePendingConnectionSend() }
            }
            return
        }
        cancelPendingConnectionSend()
        let textToSend = text, sentAttachments = attachments, sentSelection = canvasSelection
        draft = ""; attachments = []; canvasSelection = nil
        sendMessage(text: textToSend, sentAttachments: sentAttachments, sentSelection: sentSelection, fromComposer: true)
    }
    private func sendMessage(text: String, sentAttachments: [ChatAttachment], sentSelection: CanvasSelection?, fromComposer: Bool) {
        let token = sessionToken
        let prompt = text.isEmpty ? "Help me understand the attached files." : text
        var userTurn = ChatTurn(role: "user", text: prompt)
        userTurn.attachments = sentAttachments.map(\.label)
        userTurn.canvasSelection = sentSelection
        turns.append(userTurn); isSending = true
        if let i = conversations.firstIndex(where: { $0.id == activeID }), conversations[i].title == "New chat" { conversations[i].title = String(prompt.prefix(55)) }
        let sentTurns = turns, sentGraph = graph, sentContext = selectedSource, config = connection
        let sentCanvasRevision = canvasRevision
        persist()
        requestTask = Task {
            defer { isSending = false; persist() }
            do {
                if let flush = canvasFlusher, let latest = try await flush() { canvasScene = latest }
                let reply = try await CloudClient.complete(connection: config, token: token, turns: sentTurns, context: sentContext, diagram: sentGraph, canvasScene: canvasScene?.modelContext, attachments: sentAttachments, session: cloudSession)
                try Task.checkCancellation()
                var assistant = ChatTurn(role: "assistant", text: reply.text)
                if !reply.allDiagrams.isEmpty { assistant.diagrams = reply.allDiagrams.map { DiagramArtifact(diagram: $0) } }
                if let weatherRequest = reply.weatherRequest {
                    assistant.diagram = nil; assistant.diagrams = nil
                    do {
                        var weather = try await WeatherClient.fetch(weatherRequest)
                        weather.presentation = WeatherPresentation.requested(for: prompt)
                        try Task.checkCancellation()
                        assistant.weather = weather
                        assistant.text = (try? await CloudClient.weatherAnswer(connection: config, token: token, question: prompt, snapshot: weather, session: cloudSession)) ?? weather.fallbackAnswer()
                    } catch is CancellationError { throw CancellationError() }
                    catch { assistant.text = error.localizedDescription }
                }
                try Task.checkCancellation()
                turns.append(assistant)
                // Open selection revisions on their source canvas; keep prior proposals in chat.
                // General replies preserve an existing edited canvas.
                if let artifact = assistant.diagramArtifacts.first {
                    if (sentSelection != nil && canvasRevision == sentCanvasRevision) || (graph.nodes.isEmpty && canvasScene == nil) { openDiagram(artifact.diagram, proposalID: artifact.id) }
                    else { pane = "Architecture"; workspaceVisible = true }
                }
            } catch is CancellationError {
                if fromComposer { draft = text; attachments = sentAttachments; canvasSelection = sentSelection }
                if turns.last?.id == userTurn.id { turns.removeLast() }
            } catch {
                if !Task.isCancelled {
                    if fromComposer { draft = text; attachments = sentAttachments; canvasSelection = sentSelection }
                    if turns.last?.id == userTurn.id { turns.removeLast() }
                    self.error = error.localizedDescription
                }
            }
        }
    }
    func cancel() { requestTask?.cancel() }
}
