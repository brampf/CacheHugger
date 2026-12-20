import CacheKit
import SwiftUI
import TreemapLayout

/// Shows repositories as tiles whose area corresponds to their size on disk.
struct TreemapView: View {
    /// Largest first.
    let repos: [Repo]

    var body: some View {
        GeometryReader { proxy in
            let tiles = TreemapLayout.tiles(for: repos.map { Double($0.size) }, in: CGRect(origin: .zero, size: proxy.size))
            ForEach(Array(zip(repos, tiles)), id: \.0.id) { repo, frame in
                // Anything smaller could be neither seen nor clicked.
                if min(frame.width, frame.height) > 6 {
                    Tile(repo: repo, size: CGSize(width: frame.width - 2, height: frame.height - 2))
                        .offset(x: frame.minX, y: frame.minY)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Repositories by size")
    }
}

private struct Tile: View {
    @Environment(AppModel.self) private var model
    @State private var isHovered = false
    let repo: Repo
    let size: CGSize

    var body: some View {
        Button { model.show(repo.id) } label: {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: min(8, size.width / 3, size.height / 3))
                    .fill(repo.formatGroup.color.opacity(isHovered ? 0.42 : 0.28))
                    .strokeBorder(repo.formatGroup.color.opacity(isHovered ? 1 : 0.55))
                if size.width > 84, size.height > 40 {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(repo.id.shortName).fontWeight(.medium).lineLimit(size.height > 74 ? 2 : 1)
                        if size.height > 56 {
                            Text(repo.size.bytes).font(.callout).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .padding(10)
                }
            }
            .frame(width: size.width, height: size.height)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("\(repo.id.name)\n\(repo.size.bytes) · \(repo.metadata.format.rawValue)")
        .contextMenu { RepoActions(ids: [repo.id]) }
        .accessibilityLabel("\(repo.id.name), \(repo.size.bytes), \(repo.metadata.format.rawValue)")
    }
}
