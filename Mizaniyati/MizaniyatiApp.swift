import SwiftUI
import WebKit

// ميزانيتي: the monthly budget web app (web/index.html) running inside a native iPhone app.
// The page is copied into the app at build time (see the "Copy web app" build phase),
// so the app and the web version always come from the same file.

@main
struct MizaniyatiApp: App {
    var body: some Scene {
        WindowGroup {
            BudgetWebView()
                .ignoresSafeArea(.container, edges: .bottom)
                .background(Color(red: 0, green: 70 / 255, blue: 60 / 255).ignoresSafeArea())
        }
    }
}

/// Keeps a copy of the budget in the app's Documents folder, so it survives
/// WebKit clearing its storage and is included in the iPhone's backups.
enum BudgetFile {
    static var url: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("budget.json")
    }

    static func load() -> String? {
        try? String(contentsOf: url, encoding: .utf8)
    }

    static func save(_ json: String) {
        try? json.write(to: url, atomically: true, encoding: .utf8)
    }
}

struct BudgetWebView: UIViewRepresentable {
    static let scheme = "mizaniyati"
    static let storageKey = "budget.v1"

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        // Serve the page from a fixed origin so its saved data (localStorage) stays put.
        config.setURLSchemeHandler(context.coordinator, forURLScheme: Self.scheme)

        let content = WKUserContentController()
        content.add(context.coordinator, name: "store")
        content.add(context.coordinator, name: "copy")
        // If WebKit's copy is missing, put back the one kept in Documents before the page reads it.
        if let saved = BudgetFile.load(), let literal = Self.jsString(saved) {
            let js = "try{if(!localStorage.getItem('\(Self.storageKey)'))localStorage.setItem('\(Self.storageKey)',\(literal))}catch(e){}"
            content.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        config.userContentController = content

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.allowsBackForwardNavigationGestures = false
        webView.load(URLRequest(url: URL(string: "\(Self.scheme)://localhost/index.html")!))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    /// A JavaScript string literal for `text`.
    static func jsString(_ text: String) -> String? {
        guard let data = try? JSONEncoder().encode(text) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    final class Coordinator: NSObject, WKURLSchemeHandler, WKScriptMessageHandler {
        // Serves index.html from the app bundle.
        func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
            guard let url = task.request.url,
                  let file = Bundle.main.url(forResource: "index", withExtension: "html"),
                  let data = try? Data(contentsOf: file) else {
                task.didFailWithError(URLError(.fileDoesNotExist))
                return
            }
            let response = HTTPURLResponse(
                url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store"])!
            task.didReceive(response)
            task.didReceive(data)
            task.didFinish()
        }

        func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}

        // Messages from the page: "store" = the whole budget after each change, "copy" = text for the clipboard.
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let text = message.body as? String else { return }
            switch message.name {
            case "store": BudgetFile.save(text)
            case "copy": UIPasteboard.general.string = text
            default: break
            }
        }
    }
}
