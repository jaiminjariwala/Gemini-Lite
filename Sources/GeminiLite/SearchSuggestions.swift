import SwiftUI
import WebKit

/// Displays the provider's supplied search-entry-point styling in an isolated,
/// nonpersistent web view. Website scripts and arbitrary navigation are disabled.
struct SearchSuggestions: NSViewRepresentable {
    let html: String
    @Binding var height: CGFloat
    final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: SearchSuggestions
        var loaded = ""
        init(_ parent: SearchSuggestions) { self.parent = parent }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            webView.evaluateJavaScript("Math.max(document.body.scrollHeight, document.documentElement.scrollHeight)") { [weak self] result, _ in
                if let n = result as? Double { Task { @MainActor in self?.parent.height = min(320, max(60, n)) } }
            }
        }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            if action.navigationType == .linkActivated {
                if let url = action.request.url, url.scheme == "https", url.user == nil, url.password == nil { NSWorkspace.shared.open(url) }
                decisionHandler(.cancel)
            } else { decisionHandler(action.request.url?.scheme == "about" ? .allow : .cancel) }
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration(); config.websiteDataStore = .nonPersistent(); config.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: .zero, configuration: config); view.navigationDelegate = context.coordinator; view.setValue(false, forKey: "drawsBackground"); return view
    }
    func updateNSView(_ view: WKWebView, context: Context) {
        context.coordinator.parent = self
        guard context.coordinator.loaded != html else { return }; context.coordinator.loaded = html
        let csp = "default-src 'none'; style-src 'unsafe-inline'; img-src data: https://www.gstatic.com https://www.google.com; base-uri 'none'; form-action 'none'; script-src 'none'"
        view.loadHTMLString("<!doctype html><html><head><meta name='viewport' content='width=device-width'><meta http-equiv='Content-Security-Policy' content=\"\(csp)\"></head><body style='margin:0'>\(html)</body></html>", baseURL: nil)
    }
}
