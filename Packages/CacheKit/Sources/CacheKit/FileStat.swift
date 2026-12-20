import Darwin
import Foundation

/// Identifies a file's storage independently of the paths that lead to it.
public struct FileIdentity: Hashable, Sendable {
    public let device: UInt64
    public let inode: UInt64

    public init(device: UInt64, inode: UInt64) {
        self.device = device
        self.inode = inode
    }
}

/// The subset of `stat(2)` the scanner needs.
struct FileStat {
    enum Kind { case regular, directory, symlink, other }

    let kind: Kind
    let identity: FileIdentity
    /// Apparent length in bytes.
    let size: Int64
    /// Bytes actually occupied on disk.
    let allocated: Int64
    let modified: Date
    let accessed: Date

    init?(path: String, followingLinks: Bool) {
        var raw = stat()
        let result = followingLinks ? stat(path, &raw) : lstat(path, &raw)
        guard result == 0 else { return nil }
        switch raw.st_mode & S_IFMT {
        case S_IFREG: kind = .regular
        case S_IFDIR: kind = .directory
        case S_IFLNK: kind = .symlink
        default: kind = .other
        }
        identity = FileIdentity(device: UInt64(UInt32(bitPattern: raw.st_dev)), inode: raw.st_ino)
        size = raw.st_size
        allocated = Int64(raw.st_blocks) * 512
        modified = Date(timeIntervalSince1970: TimeInterval(raw.st_mtimespec.tv_sec))
        accessed = Date(timeIntervalSince1970: TimeInterval(raw.st_atimespec.tv_sec))
    }
}

extension URL {
    /// Names in a directory, sorted, without Finder metadata. A missing directory is empty.
    func childNames() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? [])
            .filter { $0 != ".DS_Store" }
            .sorted()
    }

    /// The immediate destination of a symbolic link as an absolute path. Further links are not resolved.
    var linkDestination: URL? {
        guard let target = try? FileManager.default.destinationOfSymbolicLink(atPath: path) else { return nil }
        let url = target.hasPrefix("/") ? URL(filePath: target) : deletingLastPathComponent().appending(path: target)
        return url.lexicallyNormalized
    }

    /// Removes `.` and `..` without consulting the disk.
    ///
    /// `standardizedFileURL` is unsuitable here: it can follow links, and a repository blob may itself be one.
    var lexicallyNormalized: URL {
        URL(filePath: "/" + normalizedComponents.joined(separator: "/"))
    }

    private var normalizedComponents: [String] {
        path.split(separator: "/").reduce(into: []) { result, part in
            switch part {
            case ".": break
            case "..": _ = result.popLast()
            default: result.append(String(part))
            }
        }
    }

    /// True if `self` lies strictly below `ancestor`, comparing path components only.
    func isInside(_ ancestor: URL) -> Bool {
        let mine = normalizedComponents, theirs = ancestor.normalizedComponents
        return mine.count > theirs.count && Array(mine.prefix(theirs.count)) == theirs
    }
}
