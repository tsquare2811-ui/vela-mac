import SwiftUI
import AppKit
import UniformTypeIdentifiers

enum VelaTheme: String, CaseIterable, Identifiable {
    case aurora = "Aurora"
    case midnight = "Midnight"
    case sunset = "Sunset"
    case ocean = "Ocean"
    case forest = "Forest"
    case macGlass = "Mac Glass"
    case custom = "Custom Image"

    var id: String { rawValue }

    var colors: [Color] {
        switch self {
        case .aurora, .custom, .macGlass:
            return [Color(red: 0.10, green: 0.08, blue: 0.25), Color(red: 0.02, green: 0.15, blue: 0.30), Color(red: 0.25, green: 0.06, blue: 0.22)]
        case .midnight:
            return [Color(red: 0.03, green: 0.03, blue: 0.08), Color(red: 0.06, green: 0.07, blue: 0.16), Color(red: 0.02, green: 0.02, blue: 0.05)]
        case .sunset:
            return [Color(red: 0.30, green: 0.08, blue: 0.18), Color(red: 0.42, green: 0.16, blue: 0.14), Color(red: 0.16, green: 0.06, blue: 0.24)]
        case .ocean:
            return [Color(red: 0.02, green: 0.12, blue: 0.25), Color(red: 0.03, green: 0.26, blue: 0.36), Color(red: 0.04, green: 0.10, blue: 0.22)]
        case .forest:
            return [Color(red: 0.03, green: 0.14, blue: 0.12), Color(red: 0.06, green: 0.24, blue: 0.18), Color(red: 0.03, green: 0.10, blue: 0.14)]
        }
    }
}

enum Wallpaper {
    static var url: URL? {
        guard let base = try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        ) else { return nil }
        let dir = base.appendingPathComponent("Vela", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("wallpaper")
    }

    static func image() -> NSImage? {
        guard let url else { return nil }
        return NSImage(contentsOf: url)
    }
}

struct VelaBackground: View {
    @AppStorage("vela.theme") private var themeName = VelaTheme.aurora.rawValue
    @AppStorage("vela.wallpaperVersion") private var wallpaperVersion = 0

