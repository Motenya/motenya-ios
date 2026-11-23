import Foundation

/// An `html` message body as an inert page: a Content-Security-Policy that allows no network, no
/// scripts and no frames (inline styles and `data:` images only), ahead of the document so it
/// applies to all of it.
enum InertHTML {
    static func page(for document: String) -> String {
        """
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src data:; font-src data:; script-src 'none'; frame-src 'none'; form-action 'none'; base-uri 'none'">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>:root { color-scheme: light dark; } body { font: -apple-system-body; margin: 0; overflow-wrap: anywhere; } img { max-width: 100%; height: auto; }</style>
        \(document)
        """
    }
}

#if canImport(UIKit)
import SwiftUI
import UIKit
import WebKit

/// Renders an `html` body with JavaScript off, a non-persistent data store, no loads beyond the
/// document itself, and links opened outside the app.
struct HTMLMessageView: View {
    let document: String
    @State private var height: CGFloat = 44

    var body: some View {
        InertWebView(document: document, height: $height)
            .frame(height: height)
    }
}

private struct InertWebView: UIViewRepresentable {
    let document: String
    @Binding var height: CGFloat

    func makeCoordinator() -> Coordinator { Coordinator(height: $height) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.dataDetectorTypes = []
        configuration.allowsInlineMediaPlayback = false
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.allowsLinkPreview = false
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        load(webView, context: context)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        if context.coordinator.loadedDocument != document { load(webView, context: context) }
    }

    private func load(_ webView: WKWebView, context: Context) {
        context.coordinator.loadedDocument = document
        // No base URL: the page is `about:blank`, with no access to files or any origin.
        webView.loadHTMLString(InertHTML.page(for: document), baseURL: nil)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var loadedDocument: String?
        private let height: Binding<CGFloat>

        init(height: Binding<CGFloat>) {
            self.height = height
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else { return decisionHandler(.cancel) }
            if url.scheme == "about", navigationAction.navigationType == .other {
                return decisionHandler(.allow)
            }
            if navigationAction.navigationType == .linkActivated, ["https", "http", "mailto", "tel"].contains(url.scheme?.lowercased() ?? "") {
                UIApplication.shared.open(url)
            }
            decisionHandler(.cancel)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            let measured = webView.scrollView.contentSize.height
            if measured > 0, abs(measured - height.wrappedValue) > 1 { height.wrappedValue = measured }
        }
    }
}
#endif
