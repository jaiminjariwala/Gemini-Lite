import AppKit
import XCTest
@testable import GeminiLite

@MainActor final class ChatTextTests: XCTestCase {
    func testArchitectureReply() throws {
        let reply = ChatTextView.render("### Recommendation\n- **Redis** for hot links\n- Pub/Sub")
        XCTAssertEqual(reply.string, "Recommendation\n•\tRedis for hot links\n•\tPub/Sub")
        let font = try XCTUnwrap(reply.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        XCTAssertGreaterThan(font.pointSize, 13)
        let style = try XCTUnwrap(reply.attribute(.paragraphStyle, at: reply.length - 1, effectiveRange: nil) as? NSParagraphStyle)
        XCTAssertGreaterThan(style.headIndent, 0)
        XCTAssertTrue(ChatTextView.render("```sh\n### literal\n```").string.contains("### literal"))
    }

    func testSelectionPreservesCopyAndFirstResponder() throws {
        let view = ChatTextView(frame: NSRect(x: 0, y: 0, width: 440, height: 150))
        view.isEditable = false; view.isSelectable = true
        view.setContent("Copy these **selected words** from the response.", sourceID: UUID(), rendersMarkdown: true)
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = view
        defer { window.close() }
        window.makeKeyAndOrderFront(nil); window.makeFirstResponder(view)
        let range = (view.string as NSString).range(of: "selected words")
        view.setSelectedRange(range)
        XCTAssertTrue(window.firstResponder === view)
        XCTAssertEqual(view.selectedRange(), range)
        let clipboard = NSPasteboard.general
        let original = (clipboard.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        }
        defer {
            clipboard.clearContents()
            let items = original.map { values in
                let item = NSPasteboardItem()
                for (type, data) in values { item.setData(data, forType: type) }
                return item
            }
            if !items.isEmpty { clipboard.writeObjects(items) }
        }
        view.copy(nil)
        XCTAssertEqual(clipboard.string(forType: .string), "selected words")
    }
    func testPromptSelectionClearsOutsideAndSharesItsNativeMenuWithDelete() throws {
        let view = ChatTextView(frame: NSRect(x: 20, y: 20, width: 180, height: 70))
        view.isEditable = false; view.isSelectable = true
        let prompt = "Copy **this** prompt"
        view.setContent(prompt, sourceID: UUID())
        XCTAssertEqual(view.string, prompt)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 150),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(view)
        defer { window.close() }
        let range = (view.string as NSString).range(of: "Copy")
        func click(at point: NSPoint, type: NSEvent.EventType = .leftMouseDown) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                                            windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                            clickCount: 1, pressure: 1))
        }
        view.setSelectedRange(range)
        view.clearSelectionIfOutside(try click(at: NSPoint(x: 30, y: 40)))
        XCTAssertEqual(view.selectedRange(), range)
        view.clearSelectionIfOutside(try click(at: NSPoint(x: 280, y: 40)))
        XCTAssertEqual(view.selectedRange().length, 0)

        var didDelete = false
        view.onDelete = { didDelete = true }
        view.setSelectedRange(range)
        let event = try click(at: NSPoint(x: 30, y: 78), type: .rightMouseDown)
        let menu = try XCTUnwrap(view.menu(for: event))
        let delete = try XCTUnwrap(menu.item(withTitle: "Delete message and response"))
        XCTAssertTrue(menu.items.contains { $0.action == #selector(NSText.copy(_:)) })
        XCTAssertTrue(NSApp.sendAction(try XCTUnwrap(delete.action), to: delete.target, from: delete))
        XCTAssertTrue(didDelete)
    }

    func testReplyMeasuresAllWrappedLinesWithoutChangingItsDrawingContainer() throws {
        let view = ChatTextView(frame: NSRect(x: 0, y: 0, width: 500, height: 250))
        view.setContent("Here is an architecture design for building a scalable URL shortener on Google Cloud using serverless components.",
                        sourceID: UUID(), rendersMarkdown: true)
        let drawing = try XCTUnwrap(view.textContainer)
        drawing.lineFragmentPadding = 0
        drawing.containerSize = NSSize(width: 500, height: 250)
        let narrow = view.sizeForChat(width: 250)
        let wide = view.sizeForChat(width: 500)
        XCTAssertGreaterThan(narrow.height, wide.height)
        XCTAssertEqual(drawing.containerSize, NSSize(width: 500, height: 250))
        drawing.containerSize = NSSize(width: 250, height: CGFloat.greatestFiniteMagnitude)
        let layout = try XCTUnwrap(view.layoutManager)
        layout.ensureLayout(for: drawing)
        XCTAssertGreaterThanOrEqual(narrow.height, layout.usedRect(for: drawing).maxY)
    }

    func testNativeResponseLayoutWrapsAndPreservesLinksAndCode() throws {
        let rendered = ChatTextView.render("**Bold** and `code` with [link](https://example.com).\nNext line.")
        XCTAssertEqual(rendered.string, "Bold and code with link.\nNext line.")
        let text = rendered.string as NSString
        XCTAssertNotNil(rendered.attribute(.link, at: text.range(of: "link").location, effectiveRange: nil))
        let font = try XCTUnwrap(rendered.attribute(.font, at: text.range(of: "code").location, effectiveRange: nil) as? NSFont)
        XCTAssertTrue(font.isFixedPitch)
        let view = ChatTextView(frame: NSRect(x: 0, y: 0, width: 240, height: 400))
        view.textStorage?.setAttributedString(ChatTextView.render(String(repeating: "A response with wrapped words. ", count: 10)))
        let manager = try XCTUnwrap(view.layoutManager), container = try XCTUnwrap(view.textContainer)
        container.containerSize = NSSize(width: 240, height: CGFloat.greatestFiniteMagnitude)
        manager.ensureLayout(for: container)
        XCTAssertGreaterThan(manager.usedRect(for: container).height, 100)
    }
}
