import Darwin
import Foundation

public struct CouncilVote: Codable, Sendable {
    public let judge: String
    public let score: Int
    public let reason: String
    public let variantSHA256: String?
}

/// The producer proposes one experiment after the independent votes are in.
/// Suggestions are untrusted text. They never authorize a change to a project.
public struct CouncilExperiment: Codable, Sendable {
    public let keep: String
    public let change: String
    public let test: String
}

public struct CouncilReview: Codable, Sendable {
    public let gameID: String
    public let sha256: String
    public let traceSHA256: String
    public let outcome: String
    public let summary: String
    public let coverage: String
    public let votes: [CouncilVote]
    public let experiment: CouncilExperiment?

    public var score: Double { votes.isEmpty ? 0 : Double(votes.reduce(0) { $0 + $1.score }) / Double(votes.count) }
    public var median: Int { votes.isEmpty ? 0 : votes.map(\.score).sorted()[votes.count / 2] }

    fileprivate func validate() throws {
        guard gameID.utf8.count <= 80, gameID.matches("^[a-z0-9]+(-[a-z0-9]+)*$"),
              sha256.matches("^[0-9a-f]{64}$"), traceSHA256.matches("^[0-9a-f]{64}$"),
              ["finished", "arcade", "partial"].contains(outcome) else {
            throw LibraryError("Invalid review identity or coverage.")
        }
        try summary.checkText(480)
        try coverage.checkText(480)
        if let experiment {
            try experiment.keep.checkText(320)
            try experiment.change.checkText(320)
            try experiment.test.checkText(320)
        }
        if outcome == "partial" {
            guard votes.isEmpty else { throw LibraryError("Unfinished playtests cannot have scores.") }
        } else {
            guard votes.count == 3, Set(votes.map(\.judge)) == ["Feel", "Depth", "Replay"] else {
                throw LibraryError("The council needs one ballot from each of three different seats.")
            }
            for vote in votes {
                guard (1...10).contains(vote.score) else { throw LibraryError("Use scores from 1 to 10.") }
                try vote.reason.checkText(240)
                if let variant = vote.variantSHA256 {
                    guard variant.matches("^[0-9a-f]{64}$"), variant != traceSHA256 else {
                        throw LibraryError("Invalid changed-input trace identity.")
                    }
                }
            }
        }
    }
}

/// The app reads one atomic snapshot. The external council never writes library
/// preferences, device records, ROMs or the index.
public struct CouncilReport: Codable, Sendable {
    public let schemaVersion: Int
    public let reviews: [CouncilReview]

    private static let limit = 8 << 20
    private static let filename = "council.json"

    public static func read(_ url: URL) throws -> Self {
        let data = try LocalFile(url, maxBytes: limit).data
        let report = try JSONDecoder().decode(Self.self, from: data)
        guard report.schemaVersion == 1, report.reviews.count <= 4096 else {
            throw LibraryError("Unknown or oversized council report.")
        }
        var keys = Set<String>()
        for review in report.reviews {
            try review.validate()
            guard keys.insert(review.gameID + "/" + review.sha256).inserted else {
                throw LibraryError("Two reviews cover the same build.")
            }
        }
        return report
    }

    public static func load(root: URL) throws -> [CouncilReview] {
        let url = root.appendingPathComponent(filename)
        if !FileManager.default.fileExists(atPath: url.path), !ProjectFiles.isLink(url) { return [] }
        return try read(url).reviews
    }

