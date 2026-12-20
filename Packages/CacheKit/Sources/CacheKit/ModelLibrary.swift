import Foundation

/// A model that LM Studio lists and that is stored in the Hugging Face cache.
///
/// LM Studio and Bionic share one library folder, so an entry applies to both.
public struct LibraryEntry: Hashable, Sendable {
    public let repo: RepoID
    /// LM Studio's classification, e.g. `llm`, `drafter` or `embedding`.
    public let role: String
    public let lastLoaded: Date?
}

/// Reads LM Studio's private index files. Their format is undocumented, so anything unexpected means "unknown".
public struct LMStudioLibrary: Sendable {
    public let home: URL

    public init(home: URL) { self.home = home }

    /// Finds the library folder the way LM Studio does.
    public static func standard(userHome: URL = FileManager.default.homeDirectoryForCurrentUser) -> LMStudioLibrary {
        let pointer = try? String(contentsOf: userHome.appending(path: ".lmstudio-home-pointer"), encoding: .utf8)
        let path = pointer?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
        return LMStudioLibrary(home: path.map { URL(filePath: $0) } ?? userHome.appending(path: ".lmstudio"))
    }

    public func entries(hub: URL) -> [LibraryEntry] {
        struct Index: Decodable {
            struct Model: Decodable { let domain: String?; let containingDirAbsolutePath: String? }
            let models: [Model]
        }
        guard let data = try? Data(contentsOf: home.appending(path: ".internal/model-index-cache.json")),
              let index = try? JSONDecoder().decode(Index.self, from: data) else { return [] }
        let loaded = lastLoaded()
        let depth = hub.lexicallyNormalized.pathComponents.count
        var result: [RepoID: LibraryEntry] = [:]
        for model in index.models {
            guard let path = model.containingDirAbsolutePath else { continue }
            let folder = URL(filePath: path).resolvingSymlinksInPath().lexicallyNormalized
            guard folder.isInside(hub), let repo = RepoID(folderName: folder.pathComponents[depth]) else { continue }
            // A pipeline is indexed once per component; one entry is enough.
            if result[repo] == nil {
                result[repo] = LibraryEntry(repo: repo, role: model.domain ?? "model", lastLoaded: loaded[repo.name.lowercased()])
            }
        }
        return result.values.sorted { $0.repo.name < $1.repo.name }
    }

    /// `model-data.json` holds `[key, record]` pairs.
    private func lastLoaded() -> [String: Date] {
        guard let data = try? Data(contentsOf: home.appending(path: ".internal/model-data.json")),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let pairs = root["json"] as? [[Any]] else { return [:] }
        var result: [String: Date] = [:]
        for pair in pairs where pair.count == 2 {
            guard let record = pair[1] as? [String: Any], let time = record["lastLoadedTimestamp"] as? Double,
                  let source = record["source"] as? [String: Any], source["type"] as? String == "huggingface",
                  let owner = source["owner"] as? String, let name = source["repo"] as? String else { continue }
            let date = Date(timeIntervalSince1970: time / 1000)
            let key = "\(owner)/\(name)".lowercased()
            result[key] = max(result[key] ?? .distantPast, date)
        }
        return result
    }
}
