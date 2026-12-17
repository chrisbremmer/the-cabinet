import Foundation
import XCTest
@testable import CabinetCore

final class LibraryTests: XCTestCase {
    private var scratch: URL!
    private var projects: URL { scratch.appendingPathComponent("Projects") }
    private var game: URL { projects.appendingPathComponent("Moon") }
    private var manifest: URL { game.appendingPathComponent("cabinet.json") }
    private var dist: URL { game.appendingPathComponent("dist") }
    private var binary: URL { dist.appendingPathComponent("moon.gbc") }
    private var vault: URL { scratch.appendingPathComponent("Private") }
    private let files = FileManager.default

    override func setUpWithError() throws {
        scratch = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try files.createDirectory(at: dist, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try files.removeItem(at: scratch)
    }

    private func writeManifest(_ fields: [String: Any] = [:]) throws {
        var object: [String: Any] = ["schemaVersion": 1, "id": "moon", "title": "Moon", "platform": "gbc"]
        object.merge(fields) { _, rhs in rhs }
        try JSONSerialization.data(withJSONObject: object).write(to: manifest, options: .atomic)
    }

    /// Synthetic, zero-filled cartridge with just the mandatory header and checksums.
    private func cartridge(_ marker: UInt8 = 0) throws -> Data {
        var bytes = Data(repeating: 0, count: 32768)
        let logo = try XCTUnwrap(Data(base64Encoded: "zu1mZswNAAsDcwCDAAwADQAIER+IiQAO3Mxu5t3d2Zm7u2djbg7szN3cmZ+7uTM+"))
        bytes.replaceSubrange(0x104..<0x134, with: logo)
        bytes[0x143] = 0xc0
        bytes[0x150] = marker
        bytes[0x14d] = bytes[0x134...0x14c].reduce(0) { $0 &- $1 &- 1 }
        let sum = bytes.reduce(UInt16(0)) { $0 &+ UInt16($1) }
        bytes[0x14e] = UInt8(truncatingIfNeeded: sum >> 8)
        bytes[0x14f] = UInt8(truncatingIfNeeded: sum)
        return bytes
    }

    func testHeaderAndContentValidationIncludingSlices() throws {
        let data = try cartridge()
        let rom = try ROM.inspect(data)
        XCTAssertEqual(rom.mapper, "ROM")
        XCTAssertEqual(rom.size, 32768)
        XCTAssertEqual(rom.platform, "gbc")
        XCTAssertEqual(try ROM.inspect((Data([0]) + data).dropFirst()).sha256, rom.sha256)
        for index in [0x104, 0x134, 0x148, 0x14e, 0x14f, 0x150, data.count - 1] {
            var bad = data
            bad[index] ^= 1
            XCTAssertThrowsError(try ROM.inspect(bad))
        }
        XCTAssertThrowsError(try ROM.inspect(data.dropLast()))
        XCTAssertThrowsError(try ROM.inspect(Data()))
    }

    func testStrictAssetsAndUntrustedInput() throws {
        try writeManifest(["rom": "dist/moon.gbc", "cover": "art/cover.png", "extensions": ["org.example": 1]])
        XCTAssertEqual(try ManifestValidator.validate(manifest), "moon")
        XCTAssertThrowsError(try ManifestValidator.validate(game, strict: true))
        for fields: [String: Any] in [
            ["schemaVersion": 2], ["buildScript": "anything"], ["id": "../escape"],
            ["title": "   "], ["status": "ready"], ["platform": "other"],
            ["rom": "dist/.secret.gbc"], ["rom": "dist/../secret.gbc"], ["rom": "/private/tmp/a.gbc"],
            ["rom": "C:\\temp\\x.gbc"], ["rom": "file:///etc/shadow"], ["rom": "foo.gbc\u{0}.gb"],
            ["repository": "https://github.com@attacker.example/x/y"], ["cover": "cover.app"],
            ["builds": [["rom": "foo.gbc", "commit": "bogus"]]],
            ["builds": [["rom": "foo.gbc", "channel": "unknown"]]],
            ["builds": [["rom": "foo.gbc"], ["rom": "foo.gbc"]]],
            ["builds": [["rom": "foo.gbc"]], "rom": "foo.gbc"]
        ] {
            try writeManifest(fields)
            XCTAssertThrowsError(try ManifestValidator.validate(manifest), "\(fields)")
        }
    }

    func testRejectsParentAndFinalSymlinksIncludingLegacyFallback() async throws {
        let external = scratch.appendingPathComponent("private.gbc")
        try cartridge().write(to: external)
        try files.createSymbolicLink(at: binary, withDestinationURL: external)
        try writeManifest(["rom": "dist/moon.gbc"])
        XCTAssertThrowsError(try ManifestValidator.validate(game))
        try files.removeItem(at: manifest)
        let store = LibraryStore(root: vault)
        let legacy = try await store.scan(roots: [projects])
        XCTAssertTrue(legacy.games.isEmpty)
        XCTAssertFalse(legacy.issues.isEmpty)
        try files.createSymbolicLink(at: game.appendingPathComponent("elsewhere"), withDestinationURL: scratch)
        try writeManifest(["rom": "elsewhere/private.gbc"])
        XCTAssertThrowsError(try ManifestValidator.validate(game))
    }

    func testDiscoveryRebuildsMissingFilesAndOfflineHistory() async throws {
        let store = LibraryStore(root: vault)
        try writeManifest()
        let startup = try await store.scan(roots: [projects])
        XCTAssertEqual(startup.games.first?.status, "development")
        XCTAssertEqual(startup.games.first?.builds.count, 0)
        let good = try cartridge()
        try good.write(to: binary, options: .atomic)
        let initial = try await store.scan(roots: [projects, game])
        let first = try XCTUnwrap(initial.games.first?.builds.first)
        XCTAssertEqual(first.sha256, good.digest)
        XCTAssertNotEqual(first.rom, binary)
        try good.prefix(200).write(to: binary)
        let interrupted = try await store.scan(roots: [projects])
        XCTAssertFalse(interrupted.issues.isEmpty)
        XCTAssertEqual(interrupted.games.first?.builds, [first])
        try cartridge(1).write(to: binary, options: .atomic)
        let updated = try await store.scan(roots: [projects])
        XCTAssertEqual(updated.games.first?.builds.count, 2)
        XCTAssertEqual(updated.games.first?.builds.last, first)
        try writeManifest(["title": "Moon Post"])
        let moved = projects.appendingPathComponent("Other")
        try files.moveItem(at: game, to: moved)
        let renamed = try await store.scan(roots: [projects])
        XCTAssertEqual(renamed.games.count, 1)
        XCTAssertEqual(renamed.games.first?.title, "Moon Post")
        XCTAssertEqual(renamed.games.first?.project?.lastPathComponent, "Other")
        try files.removeItem(at: moved)
        let offline = try await LibraryStore(root: vault).scan(roots: [projects])
        XCTAssertEqual(offline.games.first?.available, false)
        XCTAssertEqual(offline.games.first?.builds.count, 2)
        XCTAssertEqual(try Data(contentsOf: first.rom), good)
        try Data([1]).write(to: first.rom)
        let damaged = try await LibraryStore(root: vault).scan(roots: [projects])
        XCTAssertFalse(damaged.issues.isEmpty)
        XCTAssertEqual(damaged.games.first?.builds.count, 1)
    }

    func testPinProvenanceAndCompatibilityNeverFollowAChangedBuild() async throws {
        let good = try cartridge()
        let current: [String: Any] = [
            "rom": "dist/moon.gbc", "version": "1.0", "channel": "stable", "sha256": good.digest,
            "commit": "abcdef1", "tests": "Emulator check", "saveCompatibility": "v2"
        ]
        try writeManifest(["status": "released", "saveCompatibility": "v1", "builds": [current]])
        try good.write(to: binary)
        _ = try ManifestValidator.validate(game, strict: true)
        let store = LibraryStore(root: vault)
        let original = try await store.scan(roots: [projects])
        XCTAssertEqual(original.games.first?.builds.first?.saveCompatibility, "v2")
        try cartridge(2).write(to: binary, options: .atomic)
        XCTAssertThrowsError(try ManifestValidator.validate(manifest))
        let rebuilt = try await store.scan(roots: [projects])
        let builds = try XCTUnwrap(rebuilt.games.first?.builds)
        XCTAssertEqual(builds.map(\.channel), ["development", "stable"])
        XCTAssertNil(builds[0].saveCompatibility)
        XCTAssertNil(builds[0].tests)
        XCTAssertNil(builds[0].commit)
        XCTAssertEqual(builds[1].sha256, good.digest)
        XCTAssertFalse(rebuilt.issues.isEmpty)
    }

    func testManualImportsDeduplicateAndPersistWithoutSource() async throws {
        let store = LibraryStore(root: vault)
        let good = try cartridge()
        try good.write(to: binary)
        let initial = try await store.importROM(binary)
        let id = try XCTUnwrap(initial.games.first?.id)
        let duplicate = try await store.importROM(binary)
        XCTAssertEqual(duplicate.games.count, 1)
        XCTAssertEqual(duplicate.games.first?.builds.count, 1)
        try cartridge(1).write(to: binary)
        do {
            _ = try await store.importROM(binary, gameID: id, expectedSHA256: good.digest)
            XCTFail("A mismatched download was accepted")
        } catch {}
        _ = try await store.importROM(binary, gameID: id, version: "0.7", channel: "prerelease")
        try files.removeItem(at: game)
        let archived = try await LibraryStore(root: vault).scan(roots: [])
        XCTAssertEqual(archived.games.count, 1)
        XCTAssertEqual(archived.games.first?.builds.map(\.channel), ["prerelease", "manual"])
    }

    func testDuplicateWorktreesIgnoredAndCorruptManifestRecoverable() async throws {
        try writeManifest()
        try cartridge().write(to: binary)
        try files.copyItem(at: game, to: projects.appendingPathComponent("Moon2"))
        for name in ["node_modules", "build", "target", ".hidden", "Linked"] {
            let folder = projects.appendingPathComponent(name)
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data("invalid".utf8).write(to: folder.appendingPathComponent("cabinet.json"))
            if name == "Linked" { try Data().write(to: folder.appendingPathComponent(".git")) }
        }
        let store = LibraryStore(root: vault)
        let initial = try await store.scan(roots: [projects])
        XCTAssertEqual(initial.games.count, 1)
        XCTAssertEqual(initial.issues.count, 1)
        try files.removeItem(at: projects.appendingPathComponent("Moon2"))
        try Data("{".utf8).write(to: manifest)
        let malformed = try await store.scan(roots: [projects])
        XCTAssertEqual(malformed.games.first?.builds.count, 1)
        XCTAssertEqual(malformed.games.first?.available, false)
        XCTAssertEqual(malformed.issues.count, 1)
    }

    func testIndexMigrationAndRefusalToClobberUnknownData() async throws {
        try writeManifest()
        let original = try await LibraryStore(root: vault).scan(roots: [projects])
        let url = vault.appendingPathComponent("library.json")
        try JSONEncoder().encode(original.games).write(to: url)
        let migrated = try await LibraryStore(root: vault).scan(roots: [])
        XCTAssertEqual(migrated.games.first?.id, "moon")
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        XCTAssertEqual(object?["schemaVersion"] as? Int, 1)
        for bytes in [Data("{".utf8), Data(#"{"schemaVersion":20,"games":[]}"#.utf8)] {
            try bytes.write(to: url)
            do {
                _ = try await LibraryStore(root: vault).scan(roots: [projects])
                XCTFail("Should have refused to overwrite an unknown index")
            } catch {}
            XCTAssertEqual(try Data(contentsOf: url), bytes)
        }
    }

    func testSimultaneousPublicationAndScansNeverRetainPartialROMs() async throws {
        try writeManifest()
        let store = LibraryStore(root: vault)
        let roots = [projects]
        let target = binary
        let good = try (0...2).map { try cartridge(UInt8($0)) }
        let allowed = Set(good.map(\.digest))
        try await withThrowingTaskGroup(of: Void.self) { tasks in
            tasks.addTask {
                for data in good {
                    try data.prefix(100).write(to: target, options: .atomic)
                    try data.write(to: target, options: .atomic)
                }
            }
            for _ in 0..<8 {
                tasks.addTask {
                    let snapshot = try await store.scan(roots: roots)
                    for build in snapshot.games.flatMap(\.builds) {
                        XCTAssertTrue(allowed.contains(build.sha256))
                        XCTAssertEqual(try ROM.inspect(build.rom).sha256, build.sha256)
                    }
                }
            }
            try await tasks.waitForAll()
        }
        let final = try await store.scan(roots: roots)
        XCTAssertEqual(final.games.first?.builds.first?.sha256, good.last?.digest)
    }

    func testMediaValidationAndCachedDocuments() async throws {
        let file = game.appendingPathComponent("cover.png")
        let doc = game.appendingPathComponent("README.md")
        try writeManifest(["cover": "cover.png", "documents": ["README.md"]])
        try Data([1,2,3]).write(to: file)
        try Data("Guide".utf8).write(to: doc)
        XCTAssertThrowsError(try ManifestValidator.validate(game, strict: true))
        let store = LibraryStore(root: vault)
        let first = try await store.scan(roots: [projects])
        XCTAssertNil(first.games.first?.cover)
        let cached = try XCTUnwrap(first.games.first?.documents.first)
        XCTAssertNotEqual(cached, doc)
        try Data("New guide".utf8).write(to: doc)
        let second = try await store.scan(roots: [projects])
        XCTAssertNotEqual(cached, second.games.first?.documents.first)
        XCTAssertEqual(try String(contentsOf: cached, encoding: .utf8), "Guide")
    }

    func testWatcherRespectsExplicitNestedShelfWithoutExposingPrivateBuilds() {
        let parent = projects.path
        let hidden = parent + "/studio/.local"
        let shelf = hidden + "/winners"
        for roots in [[parent, shelf], [shelf, parent]] {
            let observer = LibraryWatcher.Observer(roots) {}
            XCTAssertTrue(observer.affectsLibrary(shelf + "/one/cabinet.json", flags: 0))
            XCTAssertTrue(observer.affectsLibrary(shelf + "/one/dist/play.gbc", flags: 0))
            XCTAssertTrue(observer.affectsLibrary(shelf + "/one/TESTING.md", flags: 0))
            XCTAssertFalse(observer.affectsLibrary(shelf + "/one/.cache/game.gbc", flags: 0))
            XCTAssertFalse(observer.affectsLibrary(hidden + "/winners-old/game.gbc", flags: 0))
            XCTAssertFalse(observer.affectsLibrary(hidden + "/work/cabinet.json", flags: 0))
        }
    }

    func testWatcherSignalsNewManifest() async throws {
        let changed = expectation(description: "Directory change")
        changed.assertForOverFulfill = false
        let watcher = LibraryWatcher(roots: [projects]) { changed.fulfill() }
        defer { withExtendedLifetime(watcher) {} }
        try writeManifest()
        await fulfillment(of: [changed], timeout: 14)
    }
}

extension LibraryTests {
    func testCouncilPublishRechecksEvidenceAndProtectsCurrentResults() async throws {
        try writeManifest(["rom": "dist/moon.gbc"])
        try cartridge().write(to: binary)
        let snapshot = try await LibraryStore(root: vault).scan(roots: [game])
        let build = try XCTUnwrap(snapshot.games.first?.builds.first)
        let hash = build.sha256
        let report = scratch.appendingPathComponent("batch.json")
        let path = scratch.appendingPathComponent(hash + ".trace.json")
        let trace: [String: Any] = [
            "gameID": "moon", "sha256": hash, "emulator": "Test double", "frames": 20,
            "captures": [["frame": 1, "rgb": hash], ["frame": 20, "rgb": hash]],
            "inputs": [[1,""], [19,"a"]]
        ]
        let evidence = try JSONSerialization.data(withJSONObject: trace)
        try evidence.write(to: path)
        func batch(_ names: [String] = ["Feel", "Depth", "Replay"], outcome: String = "finished",
                   digest: String? = nil, score: Int = 7, duplicate: Bool = false) throws {
            let votes = names.map { ["judge": $0, "reason": "A test reason for \($0).", "score": score] as [String: Any] }
            let review: [String: Any] = [
                "gameID": "moon", "sha256": hash, "traceSHA256": digest ?? evidence.digest, "outcome": outcome,
                "summary": "Fixture", "coverage": "Synthetic test", "votes": votes
            ]
            try JSONSerialization.data(withJSONObject: ["schemaVersion": 1, "reviews": duplicate ? [review, review] : [review]])
                .write(to: report)
        }
        func publish() throws { try CouncilReport.publish(report, root: vault) }
        try batch([], outcome: "partial")
        try publish()
        XCTAssertTrue(try XCTUnwrap(CouncilReport.load(root: vault).first).votes.isEmpty)
        try batch()
        try publish()
        try publish()
        XCTAssertEqual(try CouncilReport.load(root: vault).map(\.score), [7])
        try batch(["Feel","Feel","Depth"])
        XCTAssertThrowsError(try publish())
        try batch(outcome: "partial")
        XCTAssertThrowsError(try publish())
        try batch([], outcome: "partial")
        XCTAssertThrowsError(try publish())
        try batch(score: 11)
        XCTAssertThrowsError(try publish())
        try batch(duplicate: true)
        XCTAssertThrowsError(try publish())
        try batch(score: 9)
        try Data("bad trace".utf8).write(to: path)
        XCTAssertThrowsError(try publish())
        var bad = trace
        bad["inputs"] = [[20, "rewind"]]
        let altered = try JSONSerialization.data(withJSONObject: bad)
        try altered.write(to: path)
        try batch(digest: altered.digest)
        XCTAssertThrowsError(try publish())
        try batch(score: 9)
        try evidence.write(to: path)
        let prefs = vault.appendingPathComponent("preferences.json")
        try Data(#"{"hidden":["moon"],"pinned":{}}"#.utf8).write(to: prefs)
        XCTAssertTrue(try CouncilReport.candidates(root: vault).isEmpty)
        XCTAssertThrowsError(try publish())
        try Data(#"{"hidden":[],"pinned":{"moon":"missing"}}"#.utf8).write(to: prefs)
        XCTAssertThrowsError(try publish())
        try files.removeItem(at: prefs)
        try cartridge(1).write(to: build.rom)
        XCTAssertThrowsError(try publish())
        XCTAssertEqual(try CouncilReport.load(root: vault).map(\.score), [7])
        let redirect = scratch.appendingPathComponent("redirect")
        try files.createSymbolicLink(at: redirect, withDestinationURL: report)
        XCTAssertThrowsError(try CouncilReport.read(redirect))
    }
}
