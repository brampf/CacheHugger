import Foundation
import Synchronization

public enum ModelFormat: String, CaseIterable, Sendable {
    case gguf = "GGUF"
    case mlx = "MLX"
    case diffusers = "Diffusers"
    case safetensors = "Safetensors"
    case pytorch = "PyTorch"
    case onnx = "ONNX"
    case coreML = "Core ML"
    case other = "Other"
}

/// What can be learned about a repository from its own cached files.
public struct RepoMetadata: Hashable, Sendable {
    public var format: ModelFormat = .other
    public var architecture: String?
    public var task: String?
    public var license: String?
    public var library: String?
    /// Hub names of the models this one was made from, e.g. `Qwen/Qwen3-8B`.
    public var baseModels: [String] = []
    /// How it was made from them, e.g. `quantized` or `finetune`.
    public var baseModelRelation: String?
    public var quantizations: [String] = []
    public var sizeLabel: String?
    public var contextLength: Int?

    public init() {}
}

/// Extracts metadata and remembers it until a file changes.
public final class MetadataReader: Sendable {
    private struct Key: Hashable, Sendable {
        let path: String
        let identity: FileIdentity
        let modified: Date
    }
    private let cache = Mutex<[Key: Facts]>([:])

    public init() {}

    func metadata(for id: RepoID, revisions: [Revision]) -> RepoMetadata {
        var result = RepoMetadata()
        let files = revisions.flatMap(\.files).filter { $0.blob != nil }
        let names = files.map { $0.path.lowercased() }
        let config = files.first { $0.path == "config.json" }.map(facts)
        let card = files.first { $0.path == "README.md" }.map(facts)
        let ggufs = files.filter { $0.path.lowercased().hasSuffix(".gguf") }
        let gguf = (ggufs.first { !ModelFile(path: $0.path).isAuxiliary } ?? ggufs.first).map(facts)

        let isMLX = id.name.lowercased().hasPrefix("mlx-community/") || card?.library == "mlx" || config?.hasMLXQuantization == true
        result.format = if !ggufs.isEmpty { .gguf }
            else if names.contains("model_index.json") { .diffusers }
            else if isMLX { .mlx }
            else if names.contains(where: { $0.hasSuffix(".safetensors") }) { .safetensors }
            else if names.contains(where: { $0.hasSuffix(".onnx") }) { .onnx }
            else if names.contains(where: { $0.contains(".mlpackage/") || $0.contains(".mlmodelc/") }) { .coreML }
            else if names.contains(where: { $0.hasSuffix(".bin") || $0.hasSuffix(".pt") || $0.hasSuffix(".pth") }) { .pytorch }
            else { .other }

        result.architecture = config?.architecture ?? gguf?.architecture
        result.task = card?.task
        result.license = card?.license ?? gguf?.license
        result.library = card?.library
        result.baseModels = card?.baseModels.nonEmpty ?? gguf?.baseModels ?? []
        result.baseModelRelation = card?.baseModelRelation
        result.sizeLabel = gguf?.sizeLabel
        result.contextLength = config?.contextLength ?? gguf?.contextLength
        let fileQuantizations = ggufs.map { ModelFile(path: $0.path) }.filter { !$0.isAuxiliary }.compactMap(\.quantization)
        result.quantizations = Array(Set(fileQuantizations)).sorted()
        if result.quantizations.isEmpty, let bits = config?.quantizationBits { result.quantizations = ["\(bits)-bit"] }
        return result
    }

    /// The caller guarantees that `file.blob` exists.
    private func facts(_ file: CachedFile) -> Facts {
        guard let blob = file.blob else { return Facts() }
        let key = Key(path: file.path, identity: blob.identity, modified: blob.modified)
        if let known = cache.withLock({ $0[key] }) { return known }
        let facts = switch file.url.pathExtension.lowercased() {
        case "json": Facts(configAt: file.url)
        case "md": Facts(modelCardAt: file.url)
        default: Facts(ggufAt: file.url)
        }
        cache.withLock { $0[key] = facts }
        return facts
    }
}

struct Facts: Sendable {
    var architecture: String?
    var task: String?
    var license: String?
    var library: String?
    var baseModels: [String] = []
    var baseModelRelation: String?
    var sizeLabel: String?
    var contextLength: Int?
    var quantizationBits: Int?
    var hasMLXQuantization = false

    init() {}

    init(configAt url: URL) {
        guard let data = readPrefix(of: url, limit: 4 << 20),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        let text = json["text_config"] as? [String: Any]
        architecture = json["model_type"] as? String ?? (json["architectures"] as? [String])?.first
        contextLength = (json["max_position_embeddings"] ?? text?["max_position_embeddings"]) as? Int
        let mlx = json["quantization"] as? [String: Any]
        let generic = json["quantization_config"] as? [String: Any]
        quantizationBits = (mlx?["bits"] ?? generic?["bits"]) as? Int
        hasMLXQuantization = mlx?["group_size"] != nil
    }

    init(modelCardAt url: URL) {
        guard let data = readPrefix(of: url, limit: 256 << 10) else { return }
        let card = FrontMatter(text: String(decoding: data, as: UTF8.self))
        task = card["pipeline_tag"].first
        let name = card["license"].first
        license = name == "other" ? card["license_name"].first ?? name : name
        library = card["library_name"].first
        baseModels = card["base_model"]
        baseModelRelation = card["base_model_relation"].first
    }

    init(ggufAt url: URL) {
        // General keys come first; the megabytes of tokenizer data after them are not needed.
        guard let data = readPrefix(of: url, limit: 1 << 20), let header = GGUFHeader(data: data) else { return }
        architecture = header.string("general.architecture")
        license = header.string("general.license")
        sizeLabel = header.string("general.size_label")
        contextLength = architecture.flatMap { header.integer("\($0).context_length") }
        let count = min(header.integer("general.base_model.count") ?? 0, 16)
        baseModels = (0..<max(count, 0)).compactMap { index in
            let prefix = "general.base_model.\(index)"
            if let link = header.string("\(prefix).repo_url"), let url = URL(string: link), url.host() == "huggingface.co" {
                return url.path().split(separator: "/").prefix(2).joined(separator: "/").nonEmpty
            }
            return nil
        }
    }
}

private func readPrefix(of url: URL, limit: Int) -> Data? {
    guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
    defer { try? handle.close() }
    return try? handle.read(upToCount: limit)
}

extension Collection {
    var nonEmpty: Self? { isEmpty ? nil : self }
}
