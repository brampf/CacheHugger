import Foundation

/// Something the user can remove from the cache.
public enum DeletionItem: Hashable, Sendable {
    case repo(RepoID)
    case revision(RepoID, commit: String)
    /// Files by path, in every cached revision.
    case files(RepoID, paths: Set<String>)
    case partialDownloads(RepoID)
    case unreferencedBlobs(RepoID)
    /// Content in the shared store that no repository links to.
    case unusedSharedBlobs(hashes: Set<String>)
    /// Xet shard cache, staging area and logs.
    case transferCache
}

/// The exact effect of removing a set of items, computed without touching the disk.
public struct DeletionPlan: Sendable {
    /// Repositories that disappear completely.
    public internal(set) var removedRepos: Set<RepoID> = []
    /// Every repository that loses something.
    public internal(set) var touchedRepos: Set<RepoID> = []
    /// Disk space that becomes free.
    public internal(set) var freedBytes: Int64 = 0
    /// Content that is removed for good.
    public internal(set) var identities: Set<FileIdentity> = []
    /// Space that remains occupied because other repositories use the same content.
    public internal(set) var keptSharedBytes: Int64 = 0

    /// Links and files to unlink, ordered so that an interruption never leaves a snapshot pointing to nothing.
    var entries: [URL] = []
    /// Folders to remove with everything in them.
    var folders: [URL] = []
    var sharedHashes: Set<String> = []

    public static let empty = DeletionPlan()

    public var isEmpty: Bool { entries.isEmpty && folders.isEmpty && sharedHashes.isEmpty }
}

extension CacheSnapshot {
    public func plan(for items: some Collection<DeletionItem>) -> DeletionPlan {
        var plan = DeletionPlan()
        var unusedHashes = Set<String>()
        for case .unusedSharedBlobs(let hashes) in items { unusedHashes.formUnion(hashes) }
        var removedEntries = Set<URL>()
        for repo in repos { plan.add(items, for: repo, removedEntries: &removedEntries) }

        // Shared content goes only when its last link does.
        for shared in sharedBlobs {
            let links = repos.flatMap { repo in repo.blobs.filter { $0.sharedHash == shared.hash } }
            let removed = links.filter { removedEntries.contains($0.url) }
            let isUnused = links.isEmpty && unusedHashes.contains(shared.hash)
            guard !removed.isEmpty || isUnused else { continue }
            if removed.count == links.count, shared.hasManifest {
                plan.sharedHashes.insert(shared.hash)
                if plan.identities.insert(shared.identity).inserted { plan.freedBytes += shared.allocated }
            } else {
                plan.keptSharedBytes += shared.allocated
            }
        }
        if items.contains(.transferCache), transferCacheSize > 0 {
            plan.folders.append(location.xet)
            plan.freedBytes += transferCacheSize
        }
        return plan
    }
}

private extension DeletionPlan {
    mutating func add(_ items: some Collection<DeletionItem>, for repo: Repo, removedEntries: inout Set<URL>) {
        var commits = Set<String>()
        var paths = Set<String>()
        var wholeRepo = false, partials = false, unreferenced = false
        for item in items {
            switch item {
            case .repo(repo.id): wholeRepo = true
            case .revision(repo.id, let commit): commits.insert(commit)
            case .files(repo.id, let names): paths.formUnion(names)
            case .partialDownloads(repo.id): partials = true
            case .unreferencedBlobs(repo.id): unreferenced = true
            default: break
            }
        }
        // A repository without any remaining revision has no purpose.
        if !repo.revisions.isEmpty, repo.revisions.allSatisfy({ commits.contains($0.commit) }) { wholeRepo = true }

        var blobs: [Blob] = []
        var removedPartials: [PartialDownload] = []
        if wholeRepo {
            blobs = repo.allBlobs
            removedPartials = repo.partials
            // Snapshots first: an interruption then leaves unreferenced blobs, not broken files.
            folders += ["snapshots", "refs", "blobs"].map { repo.url.appending(path: $0) } + [repo.url]
            removedRepos.insert(repo.id)
        } else {
            let removedFiles = repo.revisions.flatMap { revision in
                revision.files.filter { commits.contains(revision.commit) || paths.contains($0.path) }
            }
            let removedURLs = Set(removedFiles.map(\.url))
            let remaining = repo.revisions.flatMap(\.files).filter { !removedURLs.contains($0.url) }.compactMap(\.blob)
            blobs = removedFiles.compactMap(\.blob).filter(notUsed(by: remaining))
            if unreferenced { blobs += repo.unreferencedBlobs }
            if partials { removedPartials = repo.partials.filter { !$0.isLocked } }

            entries += repo.revisions.filter { !commits.contains($0.commit) }
                .flatMap(\.files).filter { paths.contains($0.path) }.map(\.url)
            for revision in repo.revisions where commits.contains(revision.commit) {
                folders.append(revision.url)
                folders.append(repo.url.appending(path: ".no_exist/\(revision.commit)"))
                entries.append(repo.url.appending(path: "trees/\(revision.commit).json"))
                entries += revision.refs.map { repo.url.appending(path: "refs/\($0)") }
            }
            // No-symlink files were already unlinked as snapshot entries.
            entries += blobs.map(\.url).filter { !removedURLs.contains($0) && !$0.isInside(repo.url.appending(path: "snapshots")) }
            entries += removedPartials.map(\.url)
        }
        guard wholeRepo || !blobs.isEmpty || !removedPartials.isEmpty || !commits.isEmpty || !paths.isEmpty else { return }
        touchedRepos.insert(repo.id)
        for blob in blobs {
            removedEntries.insert(blob.url)
            if blob.sharedHash == nil, identities.insert(blob.identity).inserted { freedBytes += blob.allocated }
        }
        for partial in removedPartials where identities.insert(partial.identity).inserted { freedBytes += partial.allocated }
    }
}
