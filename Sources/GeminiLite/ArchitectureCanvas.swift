import SwiftUI
import WebKit
import GeminiLiteCore

/// The official Excalidraw editor, running in the system WebKit engine.
struct ExcalidrawPanel: NSViewRepresentable {
    @EnvironmentObject var store: WorkspaceStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var theme = "light"
    var previewGraph: Architecture?
    var onThumbnail: ((String) -> Void)?
    func makeCoordinator() -> Coordinator { Coordinator(store: store, previewGraph: previewGraph, onThumbnail: onThumbnail) }
    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(context.coordinator, name: "nativeCanvas")
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = context.coordinator
        web.setValue(false, forKey: "drawsBackground")
        context.coordinator.webView = web
        context.coordinator.theme = theme
        context.coordinator.reduceMotion = reduceMotion
        if previewGraph == nil {
            let coordinator = context.coordinator
            store.canvasFlusher = { [weak coordinator] in try await coordinator?.flush() }
        }
        if let url = Bundle.module.url(forResource: "index", withExtension: "html", subdirectory: "Excalidraw") {
            web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else { store.error = "Excalidraw assets are missing. Run scripts/build-app.sh to rebuild the app." }
        return web
    }
    func updateNSView(_ web: WKWebView, context: Context) {
        context.coordinator.theme = theme
        context.coordinator.reduceMotion = reduceMotion
        context.coordinator.synchronize()
    }
    static func dismantleNSView(_ web: WKWebView, coordinator: Coordinator) {
        web.configuration.userContentController.removeScriptMessageHandler(forName: "nativeCanvas")
        web.stopLoading()
    }
    @MainActor final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        weak var webView: WKWebView?
        let store: WorkspaceStore
        let previewGraph: Architecture?
        let onThumbnail: ((String) -> Void)?
        var ready = false
        var loadedRevision: Int?
        var loadedTheme: String?
        var theme = "light"
        var reduceMotion = false
        init(store: WorkspaceStore, previewGraph: Architecture?, onThumbnail: ((String) -> Void)?) {
            self.store = store; self.previewGraph = previewGraph; self.onThumbnail = onThumbnail
        }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, message.frameInfo.request.url?.isFileURL == true,
                  let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
            switch type {
            case "ready": ready = true; synchronize()
            case "changed":
                guard previewGraph == nil, let json = body["json"] as? String, let revision = body["revision"] as? Int else { return }
                do { store.receiveScene(try ExcalidrawScene(json: json, previewPNG: body["previewPNG"] as? String), revision: revision) }
                catch { store.error = error.localizedDescription }
            case "askSelection":
                guard previewGraph == nil, let revision = body["revision"] as? Int, let prompt = body["prompt"] as? String,
                      let selection = body["selection"] as? [String: Any], let data = try? JSONSerialization.data(withJSONObject: selection), data.count <= 40_000 else { return }
                do {
                    var target = try JSONDecoder().decode(CanvasSelection.self, from: data)
                    if let preview = body["previewPNG"] as? String, preview.hasPrefix("data:image/png;base64,"), preview.utf8.count <= 480_000 {
                        target.previewPNG = preview
                    }
                    store.askAboutCanvas(target, prompt: prompt, revision: revision)
                }
                catch { store.error = error.localizedDescription }
            case "selectCloudVariant":
                guard previewGraph == nil, let revision = body["revision"] as? Int,
                      let id = (body["id"] as? String).flatMap(UUID.init(uuidString:)) else { return }
                store.switchCloudVariant(to: id, revision: revision)
            case "openPricing":
                guard previewGraph == nil, let raw = body["url"] as? String, let url = URL(string: raw),
                      url.scheme == "https", url.host == "cloud.google.com", url.user == nil, url.password == nil,
                      url.query == nil, url.fragment == nil,
                      url.path.hasSuffix("/pricing") || ["/products/calculator", "/vpc/network-pricing"].contains(url.path) else { return }
                NSWorkspace.shared.open(url)
            case "thumbnail": if let png = body["image"] as? String { onThumbnail?(png) }
            case "error": store.error = "Excalidraw: \(String((body["message"] as? String ?? "Could not load the canvas.").prefix(250)))"
            default: break
            }
        }
        func synchronize() {
            guard ready, let web = webView else { return }
            let revision = previewGraph == nil ? store.canvasRevision : 0
            if loadedRevision != revision {
                loadedRevision = revision; loadedTheme = theme
                do {
                    let graph = previewGraph ?? store.graph
                    let graphData = try JSONEncoder().encode(graph)
                    let object = try JSONSerialization.jsonObject(with: graphData)
                    let isEditor = previewGraph == nil
                    let cloudVariants: [[String: Any]] = isEditor ? store.canvasCloudVariants.compactMap { artifact in
                        guard let variant = artifact.diagram.cloudVariant else { return nil }
                        return [
                            "id": artifact.id.uuidString, "label": variant.provider.label,
                            "rationale": variant.rationale, "recommended": variant.recommended,
                            "selected": artifact.id == store.activeProposalID
                        ]
                    } : []
                    let payload: [String: Any] = [
                        "graph": object, "scene": isEditor ? (store.canvasScene?.json as Any? ?? NSNull()) : NSNull(),
                        "revision": revision, "theme": theme, "reduceMotion": reduceMotion,
                        "mode": isEditor ? "editor" : "preview", "cloudVariants": cloudVariants
                    ]
                    let json = String(decoding: try JSONSerialization.data(withJSONObject: payload), as: UTF8.self)
                    Task { [weak self] in
                        do { _ = try await web.callAsyncJavaScript("return await window.nativeCanvas.load(payload);", arguments: ["payload": json], in: nil, contentWorld: .page) }
                        catch { self?.store.error = "Could not open Excalidraw: \(error.localizedDescription)" }
                    }
                } catch { store.error = error.localizedDescription }
            } else if loadedTheme != theme {
                loadedTheme = theme
                Task { _ = try? await web.callAsyncJavaScript("window.nativeCanvas.setTheme(theme); return true;", arguments: ["theme": theme], in: nil, contentWorld: .page) }
            }
        }
        func flush() async throws -> ExcalidrawScene? {
            guard ready, let web = webView else { return nil }
            let value = try await web.callAsyncJavaScript("return await window.nativeCanvas.flush();", arguments: [:], in: nil, contentWorld: .page)
            guard let json = value as? String, let data = json.data(using: .utf8), let result = try JSONSerialization.jsonObject(with: data) as? [String: Any], let scene = result["json"] as? String else { return nil }
            return try ExcalidrawScene(json: scene, previewPNG: result["previewPNG"] as? String)
        }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            // Local editor only. Provider credentials never enter this web view.
            return action.request.url?.isFileURL == true ? .allow : .cancel
        }
    }
}
