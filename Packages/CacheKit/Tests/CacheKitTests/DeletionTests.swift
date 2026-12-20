import Foundation
import Testing
@testable import CacheKit

@Suite struct DeletionTests {
    let repo = "models--org--name", other = "models--org--other"
    let id = RepoID(kind: .model, name: "org/name")
    let a = CacheFixture.commit("a"), b = CacheFixture.commit("b")
    let hash = CacheFixture.hash("d")
    let block = Int64(CacheFixture.blockSize)

    @Test func deletingARevisionKeepsContentOthersNeed() throws {
        let cache = try CacheFixture()
        try cache.add("common.json", etag: "common", to: repo, commit: a)
        try cache.add("common.json", etag: "common", to: repo, commit: b)
        try cache.add("old.bin", etag: "old", blocks: 2, to: repo, commit: a)
        try cache.write("\(repo)/refs/pr/1", text: a)
        try cache.write("\(repo)/refs/main", text: b)

        let plan = try cache.cleaner.delete([.revision(id, commit: a)])
        #expect(plan.freedBytes == 2 * block)
        #expect(!cache.exists("\(repo)/snapshots/\(a)"))
        #expect(!cache.exists("\(repo)/blobs/old"))
        #expect(!cache.exists("\(repo)/refs/pr/1"))
        #expect(cache.exists("\(repo)/refs/main"))
        #expect(cache.exists("\(repo)/snapshots/\(b)/common.json"))
    }

    @Test func deletingEveryRevisionRemovesTheRepo() throws {
        let cache = try CacheFixture()
        try cache.add("x", etag: "x", to: repo, commit: a)
        try cache.add("y", etag: "y", to: repo, commit: b)
        let plan = try cache.cleaner.delete([.revision(id, commit: a), .revision(id, commit: b)])
        #expect(plan.removedRepos == [id])
        #expect(plan.freedBytes == 2 * block)
        #expect(!cache.exists(repo))
    }

    @Test func deletingAVariantRemovesOnlyItsFiles() throws {
        let cache = try CacheFixture()
        try cache.add("Q4/model-Q4_K_M-00001-of-00002.gguf", etag: "1", to: repo, commit: a)
        try cache.add("Q4/model-Q4_K_M-00002-of-00002.gguf", etag: "2", to: repo, commit: a)
        try cache.add("model-Q8_0.gguf", etag: "3", to: repo, commit: a)
        let variants = try #require(try cache.scanner.scan().repo(id)?.variants)
        #expect(Set(variants.map(\.name)) == ["Q4_K_M", "Q8_0"])
        let target = try #require(variants.first { $0.name == "Q4_K_M" })
        #expect(try cache.cleaner.delete([.files(id, paths: Set(target.paths))]).freedBytes == 2 * block)
        #expect(!cache.exists("\(repo)/snapshots/\(a)/Q4"))
        #expect(cache.exists("\(repo)/snapshots/\(a)/model-Q8_0.gguf"))
    }

    @Test func sharedContentSurvivesUntilItsLastUserIsGone() throws {
        let cache = try CacheFixture()
        try cache.addShared("f", etag: "e", hash: hash, blocks: 3, to: repo, commit: a)
        try cache.addShared("f", etag: "e", hash: hash, to: other, commit: b)
        let shared = "blobs/dd/\(hash)"

        let first = try cache.cleaner.delete([.repo(id)])
        #expect(first.freedBytes == 0)
        #expect(first.keptSharedBytes == 3 * block)
        #expect(cache.exists("\(other)/snapshots/\(b)/f"))

        let second = try cache.cleaner.delete([.repo(RepoID(kind: .model, name: "org/other"))])
        #expect(second.freedBytes == 3 * block)
        #expect(!cache.exists(shared))
        #expect(!cache.exists(shared + ".refs"))
    }

    @Test func deletingARevisionUnlinksItsSharedContent() throws {
        let cache = try CacheFixture()
        try cache.addShared("old", etag: "e", hash: hash, blocks: 3, to: repo, commit: a)
        try cache.add("new", etag: "n", to: repo, commit: b)
        #expect(try cache.cleaner.delete([.revision(id, commit: a)]).freedBytes == 3 * block)
        #expect(!cache.exists("blobs/dd/\(hash)"))
        #expect(try cache.scanner.scan().repo(id)?.blobs.map(\.etag) == ["n"])
    }

    @Test func deletingAllUsersTogetherFreesSharedContentOnce() throws {
        let cache = try CacheFixture()
        try cache.addShared("f", etag: "e", hash: hash, blocks: 3, to: repo, commit: a)
        try cache.addShared("f", etag: "e", hash: hash, to: other, commit: b)
        let items: Set<DeletionItem> = [.repo(id), .repo(RepoID(kind: .model, name: "org/other"))]
        #expect(try cache.cleaner.delete(items).freedBytes == 3 * block)
        #expect(!cache.exists("blobs/dd/\(hash)"))
    }

