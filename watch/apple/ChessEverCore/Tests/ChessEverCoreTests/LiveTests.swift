import ChessEverCore
import ChessEverPictures
import Foundation
import Testing

@testable import ChessEverLive

private func json(_ value: Any) -> Data { try! JSONSerialization.data(withJSONObject: value) }

private func game(_ id: String, at time: String, move: String = "e2e4", status: String = "*",
                  fide: Int = 1, rating: Int = 2500) -> [String: Any] {
    ["id": id, "round_id": "r1", "fen": "8/8/8/8/8/8/8/8 w - - 0 1", "status": status,
     "last_move": move, "last_move_time": "2026-12-25T14:\(time)+00:00",
     "players": [["name": "A", "fideId": fide, "rating": rating]]]
}

/// Answers requests from a script and remembers them.
private actor Server {
    var requests = [URLRequest]()
    var answers: [(match: String, data: Data)]
    init(_ answers: [(String, Data)]) { self.answers = answers }
    func answer(_ request: URLRequest) throws -> Data {
        requests.append(request)
        let url = (request.httpMethod ?? "GET") + " " + request.url!.absoluteString.removingPercentEncoding!
        guard let i = answers.firstIndex(where: { url.contains($0.match) }) else {
            throw FeedError.status(404)
        }
        return answers.remove(at: i).data
    }
    func paths() -> [String] { requests.map { $0.url!.absoluteString.removingPercentEncoding! } }
}

private func feed(_ server: Server) -> Feed {
    Feed(base: URL(string: "https://test.invalid")!, key: "public") { try await server.answer($0) }
}

private struct Script: ChangeSource {
    let steps: [FeedChange]
    func changes(gameIds: [String]) -> AsyncThrowingStream<FeedChange, Error> {
        AsyncThrowingStream { c in steps.forEach { c.yield($0) }; c.finish() }
    }
}

private func row(_ g: [String: Any]) -> GameRow { try! JSONDecoder().decode(GameRow.self, from: json(g)) }

@Test func readsTheSnapshotOfPhonesAlreadyOut() throws {
    let old = #"{"kind":"chessever.account.v1","revision":7,"userId":"u","name":"N","eventIds":["e"],"playerIds":["44599790","x"],"playerNames":["Erdogmus"],"preferences":{"heads_up_alerts":true},"publicApiKey":"k"}"#
    let account = try #require(Account.decode(["_fwl_v1": old]))
    #expect(account.followed == [44_599_790])
    #expect(account.boardThemeIndex == nil && BoardTheme.at(account.boardThemeIndex).name == "Gray")
    #expect(account.isNewer(than: nil) && !account.isNewer(than: account))
    let out = #"{"kind":"chessever.account.v1","revision":8,"userId":null,"playerIds":["1"],"publicApiKey":"k"}"#
    #expect(Account.decode(["_fwl_v1": out])?.followed == [])
    #expect(Account.decode(["_fwl_v1": #"{"kind":"other","revision":1}"#]) == nil)
    #expect(Account.decode(["revision": 1]) == nil)
    #expect(Account.openGame("a/b") == nil)
    #expect((Account.openGame("abc", fen: "8/8 w")?["_fwl_v1"] as? String)?.contains(#""fen":"8\/8 w""#) == true)
    #expect(gameLink("abc", fen: "8/8 w - - 0 1")?.absoluteString == "https://chessever.com/games/abc?fen=8/8%20w%20-%20-%200%201")
    #expect(Account.wasAccepted(["_fwl_v1": #"{"accepted":true}"#]) && !Account.wasAccepted([:]))
}

@Test func followedPlayersComeInTheReadersOrder() async throws {
    let rounds = json([["live_round_ids": ["r1"]]])
    var stray = game("stray", at: "40:00", fide: 5)
    stray["round_id"] = "over"
    let server = Server([("settings", rounds), ("games", json([
        game("b", at: "40:00", fide: 9), game("a", at: "41:00", fide: 5), stray,
    ]))])
    let games = try await feed(server).liveGames(followed: [5, 9])
    #expect(games.map(\.id) == ["a", "b"])
    #expect(await server.paths().contains { $0.contains("player_fide_ids=ov.{5,9}") && $0.contains("is_mirror=is.false") })
}

