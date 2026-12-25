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
    struct Dial: Decodable { let last: Int, start: Int, turns: [Double], stops: [Int] }
    let games: [Game], now: String, clocks: [Clock], clockTexts: [Text], calmTexts: [Text]
    let evalLabels: [Label], evalShares: [Share], dial: Dial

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

@Test func turnsTheSharedDial() {
    let shared = Rules.shared.dial
    var dial = ReplayDial(), index = shared.start
    for (turn, stop) in zip(shared.turns, shared.stops) {
        index = dial.turn(turn, index: index, last: shared.last)
        #expect(index == stop)
    }
}
