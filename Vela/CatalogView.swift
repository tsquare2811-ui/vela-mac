import Combine
import SwiftUI

enum MediaKind: String, Codable {
    case movie, tv
    var title: String { self == .movie ? "Movies" : "Series" }
}

struct LanguageOption: Hashable, Identifiable {
    let code: String
    let name: String
    var id: String { code }
}

let velaLanguages: [LanguageOption] = [
    LanguageOption(code: "", name: "All Languages"),
    LanguageOption(code: "hi", name: "Hindi"),
    LanguageOption(code: "ta", name: "Tamil"),
    LanguageOption(code: "te", name: "Telugu"),
    LanguageOption(code: "ml", name: "Malayalam"),
    LanguageOption(code: "kn", name: "Kannada"),
    LanguageOption(code: "bn", name: "Bengali"),
    LanguageOption(code: "mr", name: "Marathi"),
    LanguageOption(code: "pa", name: "Punjabi"),
    LanguageOption(code: "en", name: "English"),
    LanguageOption(code: "ko", name: "Korean"),
    LanguageOption(code: "ja", name: "Japanese")
]

enum SortOption: String, CaseIterable, Identifiable {
    case popular = "Popular"
    case topRated = "Top Rated"
    case newest = "Newest"
    var id: String { rawValue }

    func value(for kind: MediaKind) -> String {
        switch self {
        case .popular: return "popularity.desc"
        case .topRated: return "vote_average.desc"
        case .newest: return kind == .movie ? "primary_release_date.desc" : "first_air_date.desc"
        }
    }
}

struct CatalogSource: Identifiable, Hashable {
    let id: String
    let label: String
    let addon: Addon?
    let catalog: ManifestCatalog?

    var isTMDB: Bool { addon == nil }
}

@MainActor
final class CatalogModel: ObservableObject {
    @Published var items: [TMDBItem] = []
    @Published var metas: [AddonMeta] = []
    @Published var loading = false
    @Published var error: String?

    private var kind: MediaKind = .movie
    private var language = ""
    private var sort: SortOption = .popular
    private var query = ""
    private var source: CatalogSource?
    private var page = 1
    private var canLoadMore = true
    private var generation = 0

    func reload(kind: MediaKind, language: String, sort: SortOption, query: String, source: CatalogSource?) {
        generation += 1
        loading = false
        items = []
        metas = []
        page = 1
        canLoadMore = true
        error = nil
        self.kind = kind
        self.language = language
        self.sort = sort
        self.query = query
        self.source = source
    }

    private var today: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    private func request(page: Int) -> (String, [URLQueryItem]) {
        var extra = [
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "include_adult", value: "false")
        ]
        if !query.isEmpty {
            extra.append(URLQueryItem(name: "query", value: query))
            return ("/search/\(kind.rawValue)", extra)
        }
        extra.append(URLQueryItem(name: "sort_by", value: sort.value(for: kind)))
        if !language.isEmpty {
            extra.append(URLQueryItem(name: "with_original_language", value: language))
        }
        if sort == .topRated {
            extra.append(URLQueryItem(name: "vote_count.gte", value: "100"))
        }
        if sort == .newest {
            let key = kind == .movie ? "primary_release_date.lte" : "first_air_date.lte"
            extra.append(URLQueryItem(name: key, value: today))
            extra.append(URLQueryItem(name: "vote_count.gte", value: "5"))
        }
        return ("/discover/\(kind.rawValue)", extra)
    }

    func loadMore() async {
        guard !loading, canLoadMore else { return }
        loading = true
        let gen = generation

        if let source, let addon = source.addon, let catalog = source.catalog, query.isEmpty {
            do {
                let result = try await AddonCatalogFetcher.fetch(addon: addon, catalog: catalog, kind: kind, skip: metas.count)
                guard gen == generation else { return }
                let existing = Set(metas.map(\.id))
                let fresh = result.filter { !existing.contains($0.id) }
                metas += fresh
                if fresh.isEmpty { canLoadMore = false }
            } catch {
                guard gen == generation else { return }
                self.error = error.localizedDescription
            }
            loading = false
            return
        }

        let currentPage = page
        let (path, extra) = request(page: currentPage)
        do {
            let result = try await TMDB.fetch(path, extra: extra)
            guard gen == generation else { return }
            let existing = Set(items.map(\.id))
            items += result.filter { !existing.contains($0.id) }
            page += 1
            if result.isEmpty || currentPage >= 500 { canLoadMore = false }
        } catch {
            guard gen == generation else { return }
            self.error = error.localizedDescription
        }
        loading = false
    }

    func retry() {
        error = nil
        Task { await loadMore() }
    }
}

struct FilterKey: Hashable {
    let language: String
    let sort: SortOption
    let search: String
    let source: String
    var key: String = ""
}

struct MetaCard: View {
    let meta: AddonMeta
    @State private var hovering = false

