import SwiftUI
import GeminiLiteCore
import UniformTypeIdentifiers

@main struct GeminiLiteApp: App {
    @StateObject private var store = WorkspaceStore()
    @StateObject private var account = NativeAccountStore()
    init() {
        Design.registerFonts()
        // Set the running Dock icon explicitly; Launch Services can otherwise
        // retain a previous icon when a development build replaces the bundle.
        if let url = Bundle.main.url(forResource: "GeminiLite", withExtension: "icns"), let icon = NSImage(contentsOf: url) {
            NSApplication.shared.applicationIconImage = icon
        }
    }
    var body: some Scene {
        WindowGroup("Gemini Lite") {
            WorkspaceView().environmentObject(store).environmentObject(account).frame(minWidth: 1080, minHeight: 700)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in store.persist() }
        }.defaultSize(width: 1440, height: 900)
            .windowStyle(.hiddenTitleBar)
            .commands {
                CommandGroup(replacing: .newItem) { Button("New Chat") { store.newChat() }.keyboardShortcut("n"); Button("Import Project…") { store.importFolder() }.keyboardShortcut("o") }
                CommandGroup(after: .appSettings) { Button("Account…") { account.showAccount = true }; Button("Cloud Connection…") { store.showSettings = true }.keyboardShortcut(",") }
            }
    }
}
struct WorkspaceView: View {
    @Environment(\.displayScale) private var displayScale
    @EnvironmentObject var store: WorkspaceStore
    @EnvironmentObject var account: NativeAccountStore
    @State private var sidebarVisible = true
    @State private var dictationOriginal = ""
    private let darkMode = false
    private let chatColumnWidth: CGFloat = 560
    private let chatColumnInset: CGFloat = 14
    @StateObject private var speech = SpeechInput()
    @State private var dropTargeted = false
    @State private var composerHeight: CGFloat = 32
    @State private var composerDockHeight: CGFloat = 56
    @AppStorage("native.sidebarWidth") private var savedSidebarWidth: Double = 240
    @AppStorage("native.workspaceWidth") private var savedWorkspaceWidth: Double = 580
    @State private var sidebarDragWidth: CGFloat?
    @State private var workspaceDragWidth: CGFloat?
    @State private var pendingSidebarWidth: CGFloat?
    @State private var pendingWorkspaceWidth: CGFloat?
    var body: some View {
        GeometryReader { geometry in
            let navWidth: CGFloat = sidebarVisible ? min(max(180, savedSidebarWidth), min(420, geometry.size.width - 620)) : 0
            let requestedWidth: CGFloat = store.workspaceVisible ? min(max(300, savedWorkspaceWidth), geometry.size.width - navWidth - 320) : 0
            let projectWidth = (requestedWidth * displayScale).rounded() / displayScale
            let chatWidth = geometry.size.width - navWidth - projectWidth
            let margin = max(0, (chatWidth - chatColumnWidth) / 2) + chatColumnInset
            let showWorkspaceButton = !store.workspaceVisible && store.hasWorkspaceContent
            // Only reserve space if the window controls would overlap a narrow chat.
            let needsClearance = (!sidebarVisible && margin < 110) || (showWorkspaceButton && margin < 36)
            HStack(spacing: 0) {
                if sidebarVisible {
                    sidebar.padding(.top, 38).frame(width: navWidth)
                }
                chat.frame(maxWidth: .infinity)
                    .padding(.top, needsClearance ? 34 : 0)
                if store.workspaceVisible {
                    VStack(spacing: 0) {
                        HStack(spacing: 4) {
                            ForEach(["Architecture", "Files"], id: \.self) { pane in
                                Button { store.pane = pane } label: {
                                    HStack(spacing: 7) { Image(systemName: pane == "Architecture" ? "point.3.connected.trianglepath.dotted" : "doc.text"); Text(pane) }
                                        .font(.ui(size: 12)).foregroundStyle(Design.muted).padding(.horizontal, 10).frame(height: 28)
                                        .background(store.pane == pane ? Design.subtle : .clear, in: RoundedRectangle(cornerRadius: 8))
                                }.buttonStyle(.plain)
                            }
                            Spacer(minLength: 0)
                            ChromeButton(symbol: "sidebar.right", help: "Hide workspace", active: true) { store.workspaceVisible = false }
                        }.padding(.horizontal, 5).frame(height: 38)
                        if store.pane == "Architecture" {
                            ExcalidrawPanel(theme: darkMode ? "dark" : "light")
                        } else {
                            fileWorkspace
                        }
                    }.frame(width: projectWidth)
                }
            }
            .overlay(alignment: .topLeading) {
                ChromeButton(symbol: "sidebar.left", help: "Toggle chat sidebar") { sidebarVisible.toggle() }
                    .padding(.leading, 76)
            }
            .overlay(alignment: .topTrailing) {
                if showWorkspaceButton {
                    ChromeButton(symbol: "sidebar.right", help: "Show workspace") { store.showWorkspace() }
                        .padding(5)
                }
            }
            .background {
                HStack(spacing: 0) {
                    if sidebarVisible { SidebarBackdrop().frame(width: navWidth) }
                    Design.background
                }.ignoresSafeArea()
            }
            .overlay(alignment: .trailing) {
                if store.workspaceVisible {
                    // One physical pixel over both rows, independent of WebKit layout.
                    Rectangle()
                        .fill(Design.adaptive(light: 0xc8c8cf, dark: 0x38383e))
                        .frame(width: 1 / displayScale)
                        .frame(width: projectWidth, alignment: .leading)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .overlay(alignment: .topLeading) {
                PanelResizeHandle(label: "Resize chat sidebar") { translation in
                    if sidebarDragWidth == nil { sidebarDragWidth = navWidth }
                    let width = (sidebarDragWidth ?? navWidth) + translation
                    pendingSidebarWidth = width
                    savedSidebarWidth = min(420, max(180, width))
                } onEnd: {
                    if let pending = pendingSidebarWidth, pending < 140 {
                        sidebarVisible = false
                        if let width = sidebarDragWidth { savedSidebarWidth = width }
                    }
                    sidebarDragWidth = nil; pendingSidebarWidth = nil
                }
                .frame(width: 10, height: geometry.size.height - 38)
                .offset(x: (sidebarVisible ? navWidth : 0) - 5, y: 38)
                .opacity(sidebarVisible || sidebarDragWidth != nil ? 1 : 0)
                .allowsHitTesting(sidebarVisible || sidebarDragWidth != nil)
            }
            .overlay(alignment: .topLeading) {
                PanelResizeHandle(label: "Resize workspace panel") { translation in
                    if workspaceDragWidth == nil { workspaceDragWidth = projectWidth }
                    let width = (workspaceDragWidth ?? projectWidth) - translation
                    pendingWorkspaceWidth = width
                    savedWorkspaceWidth = max(300, min(geometry.size.width - navWidth - 320, width))
                } onEnd: {
                    if let pending = pendingWorkspaceWidth, pending < 200 {
                        store.workspaceVisible = false
                        if let width = workspaceDragWidth { savedWorkspaceWidth = width }
                    }
                    workspaceDragWidth = nil; pendingWorkspaceWidth = nil
                }
                .frame(width: 10, height: geometry.size.height - 38)
                .offset(x: geometry.size.width - projectWidth - 5, y: 38)
                .opacity(store.workspaceVisible || workspaceDragWidth != nil ? 1 : 0)
                .allowsHitTesting(store.workspaceVisible || workspaceDragWidth != nil)
            }
        }
        .task { await Task.yield(); store.restoreLaunchDraft() }
        .background(WindowTransparency().frame(width: 0, height: 0))
        .foregroundStyle(Design.text).font(.ui(size: 13.5))
        .ignoresSafeArea(.container, edges: .top).preferredColorScheme(darkMode ? .dark : .light)
        .disabled(store.showSettings || account.showAccount)
        .accessibilityHidden(store.showSettings || account.showAccount)
        .overlay {
            if store.showSettings || account.showAccount {
                ZStack {
                    Color.black.opacity(0.16).ignoresSafeArea()
                        .onTapGesture {
                            if account.showAccount { account.showAccount = false }
                            else { store.showSettings = false }
                        }
                    if account.showAccount {
                        AccountSheet()
                    } else {
                        ConnectionSheet()
                    }
                }
            }
        }
        .sheet(isPresented: $store.showProject) { ProjectReview().environmentObject(store) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in store.checkLiveWeather() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in store.checkLiveWeather() }
        .alert("Gemini Lite", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) { Button("OK") { store.error = nil } } message: { Text(store.error ?? "") }
    }
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) { GeminiMark().frame(width: 21, height: 21); Text("Gemini Lite").font(.ui(size: 15, weight: .medium)) }.frame(height: 46).padding(.horizontal, 20)
            Button { store.newChat() } label: {
                HStack(spacing: 9) { NewChatIcon().frame(width: 17, height: 17); Text("New chat").font(.ui(size: 13)); Spacer(minLength: 0) }
                    .padding(.horizontal, 12).frame(height: 36)
                    .background(RoundedRectangle(cornerRadius: 11).fill(.white.opacity(darkMode ? 0.10 : 0.24)).overlay(RoundedRectangle(cornerRadius: 11).stroke(.white.opacity(darkMode ? 0.20 : 0.65), lineWidth: 0.7)))
            }.buttonStyle(.plain).disabled(store.isSending).padding(.horizontal, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(store.chatHistory) { chat in
                        Button { store.openChat(chat.id) } label: {
                            Text(chat.title)
                                .font(.ui(size: 13))
                                .lineLimit(1)
                                .padding(.horizontal, 12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .frame(height: 36)
                                .background {
                                    if chat.id == store.activeID {
                                        RoundedRectangle(cornerRadius: 11)
                                            .fill(.white.opacity(darkMode ? 0.10 : 0.24))
                                            .overlay(RoundedRectangle(cornerRadius: 11)
                                                .stroke(.white.opacity(darkMode ? 0.20 : 0.65), lineWidth: 0.7))
                                            .shadow(color: .black.opacity(0.025), radius: 5, y: 2)
                                    }
                                }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(store.isSending)
                        .accessibilityAddTraits(chat.id == store.activeID ? .isSelected : [])
                        .contextMenu { Button("Delete chat", role: .destructive) { store.deleteChat(chat.id) } }
                    }
                }.padding(.horizontal, 8).padding(.top, 18)
            }
            Spacer(minLength: 0)
            HStack(spacing: 3) {
                Button { account.showAccount = true } label: {
                    HStack(spacing: 5) {
                        AccountAvatar(user: account.user, size: 23)
                        Text(account.displayName).font(.ui(size: 13)).lineLimit(1)
                        Spacer(minLength: 0)
                    }.foregroundStyle(Design.muted).frame(height: 44)
                }.buttonStyle(.plain).help("Account")
                ChromeButton(symbol: "gearshape", help: "Cloud connection") { store.showSettings = true }
            }.padding(.horizontal, 17)
        }
    }
    private var chat: some View {
        ZStack(alignment: .bottom) {
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 24) {
                        ForEach(store.turns) { turn in
                            VStack(alignment: .leading, spacing: 14) {
                                if turn.role == "user" {
                                    VStack(alignment: .trailing, spacing: 7) {
                                        if let files = turn.attachments, !files.isEmpty {
                                            ForEach(files) { file in Label(file.name, systemImage: file.kind == "image" ? "photo" : "doc.text").font(.ui(size: 11)).foregroundStyle(.secondary) }
                                        }
                                        HStack {
                                            Spacer(minLength: 30)
                                            VStack(alignment: .leading, spacing: 4) {
                                                if let selection = turn.canvasSelection, selection.area == nil {
                                                    Text(verbatim: selection.displayTitle)
                                                        .font(.ui(size: 12, weight: .medium))
                                                        .foregroundStyle(Design.muted)
                                                        .lineLimit(1)
                                                }
                                                ChatText(
                                                    markdown: turn.text,
                                                    sourceID: turn.id,
                                                    onDelete: store.isSending ? nil : { store.deleteMessage(turn.id) }
                                                )
                                            }
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, turn.canvasSelection == nil ? 14 : 10)
                                            .background(Design.subtle, in: RoundedRectangle(cornerRadius: 14))
                                        }
                                    }.frame(maxWidth: .infinity, alignment: .trailing)
                                } else {
                                    if let weather = turn.weather, !weather.days.isEmpty { WeatherCard(snapshot: weather, refreshing: store.weatherRefreshing.contains(turn.id), refreshError: store.weatherRefreshErrors[turn.id]) { store.refreshWeatherNow(turn.id) } }
                                    if let statistics = turn.statistics, !statistics.charts.isEmpty {
                                        StatisticsCard(snapshot: statistics, animateEntry: turn.id == store.newResponseID, refreshing: store.statisticsRefreshing.contains(turn.id), refreshError: store.statisticsRefreshErrors[turn.id], onRefresh: { store.refreshStatistics(turn.id) }, onAsk: { store.draft = $0 })
                                    }
                                    if turn.statistics == nil {
                                        ChatText(markdown: turn.text, sourceID: turn.id, rendersMarkdown: true)
                                            .fixedSize(horizontal: false, vertical: true)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .clipped()
                                    }
                                    DiagramProposals(artifacts: turn.diagramArtifacts)
                                }
                            }.id(turn.id)
                        }
                        if store.isSending { HStack(spacing: 9) { ProgressView().controlSize(.small); Text("Thinking…").font(.ui(size: 12)).foregroundStyle(.secondary) } }
                        Color.clear.frame(height: composerDockHeight + 8).id("bottom")
                    }
                    .padding(.vertical, 8)
                    .frame(maxWidth: chatColumnWidth - 2 * chatColumnInset)
                    .padding(.horizontal, chatColumnInset)
                    .frame(maxWidth: .infinity)
                }
                .defaultScrollAnchor(.bottom)
                .onChange(of: store.turns.count) { previous, current in
                    if current > previous { proxy.scrollTo("bottom", anchor: .bottom) }
                }
            }
            .id(store.chatPresentationID)
            // The dock overlays the conversation. Only its rounded controls
            // obscure content; its upper corners remain transparent.
            VStack(spacing: 0) {
            if let selection = store.canvasSelection {
                HStack(spacing: 7) {
                    Text(verbatim: selection.displayTitle).lineLimit(1)
                    Spacer()
                    Button { store.canvasSelection = nil } label: { Image(systemName: "xmark") }.buttonStyle(.plain).accessibilityLabel("Remove canvas selection")
                }.font(.ui(size: 11)).foregroundStyle(Design.muted).padding(.horizontal, 20).padding(.bottom, 8)
            }
            if !store.attachments.isEmpty || store.projectAttachedToComposer {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        if store.projectAttachedToComposer, let project = store.project {
                            HStack(spacing: 8) {
                                Image(nsImage: NSWorkspace.shared.icon(for: .folder)).resizable().scaledToFit().frame(width: 25, height: 25)
                                Button { store.pane = "Files"; store.workspaceVisible = true } label: {
                                    Text(project.name).font(.ui(size: 12)).lineLimit(1).truncationMode(.middle).frame(width: 106, alignment: .leading)
                                }.buttonStyle(.plain).help(project.name)
                                Button { store.project = nil; store.projectAttachedToComposer = false; store.selectedFiles = []; store.selectedFile = nil } label: {
                                    Image(systemName: "xmark").font(.system(size: 10, weight: .medium)).frame(width: 20, height: 24)
                                }.buttonStyle(.plain).accessibilityLabel("Remove \(project.name)")
                            }.padding(.leading, 9).padding(.trailing, 4).padding(.vertical, 7)
                                .background(Design.background, in: RoundedRectangle(cornerRadius: 13))
                                .overlay(RoundedRectangle(cornerRadius: 13).stroke(Design.border, lineWidth: 1))
                        }
                        ForEach(store.attachments) { file in
                            HStack(spacing: 8) {
                                if let data = file.imageData, let image = NSImage(data: data) {
                                    Image(nsImage: image).resizable().scaledToFill().frame(width: 25, height: 25).clipShape(RoundedRectangle(cornerRadius: 6))
                                } else {
                                    Image(nsImage: NSWorkspace.shared.icon(for: UTType(filenameExtension: (file.label.name as NSString).pathExtension) ?? .data)).resizable().scaledToFit().frame(width: 25, height: 25)
                                }
                                Text(file.label.name).font(.ui(size: 12)).lineLimit(1).truncationMode(.middle).frame(width: 106, alignment: .leading).help(file.label.name)
                                Button { store.removeAttachment(file.id) } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .medium)).frame(width: 20, height: 24) }.buttonStyle(.plain).accessibilityLabel("Remove \(file.label.name)")
                            }.padding(.leading, 9).padding(.trailing, 4).padding(.vertical, 7)
                                .background(Design.background, in: RoundedRectangle(cornerRadius: 13))
                                .overlay(RoundedRectangle(cornerRadius: 13).stroke(Design.border, lineWidth: 1))
                        }
                    }.padding(2)
                }.padding(.horizontal, 14).padding(.bottom, 8)
            }
            if store.isReadingAttachments {
                HStack(spacing: 7) { ProgressView().controlSize(.small); Text("Reading attachments…").font(.ui(size: 11)).foregroundStyle(Design.muted); Spacer() }.padding(.horizontal, 18).padding(.bottom, 8)
            }
            if store.attachments.contains(where: { $0.label.kind == "reference" }) {
                Text("Some files are attached as references; their contents couldn’t be read. Export documents as PDF for analysis.").font(.ui(size: 10)).foregroundStyle(Design.muted).padding(.horizontal, 18).padding(.bottom, 8)
            }
            VStack(alignment: .leading, spacing: 10) {
                if speech.busy {
                    ComposerInput(text: $store.draft, height: $composerHeight, editable: false, onAttach: { store.attach($0) }) { }
                        .frame(height: composerHeight).padding(.horizontal, 2).padding(.top, 4)
                }
                HStack(alignment: .bottom, spacing: 10) {
                    if speech.busy {
                        Button { speech.stop(discard: true); store.draft = dictationOriginal } label: {
                            Image(systemName: "xmark").font(.system(size: 15)).frame(width: 28, height: 32)
                        }.buttonStyle(.plain).accessibilityLabel("Cancel dictation")
                    } else {
                    Button { store.chooseAttachments() } label: {
                        Image(systemName: "plus").font(.system(size: 20, weight: .light)).frame(width: 28, height: 32, alignment: .center).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(store.isSending || speech.busy).help("Attach files or a project folder").accessibilityLabel("Add attachment")
                    }
                    if !speech.busy {
                    ComposerInput(text: $store.draft, height: $composerHeight, editable: !speech.busy, onAttach: { store.attach($0) }) { store.send() }
                        .frame(height: composerHeight)
                        .overlay(alignment: .leading) {
                            if store.draft.isEmpty { Text(speech.busy ? "" : "Message Gemini Lite…").font(.ui(size: 13.5)).foregroundStyle(.tertiary).allowsHitTesting(false) }
                        }
                    }
                    if speech.busy {
                        Spacer(minLength: 0)
                        DictationWaveform(samples: speech.waveformSamples)
                            .frame(width: 160, height: 32).accessibilityLabel("Microphone audio level")
                        Spacer(minLength: 0)
                        Button { speech.stop() } label: {
                            Image(systemName: "stop.fill").font(.system(size: 11)).frame(width: 28, height: 28).overlay(Circle().stroke(Design.border, lineWidth: 1))
                        }.buttonStyle(.plain).accessibilityLabel("Finish dictation").help(speech.status)
                    } else {
                    Button {
                        let original = store.draft
                        dictationOriginal = original
                        let chatID = store.activeID
                        speech.toggle { transcript in guard store.activeID == chatID else { return }; store.draft = original + (original.isEmpty || transcript.isEmpty ? "" : " ") + transcript } onError: { store.error = $0 }
                    } label: { Image(systemName: speech.busy ? "stop.circle" : "mic").font(.system(size: 16)).foregroundStyle(speech.busy ? Color.red : Design.muted).frame(width: 26, height: 32) }.buttonStyle(.plain).disabled(store.isSending).help("Dictate a message").accessibilityLabel(speech.busy ? "Stop dictation" : "Start dictation")
                    }
                    if store.isSending {
                        Button { store.cancel() } label: { Image(systemName: "stop.fill").font(.ui(size: 11)).frame(width: 32, height: 32).background(Color.primary.opacity(0.08), in: Circle()) }.buttonStyle(.plain)
                    } else {
                        Button { store.send() } label: { Image(systemName: "arrow.up") }.buttonStyle(SendButtonStyle()).disabled((store.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && store.attachments.isEmpty) || speech.busy || store.isReadingAttachments).accessibilityLabel("Send message")
                    }
                }
            }.padding(.leading, 10).padding(.trailing, 6).padding(.vertical, 6).background(Design.background, in: RoundedRectangle(cornerRadius: 22)).overlay(RoundedRectangle(cornerRadius: 22).stroke(Design.adaptive(light: 0xdedee3, dark: 0x3c3c43), lineWidth: 1)).padding(.horizontal, chatColumnInset).padding(.bottom, 12)
                // Let content pass behind the upper curve, but cover the
                // lower curve and the gutter below the floating input.
                .background(alignment: .bottom) {
                    Design.background.frame(height: 22 + 12).allowsHitTesting(false)
                }
            }
            .frame(maxWidth: chatColumnWidth)
            .fixedSize(horizontal: false, vertical: true)
            .background {
                GeometryReader { geometry in
                    Color.clear.preference(key: ComposerDockHeight.self, value: geometry.size.height)
                }
            }
        }
        .onPreferenceChange(ComposerDockHeight.self) { composerDockHeight = $0 }
        .overlay { if dropTargeted { RoundedRectangle(cornerRadius: 16).stroke(Color.accentColor.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [5])).padding(6).allowsHitTesting(false) } }
        .onDrop(of: [UTType.fileURL], isTargeted: $dropTargeted) { providers in
            let chatID = store.activeID
            for provider in providers {
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    let url: URL?
                    if let value = item as? URL { url = value }
                    else if let data = item as? Data { url = URL(dataRepresentation: data, relativeTo: nil) }
                    else { url = nil }
                    if let url { Task { @MainActor in if store.activeID == chatID { store.attach([url]) } } }
                }
            }
            return !providers.isEmpty
        }
        .onChange(of: store.activeID) { _, _ in speech.stop() }
        .onDisappear { speech.stop() }
    }
    private var fileWorkspace: some View {
        SourceWorkspace().environmentObject(store)
    }
}
private struct DiagramProposals: View {
    @EnvironmentObject private var store: WorkspaceStore
    let artifacts: [DiagramArtifact]
    var body: some View {
        ForEach(artifacts) { artifact in
            if let comparisonID = artifact.diagram.cloudVariant?.comparisonID {
                let variants = artifacts.filter { $0.diagram.cloudVariant?.comparisonID == comparisonID }
                if variants.first?.id == artifact.id {
                    let current = variants.first(where: { $0.id == store.activeProposalID })
                        ?? variants.first(where: { $0.diagram.cloudVariant?.recommended == true })
                        ?? artifact
                    proposal(current).id(current.id)
                }
            } else {
                proposal(artifact)
            }
        }
    }

