import SwiftUI
import AppKit
import UniformTypeIdentifiers

private struct FileNode: Identifiable {
    let path: String
    var id: String { path }
    var name: String { (path as NSString).lastPathComponent }
    var children: [FileNode]?
    static func tree(_ paths: [String], prefix: String = "") -> [FileNode] {
        let groups = Dictionary(grouping: paths) { String($0.dropFirst(prefix.count).split(separator: "/").first ?? "") }
        return groups.map { name, paths in
            let path = prefix + name, nested = paths.filter { $0 != prefix + name }
            return FileNode(path: path, children: nested.isEmpty ? nil : tree(nested, prefix: path + "/"))
        }.sorted { a, b in
            if (a.children != nil) != (b.children != nil) { return a.children != nil }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }
}
struct SourceWorkspace: View {
    @EnvironmentObject var store: WorkspaceStore
    var body: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 0) {
                if let project = store.project {
                    HStack {
                        Image(systemName: "folder")
                        Text(project.name).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                        Button { store.importFolder(showReview: false) } label: { Image(systemName: "folder.badge.plus") }.buttonStyle(.plain).help("Open another folder")
                    }.font(.ui(size: 11, weight: .medium)).padding(10)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 1) {
                            ForEach(FileNode.tree(project.files.map(\.path))) { node in FileNodeRow(node: node) }
                        }.padding(5)
                    }
                    Button("\(store.selectedFiles.count) files in context") { store.showProject = true }.buttonStyle(.plain).font(.ui(size: 10)).foregroundStyle(.secondary).padding(10)
                } else { Button("Import a project…") { store.importFolder(showReview: false) }.padding() }
            }.frame(minWidth: 140, idealWidth: 180, maxWidth: 250)
            VStack(alignment: .leading, spacing: 0) {
                if let file = store.project?.files.first(where: { $0.path == store.selectedFile }) {
                    Text(file.path.replacingOccurrences(of: "/", with: "  ›  ")).font(.ui(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).padding(10)
                    Rectangle().fill(Design.border).frame(height: 0.5)
                    SourceCodeView(source: file.content, path: file.path)
                } else { Text("Select a source file to inspect it.").font(.ui(size: 12)).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity) }
            }.frame(minWidth: 100, maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
private struct FileNodeRow: View {
    @EnvironmentObject var store: WorkspaceStore
    let node: FileNode
    @State private var expanded = true
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Button {
                if node.children != nil { expanded.toggle() } else { store.selectedFile = node.path }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right").font(.system(size: 8)).frame(width: 9).opacity(node.children == nil ? 0 : 1)
                    Image(nsImage: NSWorkspace.shared.icon(for: node.children != nil ? .folder : UTType(filenameExtension: (node.name as NSString).pathExtension) ?? .sourceCode)).resizable().scaledToFit().frame(width: 15, height: 15)
                    Text(node.name).font(.ui(size: 11)).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                }.padding(.horizontal, 5).frame(height: 25).contentShape(Rectangle()).background(store.selectedFile == node.path ? Color.primary.opacity(0.07) : .clear, in: RoundedRectangle(cornerRadius: 5))
            }.buttonStyle(.plain).help(node.path)
            if expanded, let children = node.children { ForEach(children) { child in FileNodeRow(node: child) }.padding(.leading, 13) }
        }
    }
}
struct SourceCodeView: NSViewRepresentable {
    let source: String
    let path: String
    @Environment(\.colorScheme) private var scheme
    func makeNSView(context: Context) -> CodeEditorContainer {
        let scroll = NSScrollView(); scroll.hasVerticalScroller = true; scroll.hasHorizontalScroller = true; scroll.autohidesScrollers = true; scroll.drawsBackground = false
        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 1000, height: 500))
        text.isEditable = false; text.isSelectable = true; text.drawsBackground = false
        text.isHorizontallyResizable = true; text.isVerticallyResizable = true
        text.autoresizingMask = [.width]; text.textContainerInset = NSSize(width: 12, height: 12)
        text.textContainer?.widthTracksTextView = false
        text.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        text.setAccessibilityLabel("Source code")
        scroll.documentView = text
        return CodeEditorContainer(scroll: scroll, text: text)
    }
    func updateNSView(_ editor: CodeEditorContainer, context: Context) {
        let scroll = editor.scroll
        guard let text = scroll.documentView as? NSTextView else { return }
        let key = path + String(source.hashValue) + String(scheme == .dark)
        guard text.identifier?.rawValue != key else { return }
        text.identifier = NSUserInterfaceItemIdentifier(key)
        let paragraph = NSMutableParagraphStyle(); paragraph.lineSpacing = 3; paragraph.defaultTabInterval = 28; paragraph.tabStops = []
        let code = NSMutableAttributedString(string: source, attributes: [.font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular), .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph])
        func color(_ light: UInt32, _ dark: UInt32) -> NSColor {
            let hex = scheme == .dark ? dark : light
            return NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
        let keyword = color(0xb92e70, 0xfc5fa3), type = color(0x8b36d7, 0xd0a8ff)
        let symbol = color(0x27677e, 0x67b7a4), string = color(0xc43b32, 0xfc6a5d)
        let number = color(0x286fbd, 0xd0bf69), comment = color(0x7f8c98, 0x7f8c98)
        let rules: [(String, NSColor)] = [
            (#"\b[A-Z][A-Za-z0-9_]*\b"#, type),
            (#"\b[a-z_$][\w$]*(?=\s*\()|(?<=\.)[a-zA-Z_$][\w$]*"#, symbol),
            (#"\b(?:import|from|export|default|const|let|var|function|func|return|if|else|for|while|class|struct|enum|protocol|public|private|static|async|await|try|catch|throw|throws|new|extends|interface|type|true|false|null|nil|undefined|self|this|def|in|guard|case|switch|break|package)\b"#, keyword),
            (#"\b\d+(?:\.\d+)?\b"#, number),
            (#"\"(?:\\.|[^\"\\])*\"|'(?:\\.|[^'\\])*'|`(?:\\.|[^`\\])*`"#, string),
            (#"//[^\n]*|/\*[\s\S]*?\*/|<!--[\s\S]*?-->"#, comment)
        ]
        text.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        for (pattern, color) in rules {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            for match in regex.matches(in: source, range: NSRange(location: 0, length: code.length)) { code.addAttribute(.foregroundColor, value: color, range: match.range) }
        }
        text.textStorage?.setAttributedString(code)
        text.layoutManager?.ensureLayout(for: text.textContainer!)
        if let container = text.textContainer, let layout = text.layoutManager {
            let used = layout.usedRect(for: container)
            text.setFrameSize(NSSize(width: max(scroll.contentSize.width, used.width + 24), height: max(scroll.contentSize.height, used.height + 24)))
        }
        scroll.contentView.scroll(to: .zero); scroll.reflectScrolledClipView(scroll.contentView)
        text.needsDisplay = true; editor.gutter.needsDisplay = true
    }
}
final class CodeEditorContainer: NSView {
    let scroll: NSScrollView
    let gutter: CodeGutter
    private var observer: NSObjectProtocol?
    init(scroll: NSScrollView, text: NSTextView) {
        self.scroll = scroll; self.gutter = CodeGutter(text: text)
        super.init(frame: .zero)
        addSubview(scroll); addSubview(gutter)
        scroll.contentView.postsBoundsChangedNotifications = true
        observer = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: .main) { [weak gutter] _ in
            MainActor.assumeIsolated { gutter?.needsDisplay = true }
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() {
        super.layout()
        gutter.frame = NSRect(x: 0, y: 0, width: 42, height: bounds.height)
        scroll.frame = NSRect(x: 42, y: 0, width: max(0, bounds.width - 42), height: bounds.height)
        gutter.needsDisplay = true
    }
}
final class CodeGutter: NSView {
    weak var text: NSTextView?
    override var isFlipped: Bool { true }
    init(text: NSTextView) { self.text = text; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        guard let text, let layout = text.layoutManager, !text.string.isEmpty else { return }
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular), .foregroundColor: NSColor.secondaryLabelColor]
        let source = text.string as NSString
        var position = 0, line = 1
        while position < source.length {
            let glyph = layout.glyphIndexForCharacter(at: position)
            let box = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let y = box.minY + text.textContainerOrigin.y - text.visibleRect.minY
            if y > bounds.maxY { break }
            if y + box.height >= 0 {
                let label = "\(line)" as NSString
                label.draw(at: NSPoint(x: 37 - label.size(withAttributes: attrs).width, y: y + 1), withAttributes: attrs)
            }
            position = NSMaxRange(source.lineRange(for: NSRange(location: position, length: 0))); line += 1
        }
    }
}
