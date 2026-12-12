import SwiftUI
import GeminiLiteCore

struct ConnectionSheet: View {
    @EnvironmentObject var store: WorkspaceStore
    private func dismiss() { store.showSettings = false }
    private let config = CloudConnection()
    @State private var token = ""
    @State private var loadedCredential: (host: String, value: String)?
    @State private var error: String?
    @State private var status: String?
    @State private var checking = false
    private let hairline = Color.black.opacity(0.16)
    private var canSubmit: Bool { !checking && !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                Text("Gemini connection").font(.ui(size: 19, weight: .semibold))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").frame(width: 24, height: 24)
                }.buttonStyle(.plain).accessibilityLabel("Close").keyboardShortcut(.cancelAction)
            }
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text("API key").font(.ui(size: 13, weight: .medium))
                    Spacer()
                    Link(destination: URL(string: "https://aistudio.google.com/apikey")!) {
                        HStack(spacing: 4) {
                            Text("Get a key")
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 11, weight: .semibold))
                                .accessibilityHidden(true)
                        }
                    }
                }
                SecureField("Enter your Gemini API key", text: $token)
                    .textFieldStyle(.plain).padding(.horizontal, 12).frame(height: 36)
                    .background(Design.subtle, in: RoundedRectangle(cornerRadius: 10))
                    .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(hairline, lineWidth: 0.5).allowsHitTesting(false) }
                    .disabled(checking)
                    .onChange(of: token) { _, _ in error = nil; status = nil }
                Label("Uses macOS Keychain", systemImage: "lock")
                    .foregroundStyle(.secondary)
            }
            if let error { Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: 10) {
                Button { testConnection() } label: {
                    Text("Test connection")
                        .padding(.horizontal, 14).frame(height: 32)
                        .contentShape(Capsule())
                }.buttonStyle(.plain).disabled(!canSubmit)
                    .overlay { Capsule().strokeBorder(hairline, lineWidth: 0.5).allowsHitTesting(false) }
                if checking { ProgressView().controlSize(.small) }
                else if let status { Text(status).foregroundStyle(.secondary) }
                Spacer()
                Button { save() } label: {
                    Text("Save").font(.ui(size: 12, weight: .medium))
                        .padding(.horizontal, 18).frame(height: 32)
                        .background(canSubmit ? Color(red: 0.66, green: 0.81, blue: 1) : Design.subtle, in: Capsule())
                }.buttonStyle(.plain)
                    .keyboardShortcut(.defaultAction).disabled(!canSubmit)
                    .overlay { Capsule().strokeBorder(hairline, lineWidth: 0.5).allowsHitTesting(false) }
            }
        }
        .font(.ui(size: 12)).padding(24).frame(width: 430)
        .background(Design.background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.13), radius: 24, y: 8)
        .onDisappear { store.cancelPendingConnectionSend() }
        .onAppear {
            if store.host == "generativelanguage.googleapis.com" { token = store.sessionToken }
            if token.isEmpty && !store.isRestoringCredential { loadToken() }
        }
        .onReceive(store.$sessionToken) { saved in
            if token.isEmpty && store.host == "generativelanguage.googleapis.com" { token = saved }
        }
    }
    private func testConnection() {
        checking = true; error = nil; status = nil
        let credential = token.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            defer { checking = false }
            do {
                _ = try await CloudClient.complete(connection: config, token: credential, turns: [.init(role: "user", text: "Reply briefly that the connection works. Leave diagram null.")], context: "", diagram: Architecture())
                status = "Connected"
            } catch { self.error = error.localizedDescription }
        }
    }
    private func loadToken() {
        let host = URL(string: config.endpoint)?.host ?? ""
        checking = true; error = nil; status = nil
        Task {
            defer { checking = false }
            let saved = await Task.detached { Credentials.read(host: host) }.value
            if URL(string: config.endpoint)?.host == host {
                if token.isEmpty { token = saved }
                if !saved.isEmpty { loadedCredential = (host, saved) }
            }
        }
    }
    private func save() {
        do {
            let url = try config.url()
            let credential = token.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !credential.isEmpty else { throw CoreError.missingConnection }
            let host = url.host ?? ""
            let alreadySaved = (host == store.host && credential == store.sessionToken)
                || (loadedCredential?.host == host && loadedCredential?.value == credential)
            checking = true
            Task {
                defer { checking = false }
                do {
                    if !alreadySaved {
                        try await Task.detached { try Credentials.write(credential, host: host) }.value
                    }
                    store.connection = config; store.sessionToken = credential; store.persist(); dismiss(); store.resumePendingConnectionSend()
                } catch {
                    self.error = "Couldn’t verify the saved key. Make sure your login Keychain is unlocked, then try Save again."
                }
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
