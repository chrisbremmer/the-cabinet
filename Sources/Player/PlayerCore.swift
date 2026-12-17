import CBinjGB
import CoreGraphics
import CryptoKit
import Foundation

enum PlayerFailure: LocalizedError {
    case damagedROM, changedROM, stopped, damagedSave, saveConflict

    var errorDescription: String? {
        switch self {
        case .damagedROM: return "This ROM is incomplete or uses an unsupported cartridge. Choose another build."
        case .changedROM: return "The ROM changed since it was selected. Refresh the library and try again."
        case .stopped: return "The emulator stopped on an invalid instruction or frame. Try a different build."
        case .damagedSave: return "The latest emulator save failed its integrity check. Move it aside to return to an earlier save."
        case .saveConflict: return "Another session saved progress for this build. Both sessions need separate save folders."
        }
    }
}

extension URL {
    // Normalize Darwin's system aliases only. Never resolve a user-created
    // link before opening a vault file or a save directory.
    fileprivate var playerPath: String {
        path.hasPrefix("/var/") || path.hasPrefix("/tmp/") ? "/private" + path : path
    }

    func preparePlayerFolder() throws {
        guard isFileURL else { throw PlayerFailure.damagedSave }
        try FileManager.default.createDirectory(at: self, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let fd = open(playerPath, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard fd >= 0 else { throw PlayerFailure.damagedSave }
        close(fd)
    }
}

private extension Data {
    var digest: String { SHA256.hash(data: self).map { String(format: "%02x", $0) }.joined() }

    // Read one bounded snapshot of a regular file. Never map a changing file
    // or follow a symlink substituted since discovery.
    static func snapshot(_ file: URL, limit: Int, failure: PlayerFailure) throws -> Data {
        guard file.isFileURL else { throw failure }
        let descriptor = open(file.playerPath, O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
        guard descriptor >= 0 else { throw failure }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var status = stat()
        guard fstat(descriptor, &status) == 0,
              status.st_mode & S_IFMT == S_IFREG, status.st_size > 0, status.st_size <= limit,
              let data = try handle.read(upToCount: limit + 1),
              data.count == Int(status.st_size) else { throw failure }
        return data
    }
}

/// Serialized by its caller. No state or files shared with a physical cartridge.
/// Tests call this same boundary to verify input and exact-build playback.
public final class PlayerCore {
    public let sha256: String
    public let saveDirectory: URL
    public var batteryBytes: Int { cab_battery_size(handle) }

    private let handle: OpaquePointer
    private var saved: Data?
    private var lastFile: URL?
    private let manager = FileManager.default

    public init(rom: URL, sha256: String, saveRoot: URL) throws {
        let bytes = try Data.snapshot(rom, limit: 8 << 20, failure: .damagedROM)
        let digest = bytes.digest
        guard digest == sha256.lowercased() else { throw PlayerFailure.changedROM }
        self.sha256 = digest
        saveDirectory = saveRoot.appendingPathComponent(digest, isDirectory: true)
        guard let gb = bytes.withUnsafeBytes({ cab_new($0.bindMemory(to: UInt8.self).baseAddress, bytes.count) })
        else { throw PlayerFailure.damagedROM }
        handle = gb
        guard batteryBytes > 0 else { return }
        try saveDirectory.preparePlayerFolder()
        lastFile = try latest()
        if let file = lastFile {
            // Restore only this exact ROM's latest known checkpoint. A broken
            // checkpoint blocks automatic replacement with a fresh blank save.
            let data = try Data.snapshot(file, limit: batteryBytes, failure: .damagedSave)
            guard file.deletingPathExtension().lastPathComponent.hasSuffix("-" + data.digest),
                  data.withUnsafeBytes({ cab_restore(gb, $0.bindMemory(to: UInt8.self).baseAddress, data.count) })
            else { throw PlayerFailure.damagedSave }
            saved = data
        } else {
            saved = try snapshot()
        }
    }

    deinit { cab_free(handle) }

    /// Button bits (low to high) are A, B, Select, Start, Right, Left, Up, Down.
    public func step(buttons: UInt8 = 0) throws -> CGImage {
        guard cab_frame(handle, buttons), let rgba = cab_rgba(handle),
              let provider = CGDataProvider(data: Data(bytes: rgba, count: 160 * 144 * 4) as CFData),
              let frame = CGImage(width: 160, height: 144, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: 640, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { throw PlayerFailure.stopped }
        return frame
    }

    func withAudio(_ consume: (UnsafeBufferPointer<UInt8>) -> Void) {
        var frames = 0
        guard let bytes = cab_audio(handle, &frames), frames > 0 else { return }
        consume(UnsafeBufferPointer(start: bytes, count: frames * 2))
    }

    func snapshot() throws -> Data {
        let n = batteryBytes
        var ram = Data(count: n)
        guard ram.withUnsafeMutableBytes({ cab_snapshot(handle, $0.bindMemory(to: UInt8.self).baseAddress, n) })
        else { throw PlayerFailure.damagedSave }
        return ram
    }

    private func latest() throws -> URL? {
        try manager.contentsOfDirectory(at: saveDirectory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
            .filter { $0.pathExtension == "sav" }
            .max { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Append an immutable version. A crash leaves the previous save intact.
    public func flush() throws {
        guard batteryBytes > 0 else { return }
        let ram = try snapshot()
        guard saved != ram else { return }
        let lock = open(saveDirectory.playerPath, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard lock >= 0 else { throw PlayerFailure.damagedSave }
        defer { close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw PlayerFailure.saveConflict }
        guard try latest() == lastFile else { throw PlayerFailure.saveConflict }
        let next: UInt64
        if let lastFile {
            guard let index = UInt64(lastFile.lastPathComponent.prefix(16)), index < 9_999_999_999_999_999
            else { throw PlayerFailure.damagedSave }
            next = index + 1
        } else {
            next = 1
        }
        let filename = String(format: "%016llu", next) + "-" + ram.digest + ".sav"
        let file = saveDirectory.appendingPathComponent(filename)
        let temp = saveDirectory.appendingPathComponent("." + UUID().uuidString)
        try ram.write(to: temp, options: .withoutOverwriting)
        defer { try? manager.removeItem(at: temp) }
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temp.path)
        // Hard-link publication is atomic and refuses to replace a file.
        try manager.linkItem(at: temp, to: file)
        lastFile = file
        saved = ram
    }
}
