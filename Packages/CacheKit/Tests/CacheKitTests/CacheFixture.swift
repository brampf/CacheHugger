import Foundation
@testable import CacheKit

/// A synthetic cache in a temporary folder, written the way Hugging Face clients write theirs.
final class CacheFixture {
    let base: URL
    let location: CacheLocation
    var hub: URL { location.hub }
    var scanner: CacheScanner { CacheScanner(location: location) }
    /// Never looks at real processes.
    var cleaner: CacheCleaner { CacheCleaner(scanner: scanner) { _ in [] } }

    init() throws {
        base = FileManager.default.temporaryDirectory.appending(path: "CacheKitTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base.appending(path: "hub"), withIntermediateDirectories: true)
        location = CacheLocation(hub: base.appending(path: "hub"))
    }

    deinit { try? FileManager.default.removeItem(at: base) }

    static func commit(_ character: Character) -> String { String(repeating: character, count: 40) }
    static func hash(_ character: Character) -> String { String(repeating: character, count: 64) }
    static let blockSize = 4096

    func write(_ path: String, _ data: Data = Data()) throws {
        let url = hub.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }

    func write(_ path: String, text: String) throws { try write(path, Data(text.utf8)) }

    func link(_ path: String, to destination: String) throws {
        let url = hub.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: url.path, withDestinationPath: destination)
    }

    /// Adds a file to a revision; the blob is created on first use.
    func add(_ file: String, etag: String, blocks: Int = 1, to repo: String, commit: String) throws {
        if !exists("\(repo)/blobs/\(etag)") {
            try write("\(repo)/blobs/\(etag)", Data(repeating: 1, count: blocks * Self.blockSize))
        }
        let up = String(repeating: "../", count: file.split(separator: "/").count + 1)
        try link("\(repo)/snapshots/\(commit)/\(file)", to: "\(up)blobs/\(etag)")
    }

    /// Adds a file whose content is in the shared store.
    func addShared(_ file: String, etag: String, hash: String, blocks: Int = 1, to repo: String, commit: String, listed: Bool = true) throws {
        let shared = "blobs/\(hash.prefix(2))/\(hash)"
        try write("blobs/.huggingface-shared-blobs", text: "1\n")
        if !exists(shared) { try write(shared, Data(repeating: 2, count: blocks * Self.blockSize)) }
        try link("\(repo)/blobs/\(etag)", to: "../../\(shared)")
        if listed {
            let manifest = hub.appending(path: shared + ".refs")
            let old = (try? String(contentsOf: manifest, encoding: .utf8)) ?? ""
            try write(shared + ".refs", text: old + "\(repo)/blobs/\(etag)\n")
        }
        try add(file, etag: etag, to: repo, commit: commit)
    }

    /// Follows links, so a dangling link does not exist.
    func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: hub.appending(path: path).path) }

    /// Makes everything old enough to count as settled.
    func age(_ path: String) throws {
        let old = Date(timeIntervalSinceNow: -7200)
        let url = hub.appending(path: path)
        let children = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
        for item in children + [url] where (try? FileManager.default.destinationOfSymbolicLink(atPath: item.path)) == nil {
            try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: item.path)
        }
    }
}
