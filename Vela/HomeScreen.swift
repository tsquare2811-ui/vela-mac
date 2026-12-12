import Combine
import SwiftUI

struct Row: Identifiable {
    let id = UUID()
    let title: String
    var items: [TMDBItem]
    var wide = false
}

@MainActor
final class HomeModel: ObservableObject {
    @Published var hero: [TMDBItem] = []
    @Published var rows: [Row] = []
    @Published var error: String?

    private func interleave(_ a: [TMDBItem], _ b: [TMDBItem], limit: Int) -> [TMDBItem] {
        var result: [TMDBItem] = []
        var i = 0
        while result.count < limit && (i < a.count || i < b.count) {
            if i < a.count { result.append(a[i]) }
            if result.count < limit && i < b.count { result.append(b[i]) }
            i += 1
        }
        return result
    }

    func load() async {
        error = nil
        guard Config.hasTMDBKey else {
            hero = []
            rows = []
            return
        }
        async let tm = try? TMDB.fetch("/trending/movie/week")
        async let ts = try? TMDB.fetch("/trending/tv/week")
        async let pm = try? TMDB.fetch("/movie/popular")
        async let ps = try? TMDB.fetch("/tv/popular")
        async let tr = try? TMDB.fetch("/movie/top_rated")

        let trendingMovies = (await tm) ?? []
        let trendingSeries = (await ts) ?? []
        let popularMovies = (await pm) ?? []
        let popularSeries = (await ps) ?? []
        let topRated = (await tr) ?? []

        if trendingMovies.isEmpty && trendingSeries.isEmpty && popularMovies.isEmpty && topRated.isEmpty {
            error = "Couldn't load Home. Check your internet connection."
            return
        }

        let hasArt: (TMDBItem) -> Bool = { $0.backdropPath != nil }
        hero = interleave(trendingMovies.filter(hasArt), trendingSeries.filter(hasArt), limit: 6)
        let heroKeys = Set(hero.map { "\($0.kind.rawValue)-\($0.id)" })

        let spotlightAll = interleave(popularMovies.filter(hasArt), popularSeries.filter(hasArt), limit: 14)
        let spotlight = spotlightAll.filter { !heroKeys.contains("\($0.kind.rawValue)-\($0.id)") }

        var result: [Row] = []
        if !trendingMovies.isEmpty {
            result.append(Row(title: "Trending Movies", items: Array(trendingMovies.prefix(14))))
        }
        if !spotlight.isEmpty {
            result.append(Row(title: "Spotlight", items: Array(spotlight.prefix(10)), wide: true))
        }
        if !trendingSeries.isEmpty {
            result.append(Row(title: "Trending Series", items: Array(trendingSeries.prefix(14))))
        }
        if !topRated.isEmpty {
            result.append(Row(title: "Top Rated", items: Array(topRated.prefix(14))))
        }
        rows = result
    }
}

struct HeroCarousel: View {
    let items: [TMDBItem]
    @State private var index = 0
    @State private var hovering = false
    @ObservedObject private var library = Library.shared

    private var current: TMDBItem {
        items[min(index, items.count - 1)]
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear
                .aspectRatio(2.1, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: 680)
                .overlay(alignment: .top) {
                    ZStack {
                        ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                            RetryImage(url: item.backdropURL)
                                .opacity(i == index ? 1 : 0)
                        }
                    }
                }

            LinearGradient(
                colors: [Color.clear, Color.black.opacity(0.85)],
                startPoint: .center,
                endPoint: .bottom
            )
            LinearGradient(
                colors: [Color.black.opacity(0.55), Color.clear],
                startPoint: .leading,
                endPoint: .center
            )

            content
                .id(current.id)
                .transition(.opacity)

