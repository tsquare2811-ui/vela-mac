import SwiftUI
import AppKit

struct RetryImage: View {
    let url: URL?
    var fit: Bool = false
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            Rectangle().fill(.white.opacity(0.08))
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: fit ? .fit : .fill)
                    .padding(fit ? 10 : 0)
                    .transition(.opacity)
            }
        }
        .animation(.easeIn(duration: 0.25), value: image != nil)
        .task(id: url) { await load() }
    }

    private func load() async {
        guard let url else { return }
        for _ in 0..<6 {
            if Task.isCancelled { return }
            var request = URLRequest(url: url)
            request.timeoutInterval = 10
            request.cachePolicy = .returnCacheDataElseLoad
            if let (data, _) = try? await URLSession.shared.data(for: request),
               let loaded = NSImage(data: data) {
                image = loaded
                return
            }
            try? await Task.sleep(nanoseconds: 600_000_000)
        }
    }
}
