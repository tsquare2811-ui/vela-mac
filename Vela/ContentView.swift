import Combine
import SwiftUI

enum VelaSection: String, CaseIterable, Identifiable {
    case home = "Home"
    case movies = "Movies"
    case series = "Series"
    case liveTV = "Live TV"
    case sports = "Sports"
    case websites = "Websites"
    case addons = "Addons"
    case settings = "Settings"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .movies: return "film.fill"
        case .series: return "tv.fill"
        case .liveTV: return "dot.radiowaves.left.and.right"
        case .sports: return "sportscourt.fill"
        case .websites: return "globe"
        case .addons: return "puzzlepiece.extension.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

struct ContentView: View {
    @State private var selection: VelaSection? = .home
    @AppStorage("vela.theme") private var themeName = VelaTheme.aurora.rawValue

    var body: some View {
        NavigationSplitView {
            List(VelaSection.allCases, selection: $selection) { section in
                Label(section.rawValue, systemImage: section.icon)
                    .tag(section)
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
        } detail: {
            RootDetail(section: selection ?? .home)
        }
        .background(WindowGlass(enabled: themeName == VelaTheme.macGlass.rawValue))
        .onReceive(NotificationCenter.default.publisher(for: .velaOpenSettings)) { _ in
            selection = .settings
        }
    }
}

struct SectionView: View {
    let section: VelaSection

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.10, green: 0.08, blue: 0.25),
                    Color(red: 0.02, green: 0.15, blue: 0.30),
                    Color(red: 0.25, green: 0.06, blue: 0.22)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 24) {
                Text(section.rawValue)
                    .font(.largeTitle.bold())

                GlassEffectContainer(spacing: 16) {
                    HStack(spacing: 16) {
                        GlassCard(title: "Continue Watching", icon: "play.circle.fill")
                        GlassCard(title: "Trending", icon: "flame.fill")
                        GlassCard(title: "New Releases", icon: "sparkles")
                        GlassCard(title: "Favorites", icon: "heart.fill")
                    }
                }

                Spacer()
            }
            .padding(32)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct GlassCard: View {
    let title: String
    let icon: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 30))
            Text(title)
                .font(.headline)
        }
        .frame(maxWidth: .infinity, minHeight: 130)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }
}
