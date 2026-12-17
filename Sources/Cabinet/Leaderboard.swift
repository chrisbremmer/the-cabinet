import AppKit
import CabinetCore
import SwiftUI

struct Leaderboard: View {
    @Environment(Library.self) private var model
    @State private var query = ""
    @State private var guide = false
    @State private var hovered: String?
    @FocusState private var searching: Bool

    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.width < 860
            let margin: CGFloat = compact ? 20 : 32
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    PixelCup()
                    Text("Leaderboard").font(.display(compact ? 27 : 31)).tracking(-0.6)
                    Spacer()
                    HStack {
                        Image(systemName: "magnifyingglass")
                        TextField("Find a game", text: $query).textFieldStyle(.plain).focused($searching)
                            .foregroundStyle(Color.ink)
                        if query.isEmpty {
                            Text("⌘ F").font(.micro)
                        } else {
                            Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                                .accessibilityLabel("Clear search")
                        }
                    }.foregroundStyle(Color.muted).padding(.horizontal, 11)
                        .frame(width: compact ? 165 : 228, height: 33)
                        .background(Color.raised, in: RoundedRectangle(cornerRadius: 9))
                        .background(Button("Search") { searching = true }.keyboardShortcut("f").hidden())
                    Button { guide = true } label: { Label("Review guide", systemImage: "questionmark.circle") }
                        .buttonStyle(ActionStyle(compact: true)).popover(isPresented: $guide) { ReviewGuide() }
                    Button { model.refresh() } label: { Glyph("arrow.clockwise", "Refresh library and reviews") }
                        .disabled(model.scanning).foregroundStyle(Color.muted)
                }.padding(.horizontal, margin).padding(.vertical, compact ? 16 : 22)
                Divider()
                if let error = model.boardError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.honey).padding(.horizontal, margin).padding(.top, 14)
                }
                if model.ready {
                    board(model.board, compact: compact, margin: margin)
                } else {
                    Spacer(); ProgressView(); Spacer()
                }
            }
        }
    }

    private func board(_ snapshot: LeaderboardSnapshot, compact: Bool, margin: CGFloat) -> some View {
        // Keep the original positions through a search. Both sides share one scroll axis.
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches: (Game) -> Bool = { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) }
        let agents = (snapshot.council.map(\.game) + snapshot.pending).filter(matches)
        let mine = (snapshot.personal + snapshot.unranked).filter(matches)
        let councilRanks = Dictionary(uniqueKeysWithValues: snapshot.council.enumerated().map { ($1.game.id, $0 + 1) })
        let myRanks = Dictionary(uniqueKeysWithValues: snapshot.personal.enumerated().map { ($1.id, $0 + 1) })
        let gap: CGFloat = compact ? 14 : 24
        let total = snapshot.personal.count + snapshot.unranked.count
        return VStack(spacing: 0) {
            HStack(spacing: gap) {
                heading("Agent council", symbol: "person.3.fill", color: .fresh, count: councilRanks.count,
                        total: total, hint: councilRanks.isEmpty ? "See the review guide to get started." : "Select a score to explore feedback.")
                heading("My ranking", symbol: "person.fill", color: .honey, count: myRanks.count,
                        total: total, hint: !search.isEmpty ? "Moves affect your full ranking." :
                            myRanks.isEmpty ? "Rank your favorite first." : "Use arrows to reorder and … to tag what’s fun.")
            }.padding(.horizontal, margin).padding(.vertical, compact ? 16 : 22)
            if total == 0 {
                ContentUnavailableView("No games to rank", systemImage: "gamecontroller",
                                       description: Text("Add games to your library or unhide a game to get started."))
            } else if mine.isEmpty {
                ContentUnavailableView.search(text: search)
            } else {
                ScrollView {
                    HStack(alignment: .top, spacing: gap) {
                        LazyVStack(spacing: compact ? 8 : 10) {
                            ForEach(agents) { game in
                                let rank = councilRanks[game.id]
                                let entry = rank.map { snapshot.council[$0 - 1] } ?? snapshot.partial[game.id]
                                Standing(game: game, rank: rank, compact: compact, hovered: $hovered,
                                         side: .council(entry, outdated: snapshot.outdated.contains(game.id)))
                            }
                        }
                        LazyVStack(spacing: compact ? 8 : 10) {
                            ForEach(mine) { game in
                                Standing(game: game, rank: myRanks[game.id], compact: compact, hovered: $hovered,
                                         side: .mine(last: myRanks.count, councilRank: councilRanks[game.id]))
                            }
                        }
                    }.padding(.horizontal, margin).padding(.bottom, margin)
                }.id(search)
            }
        }
    }

    private func heading(_ title: String, symbol: String, color: Color, count: Int, total: Int, hint: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 9) {
                Image(systemName: symbol).foregroundStyle(color).font(.system(size: 16))
                Text(title).font(.display(20))
                Spacer()
                Text("\(count) / \(total)").font(.micro).foregroundStyle(color)
                    .accessibilityLabel("\(count) of \(total) games ranked")
            }.accessibilityAddTraits(.isHeader)
            Text(hint).foregroundStyle(Color.muted)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct Standing: View {
    enum Side {
        case council(CouncilEntry?, outdated: Bool)
        case mine(last: Int, councilRank: Int?)
    }

    @Environment(Library.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var notes = false
    let game: Game
    let rank: Int?
    let compact: Bool
    @Binding var hovered: String?
    let side: Side

    private var accent: Color {
        if case .council = side { return .fresh }
        return .honey
    }

    private var tags: [String] {
        guard case .mine = side, rank != nil else { return [] }
        return FunReason.allCases.map(\.rawValue).filter { model.prefs.funReasons?[game.id]?.contains($0) == true }
    }

    private var column: String {
        if case .council = side { return "Agent council" }
        return "My ranking"
    }

    private var subtitle: String {
        switch side {
        case .council(let entry, let outdated):
            if let entry {
                if rank == nil { return "Partial playthrough" }
                return entry.review.outcome == "finished" ? "Finished" : "Full arcade run"
            }
            if game.builds.isEmpty { return "No build yet" }
            if model.selection(game) == nil { return "Choose a build" }
            return outdated ? "Unranked build" : "Awaiting review"
        case .mine(_, let other):
            let comparison = other.map { "Council #\($0)" } ?? game.category
            return tags.isEmpty ? comparison : comparison + " · \(tags.count) " + (tags.count == 1 ? "tag" : "tags")
        }
    }

    var body: some View {
        let width: CGFloat = compact ? 34 : 46
        let active = hovered == game.id
        let shape = RoundedRectangle(cornerRadius: 12)
        HStack(spacing: compact ? 8 : 12) {
            Button { model.detail = game.id } label: {
                HStack(spacing: compact ? 9 : 13) {
                    VStack(spacing: 1) {
                        if rank == 1 { Image(systemName: "crown.fill").font(.caption) }
                        Text(rank.map { String($0) } ?? "–")
                            .font(.display(rank == 1 ? 25 : 19)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    }.frame(width: compact ? 25 : 31)
                        .foregroundStyle(rank == 1 ? accent : rank == nil ? Color.muted.opacity(0.6) : Color.ink)
                    Group {
                        if let url = model.cover(game) {
                            Artwork(url: url, title: "")
                        } else {
                            ZStack { Color.rail; Mark() }
                        }
                    }.frame(width: width, height: width * 1.5).clipShape(RoundedRectangle(cornerRadius: 5))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(game.title).font(.display(compact ? 15 : 17)).lineLimit(2)
                        Text(subtitle).foregroundStyle(Color.muted).font(.system(size: 12)).lineLimit(1)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.contentShape(Rectangle())
            }.accessibilityLabel("\(column), \(rank.map { "Rank \($0)" } ?? "Unranked"), \(game.title), \(subtitle)")
                .accessibilityHint("Open game details")
                .accessibilityValue(tags.joined(separator: ", "))
                .help(([game.title, subtitle] + tags).joined(separator: " · "))
            switch side {
            case .council(let entry, let outdated):
                if entry != nil || outdated { reviewButton(entry) }
            case .mine(let last, _):
                personalControls(last)
            }
        }.padding(.horizontal, compact ? 9 : 13).frame(height: compact ? 69 : 87)
            .background(rank == 1 ? accent.opacity(0.1) : Color.white.opacity(0.04), in: shape)
            .overlay(shape.strokeBorder(active ? accent : rank == 1 ? accent.opacity(0.4) : Color.clear))
            .onHover { over in
                if over { hovered = game.id }
                else if active { hovered = nil }
            }
            .contextMenu { GameMenu(game: game) }
    }

    private func reviewButton(_ entry: CouncilEntry?) -> some View {
        let score = rank == nil ? nil : entry?.review.score.formatted(.number.precision(.fractionLength(1)))
        let title = score ?? (entry == nil ? "History" : "Notes")
        let hint = score.map { "\($0) out of 10 · Read feedback" } ??
            (entry == nil ? "Read reviews of other builds" : "Read partial playthrough notes")
        return Button { notes = true } label: {
            HStack(spacing: 5) {
                Text(title).font(.display(score == nil ? 13 : 18)).monospacedDigit()
                Image(systemName: "chevron.right").font(.caption.weight(.bold))
            }.padding(.horizontal, 9).frame(height: 32)
                .foregroundStyle(Color.fresh).background(Color.fresh.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
        }.fixedSize().help(hint).accessibilityLabel("\(game.title), \(hint)")
            .popover(isPresented: $notes) {
                let history = model.reviewHistory(game)
                ReviewNotes(title: game.title, history: history, compact: compact).id(history.selectedSHA256)
            }
    }

    @ViewBuilder private func personalControls(_ last: Int) -> some View {
        if let rank {
            HStack(spacing: 0) {
                Button { change { model.moveRank(game, by: -1) } } label: {
                    Glyph("chevron.up", "Move \(game.title) up")
                }.disabled(rank == 1).opacity(rank == 1 ? 0.3 : 1)
                Button { change { model.moveRank(game, by: 1) } } label: {
                    Glyph("chevron.down", "Move \(game.title) down")
                }.disabled(rank == last).opacity(rank == last ? 0.3 : 1)
                Menu {
                    Menu("What made it fun?") {
                        ForEach(FunReason.allCases, id: \.self) { reason in
                            Toggle(reason.rawValue, isOn: Binding(
                                get: { model.prefs.funReasons?[game.id]?.contains(reason.rawValue) == true },
                                set: { model.setReason(reason, for: game, enabled: $0) }
                            ))
                        }
                    }
                    Divider()
                    Button("Move to first") { change { model.moveRank(game, by: 1 - rank) } }.disabled(rank == 1)
                    Button("Move to last") { change { model.moveRank(game, by: last - rank) } }.disabled(rank == last)
                    Divider()
                    Button("Remove from my ranking") { change { model.unrank(game) } }
                } label: { Glyph("ellipsis", "Ranking options for \(game.title)") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }.fixedSize()
        } else {
            Button { change { model.rank(game) } } label: {
                Label("Rank", systemImage: "plus").font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 10).frame(height: 32).foregroundStyle(Color.honey)
                    .background(Color.honey.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            }.fixedSize().accessibilityLabel("Rank \(game.title) at number \(last + 1)")
                .help("Add \(game.title) at #\(last + 1)")
        }
    }

    private func change(_ action: () -> Void) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2), action)
        if let index = model.board.personal.firstIndex(where: { $0.id == game.id }) {
            AccessibilityNotification.Announcement("\(game.title), number \(index + 1) in my ranking").post()
        } else {
            AccessibilityNotification.Announcement("\(game.title) removed from my ranking").post()
        }
    }
}

private struct ReviewNotes: View {
    let title: String
    let history: CouncilHistory
    let compact: Bool
    @State private var digest: String?

    init(title: String, history: CouncilHistory, compact: Bool) {
        self.title = title
        self.history = history
        self.compact = compact
        _digest = State(initialValue: history.current?.review.sha256)
    }

    var body: some View {
        let point = history.points.first { $0.review.sha256 == digest }
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    Text(title).font(.display(20)).lineLimit(2).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    if point != nil, history.points.count > 1 || history.current == nil {
                        Button { digest = nil } label: {
                            Label("History (\(history.points.count))", systemImage: "clock.arrow.circlepath")
                        }.buttonStyle(ActionStyle(compact: true)).fixedSize()
                    }
                }
                if history.current == nil {
                    Text(history.selectedSHA256.isEmpty ? "Unranked · No build selected" :
                            "Unranked · Awaiting review for \(history.selectedSHA256.prefix(12))…")
                        .foregroundStyle(Color.honey)
                }
                if let point {
                    identity(point)
                } else {
                    Eyebrow("Review history · Newest first")
                    Text("Changes compare each build with the previous scored ROM. Open a review to see its feedback.")
                        .foregroundStyle(Color.muted)
                }
            }.padding(.horizontal, 18).padding(.vertical, 14)
            Divider()
            if let point {
                CouncilFeedback(point: point, selectedSHA256: history.selectedSHA256).id(point.review.sha256)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(history.points.reversed(), id: \.review.sha256) { item in
                            Button { digest = item.review.sha256 } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 7) {
                                        identity(item)
                                        CouncilScore(point: item)
                                    }.frame(maxWidth: .infinity, alignment: .leading)
                                    Image(systemName: "chevron.right").foregroundStyle(Color.muted)
                                }.padding(12).background(Color.raised, in: RoundedRectangle(cornerRadius: 9))
                            }.buttonStyle(.plain).accessibilityHint("Read feedback for this ROM")
                        }
                    }.padding(12)
                }.scrollBounceBehavior(.basedOnSize)
            }
        }.frame(width: compact ? 408 : 450, height: compact ? 440 : 510)
            .background(Color.surface.ignoresSafeArea())
    }

    private func identity(_ item: CouncilPoint) -> some View {
        let selected = item.review.sha256 == history.selectedSHA256
        return HStack(spacing: 7) {
            Text(selected ? "Selected" : "Other ROM").foregroundStyle(selected ? Color.fresh : Color.iris).fixedSize()
            Text(item.buildLabel).lineLimit(1).help(item.buildLabel)
            Spacer(minLength: 0)
            Text("SHA-256 \(item.review.sha256.prefix(12))…").fixedSize().help(item.review.sha256)
        }.font(.micro).foregroundStyle(Color.muted)
    }
}