@Test func withoutAnAccountTheStrongestBoardLeads() async throws {
    let server = Server([("settings", json([["live_round_ids": ["r1"]]])), ("games", json([
        game("weak", at: "40:00", rating: 2100), game("top", at: "40:00", rating: 2780),
    ]))])
    #expect(try await feed(server).liveGames(followed: []).map(\.id) == ["top", "weak"])
}

@Test func theNextRoundPrefersFollowedEvents() async throws {
    func round(_ name: String, _ time: String, _ event: String, _ elo: Int) -> [String: Any] {
        ["name": name, "starts_at": time, "tours": ["name": event, "group_broadcast_id": event, "avg_elo": elo]]
    }
    let rounds = json([
        round("Round 1", "2026-12-26T06:00:00+00:00", "Open", 2000),
        round("Round 1", "2026-12-26T11:05:00+00:00", "World Rapid", 2650),
        round("Round 3", "2026-12-28T09:00:00+00:00", "Mine", 1900),
    ])
    let server = Server([("rounds", rounds), ("rounds", rounds)])
    #expect(try await feed(server).nextRound(followedEvents: [])?.event == "World Rapid")
    #expect(try await feed(server).nextRound(followedEvents: ["Mine"])?.event == "Mine")
}

@Test func evaluationsAreAlwaysFromWhitesSide() async throws {
    func answer(_ line: [String: Any]) -> Data { json(["status": "success", "data": ["pvs": [line]]]) }
    let server = Server([
        ("eval", answer(["cp": 120, "mate": NSNull(), "whitePerspective": true])),
        ("eval", answer(["cp": 120, "whitePerspective": false])), ("eval", answer(["cp": NSNull(), "mate": -2])),
    ])
    let black = "8/8/8/8/8/8/8/8 b - - 0 1"
    #expect(try await feed(server).evaluation(of: black) == .centipawns(120))
    #expect(try await feed(server).evaluation(of: black) == .centipawns(-120))
    #expect(try await feed(server).evaluation(of: black) == .mate(-2))
    #expect(try await feed(server).evaluation(of: black) == nil)
}

@Test func heldRequestsJoinThenDeliverMoves() async throws {
    func held(_ status: Int, _ messages: [[String: Any]] = []) -> Data {
        json(["status": status, "token": "t", "messages": messages.map { String(decoding: json($0), as: UTF8.self) }])
    }
    let server = Server([
        ("GET", held(410)), ("POST", held(200)), ("GET", held(204)),
        ("GET", held(200, [
            ["event": "phx_reply", "payload": ["status": "ok"]], ["event": "system", "payload": ["status": "ok"]],
            ["event": "postgres_changes", "payload": ["data": ["table": "games", "record": game("a", at: "42:00")]]],
        ])),
        ("GET", held(200, [["event": "postgres_changes", "payload": ["data": [
            "table": "games", "record": ["id": "a"], "errors": ["Error 413: Payload Too Large"],
        ]]]])),
        ("GET", held(410)),
    ])
    var seen = [String]()
    await #expect(throws: FeedError.self) {
        for try await change in HeldRequests(feed: feed(server)).changes(gameIds: ["a", "b"]) {
            switch change {
            case .joined: seen.append("joined")
            case .game(let g): seen.append(g.id)
            case .reload: seen.append("reload")
            }
        }
    }
    #expect(seen == ["joined", "a", "reload"])
    let join = String(decoding: await server.requests[1].httpBody!, as: UTF8.self)
    #expect(join.contains("id=in.(a,b)"))
}

/// The live service crashes on this message under any other label (500, 27 December 2026).
@Test func theFirstLiveMessageIsLabelledAsJson() async throws {
    let server = Server([("GET", json(["status": 410, "token": "t", "messages": []])), ("POST", json(["status": 200])), ("GET", json(["status": 410]))])
    do { for try await _ in HeldRequests(feed: feed(server)).changes(gameIds: ["a"]) {} } catch {}
    let first = try #require(await server.requests.first { $0.httpMethod == "POST" })
    #expect(first.value(forHTTPHeaderField: "Content-Type") == "application/json")
}

