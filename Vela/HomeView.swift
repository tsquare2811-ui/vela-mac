import Combine
import SwiftUI

struct RootDetail: View {
    let section: VelaSection
    var body: some View {
        NavigationStack {
            if section == .home {
                HomeView()
            } else {
                switch section {
                case .movies: CatalogView(kind: .movie)
                case .series: CatalogView(kind: .tv)
                case .addons: AddonsView()
                case .liveTV: LiveTVView()
                case .sports: WebsitesView(title: "Sports", category: "Sports")
                case .websites: WebsitesView(title: "Websites", category: "General")
                case .settings: SettingsView()
                default: SectionView(section: section)
                }
            }
        }
        .id(section)
    }
}

struct DetailView: View {
    let item: TMDBItem
    @ObservedObject private var store = AddonStore.shared
    @Environment(\.openWindow) private var openWindow
    @ObservedObject private var library = Library.shared
    @State private var streams: [StreamOption] = []
    @State private var loadingStreams = false
    @State private var streamsMessage: String?
    @State private var playing: PlayItem?
    @State private var scrollTick = 0
    @State private var showStreams = false
    @State private var videos: [TMDBVideo] = []
    @State private var trailerReady = false
    @State private var trailerMuted = true
    @State private var watchingVideo: TMDBVideo?

    @State private var seasons: [SeasonInfo] = []
    @State private var selectedSeason = -1
    @State private var episodes: [Episode] = []
    @State private var selectedEpisode: Episode?
    @State private var loadingEpisodes = false
    @State private var episodesMessage: String?
    @State private var imdbID: String?
    @State private var pendingFirst = false

    private var trailerKey: String? {
        videos.first(where: { $0.type == "Trailer" || $0.type == "Teaser" })?.key
    }

    private var isSeries: Bool { item.kind == .tv }

    private var episodeTag: String {
        guard let e = selectedEpisode else { return "" }
        return "S\(e.seasonNumber)E\(e.episodeNumber)"
    }

    private var playTitle: String {
        isSeries && selectedEpisode != nil ? "\(item.displayTitle) \(episodeTag)" : item.displayTitle
    }

    private var hasNext: Bool {
        guard let current = selectedEpisode else { return false }
        if let idx = episodes.firstIndex(where: { $0.id == current.id }), idx + 1 < episodes.count {
            return true
        }
        return seasons.contains { $0.seasonNumber > current.seasonNumber }
    }

