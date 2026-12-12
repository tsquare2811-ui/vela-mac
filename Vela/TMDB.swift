import Foundation

struct TMDBItem: Identifiable, Decodable, Hashable {
    let id: Int
    let title: String?
    let name: String?
    let overview: String?
    let posterPath: String?
    let backdropPath: String?
    let voteAverage: Double?
    var kind: MediaKind = .movie

    var displayTitle: String { title ?? name ?? "Untitled" }
    var posterURL: URL? {
        posterPath.flatMap { URL(string: "https://image.tmdb.org/t/p/w342\($0)") }
    }
    var backdropURL: URL? {
        backdropPath.flatMap { URL(string: "https://image.tmdb.org/t/p/w1280\($0)") }
    }

    enum CodingKeys: String, CodingKey {
        case id, title, name, overview
        case posterPath = "poster_path"
        case backdropPath = "backdrop_path"
        case voteAverage = "vote_average"
    }
}

struct TMDBPage: Decodable {
    let results: [TMDBItem]
}

struct TMDBKeyError: LocalizedError {
    var errorDescription: String? { "TMDB rejected the API key. Check it in Settings." }
}

enum TMDB {
    static func fetch(_ path: String, extra: [URLQueryItem] = []) async throws -> [TMDBItem] {
        var comps = URLComponents(string: "https://api.themoviedb.org/3\(path)")!
        var query = [URLQueryItem(name: "language", value: "en-US")] + extra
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
                let (data, response) = try await URLSession.shared.data(for: request)
                if let http = response as? HTTPURLResponse, http.statusCode == 401 {
                    throw TMDBKeyError()
                }
                var items = try JSONDecoder().decode(TMDBPage.self, from: data).results
                let kind: MediaKind = path.contains("/tv") ? .tv : .movie
                for i in items.indices { items[i].kind = kind }
                return items
            } catch let error as TMDBKeyError {
                throw error
            } catch {
                lastError = error
                try? await Task.sleep(nanoseconds: 600_000_000)
            }
        }
        throw lastError
    }
}
