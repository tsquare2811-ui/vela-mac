import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct PlayItem: Identifiable, Codable, Hashable {
    var id = UUID()
    let title: String
    let url: URL
    var progressKey: String = ""
    var titleKey: String = ""
    var startAt: Double = 0
    var subType: String = ""
    var subID: String = ""
}

struct PlayerView: View {
    let item: PlayItem
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = VelaPlayerModel()
    @State private var controlsVisible = true
    @State private var activity = 0
    @State private var scrubbing = false
    @State private var scrubValue = 0.0
    @State private var showLog = false
    @State private var showResume = false
    @State private var showSubtitleSearch = false

    var body: some View {
        ZStack {
            Color.black
            MPVVideoSurface(model: model, url: item.url, startAt: item.startAt)

            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { toggleFullScreen() }
                .onTapGesture { model.togglePause() }

            if model.buffering && model.errorText == nil {
                ProgressView()
                    .controlSize(.large)
                    .padding(22)
                    .glassEffect(.regular, in: .circle)
            }

            if model.errorText != nil {
                errorCard
            }

            if showResume {
                VStack {
                    Spacer()
                    HStack(spacing: 12) {
                        Text("Resumed at \(timeString(item.startAt))")
                        Button("Start Over") {
                            model.seek(to: 0)
                            showResume = false
                        }
                        .buttonStyle(.glass)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .glassEffect(.regular, in: .capsule)
                    .padding(.bottom, 130)
                }
            }

            VStack(spacing: 0) {
                topBar
                Spacer()
                bottomBar
            }
            .opacity(controlsVisible ? 1 : 0)
            .allowsHitTesting(controlsVisible)
            .animation(.easeInOut(duration: 0.25), value: controlsVisible)

            Group {
                Button("") { model.togglePause() }
                    .keyboardShortcut(.space, modifiers: [])
                Button("") { model.seekBy(-10) }
                    .keyboardShortcut(.leftArrow, modifiers: [])
                Button("") { model.seekBy(10) }
                    .keyboardShortcut(.rightArrow, modifiers: [])
                Button("") { model.changeVolume(by: 5) }
                    .keyboardShortcut(.upArrow, modifiers: [])
                Button("") { model.changeVolume(by: -5) }
                    .keyboardShortcut(.downArrow, modifiers: [])
                Button("") { model.toggleMute() }
                    .keyboardShortcut("m", modifiers: [])
                Button("") { toggleFullScreen() }
                    .keyboardShortcut("f", modifiers: [])
            }
            .opacity(0)
            .frame(width: 0, height: 0)
        }
        .frame(minWidth: 760, minHeight: 440)
        .navigationTitle(item.title)
        .onContinuousHover { phase in
            if case .active = phase {
                activity += 1
                controlsVisible = true
            }
        }
        .task(id: activity) {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if !Task.isCancelled && !model.paused && !showLog {
                controlsVisible = false
                NSCursor.setHiddenUntilMouseMoves(true)
            }
        }
        .sheet(isPresented: $showSubtitleSearch) {
            SubtitleSearchSheet(model: model, subType: item.subType, subID: item.subID)
        }
        .onAppear { showResume = item.startAt > 5 }
        .task(id: item.id) { await autosave() }
        .task(id: showResume) {
            guard showResume else { return }
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            showResume = false
        }
        .onDisappear {
            saveProgress()
            model.stop()
        }
    }

    private var topBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text(item.title)
                    .font(.headline)
                    .lineLimit(1)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .glassEffect(.regular, in: .capsule)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark").padding(6)
                }
                .buttonStyle(.glass)
            }
            if showLog {
                Text(model.logLines.isEmpty ? "No messages from the engine." : model.logLines.suffix(14).joined(separator: "\n"))
                    .font(.caption.monospaced())
                    .lineLimit(16)
                    .padding(12)
                    .frame(maxWidth: 720, alignment: .leading)
                    .glassEffect(.regular, in: .rect(cornerRadius: 16))
            }
        }
        .padding(20)
    }

    private var bottomBar: some View {
        HStack(spacing: 14) {
            Button {
                model.togglePause()
            } label: {
                Image(systemName: model.paused ? "play.fill" : "pause.fill")
                    .font(.title3)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)

            Text(timeString(scrubbing ? scrubValue : model.position))
                .font(.callout.monospacedDigit())
                .frame(width: 58, alignment: .trailing)

            Slider(
                value: Binding(
                    get: { scrubbing ? scrubValue : model.position },
                    set: { scrubValue = $0 }
                ),
                in: 0...max(model.duration, 1),
                onEditingChanged: { editing in
                    if editing {
                        scrubbing = true
                        scrubValue = model.position
                    } else {
                        model.seek(to: scrubValue)
                        scrubbing = false
                    }
                }
            )

            Text(timeString(model.duration))
                .font(.callout.monospacedDigit())
                .frame(width: 58, alignment: .leading)

            Image(systemName: model.volume < 1 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .frame(width: 22)

            Slider(
                value: Binding(
                    get: { model.volume },
                    set: { model.setVolume($0) }
                ),
                in: 0...100
            )
            .frame(width: 90)

            toolMenu("music.note.list") { audioMenuContent }
            toolMenu("captions.bubble") { subtitleMenuContent }
            toolMenu("speedometer") { speedMenuContent }
            toolMenu("aspectratio") { aspectMenuContent }

            Button {
                toggleFullScreen()
            } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.title3)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .glassEffect(.regular, in: .rect(cornerRadius: 26))
        .padding(24)
    }

    @ViewBuilder
    private func toolMenu<Content: View>(_ icon: String, @ViewBuilder _ content: () -> Content) -> some View {
        Menu {
            content()
        } label: {
            Image(systemName: icon)
                .font(.title3)
                .frame(width: 28, height: 28)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    @ViewBuilder
    private var audioMenuContent: some View {
        if model.audioTracks.isEmpty {
            Text("No audio tracks")
        } else {
            ForEach(model.audioTracks) { track in
                Toggle(track.label, isOn: Binding(
                    get: { track.selected },
                    set: { _ in model.selectAudio(track.id) }
                ))
            }
        }
    }

    @ViewBuilder
    private var subtitleMenuContent: some View {
        Toggle("Off", isOn: Binding(
            get: { !model.subtitleTracks.contains(where: { $0.selected }) },
            set: { _ in model.selectSubtitle(nil) }
        ))
        ForEach(model.subtitleTracks) { track in
            Toggle(track.label, isOn: Binding(
                get: { track.selected },
                set: { _ in model.selectSubtitle(track.id) }
            ))
        }
        Divider()
        Button("Search Online…") { showSubtitleSearch = true }
        Button("Add Subtitle File…") { chooseSubtitleFile() }
        Divider()
        Button("Subtitles Earlier (−0.5s)") { model.shiftSubtitles(by: -0.5) }
        Button("Subtitles Later (+0.5s)") { model.shiftSubtitles(by: 0.5) }
        Button("Reset Timing") { model.resetSubtitleDelay() }
    }

    @ViewBuilder
    private var speedMenuContent: some View {
        ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { value in
            Toggle(speedLabel(value), isOn: Binding(
                get: { abs(model.speed - value) < 0.01 },
                set: { _ in model.setSpeed(value) }
            ))
        }
    }

    @ViewBuilder
    private var aspectMenuContent: some View {
        ForEach(AspectMode.allCases) { mode in
            Toggle(mode.rawValue, isOn: Binding(
                get: { model.aspect == mode },
                set: { _ in model.setAspect(mode) }
            ))
        }
    }

    private var errorCard: some View {
        VStack(spacing: 10) {
            Text("Couldn't play this stream").font(.headline)
            Text(model.errorText ?? "")
                .font(.callout)
                .multilineTextAlignment(.center)
            if !model.logLines.isEmpty {
                Text(model.logLines.suffix(4).joined(separator: "\n"))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(8)
            }
        }
        .padding(24)
        .frame(maxWidth: 520)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }

    private func saveProgress() {
        guard !item.progressKey.isEmpty, model.duration > 60, model.position > 5 else { return }
        Library.shared.saveProgress(
            key: item.progressKey,
            titleKey: item.titleKey,
            position: model.position,
            duration: model.duration
        )
    }

    private func autosave() async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            if Task.isCancelled { return }
            saveProgress()
        }
    }

    private func speedLabel(_ value: Double) -> String {
        value == 1.0 ? "Normal" : String(format: "%g×", value)
    }

    private func toggleFullScreen() {
        NSApplication.shared.keyWindow?.toggleFullScreen(nil)
    }

    private func chooseSubtitleFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["srt", "ass", "ssa", "vtt", "sub"].compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            model.addSubtitle(path: url.path)
        }
    }

    private func timeString(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }
}
