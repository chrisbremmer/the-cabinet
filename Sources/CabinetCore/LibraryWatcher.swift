import CoreServices
import Foundation

/// FSEvents coalesces bursts. Each notification requests a complete shallow reconciliation,
/// so a dropped or coalesced notification cannot be mistaken for an exact file delta.
public final class LibraryWatcher {
    private final class Observer {
        let callback: @Sendable () -> Void
        init(_ callback: @escaping @Sendable () -> Void) { self.callback = callback }
    }

    private let stream: FSEventStreamRef?
    private let queue = DispatchQueue(label: "cabinet.library.watch", qos: .utility)
    private var timer: DispatchSourceTimer?

    public init(roots: [URL], onChange: @escaping @Sendable () -> Void) {
        let observer = Observer(onChange)
        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(observer).toOpaque(),
            retain: { pointer in
                _ = Unmanaged<Observer>.fromOpaque(pointer!).retain()
                return pointer
            },
            release: { pointer in Unmanaged<Observer>.fromOpaque(pointer!).release() },
            copyDescription: nil)
        let paths = roots.filter(\.isFileURL).map { $0.standardizedFileURL.resolvingSymlinksInPath().path }
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagWatchRoot)
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            Unmanaged<Observer>.fromOpaque(info).takeUnretainedValue().callback()
        }
        let candidate = withExtendedLifetime(observer) {
            paths.isEmpty ? nil : FSEventStreamCreate(nil, callback, &context, paths as CFArray,
                FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.8, flags)
        }
        if let candidate {
            FSEventStreamSetDispatchQueue(candidate, queue)
            if FSEventStreamStart(candidate) {
                stream = candidate
                return
            }
            FSEventStreamInvalidate(candidate)
            FSEventStreamRelease(candidate)
        }
        stream = nil
        guard !paths.isEmpty else { return }
        // Network shares and restricted sessions may not support a stream.
        let fallback = DispatchSource.makeTimerSource(queue: queue)
        fallback.schedule(deadline: .now() + 10, repeating: 10)
        fallback.setEventHandler(handler: onChange)
        fallback.resume()
        timer = fallback
    }

    deinit {
        timer?.cancel()
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }
}
