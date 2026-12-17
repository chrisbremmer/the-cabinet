import CabinetCore
import Foundation
import Player
import XCTest
@testable import Hardware

@MainActor
final class LibraryToCartridgeTests: XCTestCase {
    /// Filesystem, library, emulator, review and operation reconciliation are real.
    /// Only device I/O uses an in-process test double.
    func testWatchedProjectThroughEmulatorAndSimulatedWrite() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let projects = root.appendingPathComponent("Projects")
        let project = projects.appendingPathComponent("orbit")
        let storage = root.appendingPathComponent("Library")
        try files.createDirectory(at: projects, withIntermediateDirectories: true)
        let store = LibraryStore(root: storage)
        let discovered = expectation(description: "Watcher discovers game without a build")
        let playable = expectation(description: "Watcher discovers published ROM")
        discovered.assertForOverFulfill = false
        playable.assertForOverFulfill = false
        let watcher = LibraryWatcher(roots: [projects]) {
            Task {
                guard let game = try? await store.scan(roots: [projects]).games.first,
                      game.id == "orbit", game.status == "development" else { return }
                if game.builds.isEmpty { discovered.fulfill() } else { playable.fulfill() }
            }
        }
        defer { withExtendedLifetime(watcher) {} }
        try files.createDirectory(at: project.appendingPathComponent("dist"), withIntermediateDirectories: true)
        let metadata = #"{"schemaVersion":1,"id":"orbit","title":"Orbit","platform":"gb","rom":"dist/orbit.gb"}"#
        try Data(metadata.utf8).write(to: project.appendingPathComponent("cabinet.json"), options: .atomic)
        await fulfillment(of: [discovered], timeout: 13)
        let before = try await store.scan(roots: [projects])
        XCTAssertTrue(try XCTUnwrap(before.games.first).builds.isEmpty)

        let bytes = syntheticROM()
        let digest = try ROM.inspect(bytes).sha256
        try bytes.write(to: project.appendingPathComponent("dist/orbit.gb"), options: .atomic)
        await fulfillment(of: [playable], timeout: 13)
        let after = try await store.scan(roots: [projects])
        let game = try XCTUnwrap(after.games.first)
        let build = try XCTUnwrap(game.builds.first)
        XCTAssertEqual(build.sha256, digest)
        let emulator = try PlayerCore(rom: build.rom, sha256: build.sha256,
                                      saveRoot: storage.appendingPathComponent("Emulator"))
        XCTAssertEqual(try emulator.step().width, 160)
        XCTAssertEqual(emulator.sha256, digest)

        let fake = SimulatedPlugin()
        let device = Chromatic(vault: storage.appendingPathComponent("ROMs"), plugin: fake)
        await device.scan()
        let target = try XCTUnwrap(device.devices.last)
        let inspected = try await device.inspect(url: build.rom, digest: build.sha256)
        XCTAssertEqual(inspected.sha256, emulator.sha256)
        await device.write(inspected, title: game.title, target: target, authored: true, eraseAndWrite: true)
        let written = await fake.writtenHash
        XCTAssertEqual(written, emulator.sha256)
        XCTAssertTrue(device.lastWrite?.contains(game.title) == true)
        XCTAssertTrue(device.report?.contains("unverified") == true)
        XCTAssertFalse(device.pending)
    }

    // 32 KiB test cartridge with a two-byte spin loop, boot header and checksums.
    private func syntheticROM() -> Data {
        var bytes = Data(repeating: 0, count: 32768)
        bytes[0x100..<0x102] = Data([0x18, 0xfe])
        bytes[0x104..<0x134] = Data([
            0xce,0xed,0x66,0x66,0xcc,0x0d,0x00,0x0b,0x03,0x73,0x00,0x83,0x00,0x0c,0x00,0x0d,
            0x00,0x08,0x11,0x1f,0x88,0x89,0x00,0x0e,0xdc,0xcc,0x6e,0xe6,0xdd,0xdd,0xd9,0x99,
            0xbb,0xbb,0x67,0x63,0x6e,0x0e,0xec,0xcc,0xdd,0xdc,0x99,0x9f,0xbb,0xb9,0x33,0x3e
        ])
        bytes[0x134..<0x139] = Data("ORBIT".utf8)
        bytes[0x14d] = bytes[0x134...0x14c].reduce(0) { $0 &- $1 &- 1 }
        let sum = bytes.reduce(UInt16(0)) { $0 &+ UInt16($1) }
        bytes[0x14e] = UInt8(sum >> 8)
        bytes[0x14f] = UInt8(truncatingIfNeeded: sum)
        return bytes
    }
}
