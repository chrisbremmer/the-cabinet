import CryptoKit
import Foundation
import ImageIO
import XCTest
@testable import Player

final class PlayerTests: XCTestCase {
    private var root: URL!
    private var rom: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        rom = root.appendingPathComponent("demo.gbc")
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    // Original self-contained program. Jump to 0x150, enable MBC5 RAM,
    // increment byte 0 once, then spin. No commercial ROM or boot data.
    private func demo(mapper: UInt8 = 0x1b, tag: UInt8 = 0) -> Data {
        var data = Data(count: 32 * 1024)
        data.replaceSubrange(0x100..<0x103, with: [0xc3, 0x50, 0x01])
        data[0x143] = 0xc0
        data[0x147] = mapper
        data[0x149] = 2
        data[0x14c] = tag
        data[0x14d] = data[0x134...0x14c].reduce(0 as UInt8) { $0 &- $1 &- 1 }
        data.replaceSubrange(0x150..<0x15b, with: [0x3e, 0x0a, 0xea, 0, 0, 0x21, 0, 0xa0, 0x34, 0x18, 0xfe])
        return data
    }

    private func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func load(_ data: Data) throws -> PlayerCore {
        try data.write(to: rom)
        return try PlayerCore(rom: rom, sha256: digest(data), saveRoot: root)
    }

    func testSelectedArtifactAndFrameTiming() throws {
        let data = demo()
        let player = try load(data)
        XCTAssertEqual(player.sha256, digest(data))
        XCTAssertEqual(player.batteryBytes, 8192)
        XCTAssertThrowsError(try PlayerCore(rom: rom, sha256: digest(demo(tag: 1)), saveRoot: root))
        var samples = 0
        for i in 0..<60 {
            let frame = try player.step(buttons: UInt8(i))
            XCTAssertEqual(frame.width, 160)
            XCTAssertEqual(frame.height, 144)
            player.withAudio { samples += $0.count / 2 }
        }
        XCTAssertEqual(Double(samples), 60.0 * 70224 * 48000 / 4194304, accuracy: 2.0)
    }

    func testSaveVersionsAndIsolation() throws {
        let first = try load(demo())
        _ = try first.step()
        XCTAssertEqual(try first.snapshot()[0], 1)
        try first.flush()
        try first.flush()
        let second = try load(demo())
        XCTAssertEqual(try second.snapshot()[0], 1)
        _ = try second.step()
        try second.flush()
        XCTAssertEqual(try second.snapshot()[0], 2)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: second.saveDirectory.path).count, 2)
        let differentBuild = try load(demo(tag: 2))
        XCTAssertEqual(try differentBuild.snapshot()[0], 0)
        XCTAssertEqual(try load(demo()).snapshot()[0], 2)
    }

    func testCorruptSaveNeverReplaced() throws {
        let player = try load(demo())
        _ = try player.step()
        try player.flush()
        let url = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: player.saveDirectory, includingPropertiesForKeys: nil).first)
        var damaged = try Data(contentsOf: url)
        damaged[0] ^= 255
        try damaged.write(to: url)
        XCTAssertThrowsError(try load(demo()))
        XCTAssertEqual(try Data(contentsOf: url), damaged)
    }

    func testConcurrentSessionCannotReplaceProgress() throws {
        let a = try load(demo())
        let b = try load(demo())
        _ = try a.step()
        _ = try b.step()
        try a.flush()
        XCTAssertThrowsError(try b.flush())
    }

    func testRejectInvalidHeadersAndPaths() throws {
        XCTAssertThrowsError(try load(Data()))
        XCTAssertThrowsError(try load(demo().prefix(301)))
        XCTAssertThrowsError(try load(demo(mapper: 0xfc)))
        var damaged = demo()
        damaged[0x14d] ^= 0x80
        XCTAssertThrowsError(try load(damaged))
        let target = root.appendingPathComponent("copy.gbc")
        try demo().write(to: rom)
        try FileManager.default.createSymbolicLink(at: target, withDestinationURL: rom)
        XCTAssertThrowsError(try PlayerCore(rom: target, sha256: digest(demo()), saveRoot: root))
    }

    func testKeyboardDefaultsAndRemap() throws {
        let name = "PlayerTests-" + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { prefs.removePersistentDomain(forName: name) }
        var keys = Bindings(defaults: prefs)
        XCTAssertEqual(keys.name(.a), "Z")
        XCTAssertEqual(keys.name(.b), "X")
        XCTAssertEqual(keys.button(35), .select)
        XCTAssertEqual(keys.button(56), .select)
        keys.bind(.a, to: 7, defaults: prefs)
        XCTAssertEqual(keys.name(.b), "Z")
        XCTAssertEqual(Bindings(defaults: prefs).name(.a), "X")
        keys.bind(.a, to: 53, defaults: prefs) // Esc stays reserved.
        XCTAssertEqual(keys.name(.a), "X")
        keys.bind(.select, to: 28, defaults: prefs)
        XCTAssertNil(keys.button(35))
        XCTAssertNil(keys.button(56))
        keys.reset(defaults: prefs)
        XCTAssertEqual(Bindings(defaults: prefs).name(.a), "Z")
    }

    @MainActor func testSessionRestartAndNativeScreenshot() throws {
        let bytes = demo()
        try bytes.write(to: rom)
        let player = PlayerSession(rom: rom, sha256: digest(bytes), saveRoot: root)
        defer { player.disappear() }
        var starts = 0
        player.restart { starts += 1 }
        XCTAssertFalse(player.paused)
        player.showControls()
        XCTAssertTrue(player.paused)
        player.hideControls()
        XCTAssertFalse(player.paused)
        player.pause()
        player.takeScreenshot()
        let url = try XCTUnwrap(player.capture)
        let png = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(png, 0, nil))
        XCTAssertEqual(image.width, 160)
        XCTAssertEqual(image.height, 144)
        player.restart { starts += 1 }
        XCTAssertEqual(starts, 1)
        try demo(tag: 5).write(to: rom)
        player.restart { starts += 1 }
        XCTAssertNotNil(player.failure)
        XCTAssertEqual(starts, 1)
    }

    /// Opt in with local development ROMs. Their contents, names and paths
    /// aren't included in the test suite or printed during a successful run.
    func testLocalBuilds() throws {
        guard let paths = ProcessInfo.processInfo.environment["CABINET_TEST_ROMS"] else {
            throw XCTSkip("Set CABINET_TEST_ROMS to a colon-separated list of local ROM files")
        }
        for path in paths.split(separator: ":") {
            let url = URL(fileURLWithPath: String(path))
            let core = try PlayerCore(rom: url, sha256: digest(Data(contentsOf: url)), saveRoot: root)
            var variations = Set<SHA256.Digest>()
            for frame in 0..<300 {
                let image = try core.step(buttons: frame % 60 < 8 ? 8 : 0)
                if frame % 10 == 0, let data = image.dataProvider?.data {
                    variations.insert(SHA256.hash(data: data as Data))
                }
            }
            XCTAssertGreaterThan(variations.count, 1)
            try core.flush()
        }
    }
}
