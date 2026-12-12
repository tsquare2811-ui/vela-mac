import Foundation

struct Lossy<T: Decodable>: Decodable {
    let value: T?

    init(from decoder: Decoder) throws {
        value = try? T(from: decoder)
    }
}

struct RawMeta: Decodable {
    let id: String
    let name: String?
    let poster: String?
    let background: String?
    let description: String?
    let releaseInfo: String?
    let year: String?
    let imdbId: String?

    enum CodingKeys: String, CodingKey {
        case id, name, poster, background, description, releaseInfo, year
        case imdbId = "imdb_id"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try? c.decode(String.self, forKey: .name)
        poster = try? c.decode(String.self, forKey: .poster)
        background = try? c.decode(String.self, forKey: .background)
        description = try? c.decode(String.self, forKey: .description)
        releaseInfo = Self.text(c, .releaseInfo)
        year = Self.text(c, .year)
        imdbId = try? c.decode(String.self, forKey: .imdbId)
    }

    private static func text(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> String? {
        if let s = try? c.decode(String.self, forKey: key) { return s }
        if let i = try? c.decode(Int.self, forKey: key) { return String(i) }
        return nil
    }
}

struct RawCatalogPage: Decodable {
    let metas: [Lossy<RawMeta>]?
}

struct AddonMeta: Identifiable, Hashable {
    let id: String
    let name: String
    let poster: URL?
    let year: String
    let kind: MediaKind
    let imdb: String?
    let tmdbID: Int?
    let description: String

    static func make(_ raw: RawMeta, kind: MediaKind) -> AddonMeta {
        var tmdb: Int?
        if raw.id.hasPrefix("tmdb:") {
            tmdb = Int(raw.id.dropFirst(5))
        }
        let yearSource = raw.releaseInfo ?? raw.year ?? ""
        let year = String(yearSource.prefix(4))
        var imdb = raw.imdbId
        if imdb == nil && raw.id.hasPrefix("tt") { imdb = raw.id }
        return AddonMeta(
            id: raw.id,
            name: raw.name ?? raw.id,
            poster: raw.poster.flatMap { URL(string: $0) },
            year: year.allSatisfy(\.isNumber) ? year : "",
            kind: kind,
            imdb: imdb,
            tmdbID: tmdb,
            description: raw.description ?? ""
        )
    }
}

enum AddonCatalogFetcher {
    static func fetch(addon: Addon, catalog: ManifestCatalog, kind: MediaKind, skip: Int) async throws -> [AddonMeta] {
        let id = catalog.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? catalog.id
        var path = "\(addon.baseURL)/catalog/\(catalog.type)/\(id)"
        if skip > 0 { path += "/skip=\(skip)" }
        guard let url = URL(string: path + ".json") else { return [] }
        let data = try await Net.data(from: url)
        let decoded = try JSONDecoder().decode(RawCatalogPage.self, from: data)
        return (decoded.metas ?? []).compactMap { $0.value }.map { AddonMeta.make($0, kind: kind) }
    }
}

struct TMDBFindResponse: Decodable {
    let movie_results: [TMDBItem]?
    let tv_results: [TMDBItem]?
}

extension TMDB {
    static func raw(_ path: String, extra: [URLQueryItem] = []) async throws -> Data {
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
                let (data, _) = try await URLSession.shared.data(for: request)
                return data
            } catch {
                lastError = error
                try? await Task.sleep(nanoseconds: 600_000_000)
            }
        }
        throw lastError
    }

    static func resolve(_ meta: AddonMeta) async -> TMDBItem? {
        let kind = meta.kind

        if let tmdbID = meta.tmdbID,
           let data = try? await raw("/\(kind.rawValue)/\(tmdbID)"),
           var item = try? JSONDecoder().decode(TMDBItem.self, from: data) {
            item.kind = kind
            return item
        }

        if let imdb = meta.imdb,
           let data = try? await raw("/find/\(imdb)", extra: [URLQueryItem(name: "external_source", value: "imdb_id")]),
           let found = try? JSONDecoder().decode(TMDBFindResponse.self, from: data) {
            let list = (kind == .movie ? found.movie_results : found.tv_results) ?? []
            if var item = list.first {
                item.kind = kind
                return item
            }
        }

        var extra = [URLQueryItem(name: "query", value: meta.name)]
        if meta.year.count == 4 {
            let yearKey = kind == .movie ? "year" : "first_air_date_year"
            extra.append(URLQueryItem(name: yearKey, value: meta.year))
        }
        if let results = try? await fetch("/search/\(kind.rawValue)", extra: extra), let first = results.first {
            return first
        }
        return nil
    }
}
