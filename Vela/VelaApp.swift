import SwiftUI

@main
struct VelaApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(minWidth: 1000, minHeight: 640)
        }
        .defaultSize(width: 1200, height: 760)

        WindowGroup("Player", id: "player", for: PlayItem.self) { $item in
            if let item {
                PlayerView(item: item)
            }
        }
        .defaultSize(width: 1280, height: 720)
        .restorationBehavior(.disabled)
    }
}
