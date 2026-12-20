import Foundation

/// Interprets a file name by the conventions model publishers use.
struct ModelFile {
    let path: String
    private let name: String

    init(path: String) {
        self.path = path
        name = String(path.split(separator: "/").last ?? "")
    }

    /// Vision projectors and draft heads accompany a model; they are not a variant of it.
    var isAuxiliary: Bool { isProjector || isDraft }
    var isProjector: Bool { name.lowercased().hasPrefix("mmproj") }
    var isDraft: Bool { name.lowercased().hasPrefix("mtp-") || path.hasPrefix("MTP/") }

    var isWeight: Bool {
        let name = name.lowercased()
        return ["gguf", "safetensors", "bin", "pt", "pth", "onnx", "npz", "ckpt"].contains { name.hasSuffix("." + $0) }
    }

    /// e.g. `UD-Q4_K_M` in `Qwen-UD-Q4_K_M-00001-of-00002.gguf`.
    var quantization: String? {
        let pattern = /(?i)(?:^|[-._])((?:UD-)?(?:I?Q\d+(?:_[A-Z0-9]+)*|BF16|F16|F32|TQ\d+_\d+))(?=[-.]|$)/
        return stem.matches(of: pattern).last.map { String($0.1).uppercased() }
    }

    /// Name without extension and shard number.
    var stem: String {
        let base = name.contains(".") ? String(name[..<name.lastIndex(of: ".")!]) : name
        return base.replacing(/-\d{5}-of-\d{5}$/, with: "")
    }
}

/// Files of a repository that belong together and are useful to manage as one thing:
/// a quantization, a pipeline component, or the supporting files.
public struct Variant: Hashable, Sendable, Identifiable {
    public enum Role: Int, Sendable, Comparable {
        case weights, component, draft, projector, supporting
        public static func < (a: Role, b: Role) -> Bool { a.rawValue < b.rawValue }
    }

    public let id: String
    public let name: String
    public let role: Role
    public let paths: [String]
    /// Bytes on disk, or the download size of variants that are not cached.
    public let size: Int64
}

private struct VariantKey: Hashable {
    let id: String
    let name: String
    let role: Variant.Role
}

extension Repo {
    /// Cached files grouped into variants, largest groups first within each role.
    public var variants: [Variant] {
        Self.group(revisions.flatMap(\.files).map { ($0.path, $0.blob) }) { uniqueBytes($0.compactMap { $0 }) }
    }

    /// Weight variants the Hub offers that are not cached, even partially.
    public var availableVariants: [Variant] {
        let cached = Set(variants.map(\.id))
        return Self.group(listing.map { ($0.path, $0.size) }) { $0.reduce(0, +) }
            .filter { $0.role != .supporting && !cached.contains($0.id) }
    }

    private static func group<Value>(_ files: [(path: String, value: Value)], size: ([Value]) -> Int64) -> [Variant] {
        let groups = Dictionary(grouping: files) { entry -> VariantKey in
            let file = ModelFile(path: entry.path)
            let folder = entry.path.contains("/") ? String(entry.path.prefix { $0 != "/" }) : nil
            guard file.isWeight else { return VariantKey(id: "supporting", name: "Configuration", role: .supporting) }
            if entry.path.lowercased().hasSuffix(".gguf") {
                let quantization = file.quantization ?? file.stem
                if file.isProjector { return VariantKey(id: file.stem, name: "Vision projector \(quantization)", role: .projector) }
                if file.isDraft { return VariantKey(id: file.stem, name: "Draft head \(quantization)", role: .draft) }
                return VariantKey(id: file.stem, name: quantization, role: .weights)
            }
            if let folder { return VariantKey(id: folder, name: folder.replacing("_", with: " ").capitalized, role: .component) }
            return VariantKey(id: "weights", name: "Weights", role: .weights)
        }
        return groups.map { key, files in
            Variant(id: key.id, name: key.name, role: key.role, paths: Set(files.map { $0.path }).sorted(), size: size(files.map { $0.value }))
        }.sorted { ($0.role, $1.size, $0.name) < ($1.role, $0.size, $1.name) }
    }
}
