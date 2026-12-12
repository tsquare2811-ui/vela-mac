import SwiftUI
import AppKit

struct ParsedStream: Identifiable {
    let stream: StreamOption
    let resolution: String
    let rank: Int
    let hdr: String
    let source: String
    let codec: String
    let size: String
    let sizeMB: Double
    let languages: String
    let container: String
    let release: String

    var id: UUID { stream.id }
    var score: Int { rank * 10 - (source == "CAM" ? 100 : 0) }
}

enum StreamParser {
    private static func has(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static let languageRules: [(String, String)] = [
        ("Hindi", "hindi|\\bhin\\b"),
        ("Tamil", "tamil|\\btam\\b"),
        ("Telugu", "telugu|\\btel\\b"),
        ("Malayalam", "malayalam|\\bmal\\b"),
        ("Kannada", "kannada|\\bkan\\b"),
        ("Bengali", "bengali|bangla|\\bben\\b"),
        ("Marathi", "marathi|\\bmar\\b"),
        ("Punjabi", "punjabi|\\bpan\\b"),
        ("English", "english|\\beng\\b"),
        ("Korean", "korean|\\bkor\\b"),
        ("Japanese", "japanese|\\bjpn\\b")
    ]

    static func parse(_ stream: StreamOption) -> ParsedStream {
        let text = stream.name + "\n" + stream.detail

        var resolution = "—"
        var rank = 0
        if has(text, "(?<![0-9])2160(?![0-9])|\\b4k\\b|\\buhd\\b") {
            resolution = "4K"; rank = 5
        } else if has(text, "(?<![0-9])1440(?![0-9])") {
            resolution = "1440p"; rank = 4
        } else if has(text, "(?<![0-9])1080(?![0-9])") {
            resolution = "1080p"; rank = 3
        } else if has(text, "(?<![0-9])720(?![0-9])") {
            resolution = "720p"; rank = 2
        } else if has(text, "(?<![0-9])(480|576)(?![0-9])") {
            resolution = "480p"; rank = 1
        }

        var hdr = ""
        if has(text, "dolby.?vision|dovi|\\bdv\\b") {
            hdr = "DV"
        } else if has(text, "\\bhdr10\\+") {
            hdr = "HDR10+"
        } else if has(text, "\\bhdr(10)?\\b") {
            hdr = "HDR"
        }

        var source = ""
        if has(text, "remux") {
            source = "Remux"
        } else if has(text, "blu-?ray|bdrip|brrip|\\bbd\\b") {
            source = "BluRay"
        } else if has(text, "web-?dl") {
            source = "WEB-DL"
        } else if has(text, "webrip|web-rip") {
            source = "WEBRip"
        } else if has(text, "hdrip|hd-rip") {
            source = "HDRip"
        } else if has(text, "dvdrip|dvd-rip|\\bdvd\\b") {
            source = "DVD"
        } else if has(text, "hdtv|pdtv") {
            source = "HDTV"
        } else if has(text, "\\bcam(rip)?\\b|hdcam|telesync|hdts") {
            source = "CAM"
        }

        var codec = ""
        if has(text, "\\bav1\\b") {
            codec = "AV1"
        } else if has(text, "x265|hevc|h\\.?265") {
            codec = "HEVC"
        } else if has(text, "x264|h\\.?264|\\bavc\\b") {
            codec = "H.264"
        }

        var size = ""
        var sizeMB = 0.0
        if let range = text.range(of: "[0-9]+([.,][0-9]+)?\\s?(TB|GB|MB|GiB|MiB)", options: [.regularExpression, .caseInsensitive]) {
            let raw = String(text[range])
            let number = String(raw.prefix(while: { "0123456789.,".contains($0) })).replacingOccurrences(of: ",", with: ".")
            let upper = raw.uppercased()
            var unit = "MB"
            if upper.contains("TB") {
                unit = "TB"
            } else if upper.contains("GB") || upper.contains("GIB") {
                unit = "GB"
            }
            if let value = Double(number) {
                size = number + " " + unit
                if unit == "TB" {
                    sizeMB = value * 1_048_576
                } else if unit == "GB" {
                    sizeMB = value * 1024
                } else {
                    sizeMB = value
                }
            }
        }

        var langs: [String] = []
        for rule in languageRules where has(text, rule.1) {
            langs.append(rule.0)
        }
        if langs.count < 2 && has(text, "multi|dual.?audio") {
            langs.append("Multi")
        }
        var languages = langs.prefix(3).joined(separator: ", ")
        if langs.count > 3 { languages += " +\(langs.count - 3)" }

        var container = "—"
        let ext = stream.url.pathExtension.lowercased()
        switch ext {
        case "m3u8":
            container = "HLS"
        case "mkv", "mp4", "avi", "webm", "mov", "ts":
            container = ext.uppercased()
        default:
            if has(text, "\\.mkv") {
                container = "MKV"
            } else if has(text, "\\.mp4") {
                container = "MP4"
            }
        }

        let detailLines = stream.detail.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        var line = detailLines.first(where: { !$0.isEmpty }) ?? ""
        if line.isEmpty {
            line = stream.name.replacingOccurrences(of: "\n", with: " ")
        }
        let release = String(line.drop(while: { !$0.isLetter && !$0.isNumber }))

        return ParsedStream(
            stream: stream,
            resolution: resolution,
            rank: rank,
            hdr: hdr,
            source: source,
            codec: codec,
            size: size,
            sizeMB: sizeMB,
            languages: languages,
            container: container,
            release: release
        )
    }
}

enum StreamCol {
    static let quality: CGFloat = 80
    static let source: CGFloat = 110
    static let size: CGFloat = 84
    static let language: CGFloat = 130
    static let format: CGFloat = 60
    static let play: CGFloat = 100
}

struct StreamActions {
    let playDefault: (StreamOption) -> Void
    let playInVela: (StreamOption) -> Void
    let openIn: (ExternalPlayer, StreamOption) -> Void
    let copy: (StreamOption) -> Void
}

enum StreamSort: String, CaseIterable, Identifiable {
    case addon = "Addon order"
    case best = "Best quality"
    case largest = "Largest first"
    case smallest = "Smallest first"

