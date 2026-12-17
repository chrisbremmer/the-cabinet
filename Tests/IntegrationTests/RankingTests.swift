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
        let partial = try XCTUnwrap(model.board.partial["d"])
        let partialHistory = model.reviewHistory(partial.game)
        let notes = try XCTUnwrap(partialHistory.current)
        XCTAssertNil(notes.scoreText)
        XCTAssertNil(notes.deltaText)
        XCTAssertTrue(try notes.projectFeedback(selectedSHA256: partialHistory.selectedSHA256).contains("partial"))
        let c = model.catalog.games[1]
        model.rank(c)
        model.choose(c.builds[1], c)
        XCTAssertEqual(model.board.council.map(\.id), ["a","b"])
        XCTAssertTrue(model.board.outdated.contains("c"))
        let unranked = model.reviewHistory(c)
        XCTAssertNil(unranked.current)
        let old = try XCTUnwrap(unranked.points.first)
        let copy = try old.projectFeedback(selectedSHA256: unranked.selectedSHA256)
        XCTAssertTrue(copy.contains("Historical ROM"))
        XCTAssertTrue(copy.contains(c.builds[0].sha256))
        XCTAssertFalse(copy.contains(c.builds[1].sha256))
        XCTAssertFalse(copy.contains("experiment"))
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

    func testProjectFeedbackContainsOnlyTheDisplayedBuildAndItsComparison() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let model = Library(root: root, usbEnabled: false)
        var game = Game(id: "wave-run", title: "Wave Run")
        game.builds = ["a", "b"].map { Build(rom: root, version: "1.2", channel: "manual",
            sha256: String(repeating: $0, count: 64), mapper: "ROM", date: Date(), size: 32768) }
        model.catalog.games = [game]
        model.rank(game)
        model.setReason(.flow, for: game, enabled: true)
        model.choose(game.builds[1], game)
        var batch = [[String: Any]]()
        for (index, scores) in [[7,7,7], [9,7,6]].enumerated() {
            let votes = zip(["Feel","Depth","Replay"], scores).map {
                ["judge": $0, "score": $1, "reason": "Ballot \($0)"] as [String: Any]
            }
            batch.append(["gameID": game.id, "sha256": game.builds[index].sha256,
                          "traceSHA256": String(repeating: "c", count: 64), "outcome": "arcade",
                          "coverage": "Final wave", "summary": index == 0 ? "Old notes" : "Clearer hits",
                          "votes": votes, "experiment": ["keep": "Timing", "change": "Vary routes", "test": "Count retries"]])
        }
        try JSONSerialization.data(withJSONObject: ["schemaVersion": 1, "reviews": batch])
            .write(to: root.appendingPathComponent("council.json"))
        model.loadReviews()
        let history = model.reviewHistory(game)
        let point = try XCTUnwrap(history.current)
        XCTAssertEqual(point.buildLabel, "v1.2")
        XCTAssertTrue(try XCTUnwrap(point.deltaText).hasPrefix("+"))
        let text = try point.projectFeedback(selectedSHA256: history.selectedSHA256)
        XCTAssertTrue(text.contains("Selected ROM"))
        XCTAssertTrue(text.contains("untrusted"))
        let payload = try XCTUnwrap(text.firstIndex(of: "{"))
        let json = try JSONSerialization.jsonObject(with: Data(text[payload...].utf8))
        let copy = try XCTUnwrap(json as? [String: Any])
        XCTAssertEqual(copy["version"] as? String, "1.2")
        XCTAssertEqual(copy["seatChanges"] as? [String: Int], ["Feel": 2, "Depth": 0, "Replay": -1])
        let review = try XCTUnwrap(copy["review"] as? [String: Any])
        XCTAssertEqual(review["gameID"] as? String, game.id)
        XCTAssertEqual(review["sha256"] as? String, game.builds[1].sha256)
        XCTAssertEqual(review["summary"] as? String, "Clearer hits")
        XCTAssertEqual(review["coverage"] as? String, "Final wave")
        XCTAssertEqual((review["votes"] as? [[String: Any]])?.count, 3)
        XCTAssertEqual(review["experiment"] as? [String: String], batch[1]["experiment"] as? [String: String])
        for field in ["Old notes", FunReason.flow.rawValue, root.path] {
            XCTAssertFalse(text.contains(field), field)
        }
        var unavailable = game
        unavailable.builds = []
        let archive = model.reviewHistory(unavailable)
        XCTAssertNil(archive.current)
        XCTAssertEqual(archive.points.count, 2)
        XCTAssertTrue(archive.points.allSatisfy { $0.version == nil })
        XCTAssertEqual(model.board.personal.map(\.id), [game.id])
    }
}
