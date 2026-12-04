import SwiftUI
import WebKit

struct WebContentView: UIViewRepresentable {
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> WKWebView {
        let controller = WKUserContentController()
        controller.add(context.coordinator, name: "zhmusicBridge")

        let configuration = WKWebViewConfiguration()
        configuration.userContentController = controller
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []

        let webView = WKWebView(frame: .zero, configuration: configuration)
        context.coordinator.webView = webView
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.allowsBackForwardNavigationGestures = false

        AudioPlayerManager.shared.externalCommandHandler = { [weak webView] command, value in
            let script: String
            switch command {
            case "play": script = "window.resumePlayback && window.resumePlayback();"
            case "pause": script = "window.pausePlayback && window.pausePlayback();"
            case "next": script = "window.playTrackById && window.getNextTrackId && window.playTrackById(window.getNextTrackId(), 0, true);"
            case "previous": script = "window.playTrackById && window.getPrevTrackId && window.playTrackById(window.getPrevTrackId(), 0, true);"
            case "seek":
                let seconds = value ?? 0
                script = "window.currentTrackId && window.playTrackById && window.playTrackById(window.currentTrackId, \(seconds), false);"
            default: return
            }
            webView?.evaluateJavaScript(script)
        }

        // XcodeGen copies the listed web resources to the app bundle root.
        // Loading from the root also keeps relative manifest/script URLs valid.
        guard let htmlURL = Bundle.main.url(forResource: "index", withExtension: "html") else {
            webView.loadHTMLString(
                "<html><body style=\"background:#000;color:#fff;font:20px -apple-system;padding:24px\">Не удалось загрузить интерфейс ZHMusic.</body></html>",
                baseURL: Bundle.main.bundleURL
            )
            return webView
        }
        webView.loadFileURL(htmlURL, allowingReadAccessTo: Bundle.main.bundleURL)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        AudioPlayerManager.shared.externalCommandHandler = nil
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "zhmusicBridge")
        webView.stopLoading()
    }

    final class Coordinator: NSObject, WKScriptMessageHandler {
        weak var webView: WKWebView?

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "zhmusicBridge",
                  let body = message.body as? [String: Any],
                  let type = body["type"] as? String else { return }

            Task { @MainActor in
                let player = AudioPlayerManager.shared
                switch type {
                case "nowPlaying":
                    player.updateExternalNowPlaying(
                        id: body["id"] as? String ?? "web-track",
                        title: body["title"] as? String ?? "ZHMusic",
                        artist: body["artist"] as? String ?? "ZHMusic",
                        lyrics: body["lyrics"] as? String ?? "",
                        activeLine: body["line"] as? String,
                        coverUrl: body["coverUrl"] as? String ?? "",
                        position: Self.number(body["position"]),
                        duration: Self.number(body["duration"]),
                        isPlaying: body["isPlaying"] as? Bool ?? false
                    )
                case "play":
                    player.updateExternalPlayback(isPlaying: true)
                case "pause":
                    player.updateExternalPlayback(isPlaying: false)
                default:
                    break
                }
            }
        }

        private static func number(_ value: Any?) -> Double {
            if let value = value as? Double { return value }
            if let value = value as? NSNumber { return value.doubleValue }
            return 0
        }
    }
}
