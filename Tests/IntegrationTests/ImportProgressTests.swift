import CabinetCore
import Foundation
import XCTest
@testable import Cabinet
@testable import Player

@MainActor
final class ImportProgressTests: XCTestCase {
    private let files = FileManager.default

    // A synthetic CGB cartridge that increments the first byte of battery RAM once per boot.
    private func cartridge(_ tag: UInt8) throws -> Data {
        var bytes = Data(count: 32768)
        bytes[0x100..<0x103] = Data([0xc3, 0x50, 0x01])
        bytes[0x104..<0x134] = try XCTUnwrap(Data(base64Encoded: "zu1mZswNAAsDcwCDAAwADQAIER+IiQAO3Mxu5t3d2Zm7u2djbg7szN3cmZ+7uTM+"))
        bytes[0x143] = 0xc0
        bytes[0x147] = 0x1b
        bytes[0x149] = 2
        bytes[0x14c] = tag
        bytes[0x14d] = bytes[0x134...0x14c].reduce(0) { $0 &- $1 &- 1 }
        bytes[0x150..<0x15b] = Data([0x3e, 0x0a, 0xea, 0, 0, 0x21, 0, 0xa0, 0x34, 0x18, 0xfe])
        let sum = bytes.reduce(UInt16(0)) { $0 &+ UInt16($1) }
        bytes[0x14e] = UInt8(truncatingIfNeeded: sum >> 8)
        bytes[0x14f] = UInt8(truncatingIfNeeded: sum)
        return bytes
    }

    func testBatteryProgressSurvivesPromotionAndOfflineRelaunch() async throws {
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let storage = root.appendingPathComponent("Library")
        let model = Library(root: storage, usbEnabled: false)
        let loose = root.appendingPathComponent("demo.gbc")
        try cartridge(1).write(to: loose)
        let first = try await model.store.importROM(loose)
        let imported = try XCTUnwrap(model.selection(try XCTUnwrap(first.games.first)))
        let hash = imported.build.sha256
        XCTAssertEqual(imported.game.id, "imported-" + hash)
        let original = model.saveRoot(imported)
        let player = try PlayerCore(rom: imported.build.rom, sha256: hash, saveRoot: original)
        _ = try player.step()
        try player.flush()
        XCTAssertEqual(try player.snapshot().first, 1)

        let project = root.appendingPathComponent("Demo")
        let dist = project.appendingPathComponent("dist")
        try files.createDirectory(at: dist, withIntermediateDirectories: true)
        try files.moveItem(at: loose, to: dist.appendingPathComponent("first.gbc"))
        try cartridge(2).write(to: dist.appendingPathComponent("second.gbc"))
        let manifest = #"{"schemaVersion":1,"id":"demo","title":"Demo","platform":"gbc","rom":"dist/first.gbc"}"#
        try Data(manifest.utf8).write(to: project.appendingPathComponent("cabinet.json"))
        let merged = try await model.store.scan(roots: [project])
        XCTAssertEqual(merged.games.map(\.id), ["demo"])
        try files.removeItem(at: project)

        let reopened = Library(root: storage, usbEnabled: false)
        let offline = try await reopened.store.scan(roots: [])
        let game = try XCTUnwrap(offline.games.first)
        let selected = try XCTUnwrap(reopened.selection(game))
        XCTAssertEqual(selected.build.sha256, hash)
        reopened.choose(try XCTUnwrap(game.builds.last), game)
        let alternate = try XCTUnwrap(reopened.selection(game))
        XCTAssertNotEqual(alternate.build.sha256, hash)
        let named = storage.appendingPathComponent("Player/demo", isDirectory: true)
        let namedHistory = named.appendingPathComponent(hash)
        try files.createDirectory(at: namedHistory, withIntermediateDirectories: true)
        XCTAssertEqual(reopened.saveRoot(alternate), named)
        XCTAssertEqual(reopened.saveRoot(selected), original)
        let resumed = try PlayerCore(rom: selected.build.rom, sha256: hash, saveRoot: reopened.saveRoot(selected))
        XCTAssertEqual(try resumed.snapshot().first, 1)
        try Data([0]).write(to: namedHistory.appendingPathComponent("damaged.sav"))
        XCTAssertEqual(reopened.saveRoot(selected), named)
        XCTAssertThrowsError(try PlayerCore(rom: selected.build.rom, sha256: hash, saveRoot: reopened.saveRoot(selected)))
        XCTAssertEqual(try files.contentsOfDirectory(atPath: player.saveDirectory.path).count, 1)
    }

    func testCapturesMergeByDigestAndExcludeRedirects() throws {
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let model = Library(root: root, usbEnabled: false)
        var game = Game(id: "demo", title: "Demo")
        let hash = String(repeating: "a", count: 64)
        let build = Build(rom: root, version: "1", channel: "manual", sha256: hash,
                          mapper: "MBC5", date: Date(), size: 32768)
        game.builds = [build]
        let named = root.appendingPathComponent("Player/demo/Screenshots")
        let legacy = root.appendingPathComponent("Player/imported-" + hash)
        let captures = legacy.appendingPathComponent("Screenshots")
        for folder in [named, captures] {
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data([1]).write(to: folder.appendingPathComponent(hash + "-1.png"))
        }
        let older = captures.appendingPathComponent(hash + "-2.png")
        try Data([2]).write(to: older)
        try Data([3]).write(to: captures.appendingPathComponent("another-build.png"))
        try files.createSymbolicLink(at: captures.appendingPathComponent(hash + "-3.png"), withDestinationURL: older)
        let primary = named.appendingPathComponent(hash + "-1.png")
        XCTAssertEqual(model.captures(game).map(\.path), [older.path, primary.path])

        let outside = root.appendingPathComponent("Outside")
        try files.moveItem(at: captures, to: outside)
        try files.createSymbolicLink(at: captures, withDestinationURL: outside)
        try Data([0]).write(to: outside.appendingPathComponent("checkpoint.sav"))
        try files.createSymbolicLink(at: legacy.appendingPathComponent(hash), withDestinationURL: outside)
        XCTAssertEqual(model.captures(game).map(\.path), [primary.path])
        XCTAssertEqual(model.saveRoot(Selection(game: game, build: build)).lastPathComponent, "demo")
    }
}
