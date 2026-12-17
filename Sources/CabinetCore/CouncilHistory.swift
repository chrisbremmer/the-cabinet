import Foundation

public struct CouncilPoint: Encodable, Sendable {
    public let review: CouncilReview
    public let version: String?
    public let score: Double?
    public let previousSHA256: String?
    public let delta: Double?
    public let seatChanges: [String: Int]

    fileprivate init(review: CouncilReview, version: String?, previous: CouncilReview?) {
        self.review = review
        self.version = version
        score = review.outcome == "partial" ? nil : review.score
        guard let previous, score != nil else {
            previousSHA256 = nil
            delta = nil
            seatChanges = [:]
            return
        }
        previousSHA256 = previous.sha256
        let prior = Dictionary(uniqueKeysWithValues: previous.votes.map { ($0.judge, $0.score) })
        let changes = review.votes.compactMap { vote in
            prior[vote.judge].map { (vote.judge, vote.score - $0) }
        }
        seatChanges = Dictionary(uniqueKeysWithValues: changes)
        // Difference of the exact totals, before any display rounding.
        delta = Double(seatChanges.values.reduce(0, +)) / 3
    }
}

/// A single game's private history in review order, independent of ranking,
/// version labels, filesystem timestamps and the player's build pin.
public struct CouncilHistory: Encodable, Sendable {
    public let gameID: String
    public let selectedSHA256: String
    public let selectedVersion: String?
    public let points: [CouncilPoint]
    public var current: CouncilPoint? { points.first { $0.review.sha256 == selectedSHA256 } }
    public let status: String

    public init(game: Game, selectedSHA256: String, reviews: [CouncilReview]) {
        gameID = game.id
        self.selectedSHA256 = selectedSHA256
        var versions = [String: String]()
        for build in game.builds { versions[build.sha256] = build.version }
        selectedVersion = versions[selectedSHA256]
        var previous: CouncilReview?
        var selected: String?
        var timeline = [CouncilPoint]()
        for review in reviews where review.gameID == game.id {
            timeline.append(CouncilPoint(review: review, version: versions[review.sha256], previous: previous))
            if review.outcome != "partial" { previous = review }
            if review.sha256 == selectedSHA256 { selected = review.outcome }
        }
        points = timeline
        status = selected ?? "pending"
    }
}
