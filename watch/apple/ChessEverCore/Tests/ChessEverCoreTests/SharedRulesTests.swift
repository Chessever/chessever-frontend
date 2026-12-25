import Foundation
import Testing

@testable import ChessEverCore

/// watch/fixtures/rules.json is written by the phone's Dart code.
private struct Rules: Decodable {
    struct Game: Decodable {
        struct Stop: Decodable {
            let fen: String, label: String, uci: String?
            let clock: Double?, cp: Int?, mate: Int?
        }
        let pgn: String, positions: [Stop]
    }
    struct Clock: Decodable { let row: GameRow, white: Int?, black: Int? }
    struct Text: Decodable { let seconds: Int, text: String }
    struct Label: Decodable { let cp: Int?, mate: Int?, label: String }
    struct Share: Decodable { let pawns: Double, share: Double }
    struct Board: Decodable { let name: String, light: String, dark: String, image: String? }
    let games: [Game], now: String, clocks: [Clock], clockTexts: [Text], calmTexts: [Text]
    let evalLabels: [Label], evalShares: [Share]
    struct Table: Decodable { let players: [Standing], order: [String] }
    struct Score: Decodable { let value: Double, text: String }
    let boards: [Board], pieceSets: [String], standings: [Table], scores: [Score]

    static let shared: Rules = {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { url.deleteLastPathComponent() }
        let data = try! Data(contentsOf: url.appending(path: "fixtures/rules.json"))
        return try! JSONDecoder().decode(Rules.self, from: data)
    }()
}

private func evaluation(_ cp: Int?, _ mate: Int?) -> Evaluation? {
    mate.map(Evaluation.mate) ?? cp.map(Evaluation.centipawns)
}

@Test func replaysTheSharedGames() {
    #expect(Rules.shared.games.count > 30)
    for game in Rules.shared.games {
        let ours = replayPositions(pgn: game.pgn)
        #expect(ours.count == game.positions.count, "\(game.pgn.suffix(80))")
        for (a, b) in zip(ours, game.positions) {
            #expect(a.fen == b.fen)
            #expect(a.label == b.label)
            #expect(a.uci == b.uci)
            #expect(a.clock == b.clock)
            #expect(a.eval == evaluation(b.cp, b.mate))
        }
    }
}

@Test func runsTheSharedClocks() throws {
    let now = try #require(timestamp(Rules.shared.now))
    for (i, c) in Rules.shared.clocks.enumerated() {
        #expect(c.row.remainingSeconds(.white, now: now) == c.white, "white, case \(i)")
        #expect(c.row.remainingSeconds(.black, now: now) == c.black, "black, case \(i)")
    }
    for t in Rules.shared.clockTexts { #expect(clockText(t.seconds) == t.text) }
    for t in Rules.shared.calmTexts { #expect(calmClockText(t.seconds) == t.text) }
}

@Test func readsTheSharedEvaluations() {
    for l in Rules.shared.evalLabels { #expect(evaluation(l.cp, l.mate)?.label == l.label) }
    for s in Rules.shared.evalShares {
        #expect(abs(Evaluation.centipawns(Int((s.pawns * 100).rounded())).whiteShare - s.share) < 0.0001)
    }
}

@Test func ranksAsThePhoneDoes() {
    for t in Rules.shared.standings { #expect(table(t.players).map(\.name) == t.order) }
    for s in Rules.shared.scores { #expect(scoreText(s.value) == s.text) }
    let shared = table(Rules.shared.standings[1].players)
    #expect(shared.indices.map { place(of: $0, in: shared) } == [1, 2, 2, 4])
}

@Test func offersThePhonesBoardsAndPieces() {
    #expect(BoardTheme.all.map(\.name) == Rules.shared.boards.map(\.name))
    #expect(BoardTheme.all.map(\.light) == Rules.shared.boards.map { UInt32($0.light, radix: 16) })
    #expect(BoardTheme.all.map(\.dark) == Rules.shared.boards.map { UInt32($0.dark, radix: 16) })
    #expect(BoardTheme.all.map(\.image) == Rules.shared.boards.map(\.image))
    #expect(pieceSets == Rules.shared.pieceSets)
}

@Test func findsTheSlipInARealGame() throws {
    // Erdogmus - Niemann: 20...Qb6 loses to 21.Bxd7.
    let game = try #require(Rules.shared.games.first { $0.pgn.contains("Erdogmus") })
    let moves = replayPositions(pgn: game.pgn)
    let i = try #require(turningPoint(in: moves))
    #expect(moves[i].label == "20… Qb6")
    #expect(moves[i + 1].san == "Bxd7")
}

/// Going move by move, as a live game does, must name every move as the PGN
/// does and end in the same positions.
@Test func followingLiveNamesTheSameMoves() {
    func bare(_ san: String) -> String { String(san.prefix { !"+#!?".contains($0) }) }
    for game in Rules.shared.games.prefix(3) {
        let all = replayPositions(pgn: game.pgn)
        var replay = Replay()
        replay.update(Array(all.prefix(1)))
        for p in all.dropFirst() {
            let known = replay.follow(GameRow(id: "a", fen: p.fen, lastMove: p.uci))
            #expect(known)
            #expect(bare(replay.shown!.san) == bare(p.san))
            #expect(replay.shown!.san.contains("+") == (p.san.contains("+") || p.san.contains("#")))
            #expect(replay.shown!.fen == p.fen)
        }
        #expect(replay.index == all.count - 1)
        let stray = replay.follow(GameRow(id: "a", fen: "8/8/8/8/8/8/8/8 w - - 0 1", lastMove: "e2e4"))
        #expect(!stray)
    }
}

@Test func aSilentRelayDoesNotFlagThePlayer() throws {
    // 32 seconds left, last heard 30 seconds ago; then nothing for a minute.
    let row = Rules.shared.clocks[0].row, now = try #require(timestamp(Rules.shared.now))
    #expect(!row.clockHasRunOut(.white, now: now))
    #expect(row.clockHasRunOut(.white, now: now + 60))
    #expect(!row.clockHasRunOut(.black, now: now + 60))
    #expect(row.reportedSeconds(.white) == 32)
}

@Test func countsDownToTheRound() {
    #expect([200_000, 73_380, 3599, -4].map(countdown) == ["2 days", "20h 23m", "59:59", "0:00"])
}
