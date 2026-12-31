import AppKit
import WebKit

@MainActor
final class LookupBrowserToolbar: NSView {
    private weak var webView: WKWebView?
    private var observations: [NSKeyValueObservation] = []
    private let domain = NSTextField(labelWithString: "")
    private lazy var back = button("chevron.left", "Back (⌘[)", #selector(goBack))
    private lazy var forward = button("chevron.right", "Forward (⌘])", #selector(goForward))
    private lazy var reload = button("arrow.clockwise", "Reload (⌘R)", #selector(reloadPage))
    private lazy var external = button("arrow.up.forward.square", "Open in default browser", #selector(openExternally))

    override init(frame: NSRect) {
        super.init(frame: frame)
        isHidden = true
        domain.textColor = .secondaryLabelColor
        domain.font = .systemFont(ofSize: 12)
        domain.alignment = .center
        // Keep the domain suffix visible even for a long chain of subdomains.
        domain.lineBreakMode = .byTruncatingHead
        domain.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        domain.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let row = NSStackView(views: [back, forward, reload, domain, external])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 4
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func button(_ symbol: String, _ label: String, _ action: Selector) -> NSButton {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: label) ?? NSImage()
        let button = NSButton(image: image, target: self, action: action)
        button.isBordered = false
        button.toolTip = label
        button.widthAnchor.constraint(equalToConstant: 24).isActive = true
        button.heightAnchor.constraint(equalToConstant: 24).isActive = true
        return button
    }

    func bind(_ webView: WKWebView?) {
        observations.removeAll()
        self.webView = webView
        isHidden = webView == nil
        refresh()
        guard let webView else { return }

        func observe<Value>(_ key: KeyPath<WKWebView, Value>) -> NSKeyValueObservation {
            webView.observe(key, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.refresh() }
            }
        }
        observations = [observe(\.url), observe(\.canGoBack), observe(\.canGoForward)]
    }

    private func refresh() {
        back.isEnabled = webView?.canGoBack == true
        forward.isEnabled = webView?.canGoForward == true
        let url = webView?.url
        domain.stringValue = url?.host() ?? ""
        domain.toolTip = url?.absoluteString
        external.isEnabled = url.map { LookupNavigation.isWebURL($0) } ?? false
    }

    func performShortcut(_ event: NSEvent) -> Bool {
        guard webView != nil, event.type == .keyDown,
              event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command
        else { return false }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "[": goBack()
        case "]": goForward()
        case "r": reloadPage()
        default: return false
        }
        return true
    }

    @objc private func goBack() { webView?.goBack() }
    @objc private func goForward() { webView?.goForward() }
    @objc private func reloadPage() { webView?.reload() }

    @objc private func openExternally() {
        guard let url = webView?.url, LookupNavigation.isWebURL(url) else { return }
        NSWorkspace.shared.open(url)
    }
}
