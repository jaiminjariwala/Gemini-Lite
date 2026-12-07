import SwiftUI
import CoreText

enum Design {
    static let background = adaptive(light: 0xffffff, dark: 0x171719)
    static let subtle = adaptive(light: 0xf7f7f8, dark: 0x222225)
    static let border = adaptive(light: 0xececef, dark: 0x303035)
    static let text = adaptive(light: 0x1a1a1c, dark: 0xededee)
    static let muted = adaptive(light: 0x6b6b73, dark: 0x97979f)
    static func adaptive(light: Int, dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(red: CGFloat((hex >> 16) & 255)/255, green: CGFloat((hex >> 8) & 255)/255, blue: CGFloat(hex & 255)/255, alpha: 1)
        })
    }
    static func registerFonts() {
        if let url = Bundle.module.url(forResource: "Inter", withExtension: "ttf") { CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil) }
    }
}
extension Font {
    static func ui(size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        if design == .monospaced { return .system(size: size, weight: weight, design: design) }
        return .custom("Inter-Regular", size: size).weight(weight)
    }
}
struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.ui(size: 12)).foregroundStyle(Design.text).padding(.horizontal, 9).padding(.vertical, 5)
            .background(configuration.isPressed ? Design.border : Design.subtle, in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(Design.border, lineWidth: 1))
    }
}
struct ChromeButton: View {
    let symbol: String
    let help: String
    var active = false
    let action: () -> Void
    var body: some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 15, weight: .regular)).foregroundStyle(Design.muted).frame(width: 28, height: 28).background(active ? Design.subtle : .clear, in: RoundedRectangle(cornerRadius: 8)) }.buttonStyle(.plain).help(help)
    }
}
struct ThinDivider: View {
    var vertical = false
    var body: some View { Rectangle().fill(Design.adaptive(light: 0xc8c8cf, dark: 0x38383e)).frame(width: vertical ? 0.25 : nil, height: vertical ? nil : 0.5) }
}
struct WorkspaceFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration.font(.ui(size: 12)).textFieldStyle(.plain).padding(.horizontal, 8).padding(.vertical, 6)
            .background(Design.background, in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(Design.border, lineWidth: 1))
    }
}

/// Uses the desktop and windows behind this window as the blur source.
/// Do not place an opaque SwiftUI background beneath this view.
struct SidebarBackdrop: NSViewRepresentable {
    final class BackgroundEffect: NSVisualEffectView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> NSVisualEffectView {
        let effect = BackgroundEffect()
        effect.material = .underWindowBackground
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.alphaValue = 1
        return effect
    }
    func updateNSView(_ effect: NSVisualEffectView, context: Context) {}
}
struct WindowTransparency: NSViewRepresentable {
    final class HostView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.isOpaque = false
            window?.backgroundColor = .clear
            window?.titlebarAppearsTransparent = true
        }
    }
    func makeNSView(context: Context) -> HostView { HostView() }
    func updateNSView(_ view: HostView, context: Context) {
        view.window?.isOpaque = false
        view.window?.backgroundColor = .clear
    }
}

struct SendButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 17, weight: .regular))
            .foregroundStyle(Color.black).frame(width: 32, height: 32)
            .background(Color(red: 0.66, green: 0.81, blue: 1), in: Circle())
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Circle())
    }
}
struct PanelResizeHandle: NSViewRepresentable {
    let label: String
    let onDrag: (CGFloat) -> Void
    let onEnd: () -> Void
    final class HandleView: NSView {
        var dragStartX: CGFloat?
        var onDrag: (CGFloat) -> Void = { _ in }
        var onEnd: () -> Void = {}
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
        override func mouseDown(with event: NSEvent) { dragStartX = NSEvent.mouseLocation.x }
        override func mouseDragged(with event: NSEvent) {
            if let start = dragStartX { onDrag(NSEvent.mouseLocation.x - start) }
        }
        override func mouseUp(with event: NSEvent) {
            if let start = dragStartX { onDrag(NSEvent.mouseLocation.x - start) }
            dragStartX = nil; onEnd(); NSCursor.arrow.set()
        }
    }
    func makeNSView(context: Context) -> HandleView {
        let view = HandleView()
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.splitter)
        view.setAccessibilityLabel(label)
        view.onDrag = onDrag; view.onEnd = onEnd
        return view
    }
    func updateNSView(_ view: HandleView, context: Context) { view.onDrag = onDrag; view.onEnd = onEnd }
}