            HStack(spacing: 8) {
                ForEach(0..<items.count, id: \.self) { i in
                    Button {
                        withAnimation(.easeInOut(duration: 0.6)) { index = i }
                    } label: {
                        Capsule()
                            .fill(Color.white.opacity(i == index ? 0.95 : 0.35))
                            .frame(width: i == index ? 26 : 8, height: 8)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(40)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
        .clipShape(RoundedRectangle(cornerRadius: 28))
        .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
        .padding(.horizontal, 32)
        .animation(.easeInOut(duration: 0.6), value: index)
        .onHover { hovering = $0 }
        .task(id: index) {
            guard items.count > 1 else { return }
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            if Task.isCancelled { return }
            withAnimation(.easeInOut(duration: 0.6)) {
                index = (index + 1) % items.count
            }
        }
    }

    private var content: some View {
        let item = current
        return VStack(alignment: .leading, spacing: 14) {
            Text(item.kind == .movie ? "TRENDING MOVIE" : "TRENDING SERIES")
                .font(.caption.bold())
                .tracking(1.5)
                .foregroundStyle(Color.white.opacity(0.8))
            Text(item.displayTitle)
                .font(.system(size: 52, weight: .bold))
                .lineLimit(2)
                .foregroundStyle(Color.white)
            if let rating = item.voteAverage {
                Label(String(format: "%.1f", rating), systemImage: "star.fill")
                    .font(.headline)
                    .foregroundStyle(Color.white)
            }
            Text(item.overview ?? "")
                .font(.body)
                .lineSpacing(3)
                .lineLimit(3)
                .foregroundStyle(Color.white.opacity(0.85))
                .frame(maxWidth: 560, alignment: .leading)
            HStack(spacing: 12) {
                NavigationLink(value: item) {
                    Label("Details", systemImage: "info.circle.fill")
                        .font(.headline)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glass)
                Button {
                    library.toggleFavorite(item)
                } label: {
                    Label(
                        library.isFavorite(item) ? "In My List" : "My List",
                        systemImage: library.isFavorite(item) ? "checkmark" : "plus"
                    )
                    .font(.headline)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.glass)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }
}

struct WideCard: View {
    let item: TMDBItem
    @State private var hovering = false
    @ObservedObject private var library = Library.shared

    @ViewBuilder
    private var progressBar: some View {
        if let fraction = library.recents.first(where: { $0.id == "\(item.kind.rawValue)-\(item.id)" })?.fraction,
           fraction > 0.01, fraction < 0.95 {
            GeometryReader { proxy in
                VStack {
                    Spacer()
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color.white.opacity(0.25))
                        Rectangle().fill(Color.white).frame(width: proxy.size.width * fraction)
                    }
                    .frame(height: 4)
                }
            }
        }
    }

    var body: some View {
        NavigationLink(value: item) {
            ZStack(alignment: .bottomLeading) {
                RetryImage(url: item.backdropURL ?? item.posterURL)
                    .frame(width: 380, height: 214)
                    .clipped()
                LinearGradient(
                    colors: [Color.clear, Color.black.opacity(0.8)],
                    startPoint: .center,
                    endPoint: .bottom
                )
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.displayTitle)
                        .font(.headline)
                        .lineLimit(1)
                        .foregroundStyle(Color.white)
                    if let rating = item.voteAverage {
                        Label(String(format: "%.1f", rating), systemImage: "star.fill")
                            .font(.caption)
                            .foregroundStyle(Color.white.opacity(0.85))
                    }
                }
                .padding(14)
                progressBar
            }
            .frame(width: 380, height: 214)
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .shadow(color: .black.opacity(hovering ? 0.5 : 0.25), radius: hovering ? 16 : 6, y: 6)
            .scaleEffect(hovering ? 1.03 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: hovering)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .contextMenu {
            let recentID = "\(item.kind.rawValue)-\(item.id)"
            if library.recents.contains(where: { $0.id == recentID }) {
                Button("Remove from Continue Watching") {
                    library.removeRecent(recentID)
                }
            }
        }
    }
}

struct PosterRow: View {
    let row: Row

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(row.title)
                .font(.title2.bold())
                .padding(.horizontal, 32)
            ScrollingRow(items: row.items, step: row.wide ? 2 : 4) { item in
                if row.wide {
                    WideCard(item: item)
                } else {
                    PosterCard(item: item)
                }
            }
        }
    }
}

struct PosterCard: View {
    let item: TMDBItem
    @State private var hovering = false

    var body: some View {
        NavigationLink(value: item) {
            VStack(alignment: .leading, spacing: 8) {
                RetryImage(url: item.posterURL)
                    .frame(width: 160, height: 240)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .shadow(color: .black.opacity(hovering ? 0.5 : 0.25), radius: hovering ? 16 : 6, y: 6)

                Text(item.displayTitle)
                    .font(.caption)
                    .lineLimit(1)
                    .frame(width: 160, alignment: .leading)
            }
            .scaleEffect(hovering ? 1.05 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: hovering)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

struct HomeView: View {
    @StateObject private var model = HomeModel()
    @AppStorage("vela.tmdbKey") private var tmdbKey = ""
    @ObservedObject private var library = Library.shared

    var body: some View {
        ZStack {
            VelaBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 36) {
                    if tmdbKey.isEmpty {
                        TMDBKeyCard()
                    }
                    if !model.hero.isEmpty {
                        HeroCarousel(items: model.hero)
                    }

                    if let error = model.error {
                        HStack(spacing: 12) {
                            Text(error).foregroundStyle(.red)
                            Button("Retry") {
                                Task { await model.load() }
                            }
                            .buttonStyle(.glass)
                        }
                        .padding(.horizontal, 32)
                    }

                    if !library.recents.isEmpty {
                        PosterRow(row: Row(title: "Continue Watching", items: library.recents.map(\.tmdb), wide: true))
                    }
                    if !library.favorites.isEmpty {
                        PosterRow(row: Row(title: "My List", items: library.favorites.map(\.tmdb)))
                    }

                    ForEach(model.rows) { row in
                        PosterRow(row: row)
                    }
                }
                .padding(.vertical, 24)
            }
        }
        .navigationDestination(for: TMDBItem.self) { item in
            DetailView(item: item)
        }
        .task(id: tmdbKey) { await model.load() }
    }
}
