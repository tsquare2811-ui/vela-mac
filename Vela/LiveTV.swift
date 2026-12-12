import Combine
import SwiftUI
import AppKit

struct LiveChannel: Codable, Identifiable, Hashable {
    let channelID: String
    let name: String
    let logo: String?
    let addonID: String
    let addonName: String

    var id: String { addonID + "|" + channelID }
}

struct RawChannelMeta: Decodable {
    let id: String
    let name: String?
    let poster: String?
    let logo: String?
}

struct RawChannelCatalog: Decodable {
    let metas: [RawChannelMeta]?
}

struct LiveSource: Identifiable, Hashable {
    let addon: Addon
    let catalog: ManifestCatalog

    var id: String { addon.id + "|" + catalog.id }
    var label: String { "\(addon.name) · \(catalog.name ?? catalog.id)" }
}

@MainActor
final class LiveStore: ObservableObject {
    static let shared = LiveStore()

    @Published private(set) var favorites: [LiveChannel] = []
    @Published private(set) var recents: [LiveChannel] = []

    private let favKey = "vela.live.favorites.v1"
    private let recentKey = "vela.live.recents.v1"

    init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: favKey),
           let value = try? JSONDecoder().decode([LiveChannel].self, from: data) { favorites = value }
        if let data = defaults.data(forKey: recentKey),
           let value = try? JSONDecoder().decode([LiveChannel].self, from: data) { recents = value }
    }

    private func save() {
        let defaults = UserDefaults.standard
        if let data = try? JSONEncoder().encode(favorites) { defaults.set(data, forKey: favKey) }
        if let data = try? JSONEncoder().encode(recents) { defaults.set(data, forKey: recentKey) }
    }

    func isFavorite(_ channel: LiveChannel) -> Bool {
        favorites.contains { $0.id == channel.id }
    }

    func toggleFavorite(_ channel: LiveChannel) {
        if let index = favorites.firstIndex(where: { $0.id == channel.id }) {
            favorites.remove(at: index)
        } else {
            favorites.insert(channel, at: 0)
        }
        save()
    }

    func markPlayed(_ channel: LiveChannel) {
        recents.removeAll { $0.id == channel.id }
        recents.insert(channel, at: 0)
        if recents.count > 20 { recents = Array(recents.prefix(20)) }
        save()
    }
}

@MainActor
final class LiveModel: ObservableObject {
    @Published var channels: [LiveChannel] = []
    @Published var loading = false
    @Published var error: String?
    private var generation = 0

    func load(_ source: LiveSource) async {
        generation += 1
        let gen = generation
        loading = true
        error = nil
        channels = []

        let encoded = source.catalog.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? source.catalog.id
        guard let url = URL(string: "\(source.addon.baseURL)/catalog/tv/\(encoded).json") else {
            error = "Bad catalog address."
            loading = false
            return
        }
        do {
            let data = try await Net.data(from: url)
            let decoded = try JSONDecoder().decode(RawChannelCatalog.self, from: data)
            guard gen == generation else { return }
            channels = (decoded.metas ?? []).map {
                LiveChannel(
                    channelID: $0.id,
                    name: $0.name ?? $0.id,
                    logo: $0.logo ?? $0.poster,
                    addonID: source.addon.id,
                    addonName: source.addon.name
                )
            }
        } catch {
            guard gen == generation else { return }
            self.error = "Couldn't load channels: \(error.localizedDescription)"
        }
        if gen == generation { loading = false }
    }
}

struct ChannelCard: View {
    let channel: LiveChannel
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 8) {
            RetryImage(url: channel.logo.flatMap { URL(string: $0) }, fit: true)
                .frame(width: 160, height: 100)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .shadow(color: .black.opacity(hovering ? 0.5 : 0.25), radius: hovering ? 14 : 5, y: 5)
            Text(channel.name)
                .font(.caption)
                .lineLimit(1)
                .frame(width: 160)
        }
        .scaleEffect(hovering ? 1.05 : 1)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: hovering)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}

struct LiveTVView: View {
    @ObservedObject private var store = AddonStore.shared
    @ObservedObject private var live = LiveStore.shared
    @StateObject private var model = LiveModel()
    @State private var selectedID = ""
    @State private var search = ""

    private var sources: [LiveSource] {
        store.addons
            .filter { $0.enabled && $0.roles.contains(.liveTV) && !$0.disabledRoles.contains(.liveTV) }
            .flatMap { addon in
                addon.catalogs
                    .filter { $0.type == "tv" }
                    .map { LiveSource(addon: addon, catalog: $0) }
            }
    }

    private var active: LiveSource? {
        sources.first { $0.id == selectedID } ?? sources.first
    }

