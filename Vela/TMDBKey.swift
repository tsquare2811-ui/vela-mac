import AppKit
import SwiftUI

extension Notification.Name {
    static let velaOpenSettings = Notification.Name("velaOpenSettings")
}

extension TMDB {
    static func validate(_ key: String) async -> Bool? {
        let candidate = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty else { return false }
        var comps = URLComponents(string: "https://api.themoviedb.org/3/configuration")!
        let useBearer = candidate.count > 40
        if !useBearer {
            comps.queryItems = [URLQueryItem(name: "api_key", value: candidate)]
        }
        for _ in 0..<4 {
            var request = URLRequest(url: comps.url!)
            request.timeoutInterval = 10
            if useBearer {
                request.setValue("Bearer \(candidate)", forHTTPHeaderField: "Authorization")
            }
            if let (_, response) = try? await URLSession.shared.data(for: request),
               let http = response as? HTTPURLResponse {
                if http.statusCode == 200 { return true }
                if http.statusCode == 401 || http.statusCode == 403 { return false }
            }
            try? await Task.sleep(nanoseconds: 600_000_000)
        }
        return nil
    }
}

struct TMDBKeyCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Welcome to Vela", systemImage: "sparkles")
                .font(.title.bold())
            Text("Vela needs a free TMDB key to show posters, details, episodes and trailers. It takes about a minute:")
            VStack(alignment: .leading, spacing: 6) {
                Text("1. Create a free account at themoviedb.org")
                Text("2. Open Settings → API and request a key (choose Developer, personal use)")
                Text("3. Paste the key in Vela → Settings → TMDB integration")
            }
            .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Button {
                    if let url = URL(string: "https://www.themoviedb.org/settings/api") {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    Label("Get a free key", systemImage: "arrow.up.right.square")
                }
                .buttonStyle(.glass)
                Button {
                    NotificationCenter.default.post(name: .velaOpenSettings, object: nil)
                } label: {
                    Label("Open Settings", systemImage: "gearshape")
                }
                .buttonStyle(.glass)
            }
            Text("Your key stays on your Mac. Vela only sends it to TMDB.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(28)
        .frame(maxWidth: 640, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 26))
        .padding(.horizontal, 32)
    }
}
