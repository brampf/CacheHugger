import CoreServices
import Foundation

/// Reports changes anywhere below a folder.
nonisolated enum FolderMonitor {
    static func changes(in folder: URL) -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let box = Box(continuation)
            var context = FSEventStreamContext(
                version: 0, info: Unmanaged.passUnretained(box).toOpaque(), retain: nil, release: nil, copyDescription: nil
            )
            let stream = FSEventStreamCreate(
                nil,
                { _, info, _, _, _, _ in
                    guard let info else { return }
                    Unmanaged<Box>.fromOpaque(info).takeUnretainedValue().continuation.yield()
                },
                &context, [folder.path as CFString] as CFArray,
                FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 1, FSEventStreamCreateFlags(kFSEventStreamCreateFlagNone)
            )
            guard let stream else { return continuation.finish() }
            let handle = Handle(stream: stream, box: box)
            FSEventStreamSetDispatchQueue(stream, handle.queue)
            FSEventStreamStart(stream)
            continuation.onTermination = { _ in handle.stop() }
        }
    }

    private final class Box: Sendable {
        let continuation: AsyncStream<Void>.Continuation
        init(_ continuation: AsyncStream<Void>.Continuation) { self.continuation = continuation }
    }

    /// Owns the stream and the callback's context. `FSEventStream` functions are safe to call from any thread,
    /// and stopping on the callback queue ensures that no callback outlives `box`.
    private final class Handle: @unchecked Sendable {
        let queue = DispatchQueue(label: "de.brampf.cachehugger.folder-monitor")
        private let stream: FSEventStreamRef
        private let box: Box

        init(stream: FSEventStreamRef, box: Box) {
            self.stream = stream
            self.box = box
        }

        func stop() {
            queue.async { [self] in
                FSEventStreamStop(stream)
                FSEventStreamInvalidate(stream)
                FSEventStreamRelease(stream)
            }
        }
    }
}
