import Foundation

struct SeasonInfo: Decodable, Identifiable, Hashable {
    let id: Int
    let name: String
    let seasonNumber: Int

    enum CodingKeys: String, CodingKey {
        case id, name
        case seasonNumber = "season_number"
    }
}

struct ShowDetails: Decodable {
    let seasons: [SeasonInfo]?
}

struct Episode: Decodable, Identifiable, Hashable {
    let id: Int
    let name: String?
    let overview: String?
    let episodeNumber: Int
    let seasonNumber: Int
    let stillPath: String?

    var stillURL: URL? {
        stillPath.flatMap { URL(string: "https://image.tmdb.org/t/p/w300\($0)") }
    }

    enum CodingKeys: String, CodingKey {
        case id, name, overview
        case episodeNumber = "episode_number"
        case seasonNumber = "season_number"
        case stillPath = "still_path"
    }
}

struct SeasonDetails: Decodable {
    let episodes: [Episode]?
}

extension TMDB {
    static func get<T: Decodable>(_ path: String, as type: T.Type) async throws -> T {
        var comps = URLComponents(string: "https://api.themoviedb.org/3\(path)")!
        var query = [URLQueryItem(name: "language", value: "en-US")]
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
                return try JSONDecoder().decode(T.self, from: data)
            } catch {
                lastError = error
                try? await Task.sleep(nanoseconds: 600_000_000)
            }
        }
        throw lastError
    }
}