@MainActor @Test func aLateReadNeverTakesAMoveBack() async {
    let rounds = json([["live_round_ids": ["r1"]]])
    let server = Server([
        ("settings", rounds), ("ov.", json([game("a", at: "40:00", move: "one")])),
        // The read after joining is older than the pushed move.
        ("id=in", json([game("a", at: "41:00", move: "two")])),
    ])
    let live = LiveGames(
        feed: feed(server), source: Script(steps: [.game(row(game("a", at: "42:00", move: "three"))), .joined]),
        pause: { _ in throw CancellationError() })
    await live.run(followed: [1])
    #expect(live.games.map(\.lastMove) == ["three"])
    #expect(live.hasLoaded && !live.isCurrent && !live.isOffline)
}

@MainActor @Test func aGameThatEndedMeanwhileShowsItsResult() async {
    let rounds = json([["live_round_ids": ["r1"]]])
    let server = Server([
        ("settings", rounds), ("ov.", json([game("a", at: "40:00")])),
        ("settings", rounds), ("ov.", json([])), ("id=in", json([game("a", at: "50:00", status: "1-0")])),
    ])
    let live = LiveGames(feed: feed(server), source: Script(steps: []), pause: { _ in throw CancellationError() })
    await live.run(followed: [1])
    #expect(live.games.map(\.status) == ["*"])
    await live.run(followed: [1])
    #expect(live.games.map(\.status) == ["1-0"])
}

@MainActor @Test func aFailingStreamIsAskedLessAndLessOften() async {
    struct Broken: ChangeSource {
        func changes(gameIds: [String]) -> AsyncThrowingStream<FeedChange, Error> {
            AsyncThrowingStream { $0.finish(throwing: FeedError.status(500)) }
        }
    }
    actor Waits {
        var all = [Int]()
        func add(_ s: Int) throws { all.append(s); if all.count == 6 { throw CancellationError() } }
    }
    let rounds = json([["live_round_ids": ["r1"]]]), games = json([game("a", at: "40:00")])
    let server = Server((0..<6).flatMap { _ in [("settings", rounds), ("ov.", games)] })
    let waits = Waits()
    let live = LiveGames(feed: feed(server), source: Broken(), pause: { try await waits.add($0) })
    await live.run(followed: [1])
    #expect(await waits.all == [2, 4, 8, 10, 10, 10])
}

/// A feed that is open and swallows a move, then the result.
@MainActor @Test func findsWhatTheFeedSwallowed() async {
    struct Silent: ChangeSource {
        func changes(gameIds: [String]) -> AsyncThrowingStream<FeedChange, Error> { AsyncThrowingStream { _ in } }
    }
    @MainActor final class World {
        var time = timestamp("2026-12-25T14:40:00Z")!, naps = [Double]()
        var table = game("a", at: "40:00", move: "one")
        func nap(_ seconds: Double) {
            naps.append(seconds)
            time += seconds
            if naps.count == 1 { table = game("a", at: "40:05", move: "two") }
            if naps.count == 3 { table = game("a", at: "41:00", move: "three", status: "1-0") }
        }
        func read() -> Data { json([table]) }
    }
    let world = World()
    let live = LiveGames(feed: Feed(base: URL(string: "https://test.invalid")!, key: "public") { _ in await world.read() },
                         source: Silent(), nap: { await world.nap($0) }, now: { world.time })
    let running = Task { await live.run(followed: []) { try await $0.games(["a"]) } }
    for _ in 0..<10_000 where live.games.first?.isFinished != true { await Task.yield() }
    #expect(live.games.map(\.lastMove) == ["three"] && live.games.map(\.status) == ["1-0"])
    // 25 to 50 s, the same again after the find, then 50 to 60; nothing once the game is over.
    #expect(world.naps.count == 3 && (25...50).contains(world.naps[0]) && (25...50).contains(world.naps[1]) && (50...60).contains(world.naps[2]))
    running.cancel()
}

