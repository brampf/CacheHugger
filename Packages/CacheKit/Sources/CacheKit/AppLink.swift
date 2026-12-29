import Foundation

/// Links with which the widgets open the app, e.g. `cachehugger://repo/models--Qwen--Qwen3-8B`.
/// Any app can open such a link, so a link only ever navigates.
public enum AppLink: Hashable, Sendable {
    case overview
    case repo(RepoID)

    private static let scheme = "cachehugger"

    public init?(_ url: URL) {
        guard url.scheme?.lowercased() == Self.scheme else { return nil }
        switch url.host() {
        case "overview":
            self = .overview
        case "repo":
            guard url.pathComponents.count == 2, let id = RepoID(folderName: url.lastPathComponent) else { return nil }
            self = .repo(id)
        default:
            return nil
        }
    }

    public var url: URL {
        switch self {
        case .overview: URL(string: "\(Self.scheme)://overview")!
        case .repo(let id): URL(string: "\(Self.scheme)://repo")!.appending(path: id.folderName)
        }
    }
}
