import AppKit

enum ExternalPlayer: String, CaseIterable, Identifiable {
    case iina, vlc, infuse, vidhub

    var id: String { rawValue }

    var name: String {
        switch self {
        case .iina: return "IINA"
        case .vlc: return "VLC"
        case .infuse: return "Infuse"
        case .vidhub: return "VidHub"
        }
    }

    @MainActor
    func open(_ stream: URL) async -> Bool {
        let encoded = stream.absoluteString.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        switch self {
        case .iina:
            return launch(URL(string: "iina://weblink?url=\(encoded)"))
        case .infuse:
            return launch(URL(string: "infuse://x-callback-url/play?url=\(encoded)"))
        case .vidhub:
            return launch(URL(string: "open-vidhub://x-callback-url/open?url=\(encoded)"))
        case .vlc:
            guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "org.videolan.vlc") else {
                return false
            }
            do {
                _ = try await NSWorkspace.shared.open([stream], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
                return true
            } catch {
                return false
            }
        }
    }

    @MainActor
    private func launch(_ url: URL?) -> Bool {
        guard let url, NSWorkspace.shared.urlForApplication(toOpen: url) != nil else { return false }
        return NSWorkspace.shared.open(url)
    }
}
