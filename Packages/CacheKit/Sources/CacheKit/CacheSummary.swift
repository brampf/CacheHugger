import Foundation

/// What the widgets show: sizes only, without files or anything that depends on running processes.
public struct CacheSummary: Equatable, Sendable {
    public struct Item: Equatable, Sendable, Identifiable {
        public let id: RepoID
        public let size: Int64
        public let format: ModelFormat

        public init(id: RepoID, size: Int64, format: ModelFormat) {
            self.id = id
            self.size = size
            self.format = format
        }
    }

    /// Physical size. Content used by several repositories counts once.
    public let totalSize: Int64
    /// Repositories that take up space, largest first.
    public let items: [Item]

    public init(totalSize: Int64, items: [Item]) {
        self.totalSize = totalSize
        self.items = items.filter { $0.size > 0 }.sorted { ($1.size, $0.id.name) < ($0.size, $1.id.name) }
    }

    public init(_ snapshot: CacheSnapshot) {
        self.init(totalSize: snapshot.totalSize,
                  items: snapshot.repos.map { Item(id: $0.id, size: $0.size, format: $0.metadata.format) })
    }

    /// The largest repositories and the remaining ones. A single remaining one is shown itself,
    /// because "1 more" would take the same space.
    public func split(showing limit: Int) -> (shown: [Item], rest: [Item]) {
        let count = items.count <= limit + 1 ? items.count : limit
        return (Array(items.prefix(count)), Array(items.dropFirst(count)))
    }
}
