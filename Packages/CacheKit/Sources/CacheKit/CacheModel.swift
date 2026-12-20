import Foundation

/// The Hub repository types that are stored in the cache.
public enum RepoKind: String, CaseIterable, Sendable, Codable {
    case model, dataset, space

    var folderPrefix: String { rawValue + "s--" }
}

/// Identifies a cached repository, e.g. the model `Qwen/Qwen3-8B`.
public struct RepoID: Hashable, Sendable {
    public let kind: RepoKind
    /// `owner/name`, or just `name` for legacy repositories without an owner.
    public let name: String

    public init(kind: RepoKind, name: String) {
        self.kind = kind
        self.name = name
    }

    /// Parses `models--owner--name`. Hub names cannot contain `--`, so the mapping is reversible.
    public init?(folderName: String) {
        guard let kind = RepoKind.allCases.first(where: { folderName.hasPrefix($0.folderPrefix) }) else { return nil }
        let rest = folderName.dropFirst(kind.folderPrefix.count)
        guard !rest.isEmpty else { return nil }
        self.init(kind: kind, name: rest.replacingOccurrences(of: "--", with: "/"))
    }

    public var folderName: String { kind.folderPrefix + name.replacingOccurrences(of: "/", with: "--") }
    public var owner: String? { name.contains("/") ? String(name.prefix { $0 != "/" }) : nil }
    public var shortName: String { String(name.split(separator: "/").last ?? "") }

    public var webURL: URL {
        let prefix = kind == .model ? "" : kind.rawValue + "s/"
        return URL(string: "https://huggingface.co/")!.appending(path: prefix + name)
    }
}

/// File content stored in the cache.
public struct Blob: Hashable, Sendable {
    public let identity: FileIdentity
    /// The entry in the repository's `blobs` folder, or the snapshot file itself in no-symlink mode.
    public let url: URL
    /// File name in `blobs`: SHA-256 for large files, git SHA-1 for small ones.
    public let etag: String
    /// Set if the content lives in the cache-wide shared store.
    public let sharedHash: String?
    public let size: Int64
    public let allocated: Int64
    public let modified: Date
    public let accessed: Date
}

/// One file of a revision.
public struct CachedFile: Hashable, Sendable, Identifiable {
    /// Path within the repository.
    public let path: String
    /// Entry in the `snapshots` folder.
    public let url: URL
    /// `nil` if the entry points to content that no longer exists.
    public let blob: Blob?

    public var id: URL { url }
    public var size: Int64 { blob?.size ?? 0 }
}

public struct Revision: Hashable, Sendable, Identifiable {
    public let commit: String
    public let url: URL
    public let files: [CachedFile]
    /// Names below `refs`, e.g. `main` or `pr/1`.
    public let refs: [String]
    public let modified: Date

    public var id: String { commit }
    public var shortCommit: String { String(commit.prefix(8)) }
    public var size: Int64 { uniqueBytes(files.compactMap(\.blob)) }

    /// Refs named after a branch, tag or pull request, as the Hub defines them.
    public var hubRefs: [String] { refs.filter { RefNamespace(ref: $0) == nil } }
}

/// Some engines keep private refs such as `splash/<hash>/<commit>` to pin a revision they need.
public struct RefNamespace: Hashable, Sendable {
    public let name: String

    /// Recognizes refs whose last component is a full commit hash, which no branch or tag uses.
    public init?(ref: String) {
        let parts = ref.split(separator: "/")
        guard parts.count >= 2, let last = parts.last, last.count == 40, last.allSatisfy(\.isHexDigit) else { return nil }
        name = String(parts[0])
    }
}

/// An unfinished download.
public struct PartialDownload: Hashable, Sendable, Identifiable {
    public let url: URL
    public let etag: String
    public let identity: FileIdentity
    public let allocated: Int64
    public let modified: Date
    /// A process holds the download lock for this file.
    public let isLocked: Bool

    public var id: URL { url }
}

/// A file the Hub lists for a commit, whether or not it is cached.
public struct ListedFile: Hashable, Sendable {
    public let path: String
    public let size: Int64
}

