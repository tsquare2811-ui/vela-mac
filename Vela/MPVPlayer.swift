import AppKit
import Combine
import Libmpv
import Metal
import QuartzCore
import SwiftUI

nonisolated final class MetalLayer: CAMetalLayer {
    override var drawableSize: CGSize {
        get { super.drawableSize }
        set {
            if Thread.isMainThread {
                super.drawableSize = newValue
            } else {
                DispatchQueue.main.sync { super.drawableSize = newValue }
            }
        }
    }

    override var wantsExtendedDynamicRangeContent: Bool {
        get { super.wantsExtendedDynamicRangeContent }
        set {
            if Thread.isMainThread {
                super.wantsExtendedDynamicRangeContent = newValue
            } else {
                DispatchQueue.main.sync { super.wantsExtendedDynamicRangeContent = newValue }
            }
        }
    }
}

nonisolated struct MPVTrack: Identifiable, Hashable, Sendable {
    let id: Int
    let type: String
    let title: String
    let lang: String
    let codec: String
    let channels: String
    let selected: Bool
    let external: Bool

    private var channelName: String? {
        switch channels {
        case "1": return "Mono"
        case "2": return "Stereo"
        case "6": return "5.1"
        case "8": return "7.1"
        default: return nil
        }
    }

    var label: String {
        var parts: [String] = []
        if !lang.isEmpty {
            parts.append(Locale.current.localizedString(forLanguageCode: lang) ?? lang.uppercased())
        }
        if !title.isEmpty && title.lowercased() != parts.first?.lowercased() {
            parts.append(title)
        }
        if !codec.isEmpty { parts.append(codec.uppercased()) }
        if type == "audio", let name = channelName { parts.append(name) }
        if external { parts.append("external") }
        return parts.isEmpty ? "Track \(id)" : parts.joined(separator: " · ")
    }
}

enum AspectMode: String, CaseIterable, Identifiable {
    case original = "Original"
    case wide = "16:9"
    case standard = "4:3"
    case cinema = "21:9"
    case fill = "Fill Screen"

    var id: String { rawValue }

    var ratio: Double? {
        switch self {
        case .wide: return 16.0 / 9.0
        case .standard: return 4.0 / 3.0
        case .cinema: return 21.0 / 9.0
        default: return nil
        }
    }

    var panscan: Double { self == .fill ? 1 : 0 }
}