    @Test func linksMissingFromTheManifestStillProtectContent() throws {
        let cache = try CacheFixture()
        try cache.addShared("f", etag: "e", hash: hash, to: repo, commit: a)
        try cache.addShared("f", etag: "e", hash: hash, to: other, commit: b, listed: false)
        try cache.cleaner.delete([.repo(id)])
        #expect(cache.exists("\(other)/snapshots/\(b)/f"))
    }

    @Test func sharedContentWithoutManifestIsKept() throws {
        let cache = try CacheFixture()
        try cache.addShared("f", etag: "e", hash: hash, to: repo, commit: a, listed: false)
        #expect(try cache.cleaner.delete([.repo(id)]).freedBytes == 0)
        #expect(cache.exists("blobs/dd/\(hash)"))
    }

    @Test func runningDownloadBlocksDeletion() throws {
        let cache = try CacheFixture()
        try cache.add("x", etag: "x", to: repo, commit: a)
        try cache.write(".locks/\(repo)/y.lock")
        let lock = try #require(try FileLock(acquiring: cache.location.lockURL(repo: id, etag: "y")))
        #expect(throws: DeletionError.downloading(id)) { try cache.cleaner.delete([.repo(id)]) }
        #expect(cache.exists("\(repo)/snapshots/\(a)/x"))
        withExtendedLifetime(lock) {}
    }

    @Test func openFilesBlockDeletion() throws {
        let cache = try CacheFixture()
        try cache.add("x", etag: "x", to: repo, commit: a)
        let cleaner = CacheCleaner(scanner: cache.scanner) { identities in
            [ProcessUsage(pid: 1, name: "app", executable: URL(filePath: "/app"), application: nil, memoryFootprint: 0, identities: identities)]
        }
        #expect(throws: DeletionError.inUse(processes: ["app"])) { try cleaner.delete([.repo(id)]) }
        #expect(cache.exists("\(repo)/snapshots/\(a)/x"))
    }

    @Test func linksOutOfTheCacheAreNeverFollowed() throws {
        let cache = try CacheFixture()
        let outside = cache.base.appending(path: "outside")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        let precious = outside.appending(path: "precious.txt")
        try Data("keep".utf8).write(to: precious)
        // A hostile or broken cache: the snapshots folder itself points elsewhere, as does a blob.
        try cache.link("\(repo)/snapshots", to: outside.path)
        try cache.link("\(repo)/blobs/evil", to: precious.path)
        try cache.cleaner.delete([.repo(id)])
        #expect(!cache.exists(repo))
        #expect(FileManager.default.fileExists(atPath: precious.path))
    }

    @Test func cleanupFindsWasteAndLeavesUsefulThingsAlone() throws {
        let cache = try CacheFixture()
        // Useful: a fixed-commit download never has a ref.
        try cache.add("x", etag: "x", to: other, commit: a)
        // Waste: partial download, unreferenced blob, folder without content.
        try cache.add("x", etag: "x", to: repo, commit: a)
        try cache.write("\(repo)/blobs/y.12345678.incomplete", Data(repeating: 1, count: 4096))
        try cache.write("\(repo)/blobs/orphan", Data(repeating: 1, count: 8192))
        try cache.write("models--org--stub/trees/\(a).json", text: "{}")
        #expect(try cache.scanner.scan().cleanupSuggestions().isEmpty, "Recent changes may be a running download")

        for folder in [repo, other, "models--org--stub"] { try cache.age(folder) }
        let suggestions = try cache.scanner.scan().cleanupSuggestions()
        #expect(suggestions.map(\.reason) == [.abandonedDownloads, .unreferencedFiles, .leftoverFolders])
        #expect(try cache.scanner.scan().cleanupSuggestions(busy: [id]).map(\.reason) == [.leftoverFolders])

        let plan = try cache.cleaner.delete(Set(suggestions.flatMap(\.candidates).map(\.item)))
        #expect(plan.freedBytes == 3 * block)
        #expect(cache.exists("\(other)/snapshots/\(a)/x"))
        #expect(cache.exists("\(repo)/snapshots/\(a)/x"))
        #expect(!cache.exists("models--org--stub"))
    }

    @Test func transferCacheIsRemovedCompletely() throws {
        let cache = try CacheFixture()
        try cache.write("../xet/logs/x.log", Data(repeating: 1, count: 4096))
        let scan = try cache.scanner.scan()
        #expect(scan.cleanupSuggestions().map(\.reason) == [.transferCache])
        #expect(scan.cleanupSuggestions(isTransferCacheBusy: true).isEmpty)
        #expect(try cache.cleaner.delete([.transferCache]).freedBytes == block)
        #expect(!cache.exists("../xet"))
    }
}
