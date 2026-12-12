import AppKit
import SwiftUI

struct ChatText: NSViewRepresentable {
    let markdown: String
    let sourceID: UUID
    var rendersMarkdown = false
    var onDelete: (() -> Void)? = nil
    func makeNSView(context: Context) -> ChatTextView {
        let view = ChatTextView()
        view.isEditable = false; view.isSelectable = true; view.isRichText = true
        view.drawsBackground = false; view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.isHorizontallyResizable = false; view.isVerticallyResizable = false
        view.minSize = .zero
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.selectedTextAttributes = [.backgroundColor: NSColor.selectedTextBackgroundColor, .foregroundColor: NSColor.selectedTextColor]
        updateNSView(view, context: context)
        return view
    }
    func updateNSView(_ view: ChatTextView, context: Context) {
        view.onDelete = onDelete
        view.setContent(markdown, sourceID: sourceID, rendersMarkdown: rendersMarkdown)
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView view: ChatTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        return view.sizeForChat(width: width)
    }
    static func dismantleNSView(_ view: ChatTextView, coordinator: ()) {
        view.clearSelection()
    }
}

@MainActor final class ChatTextView: NSTextView {
    private var rendersMarkdown = false
    private var sourceID = UUID()
    private var source = ""
    private var outsideClickMonitor: Any?
    private var windowFocusObserver: NSObjectProtocol?
    var onDelete: (() -> Void)?
    private lazy var measurementContainer: NSTextContainer = {
        let container = NSTextContainer(size: .zero)
        container.lineFragmentPadding = 0
        let manager = NSLayoutManager()
        manager.addTextContainer(container)
        textStorage?.addLayoutManager(manager)
        return container
    }()
    func sizeForChat(width: CGFloat) -> CGSize {
        guard let storage = textStorage else { return NSSize(width: width, height: 18) }
        let textWidth: CGFloat
        if rendersMarkdown {
            textWidth = width
        } else {
            let ideal = storage.boundingRect(
                with: NSSize(width: width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin]
            ).width
            textWidth = min(width, max(1, ceil(ideal) + 1))
        }
        // SwiftUI can ask for several widths before placing the view. Measure
        // without changing the container used for drawing or text selection.
        let container = measurementContainer
        guard let manager = container.layoutManager else { return NSSize(width: textWidth, height: 18) }
        container.containerSize = NSSize(width: textWidth, height: .greatestFiniteMagnitude)
        manager.ensureLayout(for: container)
        let height = ceil(manager.usedRect(for: container).maxY)
        return NSSize(width: textWidth, height: max(18, height))
    }
    func setContent(_ markdown: String, sourceID: UUID, rendersMarkdown: Bool = false) {
        guard source != markdown || self.sourceID != sourceID || self.rendersMarkdown != rendersMarkdown else { return }
        self.rendersMarkdown = rendersMarkdown
        clearSelection()
        source = markdown; self.sourceID = sourceID
        textStorage?.setAttributedString(Self.render(markdown, parsesMarkdown: rendersMarkdown))
        setAccessibilityLabel(rendersMarkdown ? "Response text" : "Sent message")
    }
    static func render(_ markdown: String, parsesMarkdown: Bool = true) -> NSAttributedString {
        guard parsesMarkdown else { return inline(markdown, parsesMarkdown: false) }
        let output = NSMutableAttributedString()
        var fence: String?
        for (index, line) in markdown.components(separatedBy: "\n").enumerated() {
            if index > 0 { output.append(NSAttributedString(string: "\n")) }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let marker = fence {
                if trimmed.hasPrefix(marker) { fence = nil; continue }
                output.append(NSAttributedString(string: line, attributes: [
                    .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular),
                    .foregroundColor: NSColor(Design.text), .backgroundColor: NSColor(Design.subtle)
                ]))
                continue
            }
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                fence = String(trimmed.prefix(3))
                continue
            }
            let style = NSMutableParagraphStyle()
            style.lineSpacing = 5
            let content: NSMutableAttributedString
            if let heading = line.wholeMatch(of: /^ {0,3}(#{1,6})[ \t]+(.+)$/) {
                content = inline(String(heading.2))
                let size = CGFloat(max(14, 19 - heading.1.count))
                content.addAttribute(.font, value: NSFont.systemFont(ofSize: size, weight: .semibold),
                                     range: NSRange(location: 0, length: content.length))
                style.paragraphSpacing = 4
            } else if let item = line.wholeMatch(of: /^([ \t]*)([-+*]|[0-9]+[.)])[ \t]+(.+)$/) {
                let marker = item.2.count == 1 ? "•" : String(item.2)
                content = inline(marker + "\t", parsesMarkdown: false)
                content.append(inline(String(item.3)))
                style.firstLineHeadIndent = CGFloat(min(item.1.count, 12)) * 7
                style.headIndent = style.firstLineHeadIndent + max(17, CGFloat(marker.count * 9 + 5))
                style.tabStops = [NSTextTab(textAlignment: .left, location: style.headIndent)]
                style.paragraphSpacing = 5
            } else {
                content = inline(line)
            }
            content.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: content.length))
            output.append(content)
        }
        return output
    }

    private static func inline(_ markdown: String, parsesMarkdown: Bool = true) -> NSMutableAttributedString {
        let parsed = parsesMarkdown
            ? (try? AttributedString(markdown: markdown, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(markdown)
            : AttributedString(markdown)
        let result = NSMutableAttributedString(string: String(parsed.characters))
        let paragraph = NSMutableParagraphStyle(); paragraph.lineSpacing = 5
        let font = NSFont(name: "Inter-Regular", size: 13) ?? .systemFont(ofSize: 13)
        result.addAttributes([.font: font, .foregroundColor: NSColor(Design.text), .paragraphStyle: paragraph], range: NSRange(location: 0, length: result.length))
        var start = 0
        for run in parsed.runs {
            let range = NSRange(location: start, length: String(parsed.characters[run.range]).utf16.count)
            start += range.length
            let intent = run.inlinePresentationIntent ?? []
            if intent.contains(.code) {
                result.addAttributes([.font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular), .backgroundColor: NSColor(Design.subtle)], range: range)
            } else {
                var traits: NSFontTraitMask = []
                if intent.contains(.stronglyEmphasized) { traits.insert(.boldFontMask) }
                if intent.contains(.emphasized) { traits.insert(.italicFontMask) }
                if !traits.isEmpty { result.addAttribute(.font, value: NSFontManager.shared.convert(font, toHaveTrait: traits), range: range) }
            }
            if intent.contains(.strikethrough) { result.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: range) }
            if let link = run.link { result.addAttribute(.link, value: link, range: range) }
        }
        return result
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        super.mouseDown(with: event)
        selectionDidChange()
    }
    override func keyUp(with event: NSEvent) { super.keyUp(with: event); selectionDidChange() }
    override func cancelOperation(_ sender: Any?) { clearSelection() }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { clearSelection() }
    }
    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu()
        if onDelete != nil {
            let delete = NSMenuItem(title: "Delete message and response", action: #selector(deleteMessage), keyEquivalent: "")
            delete.target = self
            if !menu.items.isEmpty { menu.insertItem(.separator(), at: 0) }
            menu.insertItem(delete, at: 0)
        }
        return menu
    }
    private func selectionDidChange() {
        if selectedRange().length == 0 {
            clearSelection()
            return
        }
        if outsideClickMonitor == nil {
            outsideClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
                self?.clearSelectionIfOutside(event)
                return event
            }
            if let window {
                windowFocusObserver = NotificationCenter.default.addObserver(
                    forName: NSWindow.didResignKeyNotification, object: window, queue: .main
                ) { [weak self] _ in
                    Task { @MainActor [weak self] in self?.clearSelection() }
                }
            }
        }
    }
    func clearSelectionIfOutside(_ event: NSEvent) {
        if event.window === window, bounds.contains(convert(event.locationInWindow, from: nil)) { return }
        clearSelection()
    }
    func clearSelection() {
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        outsideClickMonitor = nil
        if let windowFocusObserver { NotificationCenter.default.removeObserver(windowFocusObserver) }
        windowFocusObserver = nil
        let range = selectedRange()
        if range.length > 0 { setSelectedRange(NSRange(location: range.location, length: 0)) }
    }
    @objc private func deleteMessage() {
        clearSelection()
        onDelete?()
    }
}