nonisolated final class MPVBackend: @unchecked Sendable {
    private var handle: OpaquePointer?
    private let queue = DispatchQueue(label: "vela.mpv")
    private var layerKeepAlive: MetalLayer?
    private var aspectBase: Double?
    private var nudge = 0

    var onProperty: (@Sendable (String, Double?, Bool?) -> Void)?
    var onEnd: (@Sendable (Bool, String) -> Void)?
    var onLog: (@Sendable (String) -> Void)?
    var onTracks: (@Sendable ([MPVTrack]) -> Void)?

    func start(layer: MetalLayer, url: String, startAt: Double = 0) {
        queue.async { [self] in
            layerKeepAlive = layer
            guard let h = mpv_create() else {
                onEnd?(true, "Couldn't create the player engine.")
                return
            }
            handle = h
            mpv_request_log_messages(h, "warn")

            var wid = Int64(Int(bitPattern: Unmanaged.passUnretained(layer).toOpaque()))
            let widResult = mpv_set_option(h, "wid", MPV_FORMAT_INT64, &wid)
            if widResult < 0 { onLog?("option wid rejected (\(widResult))") }

            let options: [(String, String)] = [
                ("profile", "fast"),
                ("vo", "gpu-next"),
                ("gpu-api", "vulkan"),
                ("hwdec", "videotoolbox"),
                ("keep-open", "yes"),
                ("osc", "no"),
                ("input-default-bindings", "no"),
                ("input-vo-keyboard", "no"),
                ("ytdl", "no"),
                ("resume-playback", "no"),
                ("cache", "yes"),
                ("demuxer-max-bytes", "200MiB"),
                ("network-timeout", "30"),
                ("user-agent", "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15")
            ]
            for (name, value) in options {
                let rc = mpv_set_option_string(h, name, value)
                if rc < 0 { onLog?("option \(name) rejected (\(rc))") }
            }

            if startAt > 5 {
                mpv_set_option_string(h, "start", String(format: "%.1f", startAt))
            }
            let status = mpv_initialize(h)
            if status < 0 {
                onEnd?(true, "The player engine failed to start (code \(status)).")
                return
            }

            mpv_observe_property(h, 0, "time-pos", MPV_FORMAT_DOUBLE)
            mpv_observe_property(h, 0, "duration", MPV_FORMAT_DOUBLE)
            mpv_observe_property(h, 0, "pause", MPV_FORMAT_FLAG)
            mpv_observe_property(h, 0, "volume", MPV_FORMAT_DOUBLE)
            mpv_observe_property(h, 0, "speed", MPV_FORMAT_DOUBLE)
            mpv_observe_property(h, 0, "sub-delay", MPV_FORMAT_DOUBLE)
            mpv_observe_property(h, 0, "paused-for-cache", MPV_FORMAT_FLAG)
            mpv_observe_property(h, 0, "track-list", MPV_FORMAT_NONE)
            mpv_observe_property(h, 0, "aid", MPV_FORMAT_NONE)
            mpv_observe_property(h, 0, "sid", MPV_FORMAT_NONE)

            mpv_set_wakeup_callback(h, { context in
                guard let context else { return }
                let backend = Unmanaged<MPVBackend>.fromOpaque(context).takeUnretainedValue()
                backend.queue.async { backend.drain() }
            }, Unmanaged.passUnretained(self).toOpaque())

            command(["loadfile", url])
        }
    }

    func command(_ args: [String]) {
        queue.async { [self] in
            guard let h = handle else { return }
            var cargs: [UnsafePointer<CChar>?] = args.map { UnsafePointer(strdup($0)) }
            cargs.append(nil)
            mpv_command_async(h, 0, &cargs)
            for p in cargs { free(UnsafeMutablePointer(mutating: p)) }
        }
    }

    func setAspect(_ ratio: Double?, panscan: Double) {
        queue.async { [self] in
            guard let h = handle else { return }
            aspectBase = ratio
            let value = ratio.map { String(format: "%.8f", $0) } ?? "-1"
            mpv_set_property_string(h, "video-aspect-override", value)
            mpv_set_property_string(h, "panscan", String(format: "%.1f", panscan))
        }
    }

    func refreshVideoSize() {
        queue.async { [self] in
            guard let h = handle else { return }
            var base = aspectBase ?? 0
            if base <= 0 {
                var aspect = 0.0
                if mpv_get_property(h, "video-params/aspect", MPV_FORMAT_DOUBLE, &aspect) < 0 { return }
                base = aspect
            }
            guard base > 0 else { return }
            nudge += 1
            let factor = nudge % 2 == 0 ? 1.000001 : 1.000002
            mpv_set_property_string(h, "video-aspect-override", String(format: "%.9f", base * factor))
        }
    }

    func stop() {
        queue.async { [self] in
            guard let h = handle else { return }
            handle = nil
            mpv_set_wakeup_callback(h, nil, nil)
            let layer = layerKeepAlive
            withExtendedLifetime(layer) {
                mpv_terminate_destroy(h)
            }
            layerKeepAlive = nil
        }
    }

    private func stringProperty(_ h: OpaquePointer, _ name: String) -> String? {
        guard let c = mpv_get_property_string(h, name) else { return nil }
        defer { mpv_free(c) }
        return String(cString: c)
    }

    private func readTracks(_ h: OpaquePointer) -> [MPVTrack] {
        guard let countText = stringProperty(h, "track-list/count"), let count = Int(countText) else { return [] }
        var result: [MPVTrack] = []
        for i in 0..<count {
            let base = "track-list/\(i)/"
            guard let type = stringProperty(h, base + "type"),
                  let idText = stringProperty(h, base + "id"),
                  let id = Int(idText) else { continue }
            if type != "audio" && type != "sub" { continue }
            result.append(MPVTrack(
                id: id,
                type: type,
                title: stringProperty(h, base + "title") ?? "",
                lang: stringProperty(h, base + "lang") ?? "",
                codec: stringProperty(h, base + "codec") ?? "",
                channels: stringProperty(h, base + "demux-channel-count") ?? "",
                selected: stringProperty(h, base + "selected") == "yes",
                external: stringProperty(h, base + "external") == "yes"
            ))
        }
        return result
    }

    private func drain() {
        guard let h = handle else { return }
        while true {
            guard let eventPointer = mpv_wait_event(h, 0) else { return }
            let event = eventPointer.pointee
            if event.event_id == MPV_EVENT_NONE { return }

            switch event.event_id {
            case MPV_EVENT_PROPERTY_CHANGE:
                if let raw = event.data {
                    let prop = raw.assumingMemoryBound(to: mpv_event_property.self).pointee
                    let name = String(cString: prop.name)
                    if name == "track-list" || name == "aid" || name == "sid" {
                        onTracks?(readTracks(h))
                    } else if prop.format == MPV_FORMAT_DOUBLE, let value = prop.data {
                        onProperty?(name, value.assumingMemoryBound(to: Double.self).pointee, nil)
                    } else if prop.format == MPV_FORMAT_FLAG, let value = prop.data {
                        onProperty?(name, nil, value.assumingMemoryBound(to: Int32.self).pointee != 0)
                    }
                }
            case MPV_EVENT_END_FILE:
                if let raw = event.data {
                    let end = raw.assumingMemoryBound(to: mpv_event_end_file.self).pointee
                    if end.reason == MPV_END_FILE_REASON_ERROR {
                        onEnd?(true, String(cString: mpv_error_string(end.error)))
                    } else if end.reason == MPV_END_FILE_REASON_EOF {
                        onEnd?(false, "")
                    }
                }
            case MPV_EVENT_LOG_MESSAGE:
                if let raw = event.data {
                    let message = raw.assumingMemoryBound(to: mpv_event_log_message.self).pointee
                    let text = String(cString: message.text).trimmingCharacters(in: .whitespacesAndNewlines)
                    if text.contains("client removed during hook handling") { continue }
                    let prefix = String(cString: message.prefix)
                    onLog?("[\(prefix)] \(text)")
                }
            case MPV_EVENT_SHUTDOWN:
                return
            default:
                break
            }
        }
    }
}

