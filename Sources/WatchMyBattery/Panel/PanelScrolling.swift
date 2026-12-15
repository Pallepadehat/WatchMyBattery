import SwiftUI

/// Lays its content out at its natural height, up to `maxHeight`. Past that it offers only `maxHeight`, and the
/// content's scroll view, the one flexible part, takes the cut while the header and footer keep their size.
///
/// A layout rather than a measured `@State` height, so the very first measurement (the one the panel opens at)
/// is already right, with no frame at the wrong size.
struct PanelHeightLimit: Layout {
    var maxHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let content = subviews.first else { return .zero }
        let natural = content.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: natural.width, height: min(natural.height, maxHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size))
    }
}

/// What tells you the panel scrolls, when it does: soft fades where the content runs under the header or the
/// menu items, and a small chevron button at the bottom that scrolls further down. Each shows only while
/// there's more to see that way, so a panel that fits looks exactly as it would without them.
struct ScrollAffordances: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.modifier(ScrollAffordancesBody())
        } else {
            content
        }
    }
}

@available(macOS 15.0, *)
private struct ScrollAffordancesBody: ViewModifier {
    private struct Edges: Equatable {
        var top = false
        var bottom = false
    }

    private struct Metrics: Equatable {
        var offset: CGFloat = 0
        var visibleHeight: CGFloat = 0
        var contentHeight: CGFloat = 0
    }

    /// The latest scroll geometry, for the button to scroll from. A plain box rather than state, as it changes
    /// on every frame of a scroll and nothing on screen depends on it directly.
    private final class Latest {
        var metrics = Metrics()
    }

    @State private var edges = Edges()
    @State private var latest = Latest()
    @State private var position = ScrollPosition(edge: .top)

    private static let topFade: CGFloat = 28
    private static let bottomFade: CGFloat = 40

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onScrollGeometryChange(for: Edges.self) { geometry in
                Edges(
                    top: geometry.visibleRect.minY > 1,
                    bottom: geometry.visibleRect.maxY < geometry.contentSize.height - 1)
            } action: { _, new in
                withAnimation(.easeOut(duration: 0.2)) { edges = new }
            }
            .onScrollGeometryChange(for: Metrics.self) { geometry in
                Metrics(
                    offset: geometry.visibleRect.minY, visibleHeight: geometry.visibleRect.height,
                    contentHeight: geometry.contentSize.height)
            } action: { [latest] _, new in
                latest.metrics = new
            }
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.black.opacity(edges.top ? 0 : 1), .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: Self.topFade)
                    Rectangle()
                    LinearGradient(colors: [.black, .black.opacity(edges.bottom ? 0 : 1)], startPoint: .top, endPoint: .bottom)
                        .frame(height: Self.bottomFade)
                }
            }
            .overlay(alignment: .bottom) {
                if edges.bottom {
                    ScrollDownButton(action: scrollDown)
                        .padding(.bottom, 6)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
    }

    /// Most of a screenful further, keeping a little of what was at the bottom in view for context.
    private func scrollDown() {
        let metrics = latest.metrics
        let end = max(0, metrics.contentHeight - metrics.visibleHeight)
        let target = min(end, metrics.offset + max(60, metrics.visibleHeight - 80))
        withAnimation(.smooth(duration: 0.45)) { position.scrollTo(y: target) }
    }
}

/// The round chevron that scrolls the panel down, on a material that stays readable over whatever it floats on.
private struct ScrollDownButton: View {
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "chevron.down")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isHovered ? .primary : .secondary)
                .frame(width: 26, height: 26)
                .contentShape(.circle)
                .modifier(RoundMaterial())
                .scaleEffect(isHovered ? 1.08 : 1)
        }
        .buttonStyle(.plain)
        .onHover { hovering in withAnimation(.snappy(duration: 0.18)) { isHovered = hovering } }
        .accessibilityLabel("Scroll Down")
        .help("Scroll Down")
    }
}

private struct RoundMaterial: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(.regularMaterial, in: .circle)
            .overlay { Circle().strokeBorder(.primary.opacity(0.1), lineWidth: 0.5) }
            .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
    }
}
