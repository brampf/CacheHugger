import Foundation

/// Where a Hugging Face cache lives on disk.
public struct CacheLocation: Hashable, Sendable {
    /// Folder with one subfolder per repository.
    public let hub: URL
    /// Xet's working directory.
    public let xet: URL

    public init(hub: URL, xet: URL? = nil) {
        let resolved = hub.resolvingSymlinksInPath().lexicallyNormalized
        self.hub = resolved
        self.xet = xet ?? resolved.deletingLastPathComponent().appending(path: "xet")
    }

    /// Resolves the location in the order the Hugging Face client uses.
    public static func standard(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> CacheLocation {
        func folder(_ key: String) -> URL? {
            guard let value = environment[key], !value.isEmpty else { return nil }
            if value == "~" { return home }
            return value.hasPrefix("~/") ? home.appending(path: String(value.dropFirst(2))) : URL(filePath: value)
        }
        let base = folder("HF_HOME")
            ?? folder("XDG_CACHE_HOME")?.appending(path: "huggingface")
            ?? home.appending(path: ".cache/huggingface")
        let hub = folder("HF_HUB_CACHE") ?? folder("HUGGINGFACE_HUB_CACHE") ?? base.appending(path: "hub")
        return CacheLocation(hub: hub, xet: folder("HF_XET_CACHE") ?? base.appending(path: "xet"))
    }

    public var exists: Bool { FileStat(path: hub.path, followingLinks: true)?.kind == .directory }

    var sharedStore: URL { hub.appending(path: "blobs") }

    /// Other software's `blobs` folder must not be touched, so the marker is mandatory.
    var hasSharedStore: Bool {
        let marker = sharedStore.appending(path: ".huggingface-shared-blobs")
        let version = try? String(contentsOf: marker, encoding: .utf8)
        return version?.trimmingCharacters(in: .whitespacesAndNewlines) == "1"
    }

    func lockURL(repo: RepoID, etag: String) -> URL {
        hub.appending(path: ".locks/\(repo.folderName)/\(etag).lock")
    }

    func sharedURL(_ hash: String) -> URL { sharedStore.appending(path: "\(hash.prefix(2))/\(hash)") }
}
