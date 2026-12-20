import Foundation

/// A group of items that can probably be removed.
public struct CleanupSuggestion: Sendable, Identifiable {
    public enum Reason: Int, CaseIterable, Sendable {
        case abandonedDownloads, unreferencedFiles, leftoverFolders, transferCache, olderRevisions

        /// Safe ones only remove data nothing can use. The others may cost a new download.
        public var isSafe: Bool { self != .olderRevisions }
    }

    public struct Candidate: Sendable, Identifiable {
        public let item: DeletionItem
        public let repo: RepoID?
        public let size: Int64
        public var id: DeletionItem { item }
    }

    public let reason: Reason
    public let candidates: [Candidate]

    public var id: Reason { reason }
}

extension CacheSnapshot {
    /// Looks for waste. Repositories in `busy` and anything changed within `gracePeriod` are left alone,
    /// because a running download looks like waste until it finishes.
    ///
    /// Revisions without a branch or tag are *not* waste by themselves: clients that request a fixed commit
    /// never write a ref. They are suggested only if the repository also has a newer revision.
    public func cleanupSuggestions(
        busy: Set<RepoID> = [], isTransferCacheBusy: Bool = false, gracePeriod: TimeInterval = 3600
    ) -> [CleanupSuggestion] {
        let cutoff = scannedAt.addingTimeInterval(-gracePeriod)
        var found: [CleanupSuggestion.Reason: [CleanupSuggestion.Candidate]] = [:]
        func suggest(_ item: DeletionItem, _ reason: CleanupSuggestion.Reason, _ repo: RepoID?) {
            found[reason, default: []].append(.init(item: item, repo: repo, size: plan(for: [item]).freedBytes))
        }

        for repo in repos where !busy.contains(repo.id) && !repo.isDownloading {
            guard max(repo.lastModified ?? .distantPast, repo.folderModified) < cutoff else { continue }
            if repo.isEmpty {
                if repo.revisions.isEmpty { suggest(.repo(repo.id), .leftoverFolders, repo.id) }
                continue
            }
            if !repo.partials.isEmpty { suggest(.partialDownloads(repo.id), .abandonedDownloads, repo.id) }
            if !repo.unreferencedBlobs.isEmpty { suggest(.unreferencedBlobs(repo.id), .unreferencedFiles, repo.id) }
            for revision in repo.revisions.dropFirst() where revision.refs.isEmpty {
                suggest(.revision(repo.id, commit: revision.commit), .olderRevisions, repo.id)
            }
        }
        let unused = sharedBlobs.filter { $0.repos.isEmpty && $0.hasManifest && $0.modified < cutoff }
        if !unused.isEmpty { suggest(.unusedSharedBlobs(hashes: Set(unused.map(\.hash))), .unreferencedFiles, nil) }
        if transferCacheSize > 0, !isTransferCacheBusy { suggest(.transferCache, .transferCache, nil) }
        return CleanupSuggestion.Reason.allCases.compactMap { reason in
            found[reason].map { CleanupSuggestion(reason: reason, candidates: $0.sorted { $0.size > $1.size }) }
        }
    }
}
