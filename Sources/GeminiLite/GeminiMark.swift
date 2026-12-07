import SwiftUI

struct GeminiMark: View {
    private var mark: NSImage? {
        guard let url = Bundle.module.url(forResource: "GeminiLite", withExtension: "png", subdirectory: "Brand") else { return nil }
        return NSImage(contentsOf: url)
    }
    var body: some View {
        if let mark { Image(nsImage: mark).resizable().scaledToFit().accessibilityHidden(true) }
    }
}