public struct Repo: Sendable, Identifiable {
    public let id: RepoID
    public let url: URL
    /// Newest first.
    public let revisions: [Revision]
    /// Every complete entry in `blobs`.
    public let blobs: [Blob]
    public let partials: [PartialDownload]
    /// The newest cached file listing, if the Hub client stored one.
    public let listing: [ListedFile]
    public let metadata: RepoMetadata
    /// When an entry was last added to or removed from the repository folder or one of its subfolders.
    public let folderModified: Date

    /// Blobs no revision points to, neither by path nor by content.
    public var unreferencedBlobs: [Blob] {
        let used = revisions.flatMap { $0.files.compactMap(\.blob) }
        return blobs.filter(notUsed(by: used))
    }

    /// Distinct content of this repository, including no-symlink files.
    public var allBlobs: [Blob] {
        var seen = Set<FileIdentity>()
        return (blobs + revisions.flatMap { $0.files.compactMap(\.blob) }).filter { seen.insert($0.identity).inserted }
    }

    /// Disk space of everything the repository refers to, including content shared with others.
    public var size: Int64 { uniqueBytes(allBlobs) + partials.reduce(0) { $0 + $1.allocated } }
    public var isEmpty: Bool { allBlobs.isEmpty && partials.isEmpty }
    public var isDownloading: Bool { partials.contains(where: \.isLocked) }
    public var brokenFiles: [CachedFile] { revisions.flatMap(\.files).filter { $0.blob == nil } }
    public var identities: Set<FileIdentity> { Set(allBlobs.map(\.identity)).union(partials.map(\.identity)) }

    /// Access times are only as reliable as the volume's bookkeeping; downloads count as access.
    public var lastAccessed: Date? {
        (allBlobs.map { max($0.accessed, $0.modified) } + partials.map(\.modified)).max()
    }
    public var lastModified: Date? { (allBlobs.map(\.modified) + partials.map(\.modified)).max() }
}

/// Content in `hub/blobs` that several repositories can link to.
public struct SharedBlob: Hashable, Sendable, Identifiable {
    public let hash: String
    public let url: URL
    public let identity: FileIdentity
    public let allocated: Int64
    public let modified: Date
    /// Without a readable manifest the specification requires keeping the file.
    public let hasManifest: Bool
    public let repos: Set<RepoID>

    public var id: String { hash }
}

/// The state of the cache at one point in time.
public struct CacheSnapshot: Sendable {
    public let location: CacheLocation
    public let repos: [Repo]
    public let sharedBlobs: [SharedBlob]
    /// Xet shard cache, upload staging and logs.
    public let transferCacheSize: Int64
    public let transferCacheIdentities: Set<FileIdentity>
    public let scannedAt: Date

    /// Physical size. Content used by several repositories counts once.
    public var totalSize: Int64 {
        var sizes: [FileIdentity: Int64] = [:]
        for repo in repos {
            for blob in repo.allBlobs { sizes[blob.identity] = blob.allocated }
            for partial in repo.partials { sizes[partial.identity] = partial.allocated }
        }
        for blob in sharedBlobs { sizes[blob.identity] = blob.allocated }
        return sizes.values.reduce(transferCacheSize, +)
    }

    /// Space saved because repositories share content.
    public var sharedSavings: Int64 {
        sharedBlobs.reduce(0) { $0 + $1.allocated * Int64(max($1.repos.count - 1, 0)) }
    }

    public func repo(_ id: RepoID) -> Repo? { repos.first { $0.id == id } }
}

/// Sums allocated bytes, counting content that appears repeatedly once.
func uniqueBytes(_ blobs: [Blob]) -> Int64 {
    var seen = Set<FileIdentity>()
    return blobs.reduce(0) { seen.insert($1.identity).inserted ? $0 + $1.allocated : $0 }
}

/// Two independent checks, so that a mistake in resolving links cannot mark content in use as disposable.
func notUsed(by used: [Blob]) -> (Blob) -> Bool {
    let paths = Set(used.map(\.url.path)), identities = Set(used.map(\.identity))
    return { !paths.contains($0.url.path) && !identities.contains($0.identity) }
}