    var id: String { rawValue }
}

struct StreamTable: View {
    let title: String
    let streams: [StreamOption]
    let showNext: Bool
    let onNext: () -> Void
    let actions: StreamActions

    @State private var sort: StreamSort = .addon
    @State private var filter = "All"

    private let filters = ["All", "4K", "1080p", "720p", "Other"]

    private func matches(_ p: ParsedStream) -> Bool {
        switch filter {
        case "All": return true
        case "Other": return !["4K", "1080p", "720p"].contains(p.resolution)
        default: return p.resolution == filter
        }
    }

    private var visible: [ParsedStream] {
        var list = streams.map { StreamParser.parse($0) }.filter { matches($0) }
        switch sort {
        case .best:
            list.sort { a, b in
                a.score != b.score ? a.score > b.score : a.sizeMB > b.sizeMB
            }
        case .largest:
            list.sort { $0.sizeMB > $1.sizeMB }
        case .smallest:
            list.sort { a, b in
                let x = a.sizeMB == 0 ? Double.infinity : a.sizeMB
                let y = b.sizeMB == 0 ? Double.infinity : b.sizeMB
                return x < y
            }
        case .addon:
            break
        }
        return list
    }

    var body: some View {
        let rows = visible
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Text(title).font(.title3.bold())
                Spacer()
                Picker("Quality", selection: $filter) {
                    ForEach(filters, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 330)
                Picker("Sort", selection: $sort) {
                    ForEach(StreamSort.allCases) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden()
                .frame(width: 150)
                if showNext {
                    Button {
                        onNext()
                    } label: {
                        Label("Next episode", systemImage: "forward.fill")
                    }
                    .buttonStyle(.glass)
                }
            }

            VStack(spacing: 0) {
                headerRow
                Divider().opacity(0.4)
                if rows.isEmpty {
                    Text("No streams match this filter.")
                        .foregroundStyle(.secondary)
                        .padding(20)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(rows) { p in
                            StreamRowView(p: p, actions: actions)
                            Divider().opacity(0.2)
                        }
                    }
                }
            }
            .glassEffect(.regular, in: .rect(cornerRadius: 22))
        }
    }

    private var headerRow: some View {
        HStack(spacing: 12) {
            Text("Release").frame(maxWidth: .infinity, alignment: .leading)
            Text("Source").frame(width: StreamCol.source, alignment: .leading)
            Text("Size").frame(width: StreamCol.size, alignment: .leading)
            Text("Language").frame(width: StreamCol.language, alignment: .leading)
            Text("Format").frame(width: StreamCol.format, alignment: .leading)
            Color.clear.frame(width: StreamCol.play, height: 1)
        }
        .font(.caption.bold())
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

struct StreamRowView: View {
    let p: ParsedStream
    let actions: StreamActions
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(p.release.isEmpty ? p.stream.name : p.release)
                    .font(.callout)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(p.stream.addon)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                Text(p.source.isEmpty ? "—" : p.source).font(.callout)
                if !p.codec.isEmpty || !p.hdr.isEmpty {
                    Text([p.codec, p.hdr].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: StreamCol.source, alignment: .leading)

            Text(p.size.isEmpty ? "—" : p.size)
                .font(.callout)
                .frame(width: StreamCol.size, alignment: .leading)

            Text(p.languages.isEmpty ? "—" : p.languages)
                .font(.callout)
                .lineLimit(1)
                .frame(width: StreamCol.language, alignment: .leading)

            Text(p.container)
                .font(.callout)
                .frame(width: StreamCol.format, alignment: .leading)

            Menu {
                Button("Vela Player") { actions.playInVela(p.stream) }
                Divider()
                ForEach(ExternalPlayer.allCases) { player in
                    Button("Open in \(player.name)") { actions.openIn(player, p.stream) }
                }
                Divider()
                Button("Copy Link") { actions.copy(p.stream) }
            } label: {
                Label("Play", systemImage: "play.fill")
            } primaryAction: {
                actions.playDefault(p.stream)
            }
            .buttonStyle(.glass)
            .fixedSize()
            .frame(width: StreamCol.play, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.white.opacity(hovering ? 0.08 : 0))
        .onHover { hovering = $0 }
        .help(p.stream.name + "\n" + p.stream.detail)
    }
}
