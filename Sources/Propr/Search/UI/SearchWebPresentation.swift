import AppKit
import WebKit

/// Request Google's narrow layout without modifying the results page.
@MainActor
enum SearchWebPresentation {
    // Desktop Google reserves a left column wider than the lookup panel can spare.
    private static let mobileSafariUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) "
        + "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1"

    static func makeConfiguration(for provider: SearchProvider) -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()

        let preferences = WKWebpagePreferences()
        preferences.allowsContentJavaScript = true
        configuration.defaultWebpagePreferences = preferences

        if let script = provider.injectedJS {
            configuration.userContentController.addUserScript(WKUserScript(
                source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true
            ))
        }
        return configuration
    }

    static func makeWebView(for provider: SearchProvider) -> WKWebView {
        let webView = WKWebView(frame: .zero, configuration: makeConfiguration(for: provider))
        if provider == .google { webView.customUserAgent = mobileSafariUserAgent }
        return webView
    }
}
