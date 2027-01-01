// Copyright © 2026 Hemal Modi. All rights reserved.

import SwiftUI
import WebKit

/// Shows a saved comparison. Scripts are off and nothing outside the page can load.
struct CompareView: View {
    let id: UUID
    var body: some View {
        Group {
            if let html = try? String(contentsOf:ComparePage.file(id),encoding:.utf8) { LocalPage(html:html).ignoresSafeArea(edges:.bottom) }
            else { ContentUnavailableView("Comparison unavailable",systemImage:"doc",description:Text("Unlock this iPhone and try again, or ask Opalo to compare them again.")) }
        }
        .skydivePage().privacySensitive()
        .navigationTitle("Comparison").navigationBarTitleDisplayMode(.inline)
        .toolbar { if ComparePage.exists(id) { ShareLink(item:ComparePage.file(id)) } }
    }
}

private struct LocalPage: UIViewRepresentable {
    let html: String
    func makeCoordinator() -> Guard { Guard() }
    func makeUIView(context: Context) -> WKWebView {
        let setup = WKWebViewConfiguration()
        setup.websiteDataStore = .nonPersistent()
        setup.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame:.zero,configuration:setup)
        view.isOpaque = false; view.backgroundColor = .black; view.scrollView.backgroundColor = .black
        view.navigationDelegate = context.coordinator
        view.loadHTMLString(html,baseURL:nil)
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {}

    final class Guard: NSObject, WKNavigationDelegate {
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            action.request.url?.absoluteString == "about:blank" ? .allow : .cancel
        }
    }
}
