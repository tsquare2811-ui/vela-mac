import Combine
import SwiftUI
import AppKit
import WebKit

struct TMDBVideo: Decodable, Identifiable, Hashable {
    let key: String
    let name: String?
    let site: String
    let type: String
    let official: Bool?

    var id: String { key }
    var thumbURL: URL? { URL(string: "https://i.ytimg.com/vi/\(key)/mqdefault.jpg") }
}

struct TMDBVideosPage: Decodable {
    let results: [TMDBVideo]
}

extension TMDB {
    private static func videoRank(_ v: TMDBVideo) -> Int {
        var base = 7
        switch v.type {
        case "Trailer": base = 0
        case "Teaser": base = 2
        case "Clip": base = 4
        case "Featurette": base = 5
        case "Behind the Scenes": base = 6
        default: base = 7
        }
        return base + ((v.official ?? false) ? 0 : 1)
    }

    static func videos(kind: MediaKind, id: Int) async throws -> [TMDBVideo] {
        var comps = URLComponents(string: "https://api.themoviedb.org/3/\(kind.rawValue)/\(id)/videos")!
        var query = [
            URLQueryItem(name: "language", value: "en-US"),
            URLQueryItem(name: "include_video_language", value: "en,hi,ta,te,ml,kn,bn,mr,pa,null")
        ]
        let key = Config.tmdbKey
        let useBearer = key.count > 40
        if !useBearer { query.append(URLQueryItem(name: "api_key", value: key)) }
        comps.queryItems = query

        var lastError: Error = URLError(.unknown)
        for _ in 0..<6 {
            do {
                var request = URLRequest(url: comps.url!)
                request.timeoutInterval = 10
                if useBearer { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
                let (data, _) = try await URLSession.shared.data(for: request)
                let page = try JSONDecoder().decode(TMDBVideosPage.self, from: data)
                let youtube = page.results.filter { $0.site == "YouTube" }
                let indexed = Array(youtube.enumerated())
                let sorted = indexed.sorted { a, b in
                    let ra = videoRank(a.element)
                    let rb = videoRank(b.element)
                    return ra != rb ? ra < rb : a.offset < b.offset
                }
                return sorted.map { $0.element }
            } catch {
                lastError = error
                try? await Task.sleep(nanoseconds: 600_000_000)
            }
        }
        throw lastError
    }
}

@MainActor
final class TrailerController: NSObject, ObservableObject, WKScriptMessageHandler {
    let webView: WKWebView
    @Published var playing = false
    @Published var failed = false

    init(key: String) {
        let config = WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback = []
        let content = WKUserContentController()
        config.userContentController = content
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        content.add(self, name: "vela")
        webView.setValue(false, forKey: "drawsBackground")
        webView.loadHTMLString(Self.html(key: key), baseURL: URL(string: "https://vela-player.example.com"))
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let text = message.body as? String else { return }
        if text == "playing" {
            playing = true
        } else if text == "error" {
            failed = true
        }
    }

    func setMuted(_ muted: Bool) {
        let command = muted ? "mute" : "unMute"
        webView.evaluateJavaScript("sendCommand('\(command)')")
    }

    func stop() {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "vela")
        webView.loadHTMLString("", baseURL: nil)
    }

    static func html(key: String) -> String {
        """
        <!DOCTYPE html>
        <html><head><meta name="viewport" content="width=device-width, initial-scale=1"><meta name="referrer" content="strict-origin-when-cross-origin">
        <style>
        html, body { margin: 0; height: 100%; background: #000; overflow: hidden; }
        iframe { position: absolute; top: 50%; left: 50%; border: 0; pointer-events: none;
          width: 100vw; height: 56.25vw; min-height: 100vh; min-width: 177.78vh;
          transform: translate(-50%, -50%); }
        </style></head><body>
        <iframe id="yt" allow="autoplay; encrypted-media"
          src="https://www.youtube.com/embed/\(key)?autoplay=1&mute=1&controls=0&loop=1&playlist=\(key)&modestbranding=1&rel=0&playsinline=1&iv_load_policy=3&disablekb=1&fs=0&enablejsapi=1&origin=https://vela-player.example.com" referrerpolicy="strict-origin-when-cross-origin"></iframe>
        <script>
        var f = document.getElementById('yt');
        function post(obj) { f.contentWindow.postMessage(JSON.stringify(obj), '*'); }
        function sendCommand(fn) { post({event: 'command', func: fn, args: ''}); }
        function notify(m) { try { window.webkit.messageHandlers.vela.postMessage(m); } catch (e) {} }
        window.addEventListener('message', function (e) {
          var d = e.data;
          if (typeof d === 'string') { try { d = JSON.parse(d); } catch (x) { return; } }
          if (!d) return;
          if (d.event === 'onError') { notify('error'); }
          if (d.event === 'onStateChange' && d.info === 1) { notify('playing'); }
          if (d.event === 'infoDelivery' && d.info && d.info.playerState === 1) { notify('playing'); }
        });
        f.addEventListener('load', function () {
          post({event: 'listening', id: 1, channel: 'widget'});
          post({event: 'command', func: 'addEventListener', args: ['onStateChange']});
          post({event: 'command', func: 'addEventListener', args: ['onError']});
        });
        </script></body></html>
        """
    }
}

