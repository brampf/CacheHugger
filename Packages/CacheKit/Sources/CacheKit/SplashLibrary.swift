import Foundation

/// A model installed in Splash. Splash keeps links to files in the Hugging Face cache, not copies.
public struct SplashModel: Hashable, Sendable, Identifiable {
    /// Where Splash keeps the installation. One model can be installed with different options.
    public let id: URL
    /// The name Splash shows, e.g. `unsloth/Qwen4-35B-A3B-GGUF:UD-Q4_K_M`.
    public let name: String
    /// Paths below the hub folder, e.g. `models--org--name/snapshots/<commit>/config.json`.
    let files: Set<String>
    /// Repositories with the files of the model itself.
    public let repos: Set<RepoID>
    /// Repositories that only supply its draft model.
    public let draftRepos: Set<RepoID>

    public func uses(_ repo: RepoID) -> Bool { repos.contains(repo) || draftRepos.contains(repo) }

    /// Whether the plan removes a file this model needs.
    public func isBroken(by plan: DeletionPlan, hub: URL) -> Bool {
        guard plan.touchedRepos.contains(where: uses) else { return false }
        let entries = Set(plan.entries.map(\.lexicallyNormalized.path))
        return files.contains { file in
            let url = hub.appending(path: file).lexicallyNormalized
            return entries.contains(url.path) || plan.folders.contains { url.isInside($0) }
        }
    }
}

/// Reads the installations Splash records. Their format is undocumented, so anything unexpected is skipped.
public struct SplashLibrary: Sendable {
    /// Holds `<owner>/<name>` links, each to a folder with a `model.json`.
    public let folder: URL

    public init(folder: URL) { self.folder = folder }

    public static func standard(userHome: URL = FileManager.default.homeDirectoryForCurrentUser) -> SplashLibrary {
        SplashLibrary(folder: userHome.appending(path: "Library/Application Support/Splash/models"))
    }

    /// Installations that use files of this cache.
    public func models(hub: URL) -> [SplashModel] {
        let roots = [hub.lexicallyNormalized, hub.resolvingSymlinksInPath().lexicallyNormalized]
        return folder.childNames().flatMap { owner in
            let parent = folder.appending(path: owner)
            return parent.childNames().map { parent.appending(path: $0) }
        }
        .filter { FileStat(path: $0.path, followingLinks: false)?.kind == .symlink }
        .compactMap { model(at: $0, roots: roots) }
        .sorted { ($0.name, $0.id.path) < ($1.name, $1.id.path) }
    }

    private func model(at link: URL, roots: [URL]) -> SplashModel? {
        struct Record: Decodable {
            struct File: Decodable { let path: String }
            let model: String
            let files: [String: File]
        }
        guard let data = try? Data(contentsOf: link.appending(path: "model.json")),
              let record = try? JSONDecoder().decode(Record.self, from: data) else { return nil }
        var files = Set<String>(), repos = Set<RepoID>(), drafts = Set<RepoID>()
        for (role, file) in record.files {
            let url = URL(filePath: file.path).lexicallyNormalized
            guard let root = roots.first(where: { url.isInside($0) }) else { continue }
            let parts = url.pathComponents.dropFirst(root.pathComponents.count)
            guard let first = parts.first, let repo = RepoID(folderName: first) else { continue }
            files.insert(parts.joined(separator: "/"))
            if role.hasPrefix("draft/") { drafts.insert(repo) } else { repos.insert(repo) }
        }
        guard !files.isEmpty else { return nil }
        return SplashModel(id: link, name: record.model, files: files, repos: repos, draftRepos: drafts.subtracting(repos))
    }
}