private struct CouncilScore: View {
    let point: CouncilPoint
    var body: some View {
        if let score = point.scoreText {
            HStack(spacing: 10) {
                Text("\(score) / 10").font(.display(17)).foregroundStyle(Color.fresh)
                if let delta = point.deltaText {
                    Text(delta).bold().foregroundStyle((point.delta ?? 0) < 0 ? Color.honey : Color.fresh)
                    Spacer(minLength: 0)
                    ForEach(["Feel", "Depth", "Replay"], id: \.self) { judge in
                        if let change = point.seatChanges[judge] {
                            Text("\(judge) \(change.formatted(.number.sign(strategy: .always())))")
                        }
                    }
                }
            }.font(.system(size: 12, weight: .medium)).monospacedDigit().accessibilityElement(children: .combine)
        } else {
            Text("Partial playthrough · Unranked").fontWeight(.semibold).foregroundStyle(Color.honey)
        }
    }
}

private struct CouncilFeedback: View {
    let point: CouncilPoint
    let selectedSHA256: String
    @State private var copied: Bool?
    var body: some View {
        let review = point.review
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        CouncilScore(point: point)
                        if let previous = point.previousSHA256 {
                            Text("Changes from previous scored ROM · \(previous.prefix(12))…")
                                .font(.caption).foregroundStyle(Color.muted).help(previous)
                        }
                    }
                    if let experiment = review.experiment {
                        VStack(alignment: .leading, spacing: 8) {
                            Eyebrow("Next experiment").accessibilityAddTraits(.isHeader)
                            suggestion("Keep", experiment.keep, .fresh)
                            suggestion("Change", experiment.change, .honey)
                            suggestion("Test", experiment.test, .iris)
                        }.padding(12).background(Color.raised, in: RoundedRectangle(cornerRadius: 10))
                    }
                    Text(review.summary)
                    Divider()
                    Eyebrow(point.score == nil ? "Partial emulator run" : "Emulator playthrough")
                    Text(review.coverage)
                    if point.score == nil {
                        Text("Pending a full run before ranking.").foregroundStyle(Color.muted)
                    } else {
                        Divider()
                        Eyebrow("Council votes")
                        ForEach(review.votes, id: \.judge) { vote in
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(vote.judge)  ·  \(vote.score)/10").fontWeight(.semibold).foregroundStyle(Color.fresh)
                                Text(vote.reason)
                            }
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).lineSpacing(2).textSelection(.enabled).padding(18)
            }.scrollBounceBehavior(.basedOnSize)
            Divider()
            HStack {
                Text(copied == false ? "Couldn’t copy feedback." : "Paste into this game’s Codex project.")
                    .font(.callout).foregroundStyle(copied == false ? Color.honey : Color.muted)
                Spacer()
                Button {
                    if let feedback = try? point.projectFeedback(selectedSHA256: selectedSHA256) {
                        NSPasteboard.general.prepareForNewContents(with: .currentHostOnly)
                        copied = NSPasteboard.general.setString(feedback, forType: .string)
                    } else {
                        copied = false
                    }
                    AccessibilityNotification.Announcement(copied == true ? "Feedback copied" : "Couldn’t copy feedback").post()
                } label: {
                    Label(copied == true ? "Copied" : "Copy feedback", systemImage: copied == true ? "checkmark" : "doc.on.doc")
                }.buttonStyle(ActionStyle(primary: true, compact: true)).fixedSize()
                    .help("Copy this review and its ROM identity to this Mac’s clipboard")
            }.padding(.horizontal, 18).padding(.vertical, 12)
        }
    }

    private func suggestion(_ label: String, _ text: String, _ color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label).bold().foregroundStyle(color).frame(width: 54, alignment: .leading)
            Text(text).frame(maxWidth: .infinity, alignment: .leading)
        }.accessibilityElement(children: .combine)
    }
}

