import Darwin
import Foundation

// Foundation shortens /private/tmp and /private/var after resolving symlinks.
// Expand these system aliases for Darwin's no-follow checks, never project links.
private extension URL {
    var noFollowPath: String {
        let name = path
        if name.hasPrefix("/tmp/") || name.hasPrefix("/var/") || name == "/tmp" || name == "/var" {
            return "/private" + name
        }
        return name
    }
}

/// Bound reads even if a build is being published in place. Never follow a link in
/// any component, traverse into a package, wait on a FIFO or map mutable file pages.
struct LocalFile {
    let data: Data
    let modified: Date

    init(_ url: URL, maxBytes: Int) throws {
        guard url.isFileURL else { throw LibraryError("Only local files are allowed.") }
        let fd = open(url.noFollowPath, O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW_ANY)
        guard fd >= 0 else { throw LibraryError("File unavailable or symbolic link disallowed.") }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var before = stat()
        guard fstat(fd, &before) == 0, before.st_mode & S_IFMT == S_IFREG,
              before.st_size > 0, before.st_size <= maxBytes else {
            throw LibraryError("Expected a nonempty regular file of at most \(maxBytes) bytes.")
        }
        let bytes = try handle.read(upToCount: Int(before.st_size) + 1) ?? Data()
        var after = stat()
        guard fstat(fd, &after) == 0, before.st_size == bytes.count, after.st_size == before.st_size,
              before.st_mtimespec.tv_sec == after.st_mtimespec.tv_sec,
              before.st_mtimespec.tv_nsec == after.st_mtimespec.tv_nsec else {
            throw LibraryError("File changed during import. Wait for the next scan.")
        }
        data = bytes
        modified = Date(timeIntervalSince1970: Double(before.st_mtimespec.tv_sec)
                        + Double(before.st_mtimespec.tv_nsec) / 1e9)
    }
}

enum ProjectFiles {
    static let excluded: Set<String> = [
        "node_modules", "vendor", "target", "deriveddata", "library", "build", "worktrees",
        "dist", "cache", "__pycache__", "pods", "venv", "packages", "carthage"
    ]
    static let romExtensions = ["gb", "gbc"]
    static let imageExtensions = ["png", "jpg", "jpeg", "gif", "webp"]
    static let documentExtensions = ["md", "txt"]

    static func resolve(_ path: String, in project: URL, extensions: [String]) throws -> URL {
        let components = path.components(separatedBy: "/")
        guard path.utf8.count <= 512, !path.contains("\\"), !path.contains(":"),
              !path.contains("~"), path.rangeOfCharacter(from: .controlCharacters) == nil,
              components.allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") }) else {
            throw LibraryError("Use a relative, non-hidden path inside the project.")
        }
        let url = project.appendingPathComponent(path, isDirectory: false)
        guard extensions.contains(url.pathExtension.lowercased()) else {
            throw LibraryError("Unexpected file type for \(path).")
        }
        var target = project
        for part in components {
            target.appendPathComponent(part, isDirectory: false)
            if isLink(target) { throw LibraryError("Symbolic links are not permitted in \(path).") }
        }
        return url
    }

    static func isLink(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0 && info.st_mode & S_IFMT == S_IFLNK
    }

    static func isDirectory(_ url: URL) -> Bool {
        let fd = open(url.noFollowPath, O_RDONLY | O_CLOEXEC | O_DIRECTORY | O_NOFOLLOW_ANY)
        guard fd >= 0 else { return false }
        close(fd)
        return true
    }

    static func children(_ url: URL) -> [URL] {
        guard isDirectory(url) else { return [] }
        let entries = (try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        return entries.sorted { $0.path < $1.path }
    }
}
