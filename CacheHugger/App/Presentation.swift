import AppKit
import CacheKit
import SwiftUI

extension Int64 {
    var bytes: String { formatted(.byteCount(style: .file, spellsOutZero: false)) }
}

extension RepoKind {
    var pluralTitle: String {
        switch self {
        case .model: "Models"
        case .dataset: "Datasets"
        case .space: "Spaces"
        }
    }

    var symbol: String {
        switch self {
        case .model: "cube"
        case .dataset: "tablecells"
        case .space: "app.dashed"
        }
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

extension Repo {
    var formatGroup: FormatGroup { FormatGroup(metadata.format) }
    var formatTitle: String { id.kind == .model && !isEmpty ? metadata.format.rawValue : "" }
    var quantizationTitle: String { metadata.quantizations.formatted(.list(type: .and, width: .narrow)) }
    var lastAccessedForSorting: Date { lastAccessed ?? .distantPast }
}

extension Variant.Role {
    var symbol: String {
        switch self {
        case .weights: "cube"
        case .component: "square.stack.3d.up"
        case .draft: "hare"
        case .projector: "eye"
        case .supporting: "doc.text"
        }
    }
}

/// The applications that share LM Studio's model library.
enum LibraryApp: String, CaseIterable, Identifiable {
    case lmStudio = "ai.elementlabs.lmstudio"
    case bionic = "ai.elementlabs.bionic"

    var id: Self { self }
    var name: String { self == .lmStudio ? "LM Studio" : "Bionic" }

    static let installed: [(app: LibraryApp, url: URL)] = allCases.compactMap { app in
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.rawValue).map { (app, $0) }
    }

    static var title: String {
        installed.isEmpty ? "LM Studio" : installed.map(\.app.name).formatted()
    }
}

enum SplashApp {
    static let name = "Splash"
    static let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "ai.inco.splash")
}

/// An application's Finder icon, or a generic symbol for command-line tools.
struct AppIcon: View {
    let url: URL?
    var size: CGFloat = 16

    var body: some View {
        if let url {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: size, height: size)
        } else {
            Image(systemName: "terminal").frame(width: size, height: size).foregroundStyle(.secondary)
        }
    }
}

extension ProcessUsage {
    var displayName: String { application?.deletingPathExtension().lastPathComponent ?? name }
}

func revealInFinder(_ urls: [URL]) { NSWorkspace.shared.activateFileViewerSelecting(urls) }

func copyToPasteboard(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}
