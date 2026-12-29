import CacheKit
import SwiftUI

extension Int64 {
    var bytes: String { formatted(.byteCount(style: .file, spellsOutZero: false)) }
}

/// Formats reduced to as many groups as colors that remain distinguishable for everyone.
enum FormatGroup: String, CaseIterable, Identifiable {
    case gguf = "GGUF", mlx = "MLX", diffusers = "Diffusers", other = "Other"

    var id: Self { self }

    init(_ format: ModelFormat) {
        self = switch format {
        case .gguf: .gguf
        case .mlx: .mlx
        case .diffusers: .diffusers
        default: .other
        }
    }

    var color: Color { Color("Format" + rawValue) }
}
