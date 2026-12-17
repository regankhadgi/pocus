import SwiftUI
import UIKit
import WebKit

struct PhoneCompanionView: UIViewRepresentable {
    let pairing: WiFiPairing

    func makeCoordinator() -> Coordinator {
        Coordinator(pairing: pairing)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.addUserScript(WKUserScript(
            source: "window.pocusNativeFocusSound = true;", injectionTime: .atDocumentStart, forMainFrameOnly: true
        ))
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.underPageBackgroundColor = UIColor(red: 0.063, green: 0.082, blue: 0.071, alpha: 1)
        webView.load(URLRequest(url: pairing.url, cachePolicy: .reloadIgnoringLocalCacheData))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let pairing: WiFiPairing

        init(pairing: WiFiPairing) {
            self.pairing = pairing
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            let allowed = navigationAction.targetFrame?.isMainFrame == true
                && navigationAction.request.url.map(pairing.contains) == true
            decisionHandler(allowed ? .allow : .cancel)
        }
    }
}
