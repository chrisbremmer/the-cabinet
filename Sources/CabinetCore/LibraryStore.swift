import Foundation

/// One writer owns both the index and immutable blobs. No project code or Git hooks run here.
public actor LibraryStore {
    private let root: URL
    private let files = FileManager.default
    private var catalog: [String: Game]?
    private var issues: [String] = []
    private var indexURL: URL { root.appendingPathComponent("library.json") }

    private struct Index: Codable {
        let schemaVersion: Int
        let games: [Game]
    }

    public init(root: URL) {
        self.root = root.standardizedFileURL.resolvingSymlinksInPath()
    }

    private func load() throws -> [String: Game] {
        if let catalog { return catalog }
        try files.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard files.fileExists(atPath: indexURL.path) else { return [:] }
        let data = try LocalFile(indexURL, maxBytes: 64 << 20).data
        let decoder = JSONDecoder()
        // Migrate unversioned array imports. Never downgrade a newer index.
        let records: [Game]
        if let array = try? decoder.decode([Game].self, from: data) {
            records = array
        } else {
            let index = try decoder.decode(Index.self, from: data)
            guard index.schemaVersion == 1 else {
                throw LibraryError("Unsupported library version. Open it with a compatible version of The Cabinet.")
            }
            records = index.games
        }
        var loaded: [String: Game] = [:]
        for game in records {
            guard loaded[game.id] == nil, game.id.matches("^[a-z0-9]+(-[a-z0-9]+)*$") else {
                throw LibraryError("The library contains invalid or duplicate game IDs.")
            }
            loaded[game.id] = game
        }
        return loaded
    }

    private func publish(_ entries: [String: Game]) throws -> LibrarySnapshot {
        let games = entries.values.sorted {
            let order = $0.title.localizedStandardCompare($1.title)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
        if entries != catalog {
            let data = try JSONEncoder().encode(Index(schemaVersion: 1, games: games))
            guard data.count <= 64 << 20 else { throw LibraryError("Library index exceeds the 64 MiB limit.") }
            try data.write(to: indexURL, options: .atomic)
            catalog = entries
        }
        return LibrarySnapshot(games: games, issues: issues)
    }

    private func store(_ data: Data, digest: String, filename: String) throws -> URL {
        let folder = ProjectFiles.romExtensions.contains((filename as NSString).pathExtension)
            ? root.appendingPathComponent("ROMs", isDirectory: true)
            : root.appendingPathComponent("Artifacts", isDirectory: true).appendingPathComponent(digest, isDirectory: true)
        let target = folder.appendingPathComponent(filename, isDirectory: false)
        if let current = try? LocalFile(target, maxBytes: data.count), current.data == data {
            return target
        }
        try files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard ProjectFiles.isDirectory(folder) else { throw LibraryError("Invalid artifact directory.") }
        try data.write(to: target, options: .atomic)
        guard try LocalFile(target, maxBytes: data.count).data.digest == digest else {
            throw LibraryError("The library copy failed verification.")
        }
        return target
    }

    private func ingest(_ source: URL, artifact: Artifact, version: String? = nil,
                        save: String? = nil, allowDevelopment: Bool = false) throws -> (Build, String) {
        let file = try LocalFile(source, maxBytes: 8 << 20)
        let rom = try ROM.inspect(file.data)
        let mismatched = artifact.sha256.map { $0.lowercased() != rom.sha256 } ?? false
        if mismatched {
            guard allowDevelopment else { throw LibraryError("The ROM differs from its declared SHA-256.") }
            issues.append("\(source.lastPathComponent) differs from its declared SHA-256. Indexed separately as development.")
        }
        let stored = try store(file.data, digest: rom.sha256, filename: "\(rom.sha256).\(rom.platform)")
        let build = Build(rom: stored, source: source,
                          version: mismatched ? "Dev " + rom.sha256.prefix(8) : artifact.version ?? version ?? source.deletingPathExtension().lastPathComponent,
                          channel: mismatched ? "development" : artifact.channel ?? "development", sha256: rom.sha256,
                          mapper: rom.mapper, date: file.modified, size: rom.size,
                          commit: mismatched ? nil : artifact.commit, tests: mismatched ? nil : artifact.tests,
                          saveCompatibility: mismatched ? nil : artifact.saveCompatibility ?? save)
        return (build, rom.platform)
    }

    private func archiveAsset(_ path: String, in project: URL, document: Bool = false,
                              updated: inout Date) -> URL? {
        do {
            let file = try ProjectFiles.resolve(path, in: project, extensions: document
                ? ProjectFiles.documentExtensions : ProjectFiles.imageExtensions)
            let asset = try ProjectFiles.asset(file, document: document)
            updated = max(updated, asset.modified)
            return try store(asset.data, digest: asset.data.digest, filename: file.lastPathComponent)
        } catch {
            issues.append("\(project.lastPathComponent)/\(path) — \(error.localizedDescription)")
            return nil
        }
    }

    /// Review cached builds before offering offline play. A replaced or missing copy
    /// cannot be silently substituted for a previously selected checksum.
    private func existingBuilds(_ builds: [Build], excluding known: Set<String>) -> [Build] {
        builds.filter { build in
            guard !known.contains(build.sha256) else { return false }
            guard build.sha256.matches("^[a-f0-9]{64}$"),
                  build.rom.deletingLastPathComponent().path == root
                    .appendingPathComponent("ROMs").path,
                  build.rom.deletingPathExtension().lastPathComponent == build.sha256,
                  (try? ROM.inspect(build.rom).sha256) == build.sha256 else {
                issues.append("Library copy unavailable or changed — \(build.version). Reimport the ROM.")
                return false
            }
            return true
        }
    }

    private func candidates(in roots: [URL]) -> [URL] {
        var seen: Set<String> = []
        var result: [URL] = []
        for root in roots where root.isFileURL {
            let folder = root.standardizedFileURL.resolvingSymlinksInPath()
            guard ProjectFiles.isDirectory(folder) else {
                issues.append("Folder unavailable — \(root.lastPathComponent)")
                continue
            }
            let entries = [folder] + ProjectFiles.children(folder)
            for url in entries where seen.insert(url.path).inserted {
                guard !ProjectFiles.excluded.contains(url.lastPathComponent.lowercased()),
                      ProjectFiles.isDirectory(url) else { continue }
                // A .git file represents a linked worktree or submodule. Never traverse its metadata.
                let git = url.appendingPathComponent(".git")
                if files.fileExists(atPath: git.path), !ProjectFiles.isDirectory(git) { continue }
                if files.fileExists(atPath: url.appendingPathComponent("cabinet.json").path)
                    || !roms(in: url.appendingPathComponent("dist")).isEmpty {
                    result.append(url)
                }
            }
        }
        return result
    }

    private func roms(in folder: URL) -> [URL] {
        ProjectFiles.children(folder).filter { ProjectFiles.romExtensions.contains($0.pathExtension.lowercased()) }
    }

    private func discover(_ project: URL) throws -> Game? {
        let hasManifest = files.fileExists(atPath: project.appendingPathComponent("cabinet.json").path)
        var metadata: Manifest?
        var updated = Date.distantPast
        if hasManifest { (metadata, updated) = try Manifest.load(project) }

        let name = project.lastPathComponent
        let slug = name.lowercased().replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let id = metadata?.id ?? (slug.isEmpty ? "project-" + Data(name.utf8).digest.prefix(12) : slug)
        let fallbackTitle = name.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ").capitalized
        var game = Game(id: id, title: metadata?.title ?? fallbackTitle, updated: updated)
        game.project = project
        game.available = true
        if let m = metadata {
            game.platform = m.platform
            game.status = m.status ?? "development"
            game.description = m.description ?? ""
            game.genre = m.genre ?? []
            game.tags = m.tags ?? []
            game.controls = m.controls ?? []
            game.instructions = m.instructions
            game.repository = m.repository
            game.version = m.version
            game.supportedHardware = m.supportedHardware ?? []
            if let path = m.cover { game.cover = archiveAsset(path, in: project, updated: &updated) }
            if let path = m.hero { game.hero = archiveAsset(path, in: project, updated: &updated) }
            if let path = m.changelog { game.changelog = archiveAsset(path, in: project, document: true, updated: &updated) }
            game.screenshots = (m.screenshots ?? []).compactMap { archiveAsset($0, in: project, updated: &updated) }
            game.documents = (m.documents ?? []).compactMap { archiveAsset($0, in: project, document: true, updated: &updated) }
        }
        var seen: Set<String> = []
        let declared = metadata?.artifacts ?? []
        let declaredPaths = Set(declared.map { $0.rom.lowercased() })
        for artifact in declared {
            let source = try ProjectFiles.resolve(artifact.rom, in: project, extensions: ProjectFiles.romExtensions)
            if !files.fileExists(atPath: source.path) { continue }
            do {
                let (build, _) = try ingest(source, artifact: artifact, version: metadata?.version, save: metadata?.saveCompatibility, allowDevelopment: artifact.rom.hasPrefix("dist/"))
                if seen.insert(build.sha256).inserted { game.builds.append(build) }
            } catch {
                issues.append("\(name)/\(artifact.rom) — \(error.localizedDescription)")
            }
        }
        // Keep ordinary release artifacts separate from historical GB Studio milestones.
        // A declared digest failure must never fall back to an unpinned read of that path.
        var folders = ["dist"]
        if ProjectFiles.isDirectory(project.appendingPathComponent("game")),
           files.fileExists(atPath: project.appendingPathComponent("game/project.gbsproj").path) {
            folders.append("game/build")
        }
        for folder in folders {
            var extras: [Build] = []
            for source in roms(in: project.appendingPathComponent(folder)).prefix(128) {
                let path = folder + "/" + source.lastPathComponent
                guard !declaredPaths.contains(path.lowercased()) else { continue }
                let stem = source.deletingPathExtension().lastPathComponent
                if folder == "game/build" && !stem.matches("^.*-(?:m|v)[0-9][0-9a-z.-]*$") { continue }
                let label = stem.hasPrefix(id + "-") ? String(stem.dropFirst(id.count + 1)) : nil
                do {
                    let (build, platform) = try ingest(source, artifact: Artifact(rom: path, version: label))
                    if seen.insert(build.sha256).inserted {
                        extras.append(build)
                        if metadata == nil { game.platform = platform }
                    }
                } catch {
                    issues.append("\(name)/\(path) — \(error.localizedDescription)")
                }
            }
            game.builds += extras.sorted { $0.date > $1.date }
        }
        guard metadata != nil || !game.builds.isEmpty else { return nil }
        game.updated = max(updated, game.builds.map(\.date).max() ?? .distantPast)
        return game
    }

    public func scan(roots: [URL]) throws -> LibrarySnapshot {
        issues = []
        let previous = try load()
        var next = previous
        var scanned: Set<String> = []
        var hashes: [String: String] = [:]
        let active = Set(previous.values.compactMap { $0.project?.path })
        let projects = candidates(in: roots).sorted { active.contains($0.path) && !active.contains($1.path) }
        for url in projects {
            do {
                guard var game = try discover(url) else { continue }
                if scanned.contains(game.id) {
                    issues.append("Duplicate game ID \(game.id). Skipped \(url.lastPathComponent).")
                    continue
                }
                if let match = game.builds.first.flatMap({ hashes[$0.sha256] }), match != game.id {
                    issues.append("\(game.title) already indexed as \(match).")
                    continue
                }
                let current = Set(game.builds.map(\.sha256))
                if let old = previous[game.id] {
                    game.builds += existingBuilds(old.builds, excluding: current)
                    game.updated = max(game.updated, old.updated)
                }
                // Promote a previously imported loose copy to its named project.
                for old in previous.values where old.project == nil && old.id != game.id &&
                    !old.builds.isEmpty && old.builds.allSatisfy({ current.contains($0.sha256) }) {
                    next[old.id] = nil
                }
                for hash in current { hashes[hash] = game.id }
                scanned.insert(game.id)
                next[game.id] = game
            } catch {
                issues.append("\(url.lastPathComponent) — \(error.localizedDescription)")
            }
        }
        for (key, var old) in next where !scanned.contains(key) {
            old.available = false
            old.builds = existingBuilds(old.builds, excluding: [])
            next[key] = old
        }
        return try publish(next)
    }

    @discardableResult
    public func importROM(_ url: URL, gameID: String? = nil, version: String? = nil,
                          channel: String = "manual", expectedSHA256: String? = nil) throws -> LibrarySnapshot {
        var next = try load()
        if let gameID, next[gameID] == nil { throw LibraryError("Choose an existing game before adding a version.") }
        try version?.checkText(80)
        try channel.checkText(40)
        let path = url.deletingLastPathComponent().resolvingSymlinksInPath().appendingPathComponent(url.lastPathComponent)
        let metadata = Artifact(rom: url.lastPathComponent, version: version, channel: channel, sha256: expectedSHA256)
        let (build, platform) = try ingest(path, artifact: metadata)
        if let match = next.values.first(where: { $0.builds.contains(where: { $0.sha256 == build.sha256 }) }) {
            if let gameID, match.id != gameID { throw LibraryError("Already in the library as \(match.title).") }
            return try publish(next)
        }
        let id = gameID ?? "imported-\(build.sha256)"
        let title = url.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "-", with: " ")
        var game = next[id] ?? Game(id: id, title: title, platform: platform, updated: build.date)
        game.builds.insert(build, at: 0)
        game.updated = max(game.updated, build.date)
        next[id] = game
        return try publish(next)
    }
}