    var body: some View {
        NavigationLink(value: meta) {
            VStack(alignment: .leading, spacing: 8) {
                RetryImage(url: meta.poster)
                    .frame(width: 160, height: 240)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .shadow(color: .black.opacity(hovering ? 0.5 : 0.25), radius: hovering ? 16 : 6, y: 6)
                Text(meta.name)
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

struct MetaDetailLoader: View {
    let meta: AddonMeta
    @State private var item: TMDBItem?
    @State private var failed = false

    var body: some View {
        ZStack {
            if let item {
                DetailView(item: item)
            } else {
                VelaBackground()
                if failed {
                    VStack(spacing: 8) {
                        Text(Config.hasTMDBKey ? "Couldn't match this title on TMDB" : "Add your TMDB key in Settings to open details").font(.headline)
                        Text(meta.name).foregroundStyle(.secondary)
                    }
                    .padding(24)
                    .glassEffect(.regular, in: .rect(cornerRadius: 22))
                } else {
                    ProgressView().controlSize(.large)
                }
            }
        }
        .task {
            if let found = await TMDB.resolve(meta) {
                item = found
            } else {
                failed = true
            }
        }
    }
}

struct CatalogView: View {
    let kind: MediaKind
    @ObservedObject private var store = AddonStore.shared
    @StateObject private var model = CatalogModel()
    @State private var sourceID = "tmdb"
    @State private var language = ""
    @State private var sort: SortOption = .popular
    @State private var search = ""
    @AppStorage("vela.tmdbKey") private var tmdbKey = ""

    private var sources: [CatalogSource] {
        var list = [CatalogSource(id: "tmdb", label: "TMDB", addon: nil, catalog: nil)]
        let wanted = kind == .movie ? "movie" : "series"
        for addon in store.addons where addon.enabled && addon.roles.contains(.catalog) && !addon.disabledRoles.contains(.catalog) {
            for catalog in addon.catalogs where catalog.type == wanted && !catalog.needsExtra {
                list.append(CatalogSource(
                    id: addon.id + "|" + catalog.id,
                    label: "\(addon.name) · \(catalog.name ?? catalog.id)",
                    addon: addon,
                    catalog: catalog
                ))
            }
        }
        return list
    }

    private var activeSource: CatalogSource {
        sources.first(where: { $0.id == sourceID }) ?? sources[0]
    }

    private var usingAddon: Bool {
        !activeSource.isTMDB && search.isEmpty
    }

    var body: some View {
        ZStack {
            VelaBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(alignment: .center, spacing: 12) {
                        Text(kind.title)
                            .font(.largeTitle.bold())
                        Spacer()
                        if sources.count > 1 {
                            Picker("Catalog", selection: Binding(
                                get: { activeSource.id },
                                set: { sourceID = $0 }
                            )) {
                                ForEach(sources) { source in
                                    Text(source.label).tag(source.id)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 260)
                        }
                        if activeSource.isTMDB {
                            Picker("Language", selection: $language) {
                                ForEach(velaLanguages) { Text($0.name).tag($0.code) }
                            }
                            .labelsHidden()
                            .frame(width: 170)
                            Picker("Sort", selection: $sort) {
                                ForEach(SortOption.allCases) { Text($0.rawValue).tag($0) }
                            }
                            .labelsHidden()
                            .frame(width: 130)
                        }
                    }
                    .padding(.horizontal, 32)

                    if tmdbKey.isEmpty && !usingAddon {
                        TMDBKeyCard()
                    }

                    if let error = model.error {
                        HStack {
                            Text(error).foregroundStyle(.red)
                            Button("Retry") { model.retry() }
                        }
                        .padding(.horizontal, 32)
                    }

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 20)], spacing: 24) {
                        if usingAddon {
                            ForEach(model.metas) { meta in
                                MetaCard(meta: meta)
                                    .onAppear {
                                        if meta.id == model.metas.last?.id {
                                            Task { await model.loadMore() }
                                        }
                                    }
                            }
                        } else {
                            ForEach(model.items) { item in
                                PosterCard(item: item)
                                    .onAppear {
                                        if item.id == model.items.last?.id {
                                            Task { await model.loadMore() }
                                        }
                                    }
                            }
                        }
                    }
                    .padding(.horizontal, 32)

                    if model.loading {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding()
                    } else if (usingAddon ? model.metas.isEmpty : model.items.isEmpty) && model.error == nil && !(tmdbKey.isEmpty && !usingAddon) {
                        Text("No results")
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 32)
                    }
                }
                .padding(.vertical, 32)
            }
        }
        .navigationDestination(for: TMDBItem.self) { item in
            DetailView(item: item)
        }
        .navigationDestination(for: AddonMeta.self) { meta in
            MetaDetailLoader(meta: meta)
        }
        .searchable(text: $search, prompt: "Search \(kind.title)")
        .task(id: FilterKey(language: language, sort: sort, search: search, source: activeSource.id, key: tmdbKey)) {
            if !search.isEmpty {
                try? await Task.sleep(nanoseconds: 450_000_000)
            }
            if Task.isCancelled { return }
            model.reload(kind: kind, language: language, sort: sort, query: search, source: activeSource)
            if tmdbKey.isEmpty && (activeSource.isTMDB || !search.isEmpty) { return }
            await model.loadMore()
        }
    }
}
