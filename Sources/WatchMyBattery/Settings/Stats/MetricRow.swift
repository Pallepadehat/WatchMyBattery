import SwiftUI

/// One figure in a ``MetricRow``.
struct MetricItem {
    let title: Text
    let value: String
    var unit: Text?
    var symbol: String?
    var color: Color = .primary
    var help: Text?
    /// How much it changed from before, beside its name: "↑0.8°".
    var change: Text?
}

/// A row of figures like Screen Time's: small grey names over large numbers, split by hairlines. No boxes.
///
/// Each figure keeps its size, so when the row is wider than the pane (a narrow window, or the sidebar dragged wider)
/// it goes onto two lines rather than running off the edge.
struct MetricRow: View {
    let metrics: [MetricItem]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(metrics.indices, spacing: 18)
            row(metrics.indices, spacing: 12)
            let half = (metrics.count + 1) / 2
            VStack(alignment: .leading, spacing: 12) {
                row(0..<half, spacing: 18)
                row(half..<metrics.count, spacing: 18)
            }
        }
    }

    private func row(_ indices: Range<Int>, spacing: CGFloat) -> some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(indices, id: \.self) { index in
                if index > indices.lowerBound {
                    Divider()
                        .frame(height: 30)
                        .padding(.horizontal, spacing)
                }
                metric(metrics[index])
            }
        }
    }

    private func metric(_ item: MetricItem) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                item.title
                    .foregroundStyle(.secondary)
                if let change = item.change {
                    change
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .transition(.opacity)
                }
            }
            .font(.caption)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if let symbol = item.symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(item.color)
                }
                Text(item.value)
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundStyle(item.color)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                if let unit = item.unit {
                    unit
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .lineLimit(1)
        .fixedSize()
        .help(item.help ?? Text(verbatim: ""))
        .accessibilityElement(children: .combine)
    }
}

/// How much a figure changed since the period before, for a ``MetricItem``'s `change`: "↑1.2°", orange where higher
/// is worse, green where it's better, grey where it's neither.
enum ChangeText {
    /// Between two numbers, shown with `digits` decimals and `suffix`; "Same" when they round alike.
    static func number(_ now: Double?, _ before: Double?, suffix: String, digits: Int, higherIsWorse: Bool?) -> Text? {
        guard let now, let before else { return nil }
        let change = now - before
        let step = pow(10, -Double(digits))
        guard abs(change) >= step / 2 else { return Text("Same").foregroundStyle(.secondary) }
        let amount = abs(change).formatted(.number.precision(.fractionLength(digits))) + suffix
        return arrow(change > 0, amount: amount, isWorse: higherIsWorse.map { $0 == (change > 0) })
    }

    /// Between two lengths of time; more time is worse. "Same" within a minute.
    static func duration(_ now: TimeInterval, _ before: TimeInterval) -> Text? {
        let change = now - before
        guard abs(change) >= 60 else { return Text("Same").foregroundStyle(.secondary) }
        return arrow(change > 0, amount: HistoryText.duration(abs(change)), isWorse: change > 0)
    }

    /// A change already worked out as a fraction ("↑20%"); "Same" under 5% either way.
    static func fraction(_ value: Double?, higherIsWorse: Bool?) -> Text? {
        guard let value else { return nil }
        guard abs(value) >= 0.05 else { return Text("Same").foregroundStyle(.secondary) }
        let amount = abs(value).formatted(.percent.precision(.fractionLength(0)))
        return arrow(value > 0, amount: amount, isWorse: higherIsWorse.map { $0 == (value > 0) })
    }

    private static func arrow(_ up: Bool, amount: String, isWorse: Bool?) -> Text {
        let color: Color =
            switch isWorse {
            case true?: .orange
            case false?: .green
            case nil: .secondary
            }
        return Text("\(Image(systemName: up ? "arrow.up" : "arrow.down"))\(amount)").foregroundStyle(color)
    }
}
