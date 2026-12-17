import Foundation

public struct LibrarySnapshot: Sendable {
    public var games: [Game]
    public var issues: [String]

    public init(games: [Game] = [], issues: [String] = []) {
        self.games = games
        self.issues = issues
    }
}

public struct Game: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public var title: String
    public var platform: String
    public var status = "development"
    public var description = ""
    public var genre: [String] = []
    public var tags: [String] = []
    public var controls: [String] = []
    public var supportedHardware: [String] = []
    public var instructions: String?
    public var repository: String?
    public var version: String?
    public var project: URL?
    public var cover: URL?
    public var hero: URL?
    public var changelog: URL?
    public var screenshots: [URL] = []
    public var documents: [URL] = []
    public var builds: [Build] = []
    public var updated: Date
    /// Whether a project was present at the last scan. Manual imports have no project.
    public var available = false

    public init(id: String, title: String, platform: String = "gbc", updated: Date = Date()) {
        self.id = id
        self.title = title
        self.platform = platform
        self.updated = updated
    }
}

public struct Build: Identifiable, Codable, Hashable, Sendable {
    public var id: String { sha256 }
    /// Immutable library copy used by both the player and the flash review.
    public let rom: URL
    /// Original location, for navigation only. May have been rebuilt or removed.
    public var source: URL?
    public let version: String
    public let channel: String
    public let sha256: String
    public let mapper: String
    public let date: Date
    public let size: Int
    public let commit: String?
    public let tests: String?
    public let saveCompatibility: String?

    public init(rom: URL, source: URL? = nil, version: String, channel: String,
                sha256: String, mapper: String, date: Date, size: Int, commit: String? = nil,
                tests: String? = nil, saveCompatibility: String? = nil) {
        self.rom = rom
        self.source = source
        self.version = version
        self.channel = channel
        self.sha256 = sha256
        self.mapper = mapper
        self.date = date
        self.size = size
        self.commit = commit
        self.tests = tests
        self.saveCompatibility = saveCompatibility
    }
}

struct LibraryError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
