import XCTest
import CabinetCore
@testable import Cabinet

@MainActor
final class RankingTests: XCTestCase {
    func testPersonalRankingReordersSurvivesHiddenGamesAndMigratesPreferences() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let original = Library(root: root, usbEnabled: false)
        original.prefs.favorites = ["b"]
        let model = Library(root: root, usbEnabled: false)
        XCTAssertEqual(model.prefs.favorites, ["b"])
        XCTAssertNil(model.prefs.ranking)
        let a = Game(id: "a", title: "A"), b = Game(id: "b", title: "B"), c = Game(id: "c", title: "C")
        model.catalog.games = [a,b,c]
        model.open(.leaderboard)
        XCTAssertEqual(model.board.pending.count, 3)
        XCTAssertTrue(model.board.personal.isEmpty)
        for game in [a,b,c,a] { model.rank(game) }
        model.setReason(.flow, for: b, enabled: true)
        model.toggleHidden(b)
        model.moveRank(c, by: -1)
        XCTAssertEqual(model.board.personal.map(\.id), ["c","a"])
        XCTAssertFalse(model.board.pending.contains(b))
        model.toggleHidden(b)
        XCTAssertEqual(model.board.personal.map(\.id), ["c","b","a"])
        model.moveRank(a, by: Int.min)
        model.moveRank(c, by: Int.max)
        model.unrank(b)
        XCTAssertEqual(model.prefs.funReasons?["b"], ["One more try"])
        model.setReason(.choices, for: a, enabled: true)
        let reopened = Library(root: root, usbEnabled: false)
        reopened.catalog = model.catalog
        XCTAssertEqual(reopened.board.personal.map(\.id), ["a","c"])
        XCTAssertEqual(reopened.board.unranked.map(\.id), ["b"])
        XCTAssertEqual(reopened.prefs.funReasons?["a"], ["Tough choices"])
        XCTAssertEqual(reopened.prefs.favorites, ["b"])
        XCTAssertTrue(reopened.prefs.played.isEmpty)
    }

    func testRankingTiesSelectedBuildPartialAndCorruption() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let model = Library(root: root, usbEnabled: false)
        let url = root.appendingPathComponent("council.json")
        var reviews = [[String: Any]]()
        for (id, scores) in [("b",[8,7,6]),("c",[5,8,8]),("a",[7,7,7]),("d",[])] {
            var game = Game(id: id, title: id.uppercased())
            game.builds = [id, "e"].map { Build(rom: root, version: $0, channel: "manual",
                sha256: String(repeating: $0, count: 64), mapper: "ROM", date: Date(), size: 32768) }
            model.catalog.games.append(game)
            let votes = zip(["Depth","Feel","Replay"], scores).map { ["judge": $0, "score": $1, "reason": "Test"] as [String: Any] }
            reviews.append(["gameID": id, "sha256": game.builds[0].sha256, "traceSHA256": String(repeating: "f", count: 64),
                            "outcome": scores.isEmpty ? "partial" : "finished", "coverage": "Test", "summary": "Test", "votes": votes])
        }
        try JSONSerialization.data(withJSONObject: ["schemaVersion": 1, "reviews": reviews]).write(to: url)
        model.open(.leaderboard)
        XCTAssertEqual(model.board.council.map(\.id), ["c","a","b"])
        XCTAssertEqual(model.board.pending.map(\.id), ["d"])
        XCTAssertNotNil(model.board.partial["d"])
        let c = model.catalog.games[1]
        model.rank(c)
        model.choose(c.builds[1], c)
        XCTAssertEqual(model.board.council.map(\.id), ["a","b"])
        XCTAssertTrue(model.board.outdated.contains("c"))
        model.choose(c.builds[0], c)
        XCTAssertEqual(model.board.council.first?.id, "c")
        try Data("bad review".utf8).write(to: url)
        model.loadReviews()
        XCTAssertNotNil(model.boardError)
        XCTAssertEqual(model.board.personal.map(\.id), ["c"])
        XCTAssertTrue(model.board.council.isEmpty)
        XCTAssertNil(model.playing)
        XCTAssertNil(model.panel)
    }
}