struct TrailerWebHost: NSViewRepresentable {
    let controller: TrailerController

    func makeNSView(context: Context) -> WKWebView { controller.webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}

struct TrailerBackdrop: View {
    let muted: Bool
    @Binding var ready: Bool
    @StateObject private var controller: TrailerController

    init(key: String, muted: Bool, ready: Binding<Bool>) {
        self.muted = muted
        _ready = ready
        _controller = StateObject(wrappedValue: TrailerController(key: key))
    }

    var body: some View {
        TrailerWebHost(controller: controller)
            .onChange(of: controller.playing) { _, isPlaying in
                if isPlaying { ready = true }
            }
            .onChange(of: controller.failed) { _, didFail in
                if didFail { ready = false }
            }
            .onChange(of: muted) { _, value in
                controller.setMuted(value)
            }
            .task {
                try? await Task.sleep(nanoseconds: 7_000_000_000)
                if !controller.failed { ready = true }
            }
            .onDisappear {
                controller.stop()
                ready = false
            }
    }
}

struct YouTubeEmbed: NSViewRepresentable {
    let key: String

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback = []
        let view = WKWebView(frame: .zero, configuration: config)
        let html = """
        <html><head><meta name="referrer" content="strict-origin-when-cross-origin">
        <style>
        html, body { margin: 0; height: 100%; background: #000; color: #fff; font-family: -apple-system, sans-serif; }
        iframe { position: absolute; top: 0; left: 0; width: 100%; height: 100%; border: 0; }
        #msg { position: absolute; left: 0; right: 0; bottom: 24px; text-align: center; font-size: 14px; z-index: 5; text-shadow: 0 1px 4px #000; }
        </style></head><body>
        <iframe id="yt" referrerpolicy="strict-origin-when-cross-origin" allow="autoplay; encrypted-media; fullscreen" allowfullscreen
          src="https://www.youtube.com/embed/\(key)?autoplay=1&rel=0&playsinline=1&enablejsapi=1&origin=https://vela-player.example.com"></iframe>
        <div id="msg"></div>
        <script>
        var f = document.getElementById('yt');
        function post(o) { f.contentWindow.postMessage(JSON.stringify(o), '*'); }
        window.addEventListener('message', function (e) {
          var d = e.data;
          if (typeof d === 'string') { try { d = JSON.parse(d); } catch (x) { return; } }
          if (d && d.event === 'onError') {
            document.getElementById('msg').textContent = 'YouTube could not play this video here (error ' + d.info + '). Use Watch on YouTube.';
          }
        });
        f.addEventListener('load', function () {
          post({event: 'listening', id: 1, channel: 'widget'});
          post({event: 'command', func: 'addEventListener', args: ['onError']});
        });
        </script></body></html>
        """
        view.loadHTMLString(html, baseURL: URL(string: "https://vela-player.example.com"))
        return view
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}
}

struct VideoSheet: View {
    let video: TMDBVideo
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .top) {
            Color.black
            YouTubeEmbed(key: video.key)
            HStack {
                Button {
                    if let url = URL(string: "https://www.youtube.com/watch?v=\(video.key)") {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    Label("Watch on YouTube", systemImage: "arrow.up.right.square")
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                }
                .buttonStyle(.glass)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark").padding(6)
                }
                .buttonStyle(.glass)
            }
            .padding(16)
        }
        .frame(minWidth: 960, minHeight: 540)
    }
}

struct VideoCard: View {
    let video: TMDBVideo
    let onTap: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    RetryImage(url: video.thumbURL)
                        .frame(width: 280, height: 158)
                        .clipped()
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(Color.white.opacity(0.9))
                        .shadow(radius: 6)
                }
                .frame(width: 280, height: 158)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .shadow(color: .black.opacity(hovering ? 0.5 : 0.25), radius: hovering ? 14 : 5, y: 5)

                Text(video.name ?? video.type)
                    .font(.caption)
                    .lineLimit(1)
                    .frame(width: 280, alignment: .leading)
                Text(video.type)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .scaleEffect(hovering ? 1.03 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: hovering)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
