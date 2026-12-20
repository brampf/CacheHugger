import Foundation

public enum DeletionError: Error, Equatable {
    /// A process has affected content open.
    case inUse(processes: [String])
    /// A download is writing to one of the repositories.
    case downloading(RepoID)
    case outsideCache(URL)
    case failed(path: String, reason: String)
}

/// Removes items from a cache, following the rules Hugging Face publishes for third-party tools.
public struct CacheCleaner: Sendable {
    private let scanner: CacheScanner
    private let processes: @Sendable (Set<FileIdentity>) -> [ProcessUsage]

    public init(
        scanner: CacheScanner,
        processes: @escaping @Sendable (Set<FileIdentity>) -> [ProcessUsage] = { ProcessScanner().scan(for: $0) }
    ) {
        self.scanner = scanner
        self.processes = processes
    }

    /// Rescans, verifies that nothing is in use and deletes. Returns what was removed.
    ///
    /// The fresh scan matters: between the user's decision and now, a new revision may have started to use a blob.
    @discardableResult
    public func delete(_ items: Set<DeletionItem>) throws -> DeletionPlan {
        let snapshot = try scanner.scan()
        let plan = snapshot.plan(for: items)
        let locks = try lockDownloads(of: plan, in: snapshot)
        defer { withExtendedLifetime(locks) {} }

        var identities = plan.identities
        for id in plan.removedRepos { identities.formUnion(snapshot.repo(id)?.identities ?? []) }
        if items.contains(.transferCache) { identities.formUnion(snapshot.transferCacheIdentities) }
        let users = processes(identities)
        guard users.isEmpty else { throw DeletionError.inUse(processes: users.map(\.name)) }

        for url in plan.entries { try remove(url) }
        for url in plan.folders { try remove(url) }
        for hash in plan.sharedHashes { try removeSharedBlob(hash) }
        for id in plan.touchedRepos.subtracting(plan.removedRepos) {
            if let repo = snapshot.repo(id) { removeEmptyFolders(below: repo.url.appending(path: "snapshots")) }
        }
        return plan
    }

    /// Holding the locks keeps Hugging Face clients from starting a download while files disappear.
    private func lockDownloads(of plan: DeletionPlan, in snapshot: CacheSnapshot) throws -> [FileLock] {
        try plan.touchedRepos.flatMap { id -> [FileLock] in
            let folder = scanner.location.hub.appending(path: ".locks/\(id.folderName)")
            return try folder.childNames().filter { $0.hasSuffix(".lock") }.map { name in
                guard let lock = try FileLock(acquiring: folder.appending(path: name)) else {
                    throw DeletionError.downloading(id)
                }
                return lock
            }
        }
    }

    /// Deletes shared content if, under its lock, no repository links to it any more.
    private func removeSharedBlob(_ hash: String) throws {
        let location = scanner.location
        let blob = location.sharedURL(hash)
        guard location.hasSharedStore, let lock = try FileLock(acquiring: blob.appendingPathExtension("lock")) else { return }
        defer { withExtendedLifetime(lock) {} }
        guard let manifest = SharedManifest(blob: blob) else { return }

        func linksToBlob(_ url: URL) -> Bool { url.linkDestination?.path == blob.lexicallyNormalized.path }
        if manifest.entries.contains(where: { linksToBlob(location.hub.appending(path: $0)) }) { return }
        // The manifest is only a hint, so look for links it does not mention as well.
        for name in location.hub.childNames() where RepoID(folderName: name) != nil {
            let folder = location.hub.appending(path: "\(name)/blobs")
            if folder.childNames().contains(where: { linksToBlob(folder.appending(path: $0)) }) { return }
        }
        try remove(blob)
        try remove(blob.appendingPathExtension("refs"))
    }

    /// Removes a file, link or folder. Links are never followed, and nothing outside the cache is touched.
    private func remove(_ url: URL) throws {
        guard FileStat(path: url.path, followingLinks: false) != nil else { return }
        let location = scanner.location
        let parent = url.deletingLastPathComponent().resolvingSymlinksInPath()
        let target = parent.appending(path: url.lastPathComponent)
        guard target.isInside(location.hub) || url.lexicallyNormalized.path == location.xet.lexicallyNormalized.path else {
            throw DeletionError.outsideCache(url)
        }
        do {
            try FileManager.default.removeItem(at: target)
        } catch {
            throw DeletionError.failed(path: url.path, reason: error.localizedDescription)
        }
    }

    private func removeEmptyFolders(below folder: URL) {
        for name in folder.childNames() {
            let url = folder.appending(path: name)
            guard FileStat(path: url.path, followingLinks: false)?.kind == .directory else { continue }
            removeEmptyFolders(below: url)
            rmdir(url.path) // Fails harmlessly if something is left.
        }
    }
}