private struct ReviewGuide: View {
    @State private var copied = false
    private let prompt = "$cabinet-council"
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Review guide").font(.display(20))
            Text("Three agents use controller replays to score each finished game or full arcade run from 1 to 10. Their average sets the order. Ties use the median, then title.")
            Text("Scores follow the selected ROM. Open a score to copy feedback into the game’s Codex project. History compares reviewed builds. Your ranking follows the game across versions.")
            Divider()
            Text("Choose “What made it fun?” in a ranked game’s menu to tag your favorites. Jam scouts can use your order and tags as private design feedback. Judges score games independently.")
            Divider()
            Eyebrow("Request a review")
            Text("Send this prompt in The Cabinet project in Codex for new builds and unfinished reviews. Refresh this page when the council finishes.")
            HStack {
                Text(prompt).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    copied = NSPasteboard.general.setString(prompt, forType: .string)
                } label: {
                    Label(copied ? "Copied" : "Copy prompt", systemImage: copied ? "checkmark" : "doc.on.doc")
                }.buttonStyle(ActionStyle(primary: true, compact: true))
            }
        }.lineSpacing(2).padding(20).frame(width: 385)
            .background(Color.surface.ignoresSafeArea())
    }
}

private struct PixelCup: View {
    var body: some View {
        Canvas { context, size in
            let pixels = ["...aaaaaaaaaa...", "...acaaaaaabb...", "aaaacaaaaaabbaaa",
                          "a..acaaaaaabb..a", "a..acaaaaaabb..a", ".a.aaaaaaaabb.a.",
                          "..aaacaaaabbaa..", "....aaaaaabb....", ".....aaaaab.....",
                          "......aaab......", ".......ab.......", ".......ab.......",
                          ".....aaaaab.....", "....aaaaaabb....", "...bbbbbbbbbb..."]
            let step = size.width / 16
            for (y, row) in pixels.enumerated() {
                for (x, pixel) in row.enumerated() where pixel != "." {
                    let color: Color = pixel == "c" ? .ink : pixel == "b" ? Color(hex: 0xD87D3B) : .honey
                    context.fill(Path(CGRect(x: CGFloat(x) * step, y: CGFloat(y) * step, width: step, height: step)),
                                 with: .color(color))
                }
            }
        }.frame(width: 32, height: 32).accessibilityHidden(true)
    }
}
