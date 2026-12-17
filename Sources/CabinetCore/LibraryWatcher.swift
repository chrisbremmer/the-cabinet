import CoreServices
import Foundation

/// FSEvents coalesces bursts. Each notification requests a complete shallow reconciliation,
/// so a dropped or coalesced notification cannot be mistaken for an exact file delta.
public final class LibraryWatcher {
    final class Observer {
        let roots: [String]
        let callback: @Sendable () -> Void
        let fileTypes = Set(ProjectFiles.romExtensions + ProjectFiles.documentExtensions
                            + ProjectFiles.imageExtensions + ["gbsproj"])

        init(_ roots: [String], callback: @escaping @Sendable () -> Void) {
            // A separately selected shelf can live beneath a hidden directory in
            // another root. Filter hidden components relative to the closest root.
            self.roots = roots.sorted { $0.utf8.count > $1.utf8.count }
            self.callback = callback
        }

        func affectsLibrary(_ path: String, flags: FSEventStreamEventFlags) -> Bool {
            let rescan = kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged
                | kFSEventStreamEventFlagKernelDropped | kFSEventStreamEventFlagUserDropped
            if flags & FSEventStreamEventFlags(rescan) != 0 { return true }
            // macOS reports physical names for these two system aliases.
            let name = path.hasPrefix("/private/tmp/") || path.hasPrefix("/private/var/")
                ? String(path.dropFirst("/private".count)) : path
            guard let root = roots.first(where: { name == $0 || name.hasPrefix($0 + "/") }) else {
                return true
            }
            let relative = name.dropFirst(root.count).split(separator: "/")
            if relative.contains(where: { $0.hasPrefix(".") || $0 == "node_modules" || $0 == "vendor" }) {
                return false
            }
            if flags & FSEventStreamEventFlags(kFSEventStreamEventFlagItemIsDir) != 0 {
                return true
            }
            return relative.last == "cabinet.json" || fileTypes.contains((name as NSString).pathExtension.lowercased())
        }
    }

    private let stream: FSEventStreamRef?
    private let queue = DispatchQueue(label: "cabinet.library.watch", qos: .utility)
    private var timer: DispatchSourceTimer?

    public init(roots: [URL], onChange: @escaping @Sendable () -> Void) {
        let paths = roots.filter(\.isFileURL).map { $0.standardizedFileURL.resolvingSymlinksInPath().path }
        let observer = Observer(paths, callback: onChange)
        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(observer).toOpaque(),
            retain: { pointer in
                _ = Unmanaged<Observer>.fromOpaque(pointer!).retain()
                return pointer
            },
            release: { pointer in Unmanaged<Observer>.fromOpaque(pointer!).release() },
            copyDescription: nil)
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagWatchRoot | kFSEventStreamCreateFlagFileEvents)
        let callback: FSEventStreamCallback = { _, info, count, eventPaths, eventFlags, _ in
            guard let info else { return }
            let observer = Unmanaged<Observer>.fromOpaque(info).takeUnretainedValue()
            let names = eventPaths.assumingMemoryBound(to: UnsafePointer<CChar>.self)
            for i in 0..<count where observer.affectsLibrary(String(cString: names[i]), flags: eventFlags[i]) {
                observer.callback()
                return
            }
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