    /// Check the evidence files and rehash the immutable vault copies before
    /// merging. A trace proves identity and input history, not a game's win rule.
    public static func publish(_ url: URL, root: URL) throws {
        let updates = try read(url).reviews
        guard !updates.isEmpty else { throw LibraryError("Empty review batch.") }
        let lock = root.appendingPathComponent(".council.lock")
        let fd = open(lock.path, O_WRONLY | O_CREAT | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK, 0o600)
        guard fd >= 0 else { throw LibraryError("Cannot open the council lock.") }
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw LibraryError("Another council is publishing.") }
        let games = try candidates(root: root)
        var combined = try load(root: root)
        for review in updates {
            guard let build = games.first(where: { $0.gameID == review.gameID && $0.sha256 == review.sha256 }) else {
                throw LibraryError("The game is hidden, missing or has changed builds. Refresh before publishing.")
            }
            let vault = root.appendingPathComponent("ROMs").appendingPathComponent(build.sha256 + "." + build.platform)
            guard try ROM.inspect(vault).sha256 == review.sha256 else { throw LibraryError("Vault digest changed.") }
            let path = url.deletingLastPathComponent().appendingPathComponent(review.sha256 + ".trace.json")
            let data = try LocalFile(path, maxBytes: 16 << 20).data
            guard data.digest == review.traceSHA256 else { throw LibraryError("Trace digest changed.") }
            try JSONDecoder().decode(Trace.self, from: data).check(review)
            if let i = combined.firstIndex(where: { $0.gameID == review.gameID && $0.sha256 == review.sha256 }) {
                guard review.outcome != "partial" || combined[i].outcome == "partial" else {
                    throw LibraryError("A partial run cannot replace a full review.")
                }
                // Order by first scored appearance. Reassessing identical bytes
                // should never look like progress on a different build.
                if combined[i].outcome == "partial" && review.outcome != "partial" {
                    combined.remove(at: i)
                    combined.append(review)
                } else {
                    combined[i] = review
                }
            } else {
                combined.append(review)
            }
        }
        let data = try JSONEncoder().encode(Self(schemaVersion: 1, reviews: combined))
        guard combined.count <= 4096, data.count <= limit else { throw LibraryError("Review archive is full.") }
        try data.write(to: root.appendingPathComponent(filename), options: .atomic)
    }

    public struct Candidate: Encodable {
        public let gameID, title, version, sha256, platform: String
    }

    public static func candidates(root: URL) throws -> [Candidate] {
        try targets(root: root).map(\.candidate)
    }

    /// Match the exact library folder. An ID supplied by a project is never
    /// sufficient to retrieve another project's private review.
    public static func feedback(project: URL, root: URL) throws -> CouncilHistory {
        let folder = project.standardizedFileURL
        let matches = try targets(root: root).filter {
            $0.game.available && $0.game.project?.standardizedFileURL.path == folder.path
        }
        guard ProjectFiles.isDirectory(folder), matches.count == 1, let target = matches.first else {
            throw LibraryError("Choose a visible, indexed game folder with a selected build.")
        }
        guard try Manifest.load(folder).0.id == target.game.id else {
            throw LibraryError("Project identity changed. Refresh the library.")
        }
        let build = target.candidate
        let vault = root.appendingPathComponent("ROMs").appendingPathComponent(build.sha256 + "." + build.platform)
        guard try ROM.inspect(vault).sha256 == build.sha256 else { throw LibraryError("Vault digest changed.") }
        return CouncilHistory(game: target.game, selectedSHA256: build.sha256, reviews: try load(root: root))
    }

    private static func targets(root: URL) throws -> [(game: Game, candidate: Candidate)] {
        struct Index: Decodable { let schemaVersion: Int; let games: [Game] }
        struct Preferences: Decodable { let hidden: Set<String>; let pinned: [String: String] }
        let decoder = JSONDecoder()
        let index = try decoder.decode(Index.self, from: LocalFile(root.appendingPathComponent("library.json"), maxBytes: 64 << 20).data)
        guard index.schemaVersion == 1 else { throw LibraryError("Unknown library format.") }
        let url = root.appendingPathComponent("preferences.json")
        let prefs = FileManager.default.fileExists(atPath: url.path) || ProjectFiles.isLink(url)
            ? try decoder.decode(Preferences.self, from: LocalFile(url, maxBytes: 4 << 20).data)
            : Preferences(hidden: [], pinned: [:])
        return index.games.compactMap { game in
            guard !prefs.hidden.contains(game.id),
                  let build = game.builds.first(where: { prefs.pinned[game.id] == nil || $0.sha256 == prefs.pinned[game.id] }),
                  ["gb", "gbc"].contains(build.rom.pathExtension), build.sha256.matches("^[0-9a-f]{64}$") else { return nil }
            return (game, Candidate(gameID: game.id, title: game.title, version: build.version,
                                    sha256: build.sha256, platform: build.rom.pathExtension))
        }
    }
}

private struct Trace: Decodable {
    struct Input: Decodable {
        let count: Int
        let buttons: String
        init(from decoder: Decoder) throws {
            var pair = try decoder.unkeyedContainer()
            count = try pair.decode(Int.self)
            buttons = try pair.decode(String.self)
            guard pair.isAtEnd else { throw LibraryError("Invalid button trace.") }
        }
    }
    struct Capture: Decodable { let frame: Int; let rgb: String }
    let gameID, sha256, emulator: String
    let frames: Int
    let captures: [Capture]
    let inputs: [Input]

    func check(_ review: CouncilReview) throws {
        guard gameID == review.gameID, sha256 == review.sha256, (1...1_000_000).contains(frames),
              (2...96).contains(captures.count), captures.last?.frame == frames else {
            throw LibraryError("Trace identity or frame count mismatch.")
        }
        try emulator.checkText(64)
        var previous = 0
        for capture in captures {
            guard capture.frame > previous, capture.rgb.matches("^[0-9a-f]{64}$") else {
                throw LibraryError("Invalid capture sequence.")
            }
            previous = capture.frame
        }
        let keys: Set<Substring> = ["a", "b", "start", "select", "up", "down", "left", "right"]
        var remaining = frames
        for input in inputs {
            guard input.count > 0, input.count <= remaining, input.buttons.utf8.count <= 48,
                  Set(input.buttons.split(separator: " ")).isSubset(of: keys) else {
                throw LibraryError("Invalid controller input.")
            }
            remaining -= input.count
        }
        guard remaining == 0, inputs.contains(where: { !$0.buttons.split(separator: " ").isEmpty }) else {
            throw LibraryError("Incomplete controller trace.")
        }
    }
}