/// The feed comes back with one busy game; what the other missed must not wait for a pause.
@MainActor @Test func looksSoonAfterASilenceThoughMovesKeepComing() async {
    @MainActor final class World {
        var time = timestamp("2026-12-25T14:40:00Z")!, naps = [Double]()
        let (moves, feed) = AsyncThrowingStream<FeedChange, Error>.makeStream()
        var sent = 0
        func nap(_ seconds: Double) async throws {
            naps.append(seconds)
            // A move every second, from the 26th on: each ends the waiting early.
            time += naps.count == 1 ? 26 : min(seconds, 1)
            if naps.count == 1 || seconds > 1 {
                sent += 1
                feed.yield(.game(row(game("a", at: "40:\(26 + sent)", move: "m\(sent)"))))
                try await Task.sleep(for: .seconds(60))
            }
        }
        func read() -> Data { json([game("a", at: "40:59", move: "end"), game("b", at: "40:24", move: "two")]) }
    }
    struct Source: ChangeSource {
        let stream: AsyncThrowingStream<FeedChange, Error>
        func changes(gameIds: [String]) -> AsyncThrowingStream<FeedChange, Error> { stream }
    }
    let world = World()
    let live = LiveGames(feed: Feed(base: URL(string: "https://test.invalid")!, key: "public") { _ in await world.read() },
                         source: Source(stream: world.moves), nap: { try await world.nap($0) }, now: { world.time })
    let start = [row(game("a", at: "40:00", move: "one")), row(game("b", at: "40:00", move: "one"))]
    let running = Task { await live.run(followed: []) { _ in start } }
    for _ in 0..<10_000 where live.games.last?.lastMove != "two" { await Task.yield() }
    #expect(live.games.last?.lastMove == "two" && world.sent < 8)
    running.cancel()
}

@Test func tapsOnlyForWhatConcernsTheReader() {
    func g(_ fen: String, _ status: String = "*") -> GameRow {
        var v = game("a", at: "40:00", status: status)
        v["fen"] = fen
        v["players"] = [["fideId": 1], ["fideId": 2]]
        return row(v)
    }
    let white = g("8/8 w"), black = g("8/7p b")
    #expect(signal(from: white, to: black, followed: [1]) == .theirMove)
    #expect(signal(from: white, to: black, followed: [2]) == nil)
    #expect(signal(from: nil, to: black, followed: [1]) == nil)
    #expect(signal(from: white, to: g("8/7p b", "1-0"), followed: [1]) == .won)
    #expect(signal(from: white, to: g("8/7p b", "1-0"), followed: [2]) == .lost)
    #expect(signal(from: white, to: g("8/7p b", "1/2-1/2"), followed: [2]) == .drawn)
    #expect(signal(from: white, to: black, followed: [1, 2]) == nil)
}

@Test func anEarlierMoveStaysWhileTheGameGoesOn() {
    let all = replayPositions(pgn: "1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 *")
    var replay = Replay()
    replay.update(Array(all.prefix(3)))
    #expect(replay.followsGame && replay.index == 2)
    replay.update(Array(all.prefix(5)))
    #expect(replay.index == 4)
    #expect(replay.isBehind(all.last!.fen) && !replay.isBehind(all[4].fen))
    replay.go(to: 1)
    replay.update(all)
    #expect(replay.shown?.san == "e4" && !replay.followsGame)
    replay.go(to: 99)
    #expect(replay.shown?.san == "a6")
}

@Test func theFaceShowsTheGameThenItsResultThenTheNextRound() async throws {
    let now = timestamp("2026-12-25T15:00:00Z")!, live = json([["live_round_ids": ["r1"]]])
    let playing = game("a", at: "50:00"), over = game("a", at: "55:00", status: "1-0")
    let round = json([["name": "Round 5", "starts_at": "2026-12-25T19:00:00+00:00", "tours": ["name": "Open"]]])
    func load(_ answers: [(String, Data)], last: GameRow?) async throws -> FaceState {
        try await FaceState.load(feed(Server(answers)), followed: [1], events: [], last: last, now: now)
    }
    let during = try await load([("settings", live), ("ov.", json([playing]))], last: nil)
    guard case .game(let shown, _) = during.content else { Issue.record("no game"); return }
    #expect(shown.id == "a" && during.refresh == now + 900)
    let after = try await load([("settings", live), ("ov.", json([])), ("id=in", json([over]))], last: shown)
    guard case .game(let ended, _) = after.content else { Issue.record("no result"); return }
    #expect(ended.score(.white) == "1")
    // Kept for the time without a network.
    let kept = try JSONDecoder().decode(FaceState.self, from: JSONEncoder().encode(during))
    guard case .game(let again, _) = kept.content else { Issue.record("lost"); return }
    #expect(again.lastMoveTime == shown.lastMoveTime && again.player(.white)?.fideId == shown.player(.white)?.fideId)
    let later = try await load([("settings", live), ("ov.", json([])), ("rounds", round)], last: nil)
    guard case .round(let next) = later.content else { Issue.record("no round"); return }
    #expect(next.name == "Round 5" && later.refresh == now + 4 * 3600)
}

