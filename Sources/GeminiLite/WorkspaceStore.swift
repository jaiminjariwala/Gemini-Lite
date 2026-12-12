import SwiftUI
import Foundation
import Combine
import Security
import LoginKeychain
import OSLog
import GeminiLiteCore

struct Conversation: Codable, Identifiable, Sendable {
    var id = UUID()
    var title: String = "New chat"
    var turns: [ChatTurn] = []
    var graph = Architecture()
    var activeProposalID: UUID?
    var canvasScene: ExcalidrawScene?
}
struct SavedWorkspace: Codable, Sendable { var conversations: [Conversation]; var activeID: UUID?; var connection: CloudConnection }

enum Credentials {
    private static let lock = NSLock()

    private static var packaged: Bool { Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier == "dev.codexlite.native" }
    private nonisolated(unsafe) static var recovery = Set<String>() // Only accessed under lock.

    private static let geminiService = "dev.geminilite.cloud"
    private static let legacyService = "dev.codexlite.native.cloud"

    // Only migrate a readable key when the new item is absent. Never overwrite
    // a newer item or ask macOS to unlock the old app's credential.
    static func read(host: String) -> String {
        lock.withLock {
            let current = lookup(host: host, service: geminiService, interactive: false)
            guard current.status == errSecItemNotFound else { return current.value }
            let legacy = lookup(host: host, service: legacyService, interactive: false)
            guard !legacy.value.isEmpty else { return "" }
            try? saveItem(legacy.value, host: host, replacing: false)
            return legacy.value
        }
    }

    private static let accountService = "dev.geminilite.account"

    static func readAccount(host: String) -> String {
        lock.withLock {
            let item = lookup(host: host, service: accountService, interactive: false)
            guard item.status == errSecItemNotFound else { return item.value }
            let legacy = lookup(host: host, service: "dev.codexlite.native.account", interactive: false)
            guard !legacy.value.isEmpty else { return "" }
            try? saveItem(legacy.value, host: host, replacing: false, service: accountService, label: "Gemini Lite account")
            return legacy.value
        }
    }

    static func writeAccount(_ value: String, host: String) throws {
        try lock.withLock {
            try saveItem(value, host: host, replacing: true, service: accountService, label: "Gemini Lite account")
            let saved = lookup(host: host, service: accountService, interactive: false)
            guard saved.status == errSecSuccess, saved.value == value else {
                throw NSError(domain: NSOSStatusErrorDomain, code: Int(errSecAuthFailed))
            }
        }
    }

    private static func lookup(host: String, service: String, interactive: Bool) -> (status: OSStatus, value: String) {
        if packaged && (service == geminiService || service == accountService) {
            let vault = (service + ".vault") as CFString
            var result: CFTypeRef?
            let status = GeminiVaultItem(vault, host as CFString, nil, false, &result)
            if status == errSecSuccess, let data = result as? Data {
                return (status, String(decoding: data, as: UTF8.self))
            }
            guard status == errSecItemNotFound else { return (status, "") }
            // Only the foreground app can request consent for the pre-XPC item.
            let recover = CommandLine.arguments.contains("--restore-saved-access") && recovery.insert(service).inserted
            let old = directLookup(host: host, service: service, interactive: recover)
            if recover { Logger().notice("Gemini migration read status: \(old.status, privacy: .public)") }
            guard old.status == errSecSuccess, !old.value.isEmpty else { return old }
            do {
                try saveItem(old.value, host: host, replacing: false, service: service)
                return old
            } catch {
                Logger().error("Gemini migration failed: \((error as NSError).code, privacy: .public)")
                return old
            }
        }
        return directLookup(host: host, service: service, interactive: interactive)
    }

    private static func directLookup(host: String, service: String, interactive: Bool) -> (status: OSStatus, value: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service, kSecAttrAccount as String: host,
            kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        let status = interactive
            ? SecItemCopyMatching(query as CFDictionary, &result)
            : CopyLoginItemWithoutUI(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return (status, "") }
        return (status, String(decoding: data, as: UTF8.self))
    }

