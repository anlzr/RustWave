import SwiftUI
import WebKit

// A site-rendered fallback. No scripts injected, no access to the SoundCloud session.
struct GeniusBrowser:UIViewRepresentable {
    let url:URL
    func makeCoordinator()->Delegate {Delegate()}
    final class Delegate:NSObject,WKNavigationDelegate {
        func webView(_ webView:WKWebView,decidePolicyFor navigationAction:WKNavigationAction,decisionHandler:@escaping (WKNavigationActionPolicy)->Void){
            if navigationAction.targetFrame?.isMainFrame==false {decisionHandler(.allow);return}
            guard let destination=navigationAction.request.url,destination.scheme=="https",
                  let host=destination.host,host=="genius.com" || host.hasSuffix(".genius.com") else {
                decisionHandler(.cancel);return
            }
            decisionHandler(.allow)
        }
    }
    func makeUIView(context:Context)->WKWebView {
        let configuration=WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        let browser=WKWebView(frame:.zero,configuration:configuration)
        browser.navigationDelegate=context.coordinator
        browser.allowsBackForwardNavigationGestures=true
        browser.load(URLRequest(url:url))
        return browser
    }
    func updateUIView(_ view:WKWebView,context:Context){}
    static func dismantleUIView(_ view:WKWebView,coordinator:Delegate){view.stopLoading();view.navigationDelegate=nil}
}
