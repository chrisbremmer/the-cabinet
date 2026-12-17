import CabinetCore
import Foundation
import Player
import XCTest

final class StarterOnboardingTests: XCTestCase {
    private enum StarterError: Error { case failed(String, Int32) }

    func testNewGamePublishesToWatcherAndPlaysOfflineAfterRelaunch() async throws {
        let files = FileManager.default
        let checkout = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        guard files.fileExists(atPath: checkout.appendingPathComponent(".git").path) else {
            throw XCTSkip("The game starter requires a committed Cabinet checkout.")
        }
        let validator = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
            .appendingPathComponent("cabinet-validate")
        let root = files.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let projects = root.appendingPathComponent("Projects")
        let project = projects.appendingPathComponent("Orbit Game")
        let storage = root.appendingPathComponent("Library")
        try files.createDirectory(at: projects, withIntermediateDirectories: true)

        // Only the checked-in starter and its own fresh publisher copy run here.
        // No scripts are selected by the scanner, manifest, or user environment.
        func run(_ script: URL, _ arguments: String...) throws {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            process.arguments = ["-B", "-s", script.path] + arguments
            process.currentDirectoryURL = root
            process.environment = ["HOME": root.path, "TMPDIR": root.path, "PATH": "/usr/bin:/bin",
                                   "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null",
                                   "CABINET_VALIDATOR": validator.path]
            process.standardOutput = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else {
                throw StarterError.failed(script.lastPathComponent, process.terminationStatus)
            }
        }

        let store = LibraryStore(root: storage)
        let created = expectation(description: "Starter appears in development before its first build")
        let published = expectation(description: "Publisher supplies a verified version and test record")
        let missing = expectation(description: "Watcher observes the project going offline")
        for event in [created, published, missing] { event.assertForOverFulfill = false }
        let watcher = LibraryWatcher(roots: [projects]) {
            Task {
                guard let game = try? await store.scan(roots: [projects]).games.first,
                      game.id == "orbit", game.title == "Orbit", game.status == "development" else { return }
                if !game.available { missing.fulfill() }
                else if game.builds.isEmpty { created.fulfill() }
                else if game.builds.first?.tests == "Header checks passed" { published.fulfill() }
            }
        }
        defer { withExtendedLifetime(watcher) {} }
        try run(checkout.appendingPathComponent("scripts/new-game"), "orbit", "Orbit", project.path)
        await fulfillment(of: [created], timeout: 13)

        let candidate = project.appendingPathComponent("build/candidate.gbc")
        try files.createDirectory(at: candidate.deletingLastPathComponent(), withIntermediateDirectories: true)
        try syntheticROM(color: true).write(to: candidate)
        let digest = try ROM.inspect(candidate).sha256
        try run(project.appendingPathComponent("tools/publish.py"), candidate.path,
                "--version", "0.1.0", "--tests", "Header checks passed", "--sha256", digest)
        await fulfillment(of: [published], timeout: 13)

        try files.moveItem(at: project, to: root.appendingPathComponent("Disconnected"))
        await fulfillment(of: [missing], timeout: 13)
        let reopened = try await LibraryStore(root: storage).scan(roots: [projects])
        XCTAssertEqual(reopened.games.map(\.id), ["orbit"])
        let game = try XCTUnwrap(reopened.games.first)
        XCTAssertFalse(game.available)
        XCTAssertEqual(game.builds.map(\.sha256), [digest])
        let build = try XCTUnwrap(game.builds.first)
        XCTAssertEqual(build.channel, "development")
        XCTAssertEqual(build.version, "0.1.0")
        XCTAssertEqual(build.tests, "Header checks passed")
        XCTAssertEqual(build.rom.deletingLastPathComponent().path, storage.appendingPathComponent("ROMs").path)
        let player = try PlayerCore(rom: build.rom, sha256: digest, saveRoot: storage.appendingPathComponent("Emulator"))
        XCTAssertEqual(try player.step().width, 160)
    }
}