@MainActor
final class VelaPlayerModel: ObservableObject {
    @Published var position = 0.0
    @Published var duration = 0.0
    @Published var paused = false
    @Published var volume = 100.0
    @Published var speed = 1.0
    @Published var buffering = true
    @Published var errorText: String?
    @Published var logLines: [String] = []
    @Published var audioTracks: [MPVTrack] = []
    @Published var subtitleTracks: [MPVTrack] = []
    @Published var aspect: AspectMode = .original
    @Published var subDelay = 0.0

    private var backend: MPVBackend?
    private var started = false
    private var cacheWaiting = false
    private var resizeTask: Task<Void, Never>?

    func start(layer: MetalLayer, url: URL, startAt: Double = 0) {
        guard backend == nil else { return }
        let b = MPVBackend()
        b.onProperty = { [weak self] name, number, flag in
            Task { @MainActor in self?.handle(name, number, flag) }
        }
        b.onEnd = { [weak self] isError, message in
            Task { @MainActor in
                guard let self else { return }
                if isError { self.errorText = message }
            }
        }
        b.onLog = { [weak self] line in
            Task { @MainActor in
                guard let self else { return }
                self.logLines.append(line)
                if self.logLines.count > 40 {
                    self.logLines.removeFirst(self.logLines.count - 40)
                }
            }
        }
        b.onTracks = { [weak self] tracks in
            Task { @MainActor in self?.applyTracks(tracks) }
        }
        backend = b
        b.start(layer: layer, url: url.absoluteString, startAt: startAt)
    }

    private func applyTracks(_ tracks: [MPVTrack]) {
        audioTracks = tracks.filter { $0.type == "audio" }
        subtitleTracks = tracks.filter { $0.type == "sub" }
    }

