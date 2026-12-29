import CacheKit
import SwiftUI
import TreemapLayout
import WidgetKit

/// A small version of the app's overview.
struct CacheWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: CacheEntry

    var body: some View {
        if let summary = entry.summary {
            if summary.items.isEmpty {
                Notice(title: "The Cache Is Empty", symbol: "cube.transparent", text: "Downloaded models appear here.")
            } else {
                switch family {
                case .systemSmall: small(summary)
                case .systemMedium: medium(summary)
                default: large(summary)
                }
            }
        } else {
            Notice(title: "No Cache Found", symbol: "externaldrive.badge.questionmark", text: "Open CacheHugger to choose a folder.")
        }
    }

    private func small(_ summary: CacheSummary) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            WidgetSymbol()
            Spacer(minLength: 0)
            Total(summary: summary)
            FormatBar(summary: summary).padding(.vertical, 8)
            free
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func medium(_ summary: CacheSummary) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                WidgetSymbol()
                Spacer(minLength: 0)
                Total(summary: summary)
                free.padding(.top, 8)
            }
            .frame(width: 104, alignment: .leading)
            MiniTreemap(summary: summary, limit: 4)
        }
    }

    private func large(_ summary: CacheSummary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                Total(summary: summary)
                Spacer()
                WidgetSymbol()
            }
            HStack(spacing: 12) {
                ForEach(summary.groups, id: \.group) { group, _ in
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 2).fill(group.color).frame(width: 8, height: 8)
                        Text(group.rawValue)
                    }
                }
            }
            .font(.caption).foregroundStyle(.secondary)
            MiniTreemap(summary: summary, limit: 8)
            HStack {
                free
                Spacer()
                Text("Updated \(entry.date, style: .time)").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var free: some View {
        if let free = entry.volumeFree {
            Text("\(free.bytes) available").font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
    }
}

private struct WidgetSymbol: View {
    var body: some View {
        Image(systemName: "shippingbox.fill").font(.title3).foregroundStyle(Color("AccentColor")).widgetAccentable().accessibilityHidden(true)
    }
}

private struct Total: View {
    let summary: CacheSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(summary.totalSize.bytes)
                .font(.system(.title2, design: .rounded, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.7)
            Text("\(summary.items.count) \(summary.items.count == 1 ? "repository" : "repositories")")
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

private struct FormatBar: View {
    let summary: CacheSummary

    var body: some View {
        let groups = summary.groups
        let total = groups.reduce(0) { $0 + $1.size }
        GeometryReader { proxy in
            let width = proxy.size.width - CGFloat(groups.count - 1) * 2
            HStack(spacing: 2) {
                ForEach(groups, id: \.group) { group, size in
                    RoundedRectangle(cornerRadius: 2).fill(group.color)
                        .frame(width: max(2, width * CGFloat(size) / CGFloat(max(total, 1))))
                }
            }
        }
        .frame(height: 8)
        .clipped()
        .accessibilityElement()
        .accessibilityLabel(groups.map { "\($0.group.rawValue) \($0.size.bytes)" }.formatted())
    }
}

/// The largest repositories by area; the others share one tile. Each opens in the app.
private struct MiniTreemap: View {
    let summary: CacheSummary
    let limit: Int

    var body: some View {
        let (shown, rest) = summary.split(showing: limit)
        let restSize = rest.reduce(0) { $0 + $1.size }
        let sizes = shown.map { Double($0.size) } + (rest.isEmpty ? [] : [Double(restSize)])
        GeometryReader { proxy in
            let tiles = TreemapLayout.tiles(for: sizes, in: CGRect(origin: .zero, size: proxy.size))
            ForEach(Array(zip(shown, tiles)), id: \.0.id) { item, frame in
                Link(destination: AppLink.repo(item.id).url) {
                    MiniTile(title: item.id.shortName, size: item.size, color: FormatGroup(item.format).color, frame: frame)
                }
                .offset(x: frame.minX, y: frame.minY)
            }
            if !rest.isEmpty, let frame = tiles.last {
                MiniTile(title: "\(rest.count) more", size: restSize, color: FormatGroup.other.color, frame: frame)
                    .offset(x: frame.minX, y: frame.minY)
            }
        }
    }
}

private struct MiniTile: View {
    let title: String
    let size: Int64
    let color: Color
    let frame: CGRect

    var body: some View {
        // Anything smaller could be neither seen nor clicked.
        if min(frame.width, frame.height) > 6 {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: min(5, frame.width / 3, frame.height / 3))
                    .fill(color.opacity(0.28))
                    .strokeBorder(color.opacity(0.55))
                if frame.width > 44, frame.height > 22 {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(title).fontWeight(.medium).foregroundStyle(Color.primary).lineLimit(frame.height > 60 ? 2 : 1)
                        if frame.height > 38 {
                            ViewThatFits(in: .horizontal) {
                                Text(size.bytes)
                                Text(size.shortBytes)
                            }
                            .foregroundStyle(Color.secondary).lineLimit(1)
                        }
                    }
                    .font(.caption2)
                    .multilineTextAlignment(.leading)
                    .padding(5)
                }
            }
            .frame(width: frame.width - 2, height: frame.height - 2)
            .contentShape(.rect)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(title), \(size.bytes)")
        }
    }
}

private struct Notice: View {
    let title: String
    let symbol: String
    let text: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.title2).foregroundStyle(.secondary)
            Text(title).font(.callout.weight(.medium))
            Text(text).font(.caption).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private extension CacheSummary {
    /// Disk use by format, in the legend's order, without absent formats.
    var groups: [(group: FormatGroup, size: Int64)] {
        FormatGroup.allCases.compactMap { group in
            let size = items.filter { FormatGroup($0.format) == group }.reduce(0) { $0 + $1.size }
            return size > 0 ? (group, size) : nil
        }
    }
}