@Test func theFaceNeverPretendsToKnowAFastClock() {
    func clocks(_ white: Int, _ black: Int) -> GameRow {
        var g = game("a", at: "00:00")
        g["last_clock_white"] = white
        g["last_clock_black"] = black
        return row(g)
    }
    #expect(FaceState.clock(clocks(4330, 900), .white) == "1h 12")
    #expect(FaceState.clock(clocks(4330, 40), .black) == "<1 min")
    #expect(FaceState.clock(clocks(170, 180), .white) == nil)
    let moved = timestamp("2026-12-25T14:00:00Z")!
    #expect(!FaceState.isStale(clocks(4330, 900), now: moved + 600) && FaceState.isStale(clocks(4330, 900), now: moved + 1500))
}

@Test func readsAPushAboutAGame() {
    let fields: [String: Any] = ["type": "game_finished", "game_id": "abc", "fen": "8/8/8/8/8/8/8/8 w - - 0 1", "last_move": "e2e4", "event": "Open - Round 1"]
    let alert = BoardAlert(["aps": ["category": "game"], "custom": ["i": "x", "a": fields]])
    #expect(alert?.gameId == "abc" && alert?.isOver == true && alert?.lastMove == "e2e4" && alert?.event == "Open - Round 1")
    #expect(BoardAlert(fields) == alert)
    #expect(BoardAlert(["custom": ["a": ["game_id": "abc"]]])?.fen == nil)
    #expect(BoardAlert(["custom": ["a": ["game_id": "../x"]]]) == nil && BoardAlert([:]) == nil)
}

/// The order of a tournament's rounds comes from the phone's Dart code.
@Test func listsRoundsAsThePhoneDoes() throws {
    struct Case: Decodable {
        struct Block: Decodable { let label: String, games: [String], matches: [String] }
        let now: String, name: String, tours: [EventSection], rounds: [EventRound], games: [GameRow], order: [Block]
    }
    struct Rules: Decodable { let events: [Case] }
    let path = ProcessInfo.processInfo.environment["WATCH_RULES"] ?? #filePath.components(separatedBy: "/apple/")[0] + "/fixtures/rules.json"
    for (i, c) in try JSONDecoder().decode(Rules.self, from: Data(contentsOf: URL(fileURLWithPath: path))).events.enumerated() {
        let found = eventOrder(sections: c.tours, rounds: c.rounds, games: c.games, event: c.name, now: timestamp(c.now)!)
        #expect(found.map { "\($0.label) \($0.name)" } == c.order.map(\.label), "event \(i)")
        #expect(found.map { $0.games.map(\.id) } == c.order.map(\.games), "event \(i)")
        #expect(found.map { (teamMatches($0.games) ?? []).map { "\($0.home) \(scoreText($0.score(home: true))) \($0.away) \(scoreText($0.score(home: false))) \($0.games.count)" } } == c.order.map(\.matches), "event \(i)")
    }
}

/// Tournament photos arrive as WebP, which watchOS does not read by itself.
@Test func readsTheTournamentsPhotos() throws {
    let root = URL(fileURLWithPath: #filePath.components(separatedBy: "/watch/apple/")[0])
    let picture = try #require(photo(Data(contentsOf: root.appending(path: "assets/pngs/scene_dawn.webp")), pixels: 100))
    #expect(max(picture.width, picture.height) == 100 && min(picture.width, picture.height) > 20)
    #expect(photo(Data("RIFF1234WEBPnothing".utf8), pixels: 100) == nil && photo(Data("<html>not a picture</html>".utf8), pixels: 100) == nil)
}