    private var filtered: [LiveChannel] {
        search.isEmpty
            ? model.channels
            : model.channels.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        ZStack {
            VelaBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    HStack(spacing: 12) {
                        Text("Live TV").font(.largeTitle.bold())
                        Spacer()
                        if sources.count > 1 {
                            Picker("Source", selection: Binding(
                                get: { active?.id ?? "" },
                                set: { selectedID = $0 }
                            )) {
                                ForEach(sources) { source in
                                    Text(source.label).tag(source.id)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 300)
                        }
                    }

                    if sources.isEmpty {
                        Text("No Live TV addon yet. Install one in the Addons tab; it needs a Live TV badge.")
                            .foregroundStyle(.secondary)
                    }

                    if search.isEmpty {
                        if !live.favorites.isEmpty { channelRow("Favorites", live.favorites) }
                        if !live.recents.isEmpty { channelRow("Recently Watched", live.recents) }
                    }

                    if let error = model.error {
                        HStack {
                            Text(error).foregroundStyle(.red)
                            Button("Retry") {
                                Task { if let source = active { await model.load(source) } }
                            }
                        }
                    }

                    if model.loading {
                        ProgressView().frame(maxWidth: .infinity).padding()
                    }

                    if !filtered.isEmpty {
                        Text(search.isEmpty ? (active?.label ?? "Channels") : "Results")
                            .font(.title2.bold())
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 20)], spacing: 24) {
                            ForEach(filtered) { channel in
                                channelLink(channel)
                            }
                        }
                    }
                }
                .padding(32)
            }
        }
        .navigationDestination(for: LiveChannel.self) { channel in
            ChannelDetailView(channel: channel)
        }
        .searchable(text: $search, prompt: "Search channels")
        .task(id: active?.id) {
            if let source = active { await model.load(source) }
        }
    }

    @ViewBuilder
    private func channelLink(_ channel: LiveChannel) -> some View {
        NavigationLink(value: channel) {
            ChannelCard(channel: channel)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(live.isFavorite(channel) ? "Remove from Favorites" : "Add to Favorites") {
                live.toggleFavorite(channel)
            }
        }
    }

    @ViewBuilder
    private func channelRow(_ title: String, _ channels: [LiveChannel]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.title2.bold())
            ScrollingRow(items: channels, step: 4, spacing: 16, horizontalPadding: 0) { channel in
                channelLink(channel)
            }
        }
    }
}

struct ChannelDetailView: View {
    let channel: LiveChannel
    @ObservedObject private var store = AddonStore.shared
    @Environment(\.openWindow) private var openWindow
    @ObservedObject private var live = LiveStore.shared
    @State private var streams: [StreamOption] = []
    @State private var loading = true
    @State private var message: String?
    @State private var playing: PlayItem?

    var body: some View {
        ZStack {
            VelaBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 20) {
                        RetryImage(url: channel.logo.flatMap { URL(string: $0) }, fit: true)
                            .frame(width: 160, height: 100)
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                        VStack(alignment: .leading, spacing: 10) {
                            Text(channel.name).font(.largeTitle.bold())
                            Button {
                                live.toggleFavorite(channel)
                            } label: {
                                Label(
                                    live.isFavorite(channel) ? "In Favorites" : "Add to Favorites",
                                    systemImage: live.isFavorite(channel) ? "heart.fill" : "heart"
                                )
                            }
                            .buttonStyle(.glass)
                        }
                    }

                    if loading {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Finding streams...").foregroundStyle(.secondary)
                        }
                    }
                    if let message {
                        Text(message).foregroundStyle(.secondary)
                    }

                    ForEach(streams) { stream in
                        streamRow(stream)
                    }
                }
                .padding(32)
                .frame(maxWidth: 820, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .navigationTitle(channel.name)
        .sheet(item: $playing) { play in
            PlayerView(item: play)
        }
        .task { await load() }
    }

    @ViewBuilder
    private func streamRow(_ stream: StreamOption) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(stream.name).font(.subheadline.bold())
                if !stream.detail.isEmpty {
                    Text(stream.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Menu {
                Button("Vela Player") { play(stream) }
                Divider()
                ForEach(ExternalPlayer.allCases) { player in
                    Button("Open in \(player.name)") {
                        Task { await openExternal(player, stream) }
                    }
                }
            } label: {
                Label("Play", systemImage: "play.fill")
            } primaryAction: {
                playDefault(stream)
            }
            .buttonStyle(.glass)
            .fixedSize()
        }
        .padding(14)
        .glassEffect(.regular, in: .rect(cornerRadius: 16))
    }

    private func playDefault(_ stream: StreamOption) {
        let choice = UserDefaults.standard.string(forKey: "vela.defaultPlayer") ?? "vela"
        if let player = ExternalPlayer(rawValue: choice) {
            Task { await openExternal(player, stream) }
        } else {
            play(stream)
        }
    }

    private func play(_ stream: StreamOption) {
        live.markPlayed(channel)
        openWindow(id: "player", value: PlayItem(title: channel.name, url: stream.url))
    }

    private func openExternal(_ player: ExternalPlayer, _ stream: StreamOption) async {
        let ok = await player.open(stream.url)
        if ok {
            live.markPlayed(channel)
            message = nil
        } else {
            message = "Couldn't open \(player.name). Make sure it's installed and has been opened at least once."
        }
    }

    private func load() async {
        guard let addon = store.addons.first(where: { $0.id == channel.addonID }) else {
            message = "This channel's addon was removed."
            loading = false
            return
        }
        let encoded = channel.channelID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? channel.channelID
        streams = await StreamFetcher.fetch(addon: addon, type: "tv", videoID: encoded)
        if streams.isEmpty { message = "No streams found for this channel." }
        loading = false
    }
}
