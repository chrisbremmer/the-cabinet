import Darwin
import Foundation

/// Keep the index, settings and player histories under one desktop writer.
/// The hardware journal has its own independent operation lock.
@MainActor
final class LibrarySession {
    private var directory: Int32 = -1
    private(set) var library: Library?
    private(set) var failure = "Check access to The Cabinet’s Application Support folder, then reopen the app."

    init(root: URL = Library.standard, usbEnabled: Bool) {
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        } catch { return }
        let fd = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            if errno == EWOULDBLOCK {
                failure = "Another copy of The Cabinet is using this library. Switch to that window or quit the other copy and reopen this one."
            }
            close(fd)
            return
        }
        directory = fd
        library = Library(root: root, usbEnabled: usbEnabled)
    }

    deinit {
        if directory >= 0 { close(directory) }
    }
}
