import CacheKit
import SwiftUI

extension Int64 {
    var bytes: String { formatted(.byteCount(style: .file, spellsOutZero: false)) }

    /// Without decimals from 10 up, e.g. "16 GB" instead of "16.07 GB", for places too narrow for `bytes`.
    var shortBytes: String {
        var unit: Int64 = 1
        while self / unit >= 1000 { unit *= 1000 }
        let step = self / unit < 10 ? Swift.max(unit / 10, 1) : unit
        return ((self + step / 2) / step * step).bytes
    }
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