    private func handle(_ name: String, _ number: Double?, _ flag: Bool?) {
        switch name {
        case "time-pos":
            if let number {
                if abs(number - position) >= 0.25 || !started {
                    position = number
                }
                if !started {
                    started = true
                    refreshBuffering()
                }
            }
        case "duration":
            if let number { duration = number }
        case "pause":
            if let flag { paused = flag }
        case "volume":
            if let number { volume = number }
        case "speed":
            if let number { speed = number }
        case "sub-delay":
            if let number { subDelay = number }
        case "paused-for-cache":
            cacheWaiting = flag ?? false
            refreshBuffering()
        default:
            break
        }
    }

    private func refreshBuffering() {
        buffering = !started || cacheWaiting
    }

    func togglePause() {
        paused.toggle()
        backend?.command(["set", "pause", paused ? "yes" : "no"])
    }

    func toggleMute() {
        backend?.command(["cycle", "mute"])
    }

    func seek(to seconds: Double) {
        backend?.command(["seek", String(format: "%.2f", seconds), "absolute"])
    }

    func seekBy(_ seconds: Double) {
        backend?.command(["seek", String(format: "%.1f", seconds), "relative"])
    }

    func setVolume(_ value: Double) {
        volume = value
        backend?.command(["set", "volume", String(format: "%.0f", value)])
    }

    func changeVolume(by delta: Double) {
        setVolume(min(100, max(0, volume + delta)))
    }

    func setSpeed(_ value: Double) {
        speed = value
        backend?.command(["set", "speed", String(format: "%.2f", value)])
    }

    func selectAudio(_ id: Int) {
        backend?.command(["set", "aid", String(id)])
    }

    func selectSubtitle(_ id: Int?) {
        backend?.command(["set", "sid", id.map { String($0) } ?? "no"])
    }

    func addSubtitle(path: String) {
        backend?.command(["sub-add", path, "select"])
    }

    func addOnlineSubtitle(_ sub: OnlineSubtitle) {
        backend?.command(["sub-add", sub.url.absoluteString, "select", "\(OnlineSubtitles.name(sub.lang)) (online)", sub.lang])
    }

    func shiftSubtitles(by seconds: Double) {
        backend?.command(["add", "sub-delay", String(format: "%.1f", seconds)])
    }

    func resetSubtitleDelay() {
        backend?.command(["set", "sub-delay", "0"])
    }

    func setAspect(_ mode: AspectMode) {
        aspect = mode
        backend?.setAspect(mode.ratio, panscan: mode.panscan)
    }

    func videoResized() {
        resizeTask?.cancel()
        resizeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            if Task.isCancelled { return }
            self?.backend?.refreshVideoSize()
        }
    }

    func stop() {
        resizeTask?.cancel()
        backend?.stop()
        backend = nil
    }
}

final class MPVVideoView: NSView {
    let metalLayer = MetalLayer()
    var onFirstLayout: (() -> Void)?
    var onResize: (() -> Void)?
    private var didStart = false
    private var lastSize = CGSize.zero

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        metalLayer.device = MTLCreateSystemDefaultDevice()
        metalLayer.backgroundColor = NSColor.black.cgColor
        layer = metalLayer
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("not used")
    }

    override func layout() {
        super.layout()
        guard bounds.width > 0, bounds.height > 0 else { return }
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        metalLayer.contentsScale = scale
        metalLayer.drawableSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        if !didStart {
            didStart = true
            lastSize = bounds.size
            onFirstLayout?()
        } else if bounds.size != lastSize {
            lastSize = bounds.size
            onResize?()
        }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }
}

struct MPVVideoSurface: NSViewRepresentable {
    let model: VelaPlayerModel
    let url: URL
    var startAt: Double = 0

    func makeNSView(context: Context) -> MPVVideoView {
        let view = MPVVideoView(frame: .zero)
        let layer = view.metalLayer
        view.onFirstLayout = {
            model.start(layer: layer, url: url, startAt: startAt)
        }
        view.onResize = {
            model.videoResized()
        }
        return view
    }

    func updateNSView(_ nsView: MPVVideoView, context: Context) {}
}