    var body: some View {
        ZStack {
            VelaBackground()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        hero
                        HStack(alignment: .top, spacing: 28) {
                            RetryImage(url: item.posterURL)
                                .frame(width: 200, height: 300)
                                .clipShape(RoundedRectangle(cornerRadius: 18))
                                .shadow(color: .black.opacity(0.4), radius: 16, y: 8)
                            infoColumn
                        }
                        .padding(.horizontal, 32)
                        .padding(.top, 32)
                        .padding(.bottom, 24)

                        videosSection

                        streamsSection
                            .id("streams")
                    }
                }
                .onChange(of: scrollTick) { _, _ in
                    withAnimation(.easeInOut(duration: 0.4)) {
                        proxy.scrollTo("streams", anchor: .top)
                    }
                }
            }
        }
        .navigationTitle(item.displayTitle)
        .sheet(item: movieSheetItem) { play in
            PlayerView(item: play)
        }
        .sheet(isPresented: $showStreams) {
            streamsSheet
        }
        .sheet(item: $watchingVideo) { video in
            VideoSheet(video: video)
        }
        .onChange(of: playing == nil) { _, isNil in
            if !isNil { trailerMuted = true }
        }
        .onChange(of: watchingVideo == nil) { _, isNil in
            if !isNil { trailerMuted = true }
        }
        .task {
            if isSeries { await loadShow() }
        }
        .task {
            await loadVideos()
        }
        .onChange(of: selectedSeason) { _, newValue in
            Task { await loadEpisodes(newValue) }
        }
    }

    private var movieSheetItem: Binding<PlayItem?> {
        Binding(get: { isSeries ? nil : playing }, set: { playing = $0 })
    }

    private var seriesSheetItem: Binding<PlayItem?> {
        Binding(get: { isSeries ? playing : nil }, set: { playing = $0 })
    }

    private var streamsSheet: some View {
        ZStack {
            VelaBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.displayTitle).font(.title2.bold())
                            if let ep = selectedEpisode {
                                Text("\(episodeTag) · \(ep.name ?? "Episode \(ep.episodeNumber)")")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button {
                            showStreams = false
                        } label: {
                            Image(systemName: "xmark").padding(4)
                        }
                        .buttonStyle(.glass)
                    }
                    streamsContent
                }
                .padding(24)
            }
        }
        .frame(minWidth: 1020, minHeight: 560)
        .sheet(item: seriesSheetItem) { play in
            PlayerView(item: play)
        }
    }

    // detail hero v2
    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear
                .aspectRatio(2.2, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: 620)
                .overlay(alignment: .top) {
                    RetryImage(url: item.backdropURL ?? item.posterURL)
                }
                .overlay {
                    if let key = trailerKey {
                        TrailerBackdrop(key: key, muted: trailerMuted, ready: $trailerReady)
                            .id(key)
                            .opacity(trailerReady ? 1 : 0)
                            .animation(.easeInOut(duration: 1.0), value: trailerReady)
                            .allowsHitTesting(false)
                    }
                }
                .clipped()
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
            VStack(alignment: .leading, spacing: 10) {
                Text(item.kind == .movie ? "MOVIE" : "SERIES")
                    .font(.caption.bold())
                    .tracking(1.5)
                    .foregroundStyle(Color.white.opacity(0.8))
                Text(item.displayTitle)
                    .font(.system(size: 52, weight: .bold))
                    .lineLimit(2)
                    .foregroundStyle(Color.white)
            }
            .padding(40)
        }
        .overlay(alignment: .bottomTrailing) {
            muteButton
        }
        .clipShape(RoundedRectangle(cornerRadius: 28))
        .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
        .padding(.horizontal, 32)
        .padding(.top, 24)
    }

    private var infoColumn: some View {
        VStack(alignment: .leading, spacing: 20) {
            if let rating = item.voteAverage {
                Label(String(format: "%.1f", rating), systemImage: "star.fill")
                    .font(.headline)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .glassEffect(.regular, in: .capsule)
            }

            Text(item.overview ?? "")
                .font(.body)
                .lineSpacing(4)

            HStack(spacing: 12) {
                Button {
                    library.toggleFavorite(item)
                } label: {
                    Label(
                        library.isFavorite(item) ? "In My List" : "Add to My List",
                        systemImage: library.isFavorite(item) ? "heart.fill" : "heart"
                    )
                }
                .buttonStyle(.glass)
                if let note = library.lastNote(for: item) {
                    Text("Last played: \(note)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            if isSeries {
                seriesSection
            } else {
                Button {
                    loadMovieStreams()
                } label: {
                    Label("Find Streams", systemImage: "play.fill")
                        .font(.headline)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glass)
                .disabled(loadingStreams)
            }
        }
        .frame(maxWidth: 720, alignment: .leading)
    }

    private var streamsSection: some View {
        Group {
            if !isSeries {
                streamsContent
            }
        }
        .padding(.horizontal, 32)
        .padding(.bottom, 40)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var streamsContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            if loadingStreams {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Finding streams...")
                        .foregroundStyle(.secondary)
                }
            }

            if let streamsMessage {
                Text(streamsMessage)
                    .foregroundStyle(.secondary)
            }

            if !streams.isEmpty {
                StreamTable(
                    title: isSeries ? "\(streams.count) streams · \(episodeTag)" : "\(streams.count) streams",
                    streams: streams,
                    showNext: isSeries && hasNext,
                    onNext: { goNext() },
                    actions: StreamActions(
                        playDefault: { stream in playWithDefault(stream) },
                        playInVela: { stream in
                            openWindow(id: "player", value: makePlayItem(stream))
                            markPlayed()
                        },
                        openIn: { player, stream in
                            Task { await open(player, stream) }
                        },
                        copy: { stream in
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(stream.url.absoluteString, forType: .string)
                            streamsMessage = "Link copied."
                        }
                    )
                )
            }
        }
    }

    @ViewBuilder
    private var seriesSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Text("Episodes").font(.title3.bold())
                if !seasons.isEmpty {
                    Picker("Season", selection: $selectedSeason) {
                        ForEach(seasons) { season in
                            Text(season.name).tag(season.seasonNumber)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 200)
                }
                if loadingEpisodes { ProgressView().controlSize(.small) }
            }

            if let episodesMessage {
                Text(episodesMessage).foregroundStyle(.red)
            }

            LazyVStack(spacing: 10) {
                ForEach(episodes) { ep in
                    episodeRow(ep)
                }
            }
        }
    }

    @ViewBuilder
    private func episodeRow(_ ep: Episode) -> some View {
        let selected = selectedEpisode?.id == ep.id
        let watchedKey = "tv-\(item.id)-\(ep.seasonNumber)-\(ep.episodeNumber)"
        Button {
            selectEpisode(ep)
        } label: {
            HStack(spacing: 12) {
                RetryImage(url: ep.stillURL)
                    .frame(width: 128, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(ep.episodeNumber). \(ep.name ?? "Episode \(ep.episodeNumber)")")
                        .font(.subheadline.bold())
                        .lineLimit(1)
                    Text(ep.overview ?? "")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                if library.isWatched(watchedKey) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular, in: .rect(cornerRadius: 16))
        .contextMenu {
            Button(library.isWatched(watchedKey) ? "Mark as Unwatched" : "Mark as Watched") {
                library.toggleWatched(watchedKey)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.white.opacity(selected ? 0.8 : 0), lineWidth: 2)
        )
    }

    private func open(_ player: ExternalPlayer, _ stream: StreamOption) async {
        let ok = await player.open(stream.url)
        if ok {
            markPlayed()
            trailerMuted = true
        }
        streamsMessage = ok ? nil : "Couldn't open \(player.name). Make sure it's installed and has been opened at least once."
    }

    private func playWithDefault(_ stream: StreamOption) {
        let choice = UserDefaults.standard.string(forKey: "vela.defaultPlayer") ?? "vela"
        if let player = ExternalPlayer(rawValue: choice) {
            Task { await open(player, stream) }
        } else {
            openWindow(id: "player", value: makePlayItem(stream))
            markPlayed()
        }
    }

    private func makePlayItem(_ stream: StreamOption) -> PlayItem {
        let key: String
        if isSeries, let ep = selectedEpisode {
            key = "tv-\(item.id)-\(ep.seasonNumber)-\(ep.episodeNumber)"
        } else {
            key = "movie-\(item.id)"
        }
        var subType = ""
        var subID = ""
        if let imdb = imdbID {
            if isSeries, let ep = selectedEpisode {
                subType = "series"
                subID = "\(imdb):\(ep.seasonNumber):\(ep.episodeNumber)"
            } else if !isSeries {
                subType = "movie"
                subID = imdb
            }
        }
        return PlayItem(
            title: playTitle,
            url: stream.url,
            progressKey: key,
            titleKey: "\(item.kind.rawValue)-\(item.id)",
            startAt: library.resumePoint(for: key),
            subType: subType,
            subID: subID
        )
    }

    private func markPlayed() {
        if isSeries, let ep = selectedEpisode {
            library.markPlayed(item, note: episodeTag, watchedKey: "tv-\(item.id)-\(ep.seasonNumber)-\(ep.episodeNumber)")
        } else {
            library.markPlayed(item, note: nil, watchedKey: "movie-\(item.id)")
        }
    }

    private func loadVideos() async {
        if let list = try? await TMDB.videos(kind: item.kind, id: item.id) {
            videos = list
        }
    }

    @ViewBuilder
    private var muteButton: some View {
        if trailerKey != nil && trailerReady {
            Button {
                trailerMuted.toggle()
            } label: {
                Image(systemName: trailerMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .padding(6)
            }
            .buttonStyle(.glass)
            .padding(28)
        }
    }

    @ViewBuilder
    private var videosSection: some View {
        if !videos.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Videos").font(.title2.bold())
                ScrollingRow(items: Array(videos.prefix(10)), step: 3, spacing: 16, horizontalPadding: 0) { video in
                    VideoCard(video: video) { watchingVideo = video }
                }
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 24)
        }
    }

    private func loadShow() async {
        do {
            let show = try await TMDB.get("/tv/\(item.id)", as: ShowDetails.self)
            let all = show.seasons ?? []
            let regular = all.filter { $0.seasonNumber > 0 }
            seasons = regular.isEmpty ? all : regular
            if let first = seasons.first { selectedSeason = first.seasonNumber }
        } catch {
            episodesMessage = "Couldn't load seasons: \(error.localizedDescription)"
        }
    }

    private func loadEpisodes(_ number: Int) async {
        guard number >= 0 else { return }
        loadingEpisodes = true
        episodesMessage = nil
        episodes = []
        do {
            let season = try await TMDB.get("/tv/\(item.id)/season/\(number)", as: SeasonDetails.self)
            if selectedSeason == number {
                episodes = season.episodes ?? []
                if pendingFirst {
                    pendingFirst = false
                    if let first = episodes.first { selectEpisode(first) }
                }
            }
        } catch {
            episodesMessage = "Couldn't load episodes: \(error.localizedDescription)"
        }
        loadingEpisodes = false
    }

    private func goNext() {
        guard let current = selectedEpisode else { return }
        if let idx = episodes.firstIndex(where: { $0.id == current.id }), idx + 1 < episodes.count {
            selectEpisode(episodes[idx + 1])
            return
        }
        if let next = seasons.first(where: { $0.seasonNumber > current.seasonNumber }) {
            pendingFirst = true
            selectedSeason = next.seasonNumber
        }
    }

    private func selectEpisode(_ ep: Episode) {
        selectedEpisode = ep
        loadingStreams = true
        streamsMessage = nil
        streams = []
        showStreams = true
        Task {
            var imdb = imdbID
            if imdb == nil {
                imdb = (try? await TMDB.externalIDs(kind: .tv, id: item.id))?.imdbId
                imdbID = imdb
            }
            guard let imdb, !imdb.isEmpty else {
                streamsMessage = "Couldn't find an IMDb ID for this show."
                loadingStreams = false
                return
            }
            let found = await StreamFetcher.streams(
                addons: store.addons,
                type: "series",
                videoID: "\(imdb):\(ep.seasonNumber):\(ep.episodeNumber)"
            )
            guard selectedEpisode?.id == ep.id else { return }
            streams = found
            if found.isEmpty {
                streamsMessage = "No streams found for this episode."
            }
            loadingStreams = false
        }
    }

    private func loadMovieStreams() {
        loadingStreams = true
        streamsMessage = nil
        streams = []
        scrollTick += 1
        Task {
            let ids = try? await TMDB.externalIDs(kind: .movie, id: item.id)
            guard let imdb = ids?.imdbId, !imdb.isEmpty else {
                streamsMessage = "Couldn't find an IMDb ID for this title."
                loadingStreams = false
                return
            }
            imdbID = imdb
            let found = await StreamFetcher.streams(addons: store.addons, type: "movie", videoID: imdb)
            streams = found
            if found.isEmpty {
                streamsMessage = "No streams found. Check that a stream addon is installed and switched on in Addons."
            }
            loadingStreams = false
        }
    }
}
