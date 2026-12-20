import Foundation
import Testing
@testable import CacheKit

@Suite struct ScannerTests {
    let repo = "models--org--name"
    let id = RepoID(kind: .model, name: "org/name")
    let a = CacheFixture.commit("a"), b = CacheFixture.commit("b")
    let block = Int64(CacheFixture.blockSize)

    @Test func missingFolderIsAnError() {
        let location = CacheLocation(hub: URL(filePath: "/nonexistent/hub"))
        #expect(throws: CacheScanner.ScanError.self) { try CacheScanner(location: location).scan() }
    }

    @Test func contentUsedByTwoRevisionsCountsOnce() throws {
        let cache = try CacheFixture()
        try cache.add("model.safetensors", etag: "big", blocks: 4, to: repo, commit: a)
        try cache.add("model.safetensors", etag: "big", to: repo, commit: b)
        try cache.add("config.json", etag: "small", to: repo, commit: b)
        try cache.write("\(repo)/refs/main", text: b)
        try cache.write("\(repo)/refs/splash/\(CacheFixture.hash("c"))/\(a)", text: a)

        let scan = try cache.scanner.scan()
        let found = try #require(scan.repo(id))
        #expect(found.size == 5 * block)
        #expect(scan.totalSize == 5 * block)
        #expect(found.revisions.first { $0.commit == b }?.hubRefs == ["main"])
        let pinned = try #require(found.revisions.first { $0.commit == a })
        #expect(pinned.hubRefs.isEmpty)
        #expect(pinned.refs.compactMap { RefNamespace(ref: $0)?.name } == ["splash"])
    }

    @Test func sharedContentBelongsToBothReposButCountsOnce() throws {
        let cache = try CacheFixture()
        let hash = CacheFixture.hash("d")
        try cache.addShared("a.bin", etag: "e1", hash: hash, blocks: 3, to: repo, commit: a)
        try cache.addShared("b.bin", etag: "e1", hash: hash, to: "models--org--other", commit: b)
        let scan = try cache.scanner.scan()
        #expect(scan.repos.map(\.size) == [3 * block, 3 * block])
        #expect(scan.totalSize == 3 * block)
        #expect(scan.sharedSavings == 3 * block)
        #expect(scan.relationships(of: id).contains { $0.kind == .sharedContent(bytes: 3 * block) })
    }

    /// Regression: a repository blob that links to the shared store was not recognized as used by its revision.
    @Test func sharedContentUsedByARevisionIsReferenced() throws {
        let cache = try CacheFixture()
        try cache.addShared("transformer/a.bin", etag: "e1", hash: CacheFixture.hash("d"), to: repo, commit: a)
        let found = try #require(try cache.scanner.scan().repo(id))
        #expect(found.unreferencedBlobs.isEmpty)
        #expect(found.revisions.first?.files.first?.blob == found.blobs.first)
        try cache.age(repo)
        #expect(try cache.scanner.scan().cleanupSuggestions().isEmpty)
    }

    @Test func unmarkedBlobsFolderIsNotTreatedAsSharedStore() throws {
        let cache = try CacheFixture()
        try cache.write("blobs/dd/\(CacheFixture.hash("d"))", text: "someone else's")
        #expect(try cache.scanner.scan().sharedBlobs.isEmpty)
    }

    @Test func copiedSnapshotsWithoutLinksAreMeasured() throws {
        let cache = try CacheFixture()
        try cache.write("\(repo)/snapshots/\(a)/weights.bin", Data(repeating: 1, count: 2 * CacheFixture.blockSize))
        #expect(try cache.scanner.scan().repo(id)?.size == 2 * block)
    }

    @Test func danglingLinksAreReportedAsBroken() throws {
        let cache = try CacheFixture()
        try cache.link("\(repo)/snapshots/\(a)/config.json", to: "../../blobs/gone")
        #expect(try cache.scanner.scan().repo(id)?.brokenFiles.map(\.path) == ["config.json"])
    }

    @Test func heldLockMarksADownloadAsRunning() throws {
        let cache = try CacheFixture()
        try cache.write("\(repo)/blobs/etag.1234abcd.incomplete", text: "partial")
        try cache.write(".locks/\(repo)/etag.lock")
        #expect(try cache.scanner.scan().repo(id)?.isDownloading == false)
        let lock = try #require(try FileLock(acquiring: cache.location.lockURL(repo: id, etag: "etag")))
        #expect(try cache.scanner.scan().repo(id)?.isDownloading == true)
        withExtendedLifetime(lock) {}
    }

    @Test func folderNamesMapToHubNames() {
        #expect(RepoID(folderName: "datasets--org--data-set") == RepoID(kind: .dataset, name: "org/data-set"))
        #expect(RepoID(folderName: "models--gpt2")?.owner == nil)
        #expect(RepoID(folderName: ".locks") == nil)
        #expect(id.folderName == repo)
    }

    @Test func locationFollowsHuggingFaceVariables() {
        let home = URL(filePath: "/Users/someone")
        func hub(_ environment: [String: String]) -> String {
            CacheLocation.standard(environment: environment, home: home).hub.path
        }
        #expect(hub([:]) == "/Users/someone/.cache/huggingface/hub")
        #expect(hub(["XDG_CACHE_HOME": "/x"]) == "/x/huggingface/hub")
        #expect(hub(["HF_HOME": "~/hf", "XDG_CACHE_HOME": "/x"]) == "/Users/someone/hf/hub")
        #expect(hub(["HF_HUB_CACHE": "/hub", "HF_HOME": "/hf"]) == "/hub")
    }

    @Test func ownOpenFilesAreNotReportedButThoseOfOthersAre() throws {
        let cache = try CacheFixture()
        try cache.add("model.bin", etag: "m", to: repo, commit: a)
        let identities = try #require(try cache.scanner.scan().repo(id)?.identities)
        #expect(ProcessScanner().scan(for: identities).isEmpty)

        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/tail")
        process.arguments = ["-f", cache.hub.appending(path: "\(repo)/snapshots/\(a)/model.bin").path]
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        defer { process.terminate() }
        var users: [ProcessUsage] = []
        for _ in 0..<50 where users.isEmpty {
            Thread.sleep(forTimeInterval: 0.05)
            users = ProcessScanner().scan(for: identities)
        }
        #expect(users.map(\.pid) == [process.processIdentifier])
        #expect(users.first?.name == "tail")
    }
}
