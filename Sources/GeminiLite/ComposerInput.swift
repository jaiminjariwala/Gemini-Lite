import SwiftUI

/// A plain native text view with explicit line metrics, avoiding TextField's
/// built-in baseline/padding that shifted the custom-font placeholder down.
struct ComposerInput: NSViewRepresentable {
    @Binding var text: String
    @Binding var height: CGFloat
    var editable = true
    var onAttach: (([URL]) -> Void)? = nil
    let onSubmit: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView(); scroll.drawsBackground = false; scroll.borderType = .noBorder
        scroll.hasVerticalScroller = false
        scroll.verticalScrollElasticity = .none
        let view = CenteredTextView()
        view.isRichText = false; view.drawsBackground = false; view.isAutomaticQuoteSubstitutionEnabled = false; view.isAutomaticDashSubstitutionEnabled = false
        view.font = NSFont(name: "Inter-Regular", size: 13.5) ?? .systemFont(ofSize: 13.5)
        view.textColor = .labelColor; view.insertionPointColor = .labelColor
        view.isVerticallyResizable = true; view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]; view.textContainer?.widthTracksTextView = true
        view.textContainer?.lineFragmentPadding = 0
        view.textContainerInset = NSSize(width: 0, height: 7)
        view.attachFiles = { urls in context.coordinator.parent.onAttach?(urls) }
        view.registerForDraggedTypes([.fileURL])
        view.delegate = context.coordinator
        view.setAccessibilityLabel("Message Gemini Lite")
        scroll.documentView = view
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let view = scroll.documentView as? CenteredTextView else { return }
        let changed = view.string != text
        if changed {
            view.string = text
            view.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        }
        view.textColor = .labelColor; view.insertionPointColor = .labelColor
        view.isEditable = editable
        view.frame.size.width = scroll.contentSize.width
        context.coordinator.measure(view)
        if changed { context.coordinator.revealSelection(view) }
    }
    final class CenteredTextView: NSTextView {
        var attachFiles: (([URL]) -> Void)?
        override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
            if sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) { return .copy }
            return super.draggingEntered(sender)
        }
        override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
            if let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty { attachFiles?(urls); return true }
            return super.performDragOperation(sender)
        }

        override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 32) }
    }
    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ComposerInput
        init(_ parent: ComposerInput) { self.parent = parent }
        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.text = view.string; measure(view); revealSelection(view)
        }
        func measure(_ view: NSTextView) {
            guard let container = view.textContainer, let manager = view.layoutManager else { return }
            manager.ensureLayout(for: container)
            let content = max(18, manager.usedRect(for: container).height)
            let next = min(180, max(32, ceil(content) + 12))
            view.textContainerInset.height = content < 24 ? max(0, (32 - content)/2) : 6
            view.frame.size.height = max(next, content + 12)
            if abs(parent.height - next) > 0.5 { DispatchQueue.main.async { [weak self] in self?.parent.height = next } }
        }
        func revealSelection(_ view: NSTextView) {
            // Run after the height binding has resized the composer upward.
            DispatchQueue.main.async { [weak view] in
                guard let view else { return }
                view.enclosingScrollView?.layoutSubtreeIfNeeded()
                view.scrollRangeToVisible(view.selectedRange())
            }
        }
        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)), !NSEvent.modifierFlags.contains(.shift) {
                parent.onSubmit(); return true
            }
            return false
        }
    }
}
