import XCTest
import SwiftUI
import CabinetCore
@testable import Cabinet

@MainActor
final class LibraryUITests: XCTestCase {
    func testBrowsingAndDurablePlayerPreferences() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = Library(root: root, usbEnabled: false)
        let folder = root.appendingPathComponent("Games/Alpha")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(#"{"schemaVersion":1,"title":"Alpha","platform":"gb","id":"alpha","genre":["Racing"]}"#.utf8)
            .write(to: folder.appendingPathComponent("cabinet.json"))
        model.prefs.roots = [folder]
        model.refresh()
        for _ in 0..<100 where !model.ready { try await Task.sleep(for: .milliseconds(25)) }
        let game = try XCTUnwrap(model.visible.first)
        model.query = "rAcIng"
        XCTAssertEqual(model.visible.count, 1)
        model.playableOnly = true
        XCTAssertTrue(model.visible.isEmpty)
        model.toggleFavorite(game)
        model.open(.favorites)
        XCTAssertEqual(model.visible.map(\.title), ["Alpha"])
        model.prefs.collections["Top"] = [game.id]
        model.toggleHidden(game)
        XCTAssertTrue(model.visible.isEmpty)
        model.open(.hidden)
        XCTAssertEqual(model.visible.count, 1)
        model.play(game)
        model.flash(game)
        XCTAssertNil(model.playing)
        XCTAssertNil(model.panel)
        let next = Library(root: root, usbEnabled: false)
        XCTAssertEqual(next.prefs.hidden, [game.id])
        XCTAssertEqual(next.prefs.favorites, [game.id])
        XCTAssertEqual(next.prefs.collections["Top"], [game.id])
    }

    func testSelectionIsBoundToReviewedDigest() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = Library(root: root, usbEnabled: false)
        var game = Game(id: "sample", title: "Sample")
        game.builds = ["a","b"].map { Build(rom: root, version: $0, channel: "manual",
            sha256: String(repeating: $0, count: 64), mapper: "ROM", date: Date(), size: 32768) }
        model.choose(game.builds[1], game)
        model.play(game)
        model.flash(game)
        model.choose(game.builds[0], game)
        guard case .usb(let frozen) = model.panel else { return XCTFail("Missing review") }
        XCTAssertEqual(frozen?.build.sha256, model.playing?.build.sha256)
        XCTAssertEqual(frozen?.build.version, "b")
        model.selected = [:]
        model.prefs.pinned[game.id] = "missing"
        XCTAssertNil(model.selection(game))
    }

    func testReleaseAssetRequiresSizeAndPublishedDigest() {
        var asset = Release.Asset(id: 2, name: "demo.gbc", size: 32768, digest: nil)
        XCTAssertFalse(asset.eligible)
        asset.digest = "sha256:" + String(repeating: "a", count: 64)
        XCTAssertTrue(asset.eligible)
        asset.name = "installer.pkg"
        XCTAssertFalse(asset.eligible)
    }

    func testUSBDisabledLaunch() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = Library(root: root, usbEnabled: false)
        model.prefs.roots = []
        model.start()
        for _ in 0..<100 where !model.ready { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertTrue(model.ready)
        XCTAssertFalse(model.usb.inFlight)
        XCTAssertEqual(model.usb.statusLabel, "USB disabled")
    }

    func testPublicReleaseImport() async throws {
        guard let path = ProcessInfo.processInfo.environment["CABINET_RELEASE_PROJECT"] else {
            throw XCTSkip("Provide a trusted public project with a previous GitHub ROM release")
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = Library(root: root, usbEnabled: false)
        model.catalog = try await model.store.scan(roots: [URL(fileURLWithPath: path)])
        let game = try XCTUnwrap(model.visible.first)
        let repo = try XCTUnwrap(game.repository)
        XCTAssertFalse(model.enabled(game))
        model.check(game)
        func settle() async throws {
            for _ in 0..<600 where !model.checking.isEmpty { try await Task.sleep(for: .milliseconds(75)) }
            XCTAssertNil(model.releaseError[repo])
            XCTAssertTrue(model.checking.isEmpty)
        }
        try await settle()
        let older = try XCTUnwrap(model.releases[repo]?.last)
        let asset = try XCTUnwrap(older.assets.first(where: \.eligible))
        model.download(asset, of: older, game: game)
        try await settle()
        let item = try XCTUnwrap(model.visible.first.flatMap(model.selection))
        XCTAssertEqual(item.build.sha256, asset.hash)
        XCTAssertEqual(try ROM.inspect(item.build.rom).sha256, asset.hash)
        XCTAssertNil(model.panel)
        XCTAssertNil(model.playing)
    }

    /// Optional opt-in visual run. No hardware monitor, project mutations or production preferences.
    func testRenderLocalLibrary() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["CABINET_VISUAL_ROOT"], let output = env["CABINET_CAPTURE_DIR"] else {
            throw XCTSkip("Provide a game folder and private capture directory to inspect native UI.")
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        _ = NSApplication.shared
        let model = Library(root: root, usbEnabled: false)
        if let covers = env["CABINET_COVERS"] {
            try FileManager.default.copyItem(at: URL(fileURLWithPath: covers), to: root.appendingPathComponent("Covers"))
        }
        model.catalog = try await model.store.scan(roots: [URL(fileURLWithPath: path)])
        model.ready = true
        let game = try XCTUnwrap(model.visible.first)
        let view = NSHostingView(rootView: CabinetWindow().environment(model))
        let window = NSWindow(contentRect: .init(x: 0,y: 0,width: 1220,height: 790),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        window.appearance = NSAppearance(named: .darkAqua)
        func capture(_ name: String, _ w: Int = 1220, _ h: Int = 790) async throws {
            window.setContentSize(NSSize(width: w, height: h))
            view.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(750))
            view.layoutSubtreeIfNeeded()
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try data.write(to: URL(fileURLWithPath: output).appendingPathComponent(name+".png"))
        }
        try await capture("library")
        model.detail = game.id
        try await capture("detail")
        try await capture("compact-detail", 940, 650)
        model.detail = nil
        model.prefs.list = true
        try await capture("list", 940, 650)
        if let reviews = env["CABINET_VISUAL_COUNCIL"] {
            try FileManager.default.copyItem(at: URL(fileURLWithPath: reviews), to: root.appendingPathComponent("council.json"))
        }
        model.open(.leaderboard)
        XCTAssertNil(model.boardError)
        try await capture("leaderboard")
        for candidate in model.catalog.games.prefix(3) { model.rank(candidate) }
        model.moveRank(game, by: 1)
        model.setReason(.choices, for: game, enabled: true)
        try await capture("compact-leaderboard", 940, 650)
        window.orderOut(nil)
    }
}
