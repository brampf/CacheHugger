import Darwin
import Foundation

/// A running process that has cached content open or mapped into memory.
public struct ProcessUsage: Hashable, Sendable, Identifiable {
    public let pid: Int32
    public let name: String
    public let executable: URL
    /// The application the process belongs to, if it can be determined.
    public let application: URL?
    /// Memory the system attributes to the process. Mapped model files are usually not part of it.
    public let memoryFootprint: Int64
    public let identities: Set<FileIdentity>

    public var id: Int32 { pid }
}

/// Finds processes of the current user that use given files.
///
/// Matching by device and inode also finds files that were opened through a snapshot link
/// and content that is memory-mapped after its descriptor was closed.
public struct ProcessScanner: Sendable {
    /// Executables below this folder are helpers started by LM Studio or Bionic.
    private let helperFolder: URL?

    public init(helperFolder: URL? = nil) { self.helperFolder = helperFolder }

    public func scan(for targets: Set<FileIdentity>) -> [ProcessUsage] {
        guard !targets.isEmpty else { return [] }
        return processIDs().compactMap { pid -> ProcessUsage? in
            guard pid != getpid(), pid > 0 else { return nil }
            let found = openFiles(of: pid).union(mappedFiles(of: pid)).intersection(targets)
            guard !found.isEmpty, let executable = executable(of: pid) else { return nil }
            return ProcessUsage(
                pid: pid, name: scriptName(of: pid, executable: executable) ?? executable.lastPathComponent,
                executable: executable, application: application(of: pid, executable: executable),
                memoryFootprint: footprint(of: pid), identities: found
            )
        }.sorted { $0.pid < $1.pid }
    }

    private func processIDs() -> [pid_t] {
        let estimate = proc_listpids(UInt32(PROC_UID_ONLY), getuid(), nil, 0)
        guard estimate > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(estimate) / MemoryLayout<pid_t>.stride + 64)
        let used = pids.withUnsafeMutableBytes {
            proc_listpids(UInt32(PROC_UID_ONLY), getuid(), $0.baseAddress, Int32($0.count))
        }
        return Array(pids.prefix(max(0, Int(used)) / MemoryLayout<pid_t>.stride))
    }

    private func openFiles(of pid: pid_t) -> Set<FileIdentity> {
        let estimate = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard estimate > 0 else { return [] }
        var descriptors = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(estimate) / MemoryLayout<proc_fdinfo>.stride + 16)
        let used = descriptors.withUnsafeMutableBytes {
            proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0.baseAddress, Int32($0.count))
        }
        var result = Set<FileIdentity>()
        for descriptor in descriptors.prefix(max(0, Int(used)) / MemoryLayout<proc_fdinfo>.stride)
        where descriptor.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) {
            var info = vnode_fdinfo()
            let size = Int32(MemoryLayout<vnode_fdinfo>.size)
            if proc_pidfdinfo(pid, descriptor.proc_fd, PROC_PIDFDVNODEINFO, &info, size) == size {
                result.insert(FileIdentity(info.pvi.vi_stat))
            }
        }
        return result
    }

    private func mappedFiles(of pid: pid_t) -> Set<FileIdentity> {
        var result = Set<FileIdentity>()
        var address: UInt64 = 0
        let size = Int32(MemoryLayout<proc_regionwithpathinfo>.size)
        while true {
            var region = proc_regionwithpathinfo()
            guard proc_pidinfo(pid, PROC_PIDREGIONPATHINFO, address, &region, size) == size else { break }
            let stat = region.prp_vip.vip_vi.vi_stat
            if stat.vst_ino != 0 { result.insert(FileIdentity(stat)) }
            let next = region.prp_prinfo.pri_address &+ region.prp_prinfo.pri_size
            guard next > address else { break }
            address = next
        }
        return result
    }

    private func executable(of pid: pid_t) -> URL? {
        var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return URL(filePath: String(decoding: buffer.prefix(Int(length)), as: UTF8.self))
    }

    private func footprint(of pid: pid_t) -> Int64 {
        var usage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &usage) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        return result == 0 ? Int64(clamping: usage.ri_phys_footprint) : 0
    }

    private func application(of pid: pid_t, executable: URL) -> URL? {
        if let bundle = Self.bundle(containing: executable) { return bundle }
        guard let helperFolder, executable.isInside(helperFolder) else { return nil }
        var current = pid
        for _ in 0..<8 {
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            guard proc_pidinfo(current, PROC_PIDTBSDINFO, 0, &info, size) == size, info.pbi_ppid > 1 else { return nil }
            current = pid_t(info.pbi_ppid)
            if let parent = self.executable(of: current), let bundle = Self.bundle(containing: parent) { return bundle }
        }
        return nil
    }

    /// The outermost application bundle, so that nested helpers count towards their app.
    static func bundle(containing executable: URL) -> URL? {
        let parts = executable.pathComponents
        guard let index = parts.firstIndex(where: { $0.hasSuffix(".app") }) else { return nil }
        // Python frameworks run through an embedded Python.app that says nothing about the user's program.
        guard parts[index] != "Python.app" else { return nil }
        return URL(filePath: "/" + parts[1...index].joined(separator: "/"), directoryHint: .isDirectory)
    }

    /// For interpreters, the script is more telling than `python3.13`. Other arguments may be private and are not kept.
    private func scriptName(of pid: pid_t, executable: URL) -> String? {
        let interpreter = executable.lastPathComponent.lowercased()
        guard interpreter.hasPrefix("python") || interpreter == "node" else { return nil }
        var query = [CTL_KERN, KERN_PROCARGS2, pid]
        var length = 0
        guard sysctl(&query, 3, nil, &length, nil, 0) == 0, length > 4 else { return nil }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&query, 3, &buffer, &length, nil, 0) == 0, length > 4 else { return nil }
        let count = Int(buffer.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) })
        let fields = buffer[4..<length].split(separator: 0, omittingEmptySubsequences: true)
        // The executable path precedes argv.
        let arguments = fields.dropFirst().prefix(max(count, 0)).dropFirst().map { String(decoding: $0, as: UTF8.self) }
        return Self.scriptName(arguments: arguments)
    }

    static func scriptName(arguments: [String]) -> String? {
        guard let first = arguments.first else { return nil }
        if first == "-m", arguments.count > 1 { return arguments[1] }
        guard !first.hasPrefix("-") else { return nil }
        return URL(filePath: first).lastPathComponent.nonEmpty
    }
}

private extension FileIdentity {
    init(_ stat: vinfo_stat) { self.init(device: UInt64(stat.vst_dev), inode: stat.vst_ino) }
}
