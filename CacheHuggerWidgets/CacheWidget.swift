import CacheKit
import Darwin
import SwiftUI
import WidgetKit

@main
struct CacheHuggerWidgets: WidgetBundle {
    init() {
        // Looking at a model must not make it appear recently used.
        setiopolicy_np(IOPOL_TYPE_VFS_ATIME_UPDATES, IOPOL_SCOPE_PROCESS, IOPOL_ATIME_UPDATES_OFF)
    }

    var body: some Widget { CacheWidget() }
}

struct CacheWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "de.brampf.cachehugger.cache", provider: CacheProvider()) { entry in
            CacheWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
                .widgetURL(AppLink.overview.url)
        }
        .configurationDisplayName("Cache")
        .description("The models in your Hugging Face cache by size.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

nonisolated struct CacheEntry: TimelineEntry {
    let date: Date
    /// `nil` if there is no cache at the expected place.
    let summary: CacheSummary?
    let volumeFree: Int64?
}

nonisolated struct CacheProvider: TimelineProvider {
    func placeholder(in context: Context) -> CacheEntry {
        let sizes: [Int64] = [88, 33, 32, 25, 20, 17, 16, 15, 4, 2]
        let items = sizes.enumerated().map { index, size in
            CacheSummary.Item(id: RepoID(kind: .model, name: "owner/model-\(index)"), size: size * 1_000_000_000, format: .gguf)
        }
        return CacheEntry(date: .now, summary: CacheSummary(totalSize: 252_000_000_000, items: items), volumeFree: 146_000_000_000)
    }

    func getSnapshot(in context: Context, completion: @escaping (CacheEntry) -> Void) {
        completion(scan())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CacheEntry>) -> Void) {
        // The app asks for an update when it sees a change. This covers the time it is not running.
        completion(Timeline(entries: [scan()], policy: .after(Date(timeIntervalSinceNow: 30 * 60))))
    }

    private func scan() -> CacheEntry {
        let chosen = UserDefaults(suiteName: "de.brampf.cachehugger")?.string(forKey: CacheLocation.chosenFolderKey)
        let location = chosen.map(CacheLocation.init(chosenFolder:)) ?? .standard()
        let snapshot = try? CacheScanner(location: location, metadataReader: MetadataReader()).scan()
        return CacheEntry(date: .now, summary: snapshot.map(CacheSummary.init), volumeFree: location.volumeFree)
    }
}
