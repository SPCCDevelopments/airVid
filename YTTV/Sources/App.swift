import SwiftUI
import WebKit
import AVFoundation

@main
struct YTTVApp: App {
    @StateObject private var browser = Browser()
    var body: some Scene {
        WindowGroup {
            ZStack(alignment: .topTrailing) {
                WebViewWrapper(webView: browser.webView).ignoresSafeArea()
                Menu {
                    Button("Reload") { browser.load() }
                    ForEach(browser.userAgents.indices, id: \.self) { i in
                        Button((i == browser.index ? "✓ " : "") + browser.userAgents[i].0) {
                            browser.select(i)
                        }
                    }
                    Button("Clear website data") { browser.clearData() }
                } label: {
                    Image(systemName: "gearshape.fill")
                        .padding(10)
                        .background(Color.black.opacity(0.35))
                        .foregroundColor(.white)
                        .clipShape(Circle())
                }
                .padding(12)
            }
            .background(Color.black.ignoresSafeArea())
            .statusBar(hidden: true)
        }
    }
}

struct WebViewWrapper: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

final class Browser: ObservableObject {
    // Different TV-style user agents. If one doesn't give the TV layout, try the next.
    let userAgents: [(String, String)] = [
        ("Smart TV (Tizen)",
         "Mozilla/5.0 (Linux; Tizen 2.3) AppleWebKit/538.1 (KHTML, like Gecko)Version/2.3 TV Safari/538.1"),
        ("Smart TV (Samsung 2019)",
         "Mozilla/5.0 (SMART-TV; Linux; Tizen 5.0) AppleWebKit/537.36 (KHTML, like Gecko) SamsungBrowser/2.2 Chrome/63.0.3239.84 TV Safari/537.36"),
        ("Game console (PS5)",
         "Mozilla/5.0 (PlayStation; PlayStation 5/2.26) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/13.0 Safari/605.1.15"),
    ]
    @Published var index = 0
    let webView: WKWebView

    init() {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        webView = WKWebView(frame: .zero, configuration: cfg)
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.backgroundColor = .black
        webView.isOpaque = false
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        UIApplication.shared.isIdleTimerDisabled = true
        webView.customUserAgent = userAgents[0].1
        load()
    }

    func select(_ i: Int) {
        index = i
        webView.customUserAgent = userAgents[i].1
        load()
    }

    func load() {
        webView.load(URLRequest(url: URL(string: "https://www.youtube.com/tv")!))
    }

    func clearData() {
        let store = WKWebsiteDataStore.default()
        store.fetchDataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes()) { records in
            store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: records) { self.load() }
        }
    }
}
