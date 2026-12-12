import Combine
import SwiftUI
import WebKit
import AppKit

struct Site: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var url: String
    var category: String
}

@MainActor
final class SiteStore: ObservableObject {
    static let shared = SiteStore()

    @Published private(set) var sites: [Site] = []
    private let key = "vela.sites.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let value = try? JSONDecoder().decode([Site].self, from: data) {
            sites = value
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(sites) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    func add(address: String, name: String, category: String) -> String? {
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.lowercased().hasPrefix("http") { text = "https://" + text }
        guard let url = URL(string: text), let host = url.host, host.contains(".") else {
            return "That doesn't look like a website address."
        }
        let label = name.trimmingCharacters(in: .whitespaces)
        let fallback = host.replacingOccurrences(of: "www.", with: "")
        sites.append(Site(name: label.isEmpty ? fallback : label, url: url.absoluteString, category: category))
        save()
        return nil
    }

    func remove(_ site: Site) {
        sites.removeAll { $0.id == site.id }
        save()
    }
}

@MainActor
final class WebController: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    let webView: WKWebView
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var loading = false
    @Published var address = ""

    init(url: URL) {
        let config = WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.isElementFullscreenEnabled = true
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        address = url.absoluteString
        webView.load(URLRequest(url: url))
    }

    private func sync() {
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
        if let current = webView.url?.absoluteString { address = current }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        loading = true
        sync()
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        sync()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loading = false
        sync()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loading = false
        sync()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        loading = false
        sync()
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if navigationAction.navigationType == .linkActivated {
            webView.load(navigationAction.request)
        }
        return nil
    }
}

final class WebContainer: NSView {
    init(webView: WKWebView) {
        super.init(frame: .zero)
        webView.frame = bounds
        webView.autoresizingMask = [.width, .height]
        addSubview(webView)
    }

    required init?(coder: NSCoder) { fatalError("not used") }
}

struct WebViewHost: NSViewRepresentable {
    let controller: WebController

    func makeNSView(context: Context) -> WebContainer {
        WebContainer(webView: controller.webView)
    }

    func updateNSView(_ nsView: WebContainer, context: Context) {}
}

struct SiteBrowserView: View {
    let site: Site
    @StateObject private var controller: WebController

    init(site: Site) {
        self.site = site
        let url = URL(string: site.url) ?? URL(string: "https://example.com")!
        _controller = StateObject(wrappedValue: WebController(url: url))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button { controller.webView.goBack() } label: { Image(systemName: "chevron.left") }
                    .disabled(!controller.canGoBack)
                Button { controller.webView.goForward() } label: { Image(systemName: "chevron.right") }
                    .disabled(!controller.canGoForward)
                Button {
                    if controller.loading {
                        controller.webView.stopLoading()
                    } else {
                        controller.webView.reload()
                    }
                } label: {
                    Image(systemName: controller.loading ? "xmark" : "arrow.clockwise")
                }
                Text(controller.address)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .glassEffect(.regular, in: .capsule)
                Button {
                    if let url = URL(string: controller.address) { NSWorkspace.shared.open(url) }
                } label: {
                    Image(systemName: "safari")
                }
            }
            .buttonStyle(.glass)
            .padding(10)

            WebViewHost(controller: controller)
        }
        .navigationTitle(site.name)
    }
}

struct SiteCard: View {
    let site: Site

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "globe")
                .font(.system(size: 26))
                .frame(width: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(site.name).font(.headline).lineLimit(1)
                Text(URL(string: site.url)?.host ?? site.url)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
        .contentShape(Rectangle())
    }
}

struct WebsitesView: View {
    let title: String
    let category: String
    @ObservedObject private var store = SiteStore.shared
    @State private var urlText = ""
    @State private var nameText = ""
    @State private var message: String?

    private var mine: [Site] { store.sites.filter { $0.category == category } }

    var body: some View {
        ZStack {
            VelaBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(title).font(.largeTitle.bold())

                    Text(category == "Sports"
                         ? "Add sports websites. Each one opens inside Vela."
                         : "Add any website. It opens inside Vela with its own content and players.")
                        .foregroundStyle(.secondary)

                    HStack(spacing: 12) {
                        TextField("Website address, e.g. example.com", text: $urlText)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { add() }
                        TextField("Name (optional)", text: $nameText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 180)
                            .onSubmit { add() }
                        Button("Add") { add() }
                            .buttonStyle(.glass)
                            .disabled(urlText.trimmingCharacters(in: .whitespaces).isEmpty)
                    }

                    if let message {
                        Text(message).foregroundStyle(.red)
                    }

                    if mine.isEmpty {
                        Text("No sites yet.").foregroundStyle(.secondary)
                    }

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 16)], spacing: 16) {
                        ForEach(mine) { site in
                            NavigationLink(value: site) {
                                SiteCard(site: site)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Remove", role: .destructive) { store.remove(site) }
                            }
                        }
                    }
                }
                .padding(32)
            }
        }
        .navigationDestination(for: Site.self) { site in
            SiteBrowserView(site: site)
        }
    }

    private func add() {
        if let error = store.add(address: urlText, name: nameText, category: category) {
            message = error
        } else {
            urlText = ""
            nameText = ""
            message = nil
        }
    }
}