    static func write(_ token: String, host: String) throws {
        try lock.withLock {
            try saveItem(token, host: host, replacing: true)
            let saved = lookup(host: host, service: geminiService, interactive: false)
            guard saved.status == errSecSuccess, saved.value == token else {
                let status = saved.status == errSecSuccess ? errSecAuthFailed : saved.status
                throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
            }
        }
    }

    private static func saveItem(_ token: String, host: String, replacing: Bool, service: String = geminiService, label: String = "Gemini Lite API key") throws {
        guard !token.isEmpty else { throw CoreError.missingConnection }
        if packaged {
            let status = GeminiVaultItem((service + ".vault") as CFString, host as CFString, Data(token.utf8) as CFData, replacing, nil)
            guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
            return
        }
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service, kSecAttrAccount as String: host]
        let changes: [String: Any] = [kSecValueData as String: Data(token.utf8)]
        var item = query.merging(changes) { _, new in new }
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        item[kSecAttrLabel as String] = label
        let status = SaveLoginItemWithoutUI(item as CFDictionary, query as CFDictionary,
                                            replacing ? changes as CFDictionary : nil)
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }


}
@MainActor final class WorkspaceStore: ObservableObject {
    @Published var conversations: [Conversation] = []
    @Published var activeID: UUID?
    @Published var turns: [ChatTurn] = []
    private(set) var newResponseID: UUID?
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
    private let saveQueue = DispatchQueue(label: "GeminiLite.workspace-save", qos: .utility)
    let cloudSession: URLSession
    let weatherSession: URLSession
    @Published var weatherRefreshing: Set<UUID> = []
    @Published var weatherRefreshErrors: [UUID: String] = [:]
    @Published var statisticsRefreshing: Set<UUID> = []
    @Published var statisticsRefreshErrors: [UUID: String] = [:]
    var weatherUpdateTask: Task<Void, Never>?
    var weatherRequestsInFlight: Set<String> = []
    var weatherLastAttempt: [String: Date] = [:]
    init(saveURL: URL? = nil, restoreCredentials: Bool = true, session: URLSession = .shared, weatherSession: URLSession? = nil, startLiveUpdates: Bool = true) {
        cloudSession = session; self.weatherSession = weatherSession ?? session
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("CodexLiteNative")
        self.saveURL = saveURL ?? folder.appendingPathComponent("workspace.json")
        if let data = try? Data(contentsOf: self.saveURL), let state = try? JSONDecoder().decode(SavedWorkspace.self, from: data) {
            conversations = state.conversations; connection = state.connection
            // Older workspaces may pin a model that bypasses automatic failover.
            if connection.endpoint == CloudConnection().endpoint { connection.model = CloudConnection.defaultGeminiModel }
            if let active = conversations.first(where: { $0.id == state.activeID }) ?? conversations.first { activeID = active.id; turns = active.turns; graph = active.graph; activeProposalID = active.activeProposalID; canvasScene = active.canvasScene }
        }
        if conversations.isEmpty { newChat() }
        if startLiveUpdates && !CommandLine.arguments.contains("--preview") { startWeatherUpdates() }
        if restoreCredentials && !CommandLine.arguments.contains("--preview") { credentialStartupTask = Task { [weak self] in await self?.restoreSavedCredential() } }
        if CommandLine.arguments.contains("--connection") { showSettings = true }
        if CommandLine.arguments.contains("--preview") {
            // Explicit preview mode uses a local sample, never a simulated cloud response.
            graph = .example; turns = [.init(role: "assistant", text: "Example architecture · edit any service, connect nodes, or import your project to explore its deployment options.", diagram: .example)]
            if let i = CommandLine.arguments.firstIndex(of: "--statistics-preview"), CommandLine.arguments.indices.contains(i + 1),
               let data = try? Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[i + 1])),
               let snapshot = try? JSONDecoder().decode(StatisticsSnapshot.self, from: data), (try? snapshot.validated()) != nil {
                var turn = ChatTurn(role: "assistant", text: snapshot.summary); turn.statistics = snapshot
                turns = [turn]; graph = Architecture(); workspaceVisible = false
            }
        }
    }
    private func restoreSavedCredential() async {
        guard sessionToken.isEmpty, !host.isEmpty else { return }
        let savedHost = host
        isRestoringCredential = true
        defer { isRestoringCredential = false }
        let saved = await Task.detached { Credentials.read(host: savedHost) }.value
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
    private func saveActiveConversation() {
        storeActiveDiagramScene()
        guard let index = conversations.firstIndex(where: { $0.id == activeID }) else { return }
        var chat = conversations[index]
        chat.turns = turns
        chat.graph = graph
        chat.activeProposalID = activeProposalID
        chat.canvasScene = canvasScene
        conversations[index] = chat
    }
    private func snapshotForSave() -> SavedWorkspace? {
        guard !CommandLine.arguments.contains("--preview") else { return nil }
        saveActiveConversation()
        return SavedWorkspace(conversations: conversations, activeID: activeID, connection: connection)
    }
    private nonisolated static func writeWorkspace(_ snapshot: SavedWorkspace, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(snapshot)
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
    func persist() {
        saveTask?.cancel()
        guard let snapshot = snapshotForSave() else { return }
        do {
            // Explicit saves and termination run behind any queued autosave.
            try saveQueue.sync { try Self.writeWorkspace(snapshot, to: saveURL) }
        } catch {
            self.error = "Could not save this workspace: \(error.localizedDescription)"
        }
    }
    func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task {
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            guard !Task.isCancelled, let snapshot = snapshotForSave() else { return }
            let url = saveURL
            saveQueue.async { [weak store = self] in
                do { try Self.writeWorkspace(snapshot, to: url) }
                catch {
                    let message = "Could not save this workspace: \(error.localizedDescription)"
                    Task { @MainActor [weak store = store] in store?.error = message }
                }
            }
        }
    }
    private var latestDiagram: DiagramArtifact? {
        turns.reversed().lazy.compactMap { $0.diagramArtifacts.first }.first
    }

    var hasWorkspaceContent: Bool {
        project != nil || !graph.nodes.isEmpty || canvasScene != nil || latestDiagram != nil
    }

    func showWorkspace() {
        if project != nil && pane == "Files" {
            workspaceVisible = true
        } else if !graph.nodes.isEmpty || canvasScene != nil {
            pane = "Architecture"
            workspaceVisible = true
        } else if let artifact = latestDiagram {
            openDiagram(artifact.diagram, proposalID: artifact.id)
        } else if project != nil {
            pane = "Files"
            workspaceVisible = true
        }
    }

    func newChat() {
        guard !isSending else { return }
        workspaceVisible = false
        if activeID != nil, turns.isEmpty, draft.isEmpty, project == nil, attachments.isEmpty, graph.nodes.isEmpty { return }
        if activeID != nil { persist() }
        let chat = Conversation(); conversations.insert(chat, at: 0); activeID = chat.id; turns = []; graph = Architecture(); resetContext(); persist()
    }
    func openChat(_ id: UUID) {
        guard !isSending, id != activeID, let chat = conversations.first(where: { $0.id == id }) else { return }
        saveActiveConversation()
        activeID = id
        turns = chat.turns
        graph = chat.graph
        resetContext()
        activeProposalID = chat.activeProposalID
        canvasScene = chat.canvasScene
        scheduleSave()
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
    private func resetContext() { newResponseID = nil; chatPresentationID = UUID(); workspaceVisible = false; cancelPendingConnectionSend(); canvasRevision += 1; canvasScene = nil; activeProposalID = nil; project = nil; projectAttachedToComposer = false; selectedFiles = []; selectedFile = nil; attachments = []; draft = ""; canvasSelection = nil }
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
    var canvasCloudVariants: [DiagramArtifact] {
        guard let activeProposalID else { return [] }
        for turn in turns {
            let artifacts = turn.diagramArtifacts
            if let comparisonID = artifacts.first(where: { $0.id == activeProposalID })?.diagram.cloudVariant?.comparisonID {
                return artifacts.filter { $0.diagram.cloudVariant?.comparisonID == comparisonID }
            }
        }
        return []
    }
    func switchCloudVariant(to id: UUID, revision: Int) {
        guard revision == canvasRevision, id != activeProposalID,
              let artifact = canvasCloudVariants.first(where: { $0.id == id }) else { return }
        openDiagram(artifact.diagram, proposalID: artifact.id)
    }
    func cacheThumbnail(_ png: String, proposalID: UUID) {
        guard png.hasPrefix("data:image/png;base64,"), png.utf8.count < 3_000_000 else { return }
        for i in turns.indices {
            if let j = turns[i].diagrams?.firstIndex(where: { $0.id == proposalID }) {
                guard turns[i].diagrams?[j].previewPNG != png || turns[i].diagrams?[j].previewStyleVersion != ExcalidrawScene.currentPreviewStyleVersion else { return }
                turns[i].diagrams?[j].previewPNG = png; turns[i].diagrams?[j].previewStyleVersion = ExcalidrawScene.currentPreviewStyleVersion; scheduleSave(); return
            }
            if turns[i].id == proposalID {
                guard turns[i].previewPNG != png || turns[i].previewStyleVersion != ExcalidrawScene.currentPreviewStyleVersion else { return }
                turns[i].previewPNG = png; turns[i].previewStyleVersion = ExcalidrawScene.currentPreviewStyleVersion; scheduleSave(); return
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
                if sessionToken.isEmpty { await restoreSavedCredential() }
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
        let localReply = attachments.isEmpty && canvasSelection == nil ? LocalDataRequest.reply(for: text) : nil
        guard localReply != nil || !sessionToken.isEmpty else {
            guard pendingConnectionSend == nil else { return }
            pendingConnectionSend = (activeID, draft, attachments.map(\.id))
            Task { [weak self] in
                guard let self else { return }
                await credentialStartupTask?.value
                if sessionToken.isEmpty { await restoreSavedCredential() }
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
        sendMessage(text: textToSend, sentAttachments: sentAttachments, sentSelection: sentSelection, fromComposer: true, localReply: localReply)
    }
    private func sendMessage(text: String, sentAttachments: [ChatAttachment], sentSelection: CanvasSelection?, fromComposer: Bool, localReply: ModelReply? = nil) {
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
                let reply: ModelReply
                if let localReply {
                    reply = localReply
                } else {
                    if let flush = canvasFlusher, let latest = try await flush() { canvasScene = latest }
                    reply = try await CloudClient.complete(connection: config, token: token, turns: sentTurns, context: sentContext, diagram: sentGraph, canvasScene: canvasScene?.modelContext, attachments: sentAttachments, session: cloudSession)
                }
                try Task.checkCancellation()
                var assistant = ChatTurn(role: "assistant", text: reply.text)
                if !reply.allDiagrams.isEmpty { assistant.diagrams = reply.allDiagrams.map { DiagramArtifact(diagram: $0) } }
                if let statisticsRequest = reply.statisticsRequest {
                    assistant.diagram = nil; assistant.diagrams = nil
                    do {
                        let statistics = try await StatisticsClient.fetch(statisticsRequest, connection: config, token: token, session: cloudSession)
                        try Task.checkCancellation()
                        assistant.statistics = statistics; assistant.text = statistics.summary
                    } catch is CancellationError { throw CancellationError() }
                    catch { assistant.text = error.localizedDescription }
                }
                if let weatherRequest = reply.weatherRequest {
                    assistant.diagram = nil; assistant.diagrams = nil
                    do {
                        var weather = try await WeatherClient.fetch(weatherRequest, session: weatherSession, useLocalUnits: localReply != nil)
                        weather.presentation = WeatherPresentation.requested(for: prompt)
                        try Task.checkCancellation()
                        assistant.weather = weather
                            assistant.text = localReply != nil ? weather.fallbackAnswer() : (try? await CloudClient.weatherAnswer(connection: config, token: token, question: prompt, snapshot: weather, session: cloudSession)) ?? weather.fallbackAnswer()
                    } catch is CancellationError { throw CancellationError() }
                    catch { assistant.text = error.localizedDescription }
                }
                try Task.checkCancellation()
                newResponseID = assistant.id
                turns.append(assistant)
                // A new proposal stays in chat until its preview is clicked.
                // Only a follow-up from the current canvas updates it in place.
                if sentSelection != nil, canvasRevision == sentCanvasRevision,
                   let artifact = assistant.diagramArtifacts.first {
                    openDiagram(artifact.diagram, proposalID: artifact.id)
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
