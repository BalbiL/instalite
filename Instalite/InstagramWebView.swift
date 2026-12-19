import SwiftUI
import WebKit
import SafariServices

@MainActor
final class WebViewStore: ObservableObject {
    weak var webView: WKWebView?

    func reload() {
        webView?.reload()
    }

    func goHome() {
        guard let url = URL(string: "https://www.instagram.com/") else { return }
        webView?.load(URLRequest(url: url))
    }

    func reapplyScripts(css: String, js: String) {
        guard let webView else { return }
        InstagramWebView.installUserScripts(on: webView.configuration.userContentController, css: css, js: js)
        webView.reload()
    }

    func clearWebCache(includeCookies: Bool) async {
        let dataStore = WKWebsiteDataStore.default()
        var types: Set<String> = [
            WKWebsiteDataTypeDiskCache,
            WKWebsiteDataTypeMemoryCache,
            WKWebsiteDataTypeOfflineWebApplicationCache,
            WKWebsiteDataTypeFetchCache
        ]
        if includeCookies {
            types = WKWebsiteDataStore.allWebsiteDataTypes()
        }
        await dataStore.removeData(ofTypes: types, modifiedSince: .distantPast)
        if includeCookies {
            goHome()
        } else {
            reload()
        }
    }
}

struct InstagramWebView: UIViewRepresentable {
    @ObservedObject var store: WebViewStore
    let css: String
    let js: String
    let scriptRevision: UUID
    let onOpenExternalURL: (URL) -> Void

    static let homeURL = URL(string: "https://www.instagram.com/")!

    func makeCoordinator() -> Coordinator {
        Coordinator(onOpenExternalURL: onOpenExternalURL)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.applicationNameForUserAgent = "Version/17.0 Mobile/15E148 Safari/604.1"

        Self.installUserScripts(on: configuration.userContentController, css: css, js: js)

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = .systemBackground
        webView.scrollView.backgroundColor = .systemBackground
        webView.scrollView.contentInsetAdjustmentBehavior = .automatic

        store.webView = webView
        context.coordinator.lastAppliedRevision = scriptRevision

        webView.load(URLRequest(url: Self.homeURL))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        if context.coordinator.lastAppliedRevision != scriptRevision {
            context.coordinator.lastAppliedRevision = scriptRevision
            Self.installUserScripts(on: webView.configuration.userContentController, css: css, js: js)
            webView.reload()
        }
    }

    static func installUserScripts(on controller: WKUserContentController, css: String, js: String) {
        controller.removeAllUserScripts()

        if !css.isEmpty {
            let escapedCSS = css
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "`", with: "\\`")
                .replacingOccurrences(of: "${", with: "\\${")

            let cssInjector = """
            (function() {
                const css = `\(escapedCSS)`;
                function injectStyle() {
                    let style = document.getElementById('instalite-custom-css');
                    if (!style) {
                        style = document.createElement('style');
                        style.id = 'instalite-custom-css';
                        (document.head || document.documentElement).appendChild(style);
                    }
                    if (style.textContent !== css) {
                        style.textContent = css;
                    }
                }
                injectStyle();
                document.addEventListener('DOMContentLoaded', injectStyle, { once: true });
            })();
            """

            let cssScript = WKUserScript(
                source: cssInjector,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true
            )
            controller.addUserScript(cssScript)
        }

        if !js.isEmpty {
            let jsScript = WKUserScript(
                source: js,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true
            )
            controller.addUserScript(jsScript)
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let onOpenExternalURL: (URL) -> Void
        var lastAppliedRevision: UUID?

        private let allowedHostSuffixes = [
            "instagram.com",
            "cdninstagram.com",
            "facebook.com",
            "fbcdn.net",
            "accounts.google.com",
            "appleid.apple.com"
        ]

        init(onOpenExternalURL: @escaping (URL) -> Void) {
            self.onOpenExternalURL = onOpenExternalURL
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }

            let scheme = (url.scheme ?? "").lowercased()
            if scheme == "instagram" {
                // Empêche les popups d'ouverture vers l'app Instagram officielle
                decisionHandler(.cancel)
                return
            }

            guard scheme == "http" || scheme == "https" else {
                decisionHandler(.allow)
                return
            }

            // Déballe les redirections externes l.instagram.com/?u=...
            if let unwrapped = Self.unwrapInstagramRedirect(url) {
                DispatchQueue.main.async {
                    self.onOpenExternalURL(unwrapped)
                }
                decisionHandler(.cancel)
                return
            }

            let host = (url.host ?? "").lowercased()

            // Blocage natif du flux infini /reels/ et de l'onglet Reels des profils
            if isInstagramHost(host) && isBlockedReelsPath(url.path) {
                decisionHandler(.cancel)
                DispatchQueue.main.async {
                    webView.load(URLRequest(url: InstagramWebView.homeURL))
                }
                return
            }

            // Liens externes cliqués -> ouverture dans SFSafariViewController
            if navigationAction.navigationType == .linkActivated && !isAllowedHost(host) {
                DispatchQueue.main.async {
                    self.onOpenExternalURL(url)
                }
                decisionHandler(.cancel)
                return
            }

            decisionHandler(.allow)
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            guard let url = navigationAction.request.url else { return nil }

            if let unwrapped = Self.unwrapInstagramRedirect(url) {
                DispatchQueue.main.async {
                    self.onOpenExternalURL(unwrapped)
                }
                return nil
            }

            let host = (url.host ?? "").lowercased()
            if isAllowedHost(host) {
                if isInstagramHost(host) && isBlockedReelsPath(url.path) {
                    webView.load(URLRequest(url: InstagramWebView.homeURL))
                } else {
                    webView.load(navigationAction.request)
                }
            } else {
                DispatchQueue.main.async {
                    self.onOpenExternalURL(url)
                }
            }
            return nil
        }

        private func isInstagramHost(_ host: String) -> Bool {
            host == "instagram.com" || host.hasSuffix(".instagram.com")
        }

        private func isAllowedHost(_ host: String) -> Bool {
            allowedHostSuffixes.contains { suffix in
                host == suffix || host.hasSuffix(".\(suffix)")
            }
        }

        private func isBlockedReelsPath(_ path: String) -> Bool {
            let lower = path.lowercased()
            if lower == "/reels" || lower.hasPrefix("/reels/") {
                return true
            }
            if lower.hasSuffix("/reels") || lower.hasSuffix("/reels/") {
                return true
            }
            return false
        }

        private static func unwrapInstagramRedirect(_ url: URL) -> URL? {
            guard (url.host ?? "").lowercased() == "l.instagram.com",
                  let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  let rawTarget = components.queryItems?.first(where: { $0.name == "u" })?.value,
                  let targetURL = URL(string: rawTarget) else {
                return nil
            }
            return targetURL
        }
    }
}

struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let controller = SFSafariViewController(url: url)
        controller.dismissButtonStyle = .done
        return controller
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}