    var body: some View {
        let theme = VelaTheme(rawValue: themeName) ?? .aurora
        ZStack {
            if theme == .macGlass {
                VisualEffectBackground()
            } else {
                LinearGradient(colors: theme.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            if theme == .custom, let image = Wallpaper.image() {
                Color.clear
                    .overlay {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
                Color.black.opacity(0.3)
            }
        }
        .id(wallpaperVersion)
        .ignoresSafeArea()
    }
}

struct SettingsView: View {
    @AppStorage("vela.defaultPlayer") private var defaultPlayer = "vela"
    @AppStorage("vela.theme") private var themeName = VelaTheme.aurora.rawValue
    @AppStorage("vela.wallpaperVersion") private var wallpaperVersion = 0
    @State private var message: String?
    @AppStorage("vela.tmdbKey") private var storedKey = ""
    @State private var keyDraft = ""
    @State private var keyMessage: String?
    @State private var keyOK = false
    @State private var keyChecking = false

    var body: some View {
        ZStack {
            VelaBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("Settings").font(.largeTitle.bold())

                    card {
                        Text("Default player").font(.title3.bold())
                        Text("Used when you click Play on a stream or channel. The arrow next to Play still lets you pick another player.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Picker("Default player", selection: $defaultPlayer) {
                            Text("Vela Player").tag("vela")
                            ForEach(ExternalPlayer.allCases) { player in
                                Text(player.name).tag(player.rawValue)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 220)
                    }

                    card {
                        Text("TMDB integration").font(.title3.bold())
                        Text("Vela uses TMDB (free) for posters, descriptions, episodes and trailers. Create a free account, open Settings → API, and paste your API key or Read Access Token here. It stays on this Mac.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 12) {
                            SecureField(
                                storedKey.isEmpty ? "Paste your TMDB key" : "Key saved. Paste a new one to replace it",
                                text: $keyDraft
                            )
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { saveKey() }
                            Button {
                                saveKey()
                            } label: {
                                if keyChecking {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Text("Save & Test")
                                }
                            }
                            .buttonStyle(.glass)
                            .disabled(keyChecking || keyDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                        HStack(spacing: 12) {
                            Button("Get a free key") {
                                if let url = URL(string: "https://www.themoviedb.org/settings/api") {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                            .buttonStyle(.glass)
                            if !storedKey.isEmpty {
                                Button("Remove Key") {
                                    storedKey = ""
                                    keyOK = false
                                    keyMessage = "Key removed."
                                }
                                .buttonStyle(.glass)
                            }
                        }
                        if let keyMessage {
                            Text(keyMessage)
                                .foregroundStyle(keyOK ? Color.green : Color.red)
                        }
                    }

                    card {
                        Text("Appearance").font(.title3.bold())
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 14)], spacing: 14) {
                            ForEach(VelaTheme.allCases) { theme in
                                swatch(theme)
                            }
                        }
                        HStack(spacing: 12) {
                            Button("Choose Image…") { chooseWallpaper() }
                                .buttonStyle(.glass)
                            if themeName == VelaTheme.custom.rawValue {
                                Button("Remove Image") {
                                    themeName = VelaTheme.aurora.rawValue
                                    if let url = Wallpaper.url { try? FileManager.default.removeItem(at: url) }
                                    wallpaperVersion += 1
                                }
                                .buttonStyle(.glass)
                            }
                        }
                        if let message {
                            Text(message).foregroundStyle(.red)
                        }
                    }

                    card {
                        Text("Library").font(.title3.bold())
                        Text("Continue Watching and watched marks are stored only on this Mac. You can also right-click a card in Continue Watching to remove it.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Button("Clear Continue Watching") {
                            Library.shared.clearRecents()
                        }
                        .buttonStyle(.glass)
                    }

                    card {
                        Text("About").font(.title3.bold())
                        Text("Vela for Mac · version 1.0 · player engine \(MPVCheck.version)")
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(32)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder
    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            content()
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }

    @ViewBuilder
    private func swatch(_ theme: VelaTheme) -> some View {
        let selected = themeName == theme.rawValue
        Button {
            if theme == .custom && Wallpaper.image() == nil {
                chooseWallpaper()
            } else {
                themeName = theme.rawValue
                wallpaperVersion += 1
            }
        } label: {
            VStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 14)
                    .fill(theme == .macGlass ? AnyShapeStyle(Material.ultraThinMaterial) : AnyShapeStyle(LinearGradient(colors: theme.colors, startPoint: .topLeading, endPoint: .bottomTrailing)))
                    .frame(height: 70)
                    .overlay {
                        if theme == .custom {
                            Image(systemName: "photo").font(.title2)
                        } else if theme == .macGlass {
                            Image(systemName: "macwindow").font(.title2)
                        }
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(Color.white.opacity(selected ? 0.9 : 0.15), lineWidth: selected ? 3 : 1)
                    )
                Text(theme.rawValue).font(.caption)
            }
        }
        .buttonStyle(.plain)
    }

    private func saveKey() {
        let candidate = keyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty else { return }
        keyChecking = true
        keyMessage = nil
        Task {
            let result = await TMDB.validate(candidate)
            keyChecking = false
            if result == true {
                storedKey = candidate
                keyDraft = ""
                keyOK = true
                keyMessage = "Key works and is saved."
            } else if result == false {
                keyOK = false
                keyMessage = "TMDB rejected this key. Copy it again from themoviedb.org/settings/api."
            } else {
                keyOK = false
                keyMessage = "Couldn't reach TMDB. Check your connection and try again."
            }
        }
    }

    private func chooseWallpaper() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let source = panel.url, let destination = Wallpaper.url else { return }
        do {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.copyItem(at: source, to: destination)
            themeName = VelaTheme.custom.rawValue
            wallpaperVersion += 1
            message = nil
        } catch {
            message = "Couldn't use that image: \(error.localizedDescription)"
        }
    }
}
