import SwiftUI

private struct ScrollMetrics: Equatable {
    var offset: CGFloat = 0
    var content: CGFloat = 0
    var viewport: CGFloat = 0
}

struct ScrollingRow<Item: Hashable, Cell: View>: View {
    let items: [Item]
    var step: Int
    var spacing: CGFloat
    var horizontalPadding: CGFloat
    let cell: (Item) -> Cell

    @State private var position = ScrollPosition(edge: .leading)
    @State private var metrics = ScrollMetrics()
    @State private var hovering = false

    init(
        items: [Item],
        step: Int = 4,
        spacing: CGFloat = 18,
        horizontalPadding: CGFloat = 32,
        @ViewBuilder cell: @escaping (Item) -> Cell
    ) {
        self.items = items
        self.step = step
        self.spacing = spacing
        self.horizontalPadding = horizontalPadding
        self.cell = cell
    }

    private var canGoBack: Bool { metrics.offset > 4 }
    private var canGoForward: Bool { metrics.offset + metrics.viewport < metrics.content - 4 }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: spacing) {
                ForEach(items, id: \.self) { item in
                    cell(item)
                }
            }
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, 8)
        }
        .scrollPosition($position)
        .onScrollGeometryChange(for: ScrollMetrics.self) { geometry in
            ScrollMetrics(
                offset: geometry.contentOffset.x,
                content: geometry.contentSize.width,
                viewport: geometry.containerSize.width
            )
        } action: { _, newValue in
            metrics = newValue
        }
        .overlay(alignment: .leading) {
            if canGoBack {
                arrow("chevron.left") { move(-1) }
            }
        }
        .overlay(alignment: .trailing) {
            if canGoForward {
                arrow("chevron.right") { move(1) }
            }
        }
        .onHover { hovering = $0 }
    }

    private func arrow(_ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.title3.bold())
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular, in: .circle)
        .padding(.horizontal, 14)
        .opacity(hovering ? 1 : 0)
        .animation(.easeInOut(duration: 0.2), value: hovering)
    }

    private func move(_ direction: CGFloat) {
        let maxOffset = max(0, metrics.content - metrics.viewport)
        let target = min(max(metrics.offset + direction * metrics.viewport * 0.85, 0), maxOffset)
        withAnimation(.easeInOut(duration: 0.45)) {
            position.scrollTo(x: target)
        }
    }
}
