import Darwin
import Foundation
import ImageIO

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
/// any component, wait on a FIFO or map mutable file pages.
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

    static func asset(_ url: URL, document: Bool) throws -> LocalFile {
        let file = try LocalFile(url, maxBytes: document ? 2 << 20 : 16 << 20)
        if document {
            guard !file.data.contains(0), String(data: file.data, encoding: .utf8) != nil else {
                throw LibraryError("Expected a UTF-8 text document.")
            }
        } else {
            guard let image = CGImageSourceCreateWithData(file.data as CFData, nil),
                  let type = CGImageSourceGetType(image) as String?,
                  ["public.png", "public.jpeg", "com.compuserve.gif", "org.webmproject.webp"].contains(type),
                  let properties = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? Int,
                  let height = properties[kCGImagePropertyPixelHeight] as? Int,
                  (1...8192).contains(width), (1...8192).contains(height),
                  width * height <= 32_000_000 else {
                throw LibraryError("Use a PNG, JPEG, GIF or WebP image up to 8192 pixels per side and 32 megapixels.")
            }
        }
        return file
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
