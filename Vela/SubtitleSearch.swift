import SwiftUI

struct LangCount: Identifiable {
    let code: String
    let count: Int
    var id: String { code }
}

struct SubtitleSearchSheet: View {
    @ObservedObject var model: VelaPlayerModel
    let subType: String
    let subID: String
    @Environment(\.dismiss) private var dismiss
    @State private var all: [OnlineSubtitle] = []
    @State private var language = ""
    @State private var loading = true
    @State private var message: String?
    @State private var loadedID: UUID?

    private var languages: [LangCount] {
        let counts = Dictionary(grouping: all, by: { $0.lang }).mapValues { $0.count }
        let list = counts.map { LangCount(code: $0.key, count: $0.value) }
        return list.sorted { a, b in
            if a.code == "eng" { return true }
            if b.code == "eng" { return false }
            return OnlineSubtitles.name(a.code) < OnlineSubtitles.name(b.code)
        }
    }

    private var visible: [OnlineSubtitle] {
        all.filter { $0.lang == language }
    }

    var body: some View {
        ZStack {
            VelaBackground()
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Search Subtitles Online").font(.title2.bold())
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark").padding(4)
                    }
                    .buttonStyle(.glass)
                }

                if subID.isEmpty {
                    Text("This title has no IMDb ID, so Vela can't look up subtitles for it.")
                        .foregroundStyle(.secondary)
                } else if loading {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Searching…").foregroundStyle(.secondary)
                    }
                } else if all.isEmpty {
                    Text(message ?? "No subtitles found for this title.")
                        .foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 12) {
                        Text("Language")
                        Picker("Language", selection: $language) {
                            ForEach(languages) { entry in
                                Text("\(OnlineSubtitles.name(entry.code)) (\(entry.count))").tag(entry.code)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 240)
                        Spacer()
                    }

                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(Array(visible.enumerated()), id: \.element.id) { index, sub in
                                row(index: index, sub: sub)
                            }
                        }
                    }
                }

                Spacer(minLength: 0)

                HStack(spacing: 10) {
                    Text("Timing").foregroundStyle(.secondary)
                    Button("−0.5s") { model.shiftSubtitles(by: -0.5) }
                        .buttonStyle(.glass)
                    Text(String(format: "%+.1fs", model.subDelay))
                        .font(.callout.monospacedDigit())
                        .frame(width: 56)
                    Button("+0.5s") { model.shiftSubtitles(by: 0.5) }
                        .buttonStyle(.glass)
                    Button("Reset") { model.resetSubtitleDelay() }
                        .buttonStyle(.glass)
                    Spacer()
                }
                Text("If the words come too early or late, use the timing buttons, or try another entry.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(24)
        }
        .frame(width: 560, height: 540)
        .task { await load() }
    }

    @ViewBuilder
    private func row(index: Int, sub: OnlineSubtitle) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "captions.bubble")
            Text("\(OnlineSubtitles.name(sub.lang)) · Option \(index + 1)")
            Spacer()
            if loadedID == sub.id {
                Label("Loaded", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
            Button("Load") {
                loadedID = sub.id
                model.addOnlineSubtitle(sub)
            }
            .buttonStyle(.glass)
        }
        .padding(12)
        .glassEffect(.regular, in: .rect(cornerRadius: 14))
    }

    private func load() async {
        guard !subID.isEmpty else {
            loading = false
            return
        }
        do {
            let found = try await OnlineSubtitles.search(type: subType, id: subID)
            all = found
            if found.contains(where: { $0.lang == "eng" }) {
                language = "eng"
            } else {
                language = languages.first?.code ?? ""
            }
        } catch {
            message = "Couldn't reach the subtitle service: \(error.localizedDescription)"
        }
        loading = false
    }
}
