import AppKit
import HexpadKit
import WebKit

/// Rendered Markdown preview for the selected tab.
///
/// A normal, non-modal utility window (like ``FunctionListWindowController``):
/// one reused instance per main window, closed from the View menu or its own
/// close button. The HTML comes from ``MarkdownRenderer`` in HexpadKit, so this
/// controller owns only the WebKit plumbing: a JavaScript-disabled web view,
/// and a navigation policy that hands real links to the system browser while
/// refusing every other scheme.
final class MarkdownPreviewWindowController: NSWindowController, WKNavigationDelegate {

    private let webView: WKWebView
    private var headings: [MarkdownHeading] = []
    private var pendingScrollAnchor: String?

    init() {
        let configuration = WKWebViewConfiguration()
        // The preview is static HTML; no script from a document may run.
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        webView = WKWebView(frame: .zero, configuration: configuration)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 600),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Markdown Preview"
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        super.init(window: window)
        webView.navigationDelegate = self
        window.contentView = webView
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Content

    /// Renders `document` into the preview.
    ///
    /// Nothing is shown for a missing document or a non-Markdown one; an
    /// oversized document gets a short message instead of a partial render.
    func update(document: DocumentModel?) {
        guard let document, Language(rawValue: document.language) == .markdown else {
            headings = []
            webView.loadHTMLString("", baseURL: nil)
            return
        }

        let rendered = MarkdownRenderer.render(document.text)
        headings = rendered.headings
        if rendered.isTruncated {
            loadHTML("<p>Preview truncated: document is too large.</p>")
        } else {
            loadHTML(rendered.html)
        }
    }

    func scrollToSourceLine(_ line: Int) {
        guard let anchor = MarkdownAnchorMap.anchorID(forLine: line, headings: headings) else { return }
        pendingScrollAnchor = anchor
        scrollToAnchor(anchor)
    }

    private func scrollToAnchor(_ anchor: String) {
        guard let data = try? JSONSerialization.data(withJSONObject: anchor, options: .fragmentsAllowed),
              let quoted = String(data: data, encoding: .utf8) else { return }
        webView.evaluateJavaScript("document.getElementById(\(quoted))?.scrollIntoView({block:\"start\"})")
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let anchor = pendingScrollAnchor {
            scrollToAnchor(anchor)
        }
    }

    /// Closes the panel without tearing the controller down, so the next
    /// toggle reuses the same window.
    func closePanel() {
        window?.close()
    }

    private func loadHTML(_ body: String) {
        let html = """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        </head>
        <body>
        \(body)
        </body>
        </html>
        """
        webView.loadHTMLString(html, baseURL: nil)
    }

    // MARK: - WKNavigationDelegate

    /// Link clicks leave the app only for web and mail schemes. Everything
    /// else (including the initial in-place load) is handled here: ordinary
    /// loads are allowed, unknown link schemes are dropped.
    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard navigationAction.navigationType == .linkActivated else {
            decisionHandler(.allow)
            return
        }
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }
        let scheme = url.scheme?.lowercased()
        if scheme == "http" || scheme == "https" || scheme == "mailto" {
            NSWorkspace.shared.open(url)
        }
        decisionHandler(.cancel)
    }
}
