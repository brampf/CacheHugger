import Foundation

/// Reads a cache folder into a `CacheSnapshot` without changing anything.
public struct CacheScanner: Sendable {
    public let location: CacheLocation
    private let metadataReader: MetadataReader

    public init(location: CacheLocation, metadataReader: MetadataReader = MetadataReader()) {
        self.location = location
        self.metadataReader = metadataReader
    }

    public enum ScanError: Error, Equatable { case missingFolder(URL) }

    public func scan() throws -> CacheSnapshot {
        guard location.exists else { throw ScanError.missingFolder(location.hub) }
        let repos = try location.hub.childNames().compactMap { name -> Repo? in
            try Task.checkCancellation()
            let url = location.hub.appending(path: name)
            guard let id = RepoID(folderName: name),
                  FileStat(path: url.path, followingLinks: false)?.kind == .directory else { return nil }
            return scanRepo(id, at: url)
        }
        let transferFiles = files(in: location.xet, prefix: "").compactMap {
            FileStat(path: location.xet.appending(path: $0).path, followingLinks: false)
        }
        return CacheSnapshot(
            location: location,
            repos: repos,
            sharedBlobs: scanSharedStore(repos: repos),
            transferCacheSize: transferFiles.reduce(0) { $0 + $1.allocated },
            transferCacheIdentities: Set(transferFiles.map(\.identity)),
            scannedAt: .now
        )
    }

    // MARK: Repositories

    private func scanRepo(_ id: RepoID, at url: URL) -> Repo {
        var blobs: [Blob] = []
        var partials: [PartialDownload] = []
        let blobFolder = url.appending(path: "blobs")
        for name in blobFolder.childNames() {
            let entry = blobFolder.appending(path: name)
            if name.hasSuffix(".incomplete") {
                if let partial = partial(at: entry, repo: id) { partials.append(partial) }
            } else if let blob = blob(at: entry) {
                blobs.append(blob)
            }
        }

        let refs = refs(in: url.appending(path: "refs"))
        let blobsByPath = Dictionary(blobs.map { ($0.url.path, $0) }) { first, _ in first }
        let snapshots = url.appending(path: "snapshots")
        let revisions = snapshots.childNames().compactMap { commit -> Revision? in
            let folder = snapshots.appending(path: commit)
            guard let stat = FileStat(path: folder.path, followingLinks: false), stat.kind == .directory else { return nil }
            let files = files(in: folder, prefix: "").map { path -> CachedFile in
                let entry = folder.appending(path: path)
                let known = entry.linkDestination.flatMap { blobsByPath[$0.path] }
                return CachedFile(path: path, url: entry, blob: known ?? blob(at: entry))
            }
            return Revision(commit: commit, url: folder, files: files, refs: refs[commit] ?? [], modified: stat.modified)
        }.sorted { $0.modified > $1.modified }

        return Repo(
            id: id, url: url, revisions: revisions, blobs: blobs, partials: partials,
            listing: listing(in: url.appending(path: "trees"), preferred: revisions.first?.commit),
            metadata: metadataReader.metadata(for: id, revisions: revisions),
            folderModified: ([url] + url.childNames().map { url.appending(path: $0) })
                .compactMap { FileStat(path: $0.path, followingLinks: false)?.modified }.max() ?? .distantPast
        )
    }

    private func blob(at url: URL) -> Blob? {
        guard let stat = FileStat(path: url.path, followingLinks: true), stat.kind == .regular else { return nil }
        let destination = url.linkDestination
        let isShared = destination?.isInside(location.sharedStore) ?? false
        return Blob(
            identity: stat.identity, url: url, etag: url.lastPathComponent,
            sharedHash: isShared ? destination?.lastPathComponent : nil,
            size: stat.size, allocated: stat.allocated, modified: stat.modified, accessed: stat.accessed
        )
    }

    /// Names look like `<etag>.incomplete` or `<etag>.<random>.incomplete`.
    private func partial(at url: URL, repo: RepoID) -> PartialDownload? {
        guard let stat = FileStat(path: url.path, followingLinks: false), stat.kind == .regular else { return nil }
        let etag = String(url.lastPathComponent.prefix { $0 != "." })
        return PartialDownload(
            url: url, etag: etag, identity: stat.identity, allocated: stat.allocated, modified: stat.modified,
            isLocked: FileLock.isHeld(location.lockURL(repo: repo, etag: etag))
        )
    }

    /// Maps commits to the refs that point to them.
    private func refs(in folder: URL) -> [String: [String]] {
        var result: [String: [String]] = [:]
        for name in files(in: folder, prefix: "") {
            guard let text = try? String(contentsOf: folder.appending(path: name), encoding: .utf8) else { continue }
            result[text.trimmingCharacters(in: .whitespacesAndNewlines), default: []].append(name)
        }
        return result
    }

    /// Relative paths of all non-directories. Symbolic links are never followed.
    private func files(in folder: URL, prefix: String) -> [String] {
        folder.childNames().flatMap { name -> [String] in
            let url = folder.appending(path: name)
            if FileStat(path: url.path, followingLinks: false)?.kind == .directory {
                return files(in: url, prefix: prefix + name + "/")
            }
            return [prefix + name]
        }
    }

    private func listing(in folder: URL, preferred: String?) -> [ListedFile] {
        struct Tree: Decodable {
            struct Entry: Decodable { let size: Int64? }
            let files: [String: Entry]
        }
        let names = folder.childNames().filter { $0.hasSuffix(".json") }
        guard let name = names.first(where: { $0 == "\(preferred ?? "").json" }) ?? names.last,
              let data = try? Data(contentsOf: folder.appending(path: name)),
              let tree = try? JSONDecoder().decode(Tree.self, from: data) else { return [] }
        return tree.files.map { ListedFile(path: $0.key, size: $0.value.size ?? 0) }.sorted { $0.path < $1.path }
    }

    // MARK: Cache-wide storage

    private func scanSharedStore(repos: [Repo]) -> [SharedBlob] {
        guard location.hasSharedStore else { return [] }
        var users: [String: Set<RepoID>] = [:]
        for repo in repos {
            for blob in repo.blobs { if let hash = blob.sharedHash { users[hash, default: []].insert(repo.id) } }
        }
        return location.sharedStore.childNames().filter { $0.count == 2 }.flatMap { prefix -> [SharedBlob] in
            let folder = location.sharedStore.appending(path: prefix)
            return folder.childNames().compactMap { name in
                let url = folder.appending(path: name)
                guard name.count == 64, name.allSatisfy(\.isHexDigit),
                      let stat = FileStat(path: url.path, followingLinks: false), stat.kind == .regular else { return nil }
                return SharedBlob(
                    hash: name, url: url, identity: stat.identity, allocated: stat.allocated, modified: stat.modified,
                    hasManifest: SharedManifest(blob: url) != nil, repos: users[name] ?? []
                )
            }
        }
    }
}

/// The `.refs` file beside a shared blob: one repository blob path per line, relative to the cache root.
struct SharedManifest {
    let entries: [String]

    init?(blob: URL) {
        guard let text = try? String(contentsOf: blob.appendingPathExtension("refs"), encoding: .utf8) else { return nil }
        entries = text.split(whereSeparator: \.isNewline).map(String.init)
        guard !entries.isEmpty else { return nil }
    }
}
