import AppKit
import WebKit

@MainActor final class Renderer: NSObject, WKNavigationDelegate {
    var done = false
    let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 1024, height: 1024))
    let output: URL
    init(output: URL) { self.output = output; super.init(); web.navigationDelegate = self }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            let config = WKSnapshotConfiguration(); config.rect = CGRect(x: 0, y: 0, width: 1024, height: 1024); config.snapshotWidth = 1024
            webView.takeSnapshot(with: config) { image, error in
                defer { self.done = true }
                guard let image, let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff), let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("SVG rendering failed: \(String(describing: error))") }
                do { try png.write(to: self.output) } catch { fatalError(error.localizedDescription) }
            }
        }
    }
}
try MainActor.assumeIsolated {
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let brand = root.appendingPathComponent("Sources/GeminiLite/Resources/Brand")
let svg = try String(contentsOf: brand.appendingPathComponent("GeminiLite.svg"), encoding: .utf8)
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let renderer = Renderer(output: brand.appendingPathComponent("GeminiLite.png"))
renderer.web.setValue(false, forKey: "drawsBackground")
renderer.web.loadHTMLString("<html><head><style>html,body{margin:0;background:transparent;width:1024px;height:1024px}svg{width:1024px;height:1024px}</style></head><body>\(svg)</body></html>", baseURL: brand)
let deadline = Date().addingTimeInterval(30)
while !renderer.done && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
if !renderer.done { fatalError("SVG render timed out") }

}
