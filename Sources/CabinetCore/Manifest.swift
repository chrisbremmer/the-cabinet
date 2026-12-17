import Foundation

struct Artifact: Decodable {
    let rom: String
    var version: String?
    var channel: String?
    var commit: String?
    var tests: String?
    var sha256: String?
    var saveCompatibility: String?
}

struct Manifest: Decodable {
    let schemaVersion: Int
    let id: String
    let title: String
    let platform: String
    let status: String?
    let version: String?
    let genre: [String]?
    let tags: [String]?
    let description: String?
    let supportedHardware: [String]?
    let controls: [String]?
    let instructions: String?
    let repository: String?
    let saveCompatibility: String?
    let cover: String?
    let hero: String?
    let screenshots: [String]?
    let changelog: String?
    let documents: [String]?
    let rom: String?
    let builds: [Artifact]?

    var artifacts: [Artifact] {
        if let rom { return [Artifact(rom: rom, version: version, channel: status == "released" ? "stable" : "development")] }
        return builds ?? []
    }

    static func load(_ project: URL) throws -> (Manifest, Date) {
        let file = try LocalFile(project.appendingPathComponent("cabinet.json"), maxBytes: 256 << 10)
        let keys: Set<String> = [
            "schemaVersion", "id", "title", "platform", "status", "version", "genre", "tags",
            "description", "supportedHardware", "controls", "instructions", "repository", "saveCompatibility",
            "cover", "hero", "screenshots", "changelog", "documents", "rom", "builds", "extensions", "$schema"
        ]
        let buildKeys: Set<String> = ["rom", "version", "channel", "commit", "tests", "sha256", "saveCompatibility"]
        guard let object = try JSONSerialization.jsonObject(with: file.data) as? [String: Any],
              Set(object.keys).isSubset(of: keys), !object.values.contains(where: { $0 is NSNull }),
              object["extensions"] == nil || object["extensions"] is [String: Any],
              object["$schema"] == nil || object["$schema"] is String else {
            throw LibraryError("Invalid manifest keys or values. Place custom fields inside extensions.")
        }
        if let builds = object["builds"] as? [[String: Any]] {
            guard builds.allSatisfy({ Set($0.keys).isSubset(of: buildKeys) && !$0.values.contains(where: { $0 is NSNull }) }) else {
                throw LibraryError("Invalid build fields. Check the version 1 schema.")
            }
        }
        let manifest: Manifest
        do {
            manifest = try JSONDecoder().decode(Manifest.self, from: file.data)
        } catch let error as DecodingError {
            throw LibraryError("Check required fields and value types. \(error)")
        }
        try manifest.check(in: project)
        return (manifest, file.modified)
    }

    private func check(in project: URL) throws {
        guard schemaVersion == 1 else { throw LibraryError("Unsupported cabinet.json schema version \(schemaVersion).") }
        guard id.matches("^[a-z0-9]+(-[a-z0-9]+)*$"), id.count <= 80 else {
            throw LibraryError("Use a stable lowercase ID with letters, numbers and single hyphens.")
        }
        try title.checkText(120)
        guard ["gb", "gbc"].contains(platform),
              ["development", "released", "archived"].contains(status ?? "development") else {
            throw LibraryError("Invalid platform or development status.")
        }
        if let repository {
            guard repository.matches("^https://github[.]com/[A-Za-z0-9][A-Za-z0-9-]{0,38}/[A-Za-z0-9_][A-Za-z0-9._-]{0,99}$") else {
                throw LibraryError("Expected a plain HTTPS GitHub repository URL.")
            }
        }
        for list in [genre, tags, supportedHardware, controls] {
            guard (list?.count ?? 0) <= 32 else { throw LibraryError("Too many metadata entries.") }
            for item in list ?? [] { try item.checkText(300) }
        }
        try description?.checkText(2000, multiline: true)
        try instructions?.checkText(4000, multiline: true)
        try version?.checkText(80)
        try saveCompatibility?.checkText(80)
        guard (documents?.count ?? 0) <= 32, (screenshots?.count ?? 0) <= 64,
              artifacts.count <= 64, rom == nil || builds == nil else {
            throw LibraryError("Use either rom or builds. Limit to 32 documents, 64 screenshots and 64 builds.")
        }
        for name in ([cover, hero].compactMap { $0 } + (screenshots ?? [])) {
            _ = try ProjectFiles.resolve(name, in: project, extensions: ProjectFiles.imageExtensions)
        }
        for name in ([changelog].compactMap { $0 } + (documents ?? [])) {
            _ = try ProjectFiles.resolve(name, in: project, extensions: ProjectFiles.documentExtensions)
        }
        var paths: Set<String> = []
        for build in artifacts {
            _ = try ProjectFiles.resolve(build.rom, in: project, extensions: ProjectFiles.romExtensions)
            guard paths.insert(build.rom.lowercased()).inserted,
                  ["stable", "development", "prerelease"].contains(build.channel ?? "development"),
                  build.sha256?.matches("^[a-fA-F0-9]{64}$") != false,
                  build.commit?.matches("^[a-fA-F0-9]{7,40}$") != false else {
                throw LibraryError("Duplicate ROM path or invalid build channel, commit or SHA-256.")
            }
            try build.version?.checkText(80)
            try build.tests?.checkText(500)
            try build.saveCompatibility?.checkText(80)
        }
    }
}

extension String {
    func matches(_ pattern: String) -> Bool {
        guard let range = range(of: pattern, options: .regularExpression) else { return false }
        return range == startIndex..<endIndex
    }

    func checkText(_ length: Int, multiline: Bool = false) throws {
        var forbidden = CharacterSet.controlCharacters
        if multiline { forbidden.remove(charactersIn: "\r\n") }
        guard !trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              unicodeScalars.count <= length, rangeOfCharacter(from: forbidden) == nil else {
            throw LibraryError("Text must be nonempty, printable and at most \(length) characters.")
        }
    }
}

public enum ManifestValidator {
    /// The validator and runtime share the same decoder, path policy and ROM checks.
    @discardableResult
    public static func validate(_ url: URL, strict: Bool = false) throws -> String {
        let location = url.standardizedFileURL
        let folder = location.lastPathComponent == "cabinet.json" ? location.deletingLastPathComponent() : location
        let project = folder.resolvingSymlinksInPath()
        let (manifest, _) = try Manifest.load(project)
        let paths = [manifest.cover, manifest.hero, manifest.changelog].compactMap { $0 }
            + (manifest.screenshots ?? []) + (manifest.documents ?? [])
        for path in paths {
            let source = project.appendingPathComponent(path)
            if strict || FileManager.default.fileExists(atPath: source.path) {
                let document = ProjectFiles.documentExtensions.contains(source.pathExtension.lowercased())
                _ = try LocalFile(source, maxBytes: document ? 2 << 20 : 16 << 20)
            }
        }
        for artifact in manifest.artifacts {
            let source = project.appendingPathComponent(artifact.rom)
            if strict || FileManager.default.fileExists(atPath: source.path) {
                let rom = try ROM.inspect(source)
                if let expected = artifact.sha256, expected.lowercased() != rom.sha256 {
                    throw LibraryError("SHA-256 differs from \(artifact.rom).")
                }
            }
        }
        return manifest.id
    }
}
