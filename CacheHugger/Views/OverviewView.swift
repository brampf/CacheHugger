import CacheKit
import SwiftUI

struct OverviewView: View {
    @Environment(AppModel.self) private var model

    private var repos: [Repo] { model.repos.filter { $0.size > 0 }.sorted { $0.size > $1.size } }

    var body: some View {
        if let snapshot = model.snapshot {
            GeometryReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        header(snapshot)
                        if repos.isEmpty {
                            ContentUnavailableView("The Cache Is Empty", systemImage: "cube.transparent",
                                description: Text("Models you download with Hugging Face tools appear here."))
                        } else {
                            VStack(alignment: .leading, spacing: 10) {
                                legend
                                TreemapView(repos: repos)
                                    .frame(height: max(260, proxy.size.height - 310))
                            }
                        }
                        HStack(alignment: .top, spacing: 16) {
                            usageCard
                            cleanupCard
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(24)
                }
            }
            .navigationTitle("Overview")
            .toolbar { RefreshButton() }
        }
    }

    private func header(_ snapshot: CacheSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(snapshot.totalSize.bytes)
                .font(.system(size: 40, weight: .semibold, design: .rounded))
                .contentTransition(.numericText())
            Text(summary(snapshot)).foregroundStyle(.secondary)
        }
    }

    private func summary(_ snapshot: CacheSnapshot) -> String {
        var parts = ["\(repos.count) \(repos.count == 1 ? "repository" : "repositories")"]
        if let free = model.volumeFree { parts.append("\(free.bytes) available") }
        if snapshot.sharedSavings > 0 { parts.append("\(snapshot.sharedSavings.bytes) saved by sharing files") }
        return parts.joined(separator: " · ")
    }

    private var legend: some View {
        HStack(spacing: 16) {
            ForEach(FormatGroup.allCases) { group in
                let size = repos.filter { $0.formatGroup == group }.reduce(0) { $0 + $1.size }
                if size > 0 {
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 3).fill(group.color).frame(width: 10, height: 10)
                        Text(group.rawValue)
                        Text(size.bytes).foregroundStyle(.secondary).monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .font(.callout)
        .lineLimit(1)
    }

    private var usageCard: some View {
        Card(title: "Open Now", symbol: "bolt") {
            if model.processes.isEmpty {
                Text("No running app has a cached file open.").foregroundStyle(.secondary)
            } else {
                ForEach(model.processes) { process in
                    let used = model.repos.filter { !$0.identities.isDisjoint(with: process.identities) }
                    Button { if let first = used.first { model.show(first.id) } } label: {
                        ProcessRow(process: process, detail: used.map(\.id.shortName).formatted())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var cleanupCard: some View {
        Card(title: "Clean Up", symbol: "sparkles") {
            if model.reclaimable > 0 {
                HStack {
                    Text("\(model.reclaimable.bytes) can be removed safely.")
                    Spacer()
                    Button("Review…") { model.section = .cleanup }
                }
            } else {
                Text("Nothing to clean up.").foregroundStyle(.secondary)
            }
        }
    }
}

struct ProcessRow: View {
    let process: ProcessUsage
    let detail: String

    var body: some View {
        HStack(spacing: 10) {
            AppIcon(url: process.application, size: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(process.displayName)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text("\(process.memoryFootprint.bytes) memory").font(.callout).foregroundStyle(.secondary).monospacedDigit()
        }
        .contentShape(.rect)
        .help("Process \(process.pid): \(process.executable.path(percentEncoded: false))")
    }
}

private struct Card<Content: View>: View {
    let title: String
    let symbol: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: symbol).font(.headline)
            content
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 14))
    }
}

struct RefreshButton: ToolbarContent {
    @Environment(AppModel.self) private var model

    var body: some ToolbarContent {
        ToolbarItem {
            Button("Refresh", systemImage: "arrow.clockwise") { model.refresh() }
                .help("Read the cache folder again")
        }
    }
}
