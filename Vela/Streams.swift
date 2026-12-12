import Foundation

struct StreamOption: Identifiable, Hashable {
    let id = UUID()
    let addon: String
    let name: String
    let detail: String
    let url: URL
}

struct RawStream: Decodable {
    let name: String?
    let title: String?
    let description: String?
    let url: String?
}

struct RawStreams: Decodable {
    let streams: [RawStream]?
}

struct ExternalIDs: Decodable {
    let imdbId: String?
    enum CodingKeys: String, CodingKey { case imdbId = "imdb_id" }
}

extension TMDB {
    static func externalIDs(kind: MediaKind, id: Int) async throws -> ExternalIDs {
        var comps = URLComponents(string: "https://api.themoviedb.org/3/\(kind.rawValue)/\(id)/external_ids")!
        let key = Config.tmdbKey
        let useBearer = key.count > 40
        if !useBearer { comps.queryItems = [URLQueryItem(name: "api_key", value: key)] }
        var lastError: Error = URLError(.unknown)
        for _ in 0..<6 {
            do {
                var request = URLRequest(url: comps.url!)
                request.timeoutInterval = 10
                if useBearer { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
                let (data, _) = try await URLSession.shared.data(for: request)
                return try JSONDecoder().decode(ExternalIDs.self, from: data)
            } catch {
                lastError = error
                try? await Task.sleep(nanoseconds: 600_000_000)
            }
        }
        throw lastError
    }
}

enum StreamFetcher {
    static func streams(addons: [Addon], type: String, videoID: String) async -> [StreamOption] {
        let active = addons.filter {
            $0.enabled && $0.roles.contains(.stream) && !$0.disabledRoles.contains(.stream)
        }
        let tasks = active.map { addon in
            Task { await fetch(addon: addon, type: type, videoID: videoID) }
        }
        var all: [StreamOption] = []
        for task in tasks { all += await task.value }
        return all
    }

    static func fetch(addon: Addon, type: String, videoID: String) async -> [StreamOption] {
        guard let url = URL(string: "\(addon.baseURL)/stream/\(type)/\(videoID).json") else { return [] }
        for _ in 0..<3 {
            do {
                var request = URLRequest(url: url)
                request.timeoutInterval = 30
                let (data, response) = try await URLSession.shared.data(for: request)
                if let http = response as? HTTPURLResponse, http.statusCode == 404 { return [] }
                let decoded = try JSONDecoder().decode(RawStreams.self, from: data)
                return (decoded.streams ?? []).compactMap { raw in
                    guard let text = raw.url, let link = URL(string: text) else { return nil }
                    return StreamOption(
                        addon: addon.name,
                        name: raw.name ?? addon.name,
                        detail: raw.title ?? raw.description ?? "",
                        url: link
                    )
                }
            } catch {
                try? await Task.sleep(nanoseconds: 600_000_000)
            }
        }
        return []
    }
}
