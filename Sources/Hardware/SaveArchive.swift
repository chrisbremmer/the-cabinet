import Foundation
import CryptoKit

/// Exact-build archive of manual Cart Clinic exports. No cartridge access.
struct SaveArchive {
    struct Entry: Codable, Identifiable {
        let id: UUID
        let date: Date
        let title: String
        let romSHA256: String
        let saveSHA256: String
        let bytes: Data
    }

    let root: URL
    private static let limit = 1024 * 1024

    private func directory(_ digest: String) throws -> URL {
        guard digest.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil else {
            throw DeviceError("Select a validated build first.")
        }
        let folder = root.appendingPathComponent(digest)
        guard folder.resolvingSymlinksInPath().path == folder.path else {
            throw DeviceError("The archive path has been redirected.")
        }
        return folder
    }

    private func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func read(_ file: URL, limit: Int) throws -> Data {
        let facts = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard file.isFileURL, facts.isRegularFile == true, facts.isSymbolicLink == false,
              let count = facts.fileSize, (1...limit).contains(count) else {
            throw DeviceError("Choose a regular, nonempty local file within the archive limit.")
        }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        guard let data = try handle.read(upToCount: limit + 1), data.count == count else {
            throw DeviceError("The archive file changed while reading.")
        }
        return data
    }

    func store(_ url: URL, title: String, digest: String, ramBytes: Int?) throws {
        let folder = try directory(digest)
        guard url.pathExtension.lowercased() == "sav" else { throw DeviceError("Select a Cart Clinic .sav export.") }
        let data = try read(url, limit: Self.limit)
        if let ramBytes, ramBytes > 0, ramBytes != data.count {
            throw DeviceError("This file is \(data.count) bytes. The selected build declares \(ramBytes) bytes of RAM. Keep the original until you can confirm compatibility.")
        }
        let entry = Entry(id: UUID(), date: Date(), title: String(title.prefix(256)),
                          romSHA256: digest, saveSHA256: hash(data), bytes: data)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let file = folder.appendingPathComponent(entry.id.uuidString + ".json")
        guard !FileManager.default.fileExists(atPath: file.path) else { throw DeviceError("Archive name collision.") }
        try JSONEncoder().encode(entry).write(to: file, options: .atomic)
        _ = try load(entry.id, digest: digest)
    }

    private func load(_ id: UUID, digest: String) throws -> Entry {
        let file = try directory(digest).appendingPathComponent(id.uuidString + ".json")
        let data = try read(file, limit: Self.limit * 2)
        let entry = try JSONDecoder().decode(Entry.self, from: data)
        guard entry.id == id, entry.romSHA256 == digest, hash(entry.bytes) == entry.saveSHA256 else {
            throw DeviceError("Archive integrity check failed. Preserve the file and use another backup.")
        }
        return entry
    }

    func history(_ digest: String) throws -> (verified: [Entry], damaged: Int) {
        let directory = try directory(digest)
        guard FileManager.default.fileExists(atPath: directory.path) else { return ([], 0) }
        let names = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        let ids = names.filter { $0.pathExtension == "json" }.compactMap { UUID(uuidString: $0.deletingPathExtension().lastPathComponent) }
        let verified = ids.compactMap { try? load($0, digest: digest) }.sorted { $0.date > $1.date }
        return (verified, ids.count - verified.count)
    }

    func export(_ id: UUID, digest: String, to file: URL) throws {
        let entry = try load(id, digest: digest)
        try entry.bytes.write(to: file, options: .withoutOverwriting)
    }
}
