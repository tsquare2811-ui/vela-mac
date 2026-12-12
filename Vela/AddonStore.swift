import Combine
import Foundation

enum Net {
    static func data(from url: URL, tries: Int = 6) async throws -> Data {
        var last: Error = URLError(.unknown)
        for _ in 0..<tries {
            do {
                var request = URLRequest(url: url)
                request.timeoutInterval = 10
                let (data, response) = try await URLSession.shared.data(for: request)
                if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                    throw URLError(.badServerResponse)
                }
                return data
            } catch {
                last = error
                try? await Task.sleep(nanoseconds: 600_000_000)
            }
        }
        throw last
    }
}

enum AddonRole: String, Codable, CaseIterable, Identifiable {
    case catalog = "Catalog"
    case stream = "Stream"
    case subtitles = "Subtitles"
    case meta = "Meta"
    case liveTV = "Live TV"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .catalog: return "square.grid.2x2.fill"
        case .stream: return "play.rectangle.fill"
        case .subtitles: return "captions.bubble.fill"
        case .meta: return "info.circle.fill"
        case .liveTV: return "dot.radiowaves.left.and.right"
        }
    }
}

struct ManifestResource: Decodable {
    let name: String

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let text = try? container.decode(String.self) {
            name = text
        } else {
            struct Obj: Decodable { let name: String }
            name = try container.decode(Obj.self).name
        }
    }
}

struct ManifestExtra: Codable, Hashable {
    let name: String?
    let isRequired: Bool?
}

struct ManifestCatalog: Codable, Hashable {
    let type: String
    let id: String
    let name: String?
    var extra: [ManifestExtra]?
    var extraRequired: [String]?

    var needsExtra: Bool {
        (extra ?? []).contains { $0.isRequired == true } || !(extraRequired ?? []).isEmpty
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decode(String.self, forKey: .type)
        id = try c.decode(String.self, forKey: .id)
        name = try? c.decode(String.self, forKey: .name)
        extra = try? c.decode([ManifestExtra].self, forKey: .extra)
        extraRequired = try? c.decode([String].self, forKey: .extraRequired)
    }
}

struct RawManifest: Decodable {
    let id: String
    let name: String
    let version: String?
    let description: String?
    let logo: String?
    let resources: [ManifestResource]?
    let types: [String]?
    let catalogs: [ManifestCatalog]?
}

struct Addon: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var version: String
    var details: String
    var logo: String?
    var baseURL: String
    var roles: [AddonRole]
    var disabledRoles: [AddonRole]
    var enabled: Bool
    var catalogs: [ManifestCatalog]
}

enum AddonError: LocalizedError {
    case badURL
    case notAnAddon

    var errorDescription: String? {
        switch self {
        case .badURL: return "That doesn't look like a valid addon URL."
        case .notAnAddon: return "That URL didn't return a valid addon manifest."
        }
    }
}

@MainActor
final class AddonStore: ObservableObject {
    static let shared = AddonStore()

    @Published private(set) var addons: [Addon] = []
    private let key = "vela.addons.v1"

    init() { load() }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([Addon].self, from: data) else { return }
        addons = decoded
    }

    private func save() {
        if let data = try? JSONEncoder().encode(addons) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    func install(urlString: String) async throws -> String {
        var text = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("stremio://") {
            text = "https://" + String(text.dropFirst("stremio://".count))
        }
        if !text.hasSuffix("manifest.json") {
            while text.hasSuffix("/") { text.removeLast() }
            text += "/manifest.json"
        }
        guard let url = URL(string: text), url.scheme?.hasPrefix("http") == true else {
            throw AddonError.badURL
        }

        let data = try await Net.data(from: url)
        let manifest: RawManifest
        do {
            manifest = try JSONDecoder().decode(RawManifest.self, from: data)
        } catch {
            throw AddonError.notAnAddon
        }

        let names = Set((manifest.resources ?? []).map(\.name))
        let types = Set(manifest.types ?? [])
        let catalogs = manifest.catalogs ?? []

        var roles: [AddonRole] = []
        if names.contains("catalog") || !catalogs.isEmpty { roles.append(.catalog) }
        if names.contains("stream") { roles.append(.stream) }
        if names.contains("subtitles") { roles.append(.subtitles) }
        if names.contains("meta") { roles.append(.meta) }
        if types.contains("tv") || catalogs.contains(where: { $0.type == "tv" }) { roles.append(.liveTV) }

        let addon = Addon(
            id: text,
            name: manifest.name,
            version: manifest.version ?? "",
            details: manifest.description ?? "",
            logo: manifest.logo,
            baseURL: String(text.dropLast("/manifest.json".count)),
            roles: roles,
            disabledRoles: [],
            enabled: true,
            catalogs: catalogs
        )

        if let index = addons.firstIndex(where: { $0.id == addon.id }) {
            addons[index] = addon
        } else {
            addons.append(addon)
        }
        save()
        return addon.name
    }

    func move(_ addon: Addon, by offset: Int) {
        guard let index = addons.firstIndex(where: { $0.id == addon.id }) else { return }
        let target = index + offset
        guard addons.indices.contains(target) else { return }
        addons.swapAt(index, target)
        save()
    }

    func remove(_ addon: Addon) {
        addons.removeAll { $0.id == addon.id }
        save()
    }

    func toggleEnabled(_ addon: Addon) {
        guard let index = addons.firstIndex(where: { $0.id == addon.id }) else { return }
        addons[index].enabled.toggle()
        save()
    }

    func toggleRole(_ addon: Addon, _ role: AddonRole) {
        guard let index = addons.firstIndex(where: { $0.id == addon.id }) else { return }
        if addons[index].disabledRoles.contains(role) {
            addons[index].disabledRoles.removeAll { $0 == role }
        } else {
            addons[index].disabledRoles.append(role)
        }
        save()
    }
}