    private func proposal(_ artifact: DiagramArtifact) -> some View {
        let scene = store.activeProposalID == artifact.id ? store.canvasScene : artifact.scene
        return DiagramProposal(
            diagram: artifact.diagram,
            useCachedPreview: artifact.previewStyleVersion == ExcalidrawScene.currentPreviewStyleVersion || scene?.previewStyleVersion == ExcalidrawScene.currentPreviewStyleVersion,
            png: scene?.previewStyleVersion == ExcalidrawScene.currentPreviewStyleVersion ? (scene?.previewPNG ?? artifact.previewPNG) : artifact.previewPNG,
            onThumbnail: { store.cacheThumbnail($0, proposalID: artifact.id) }
        ) {
            store.openDiagram(artifact.diagram, proposalID: artifact.id)
        }
    }


}

struct DiagramProposal: View {
    @EnvironmentObject var store: WorkspaceStore
    let diagram: Architecture
    let useCachedPreview: Bool
    let png: String?
    let onThumbnail: (String) -> Void
    let onOpen: () -> Void
    private var image: NSImage? {
        guard let png, let encoded = png.split(separator: ",", maxSplits: 1).last, let data = Data(base64Encoded: String(encoded)) else { return nil }
        return NSImage(data: data)
    }
    var body: some View {
        Group {
            if useCachedPreview, let image {
                Button(action: onOpen) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(diagram.title).font(.ui(size: 12, weight: .medium)).lineLimit(2)
                        Image(nsImage: image).interpolation(.high).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 360)
                        HStack { Text("\(diagram.nodes.count) elements"); Spacer(); Text("Open canvas"); Image(systemName: "arrow.up.right") }.font(.ui(size: 10)).foregroundStyle(Design.muted)
                    }.padding(12).contentShape(Rectangle())
                }.buttonStyle(.plain)
            } else {
                ExcalidrawPanel(previewGraph: diagram, onThumbnail: onThumbnail)
                    .frame(height: diagram.nodes.count > 8 ? 360 : 270).allowsHitTesting(false)
                    .overlay { Color.clear.contentShape(Rectangle()).onTapGesture(perform: onOpen) }
            }
        }
        .background(Design.background).clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Design.border))
        .accessibilityLabel("Open architecture canvas: \(diagram.title)")
        .help("Open editable canvas")
    }
}

private struct NewChatIcon: View {
    var body: some View {
        GeometryReader { geometry in
            Path { path in
                path.move(to: CGPoint(x: 9, y: 4))
                path.addCurve(to: CGPoint(x: 3, y: 19), control1: CGPoint(x: -1, y: 5), control2: CGPoint(x: -1, y: 16))
                path.addCurve(to: CGPoint(x: 21, y: 13), control1: CGPoint(x: 8, y: 25), control2: CGPoint(x: 20, y: 23))
                path.move(to: CGPoint(x: 9, y: 14))
                path.addLine(to: CGPoint(x: 10.5, y: 9.5))
                path.addLine(to: CGPoint(x: 18, y: 2))
                path.addCurve(to: CGPoint(x: 21, y: 5), control1: CGPoint(x: 20.5, y: -0.5), control2: CGPoint(x: 23.5, y: 2.5))
                path.addLine(to: CGPoint(x: 13.5, y: 12.5))
                path.addLine(to: CGPoint(x: 9, y: 14))
            }
            .applying(CGAffineTransform(scaleX: geometry.size.width / 24, y: geometry.size.height / 24))
            .stroke(style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

private struct ComposerDockHeight: PreferenceKey {
    static let defaultValue: CGFloat = 56
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
