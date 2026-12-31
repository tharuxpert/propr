import AppKit
import WebKit

enum LookupNavigation: Equatable {
    case allow, loadHere, openExternally, cancel

    static func isWebURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http"
        else { return false }
        return !(url.host() ?? "").isEmpty
    }

    static func route(
        _ url: URL, clicked: Bool, command: Bool, newWindow: Bool
    ) -> Self {
        guard isWebURL(url) else { return .cancel }
        if clicked && command { return .openExternally }
        // Keep target="_blank" links in this view, but don't let scripted popups replace it.
        if newWindow { return clicked ? .loadHere : .cancel }
        return .allow
    }
}

/// One browsing history per lookup. A fresh search or source change ends the session.
@MainActor
final class LookupBrowser: NSObject, WKNavigationDelegate {
    let toolbar = LookupBrowserToolbar(frame: .zero)
    private var current: WKWebView?
    private let spinner: NSProgressIndicator
    var onInitialFailure: (() -> Void)?

    init(spinner: NSProgressIndicator) {
        self.spinner = spinner
        super.init()
        toolbar.isHidden = true
    }

    func show(_ url: URL, in container: NSView) {
        close()
        let view = SearchWebPresentation.makeWebView(for: .google)
        current = view
        view.navigationDelegate = self
        view.allowsBackForwardNavigationGestures = true
        view.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: container.topAnchor),
            view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            view.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        toolbar.bind(view)
        spinner.startAnimation(nil)
        view.load(URLRequest(url: url))
    }

    func close() {
        guard let view = current else { return }
        current = nil
        toolbar.bind(nil)
        view.navigationDelegate = nil
        view.stopLoading()
        view.removeFromSuperview()
        spinner.stopAnimation(nil)
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor action: WKNavigationAction
    ) async -> WKNavigationActionPolicy {
        guard current === webView, let url = action.request.url else { return .cancel }
        let clicked = action.navigationType == .linkActivated
        // Subframes may need non-network resources such as about:blank.
        if action.targetFrame?.isMainFrame == false && !clicked { return .allow }
        switch LookupNavigation.route(
            url, clicked: clicked, command: action.modifierFlags.contains(.command),
            newWindow: action.targetFrame == nil
        ) {
        case .allow: return .allow
        case .loadHere: webView.load(action.request)
        case .openExternally: NSWorkspace.shared.open(url)
        case .cancel: break
        }
        return .cancel
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        guard current === webView else { return }
        spinner.startAnimation(nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard current === webView else { return }
        spinner.stopAnimation(nil)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleFailure(error, in: webView)
    }

    func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        handleFailure(error, in: webView)
    }

    private func handleFailure(_ error: Error, in view: WKWebView) {
        guard current === view, (error as? URLError)?.code != .cancelled else { return }
        spinner.stopAnimation(nil)
        // A failed link leaves the previous page and its history available.
        guard view.backForwardList.currentItem == nil else { return }
        close()
        onInitialFailure?()
    }
}
