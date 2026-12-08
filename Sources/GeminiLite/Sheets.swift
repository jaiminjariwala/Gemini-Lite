import SwiftUI
import GeminiLiteCore

struct ConnectionSheet: View {
    @EnvironmentObject var store: WorkspaceStore
    @Environment(\.dismiss) private var dismiss
    @State private var endpoint = ""
    @State private var model = ""
    @State private var token = ""
    @State private var error: String?
    @State private var status: String?
    @State private var checking = false
    @State private var models: [String] = []
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack { Text("Gemini connection").font(.ui(size: 20, weight: .semibold)); Spacer(); Button { dismiss() } label: { Image(systemName: "xmark") }.buttonStyle(.plain) }
            Text("Use Gemini without downloading a model. Your personal key is saved in macOS Keychain and loaded automatically when Gemini Lite opens.").font(.ui(size: 12)).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 7) { Text("Model").font(.ui(size: 12)); TextField("Model ID", text: $model).textFieldStyle(WorkspaceFieldStyle()) }
            VStack(alignment: .leading, spacing: 7) { Text("Gemini API key").font(.ui(size: 12)); SecureField("Credential", text: $token).textFieldStyle(WorkspaceFieldStyle()); Button("Load saved credential for this host") { loadToken(interactive: true) }.font(.ui(size: 10)).buttonStyle(.link) }
            Text("Your Gemini app subscription and API quota are separate. Attachments and project context are shared only when you send a message.").font(.ui(size: 11)).foregroundStyle(.secondary)
            if !models.isEmpty {
                Menu("Choose an available model") {
                    ForEach(models, id: \.self) { name in Button(name) { model = name } }
                }.font(.ui(size: 12))
            }
            HStack {
                Button("Load Gemini models") { loadModels() }.disabled(checking || token.isEmpty || URL(string: endpoint)?.host != "generativelanguage.googleapis.com")
                Button("Test connection") { testConnection() }.disabled(checking || token.isEmpty)
                if checking { ProgressView().controlSize(.small) }
            }.buttonStyle(QuietButtonStyle())
            if let status { Text(status).font(.ui(size: 11)).foregroundStyle(.secondary) }
            if let error { Text(error).font(.ui(size: 11)).foregroundStyle(.red) }
            HStack { Link(destination: URL(string: "https://aistudio.google.com/apikey")!) {
                HStack(spacing: 5) { Text("Get a Gemini API key"); Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .medium)) }
            }.font(.ui(size: 11)); Spacer(); Button("Cancel") { dismiss() }; Button("Save connection") { save() }.buttonStyle(QuietButtonStyle()).disabled(checking) }
        }.padding(28).frame(width: 520).onDisappear { store.cancelPendingConnectionSend() }.onAppear { endpoint = CloudConnection().endpoint; model = store.host == "generativelanguage.googleapis.com" && !store.connection.model.hasPrefix("managed") ? store.connection.model : CloudConnection().model; token = store.host == "generativelanguage.googleapis.com" ? store.sessionToken : ""; if token.isEmpty { loadToken() } }
        .onReceive(store.$sessionToken) { saved in if token.isEmpty && store.host == "generativelanguage.googleapis.com" { token = saved } }
    }
    private func loadModels() {
        checking = true; error = nil; status = nil
        let credential = token
        Task {
            defer { checking = false }
            do {
                models = try await CloudClient.availableGeminiModels(token: credential)
                status = models.isEmpty ? "No text-generation models were returned for this key." : "Found \(models.count) models. Choose one above, then test the connection."
            } catch { self.error = error.localizedDescription }
        }
    }
    private func testConnection() {
        checking = true; error = nil; status = nil
        let config = CloudConnection(endpoint: endpoint.trimmingCharacters(in: .whitespacesAndNewlines), model: model.trimmingCharacters(in: .whitespacesAndNewlines))
        let credential = token.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            defer { checking = false }
            do {
                _ = try await CloudClient.complete(connection: config, token: credential, turns: [.init(role: "user", text: "Reply briefly that the connection works. Leave diagram null.")], context: "", diagram: Architecture())
                status = "Connected successfully to \(config.model)."
            } catch { self.error = error.localizedDescription }
        }
    }
    private func loadToken(interactive: Bool = false) {
        let host = URL(string: endpoint)?.host ?? ""
        checking = true; status = "Waiting for macOS Keychain access…"
        Task {
            defer { checking = false }
            let saved = await Task.detached { Credentials.read(host: host, allowInteraction: interactive) }.value
            if URL(string: endpoint)?.host == host { token = saved }
            status = saved.isEmpty ? "A saved key is unavailable or needs macOS permission. Use “Load saved credential” to unlock it; only enter a key if you have not saved one." : "Saved key loaded. You can test the connection."
        }
    }
    private func save() {
        do {
            let config = CloudConnection(endpoint: endpoint.trimmingCharacters(in: .whitespacesAndNewlines), model: model.trimmingCharacters(in: .whitespacesAndNewlines))
            let url = try config.url()
            guard !config.model.isEmpty else { throw CoreError.missingConnection }
            let credential = token.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !credential.isEmpty else { throw CoreError.missingConnection }
            let host = url.host ?? ""
            checking = true
            Task {
                defer { checking = false }
                do {
                    try await Task.detached { try Credentials.write(credential, host: host) }.value
                    store.connection = config; store.sessionToken = credential; store.persist(); dismiss(); store.resumePendingConnectionSend()
                } catch { self.error = error.localizedDescription }
            }
        } catch { self.error = error.localizedDescription }
    }
}
struct ProjectReview: View {
    @EnvironmentObject var store: WorkspaceStore
    @Environment(\.dismiss) private var dismiss
    @State private var preview: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack { VStack(alignment: .leading, spacing: 5) { Text("Review project context").font(.ui(size: 20, weight: .semibold)); Text("Choose which files the cloud model may read.").font(.ui(size: 12)).foregroundStyle(.secondary) }; Spacer(); Button { dismiss() } label: { Image(systemName: "xmark") }.buttonStyle(.plain) }
            if let project = store.project {
                HStack { Label(project.name, systemImage: "folder"); Spacer(); Text("\(store.selectedFiles.count) / \(project.files.count) selected").foregroundStyle(.secondary); Button("Select all") { store.selectedFiles = Set(project.files.map(\.path)) }; Button("Clear") { store.selectedFiles = [] } }.font(.ui(size: 11))
                HSplitView {
                    List(project.files) { file in
                        HStack { Toggle("", isOn: Binding(get: { store.selectedFiles.contains(file.path) }, set: { value in if value { store.selectedFiles.insert(file.path) } else { store.selectedFiles.remove(file.path) } })).labelsHidden(); Button { preview = file.path } label: { Text(file.path).font(.ui(size: 11)).frame(maxWidth: .infinity, alignment: .leading) }.buttonStyle(.plain) }
                    }.frame(minWidth: 230)
                    ScrollView([.horizontal, .vertical]) { Text(project.files.first(where: { $0.path == preview })?.content ?? "Click a file to review its contents.").font(.ui(size: 11, design: .monospaced)).textSelection(.enabled).padding(12) }.frame(minWidth: 300)
                }.frame(height: 360)
                Text("Dependencies, generated folders, hidden files, common credential filenames, large files, and files outside this folder are excluded. \(project.omitted) files omitted. This is not a complete secret scanner—review the selected contents before sharing.").font(.ui(size: 11)).foregroundStyle(.secondary)
                HStack { Text("Nothing has been uploaded.").font(.ui(size: 11)).foregroundStyle(.secondary); Spacer(); Button("Detach project") { store.project = nil; store.selectedFiles = []; dismiss() }; Button("Use selected files") { dismiss() }.buttonStyle(QuietButtonStyle()) }
            }
        }.padding(24).frame(width: 800)
    }
}
