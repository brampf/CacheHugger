import Foundation
import Testing
@testable import CacheKit

@Suite struct WidgetSupportTests {
    private func item(_ name: String, _ size: Int64) -> CacheSummary.Item {
        .init(id: RepoID(kind: .model, name: name), size: size, format: .gguf)
    }

    @Test func summaryOfAScanSortsBySizeAndOmitsEmptyRepos() throws {
        let cache = try CacheFixture()
        let a = CacheFixture.commit("a"), block = Int64(CacheFixture.blockSize)
        try cache.add("x.bin", etag: "x", blocks: 1, to: "models--org--small", commit: a)
        try cache.add("y.bin", etag: "y", blocks: 3, to: "datasets--org--large", commit: a)
        try cache.write("models--org--empty/refs/main", text: a)
        let summary = CacheSummary(try cache.scanner.scan())
        #expect(summary.items.map(\.id.name) == ["org/large", "org/small"])
        #expect(summary.items.map(\.size) == [3 * block, block])
        #expect(summary.totalSize == 4 * block)
    }

    @Test func splitNeverLeavesASingleRemainder() {
        let summary = CacheSummary(totalSize: 15, items: (1...5).map { item("org/\($0)", $0) })
        #expect(summary.split(showing: 5).rest.isEmpty)
        #expect(summary.split(showing: 4).shown.count == 5)
        let (shown, rest) = summary.split(showing: 3)
        #expect(shown.map(\.size) == [5, 4, 3])
        #expect(rest.map(\.size) == [2, 1])
        #expect(CacheSummary(totalSize: 0, items: []).split(showing: 3).shown.isEmpty)
    }

    @Test(arguments: [
        AppLink.overview, .repo(RepoID(kind: .model, name: "Qwen/Qwen3.8-27B-4bit")),
        .repo(RepoID(kind: .dataset, name: "legacy_name")), .repo(RepoID(kind: .space, name: "org/sp ace")),
    ])
    func linkSurvivesTheRoundTrip(link: AppLink) {
        #expect(AppLink(link.url) == link)
    }

    @Test(arguments: [
        "https://overview", "cachehugger://delete/models--a--b", "cachehugger://repo", "cachehugger://repo/nonsense",
        "cachehugger://repo/models--a/../b",
    ])
    func unknownLinksAreRefused(text: String) throws {
        #expect(AppLink(try #require(URL(string: text))) == nil)
    }

    @Test func chosenFolderMayBeTheOneAboveHub() throws {
        let cache = try CacheFixture()
        #expect(CacheLocation(chosenFolder: cache.base.path) == cache.location)
        #expect(CacheLocation(chosenFolder: cache.hub.path) == cache.location)
    }
}
