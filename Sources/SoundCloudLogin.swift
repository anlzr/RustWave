import SwiftUI
import WebKit
import UIKit

// Вход происходит на самом сайте SoundCloud внутри изолированного окна приложения.
// Пароль остаётся в форме сайта; RustWave получает только cookie oauth_token после входа.
struct SoundCloudLogin:View {
    let onToken:(String)->Void
    let onCancel:()->Void
    var body:some View {
        NavigationStack {
            VStack(spacing:0) {
                Text("Войдите в SoundCloud на этой странице. Для входа через Google откроется отдельное окно. После входа окна закроются сами.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .frame(maxWidth:.infinity).padding(.horizontal,16).padding(.vertical,10)
                Divider()
                SoundCloudLoginWeb(onToken:onToken).ignoresSafeArea(.container,edges:.bottom)
            }
            .navigationTitle("Вход в SoundCloud")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar{ToolbarItem(placement:.cancellationAction){Button("Закрыть",action:onCancel)}}
        }
    }
}

struct SoundCloudLoginWeb:UIViewRepresentable {
    let onToken:(String)->Void
    func makeCoordinator()->Coordinator {Coordinator(onToken:onToken)}
    func makeUIView(context:Context)->WKWebView {
        let configuration=WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        let browser=WKWebView(frame:.zero,configuration:configuration)
        browser.navigationDelegate=context.coordinator
        browser.uiDelegate=context.coordinator
        browser.allowsBackForwardNavigationGestures=true
        context.coordinator.start(browser)
        guard let address=URL(string:"https://soundcloud.com/signin") else{return browser}
        browser.load(URLRequest(url:address))
        return browser
    }
    func updateUIView(_ view:WKWebView,context:Context){}
    static func dismantleUIView(_ view:WKWebView,coordinator:Coordinator) {
        coordinator.stop()
        view.stopLoading()
        view.navigationDelegate=nil
        view.uiDelegate=nil
    }

    final class Coordinator:NSObject,WKNavigationDelegate,WKUIDelegate {
        private let onToken:(String)->Void
        private weak var browser:WKWebView?
        private var popup:WKWebView?
        private var popupNav:UINavigationController?
        private var poll:Timer?
        private var delivered=false
        private var stopped=false

        init(onToken:@escaping (String)->Void) {self.onToken=onToken}
        deinit {poll?.invalidate()}

        func start(_ browser:WKWebView) {
            self.browser=browser
            stopped=false
            let timer=Timer.scheduledTimer(withTimeInterval:0.4,repeats:true){[weak self] _ in
                Task { @MainActor in self?.check()}
            }
            RunLoop.main.add(timer,forMode:.common)
            poll=timer
        }
        func stop() {
            stopped=true
            poll?.invalidate()
            poll=nil
            dismissPopup(animated:false)
        }
        func check() {
            guard !delivered,!stopped,let store=browser?.configuration.websiteDataStore.httpCookieStore else{return}
            store.getAllCookies {[weak self] cookies in
                let values=cookies.map{(name:$0.name,domain:$0.domain,value:$0.value)}
                guard let self,let token=AuthLink.soundCloudToken(values) else{return}
                Task { @MainActor in self.deliver(token)}
            }
        }
        private func deliver(_ token:String) {
            guard !delivered,!stopped else{return}
            delivered=true
            stop()
            onToken(token)
        }
        func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!) {check()}
        func webView(_ webView:WKWebView,createWebViewWith configuration:WKWebViewConfiguration,for navigationAction:WKNavigationAction,windowFeatures:WKWindowFeatures,completionHandler:@escaping (WKWebView?)->Void) {
            guard webView === browser,popup == nil,!stopped,let host=topController(webView.window?.rootViewController) else {
                completionHandler(nil)
                return
            }
            // WebKit передаёт конфигурацию, связанную с исходным окном: у новой страницы работают window.opener и общее хранилище cookie.
            let child=WKWebView(frame:.zero,configuration:configuration)
            child.navigationDelegate=self
            child.uiDelegate=self
            child.allowsBackForwardNavigationGestures=true
            let page=SoundCloudPopupController(browser:child)
            page.onClose={[weak self] in self?.dismissPopup(animated:true)}
            let nav=UINavigationController(rootViewController:page)
            nav.modalPresentationStyle = .fullScreen
            popup=child;popupNav=nav
            host.present(nav,animated:true)
            completionHandler(child)
        }
        func webViewDidClose(_ webView:WKWebView) {
            if webView === popup {dismissPopup(animated:true)}
        }
        private func topController(_ base:UIViewController?)->UIViewController? {
            guard var top=base else{return nil}
            while let next=top.presentedViewController {top=next}
            if let nav=top as? UINavigationController,let visible=nav.visibleViewController {return topController(visible)}
            if let tabs=top as? UITabBarController,let selected=tabs.selectedViewController {return topController(selected)}
            return top
        }
        private func dismissPopup(animated:Bool) {
            guard let nav=popupNav else {popup=nil;return}
            popup?.stopLoading()
            popup?.navigationDelegate=nil
            popup?.uiDelegate=nil
            popup=nil;popupNav=nil
            if nav.presentingViewController != nil {nav.dismiss(animated:animated)}
        }
    }
}

final class SoundCloudPopupController:UIViewController {
    private let browser:WKWebView
    var onClose:(()->Void)?
    init(browser:WKWebView) {
        self.browser=browser
        super.init(nibName:nil,bundle:nil)
    }
    required init?(coder:NSCoder) {fatalError("init(coder:) has not been implemented")}
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor=UIColor.systemBackground
        navigationItem.title="Вход в SoundCloud"
        navigationItem.rightBarButtonItem=UIBarButtonItem(title:"Закрыть",style:.done,target:self,action:#selector(close))
        browser.frame=view.bounds
        browser.autoresizingMask=[.flexibleWidth,.flexibleHeight]
        view.addSubview(browser)
    }
    @objc private func close(){onClose?()}
}
