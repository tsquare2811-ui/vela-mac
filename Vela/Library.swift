import Combine
import Foundation

struct SavedItem: Codable, Identifiable, Hashable {
    let tmdbID: Int
    let kind: MediaKind
    let title: String
    let overview: String?
    let posterPath: String?
    let backdropPath: String?
    let voteAverage: Double?
    var note: String?
    var fraction: Double?

    var id: String { "\(kind.rawValue)-\(tmdbID)" }

    init(_ item: TMDBItem, note: String? = nil) {
        tmdbID = item.id
        kind = item.kind
        title = item.displayTitle
        overview = item.overview
        posterPath = item.posterPath
        backdropPath = item.backdropPath
        voteAverage = item.voteAverage
        self.note = note
    }

    var tmdb: TMDBItem {
        TMDBItem(
            id: tmdbID,
            title: title,
            name: nil,
            overview: overview,
            posterPath: posterPath,
            backdropPath: backdropPath,
            voteAverage: voteAverage,
            kind: kind
        )
    }
}

struct ProgressEntry: Codable {
    var position: Double
    var duration: Double
}

@MainActor
final class Library: ObservableObject {
    static let shared = Library()

    @Published private(set) var favorites: [SavedItem] = []
    @Published private(set) var recents: [SavedItem] = []
    @Published private(set) var watched: Set<String> = []
    @Published private(set) var progress: [String: ProgressEntry] = [:]

    private let favKey = "vela.favorites.v1"
    private let recentKey = "vela.recents.v1"
    private let watchedKey = "vela.watched.v1"
    private let progressStoreKey = "vela.progress.v1"

    init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: favKey),
           let value = try? JSONDecoder().decode([SavedItem].self, from: data) { favorites = value }
        if let data = defaults.data(forKey: recentKey),
           let value = try? JSONDecoder().decode([SavedItem].self, from: data) { recents = value }
        if let data = defaults.data(forKey: watchedKey),
           let value = try? JSONDecoder().decode(Set<String>.self, from: data) { watched = value }
        if let data = defaults.data(forKey: progressStoreKey),
           let value = try? JSONDecoder().decode([String: ProgressEntry].self, from: data) { progress = value }
    }

    private func save() {
        let defaults = UserDefaults.standard
        if let data = try? JSONEncoder().encode(favorites) { defaults.set(data, forKey: favKey) }
        if let data = try? JSONEncoder().encode(recents) { defaults.set(data, forKey: recentKey) }
        if let data = try? JSONEncoder().encode(watched) { defaults.set(data, forKey: watchedKey) }
        if let data = try? JSONEncoder().encode(progress) { defaults.set(data, forKey: progressStoreKey) }
    }

    private func key(_ item: TMDBItem) -> String { "\(item.kind.rawValue)-\(item.id)" }

    func isFavorite(_ item: TMDBItem) -> Bool {
        favorites.contains { $0.id == key(item) }
    }

    func toggleFavorite(_ item: TMDBItem) {
        if let index = favorites.firstIndex(where: { $0.id == key(item) }) {
            favorites.remove(at: index)
        } else {
            favorites.insert(SavedItem(item), at: 0)
        }
        save()
    }

    func markPlayed(_ item: TMDBItem, note: String?, watchedKey: String) {
        let previous = recents.first(where: { $0.id == key(item) })?.fraction
        recents.removeAll { $0.id == key(item) }
        var saved = SavedItem(item, note: note)
        saved.fraction = previous
        recents.insert(saved, at: 0)
        if recents.count > 20 { recents = Array(recents.prefix(20)) }
        watched.insert(watchedKey)
        save()
    }

    func lastNote(for item: TMDBItem) -> String? {
        recents.first { $0.id == key(item) }?.note
    }

    func resumePoint(for key: String) -> Double {
        guard let entry = progress[key], entry.duration > 0 else { return 0 }
        let fraction = entry.position / entry.duration
        return (entry.position > 30 && fraction < 0.93) ? entry.position : 0
    }

    func saveProgress(key: String, titleKey: String, position: Double, duration: Double) {
        guard duration > 0 else { return }
        progress[key] = ProgressEntry(position: position, duration: duration)
        let fraction = min(1, position / duration)
        if let index = recents.firstIndex(where: { $0.id == titleKey }) {
            recents[index].fraction = fraction
        }
        if fraction > 0.92 { watched.insert(key) }
        save()
    }

    func removeRecent(_ id: String) {
        recents.removeAll { $0.id == id }
        save()
    }

    func clearRecents() {
        recents = []
        save()
    }

    func isWatched(_ key: String) -> Bool { watched.contains(key) }

    func toggleWatched(_ key: String) {
        if watched.contains(key) { watched.remove(key) } else { watched.insert(key) }
        save()
    }
}
