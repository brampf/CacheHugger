import Foundation

/// How two cached repositories are connected.
public struct Relationship: Hashable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable {
        /// The other repository is this one's declared base model.
        case baseModel
        /// The other repository declares this one as its base model.
        case derivative
        /// Both declare the same base model.
        case sibling
        /// Inferred from similar names only.
        case similarName
        /// Both link to the same content on disk.
        case sharedContent(bytes: Int64)
    }

    public let repo: RepoID
    public let kind: Kind
    public var id: Self { self }
}

extension CacheSnapshot {
    public func relationships(of id: RepoID) -> [Relationship] {
        guard let repo = repo(id) else { return [] }
        var result: [Relationship] = []
        for other in repos where other.id != id && other.id.kind == id.kind {
            let mine = repo.metadata.baseModels.map { $0.lowercased() }
            let theirs = other.metadata.baseModels.map { $0.lowercased() }
            if mine.contains(other.id.name.lowercased()) {
                result.append(Relationship(repo: other.id, kind: .baseModel))
            } else if theirs.contains(id.name.lowercased()) {
                result.append(Relationship(repo: other.id, kind: .derivative))
            } else if !Set(mine).isDisjoint(with: theirs) {
                result.append(Relationship(repo: other.id, kind: .sibling))
            } else if id.familyName == other.id.familyName {
                result.append(Relationship(repo: other.id, kind: .similarName))
            }
            let own = repo.identities
            let common = other.allBlobs.filter { own.contains($0.identity) }
            if !common.isEmpty {
                result.append(Relationship(repo: other.id, kind: .sharedContent(bytes: uniqueBytes(common))))
            }
        }
        return result
    }
}

extension RepoID {
    /// The name without suffixes that describe packaging, so that `Qwen3-8B-GGUF` and `Qwen3-8B-4bit` match.
    var familyName: String {
        let packaging = /^(gguf|mlx|awq|gptq|exl\d|onnx|\d+-?bit|[bf]f?\d+|i?q\d+(_\w+)*|int\d|dflash\d*|splash|gsq|rco|dwq|ud|mtp|draft|eagle\d*)$/
        var parts = shortName.lowercased().split(separator: "-")
        while parts.count > 1, let last = parts.last, last.wholeMatch(of: packaging) != nil { parts.removeLast() }
        return parts.joined(separator: "-")
    }
}
