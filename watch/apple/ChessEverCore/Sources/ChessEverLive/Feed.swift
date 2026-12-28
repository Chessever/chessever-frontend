import ChessEverCore
import Foundation

/// One HTTPS request. watchOS blocks sockets and WebSockets on a real watch
/// (Apple TN3135) while the Simulator allows them, so everything here is plain
/// URLSession HTTP, which also goes through the iPhone when it is nearby.
public typealias Send = @Sendable (URLRequest) async throws -> Data

public enum FeedError: Error {
    case status(Int), noKey
    /// The live service said no, in its own words.
    case refused(String)
}

/// The game on chessever.com at the shown position. The phone app opens the
/// same link on its board, so Handoff carries the exact move.
public func gameLink(_ id: String, fen: String?) -> URL? {
    guard id.wholeMatch(of: /[A-Za-z0-9_-]{1,100}/) != nil else { return nil }
    let page = URL(string: "https://chessever.com/games/\(id)")!
    return fen.map { page.appending(queryItems: [URLQueryItem(name: "fen", value: $0)]) } ?? page
}

/// Public, read-only reads with the public key.
public struct Feed: Sendable {
    let base: URL
    let key: String
    let send: Send

    public init(base: URL = URL(string: "https://oelbsuggrzyqwzmvidju.supabase.co")!,
                key: String, send: @escaping Send = Feed.http) {
        self.base = base
        self.key = key
        self.send = send
    }

    @Sendable public static func http(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw FeedError.status(status) }
        return data
    }

    func request(_ path: String, _ query: [(String, String)], timeout: TimeInterval = 12) throws -> URLRequest {
        guard !key.isEmpty else { throw FeedError.noKey }
        var parts = URLComponents(url: base.appending(path: path), resolvingAgainstBaseURL: false)!
        parts.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
        // `+` in a value would be read as a space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var request = URLRequest(url: parts.url!, timeoutInterval: timeout)
        request.setValue(key, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        return request
    }

    private func rows<T: Decodable>(_ table: String, _ query: [(String, String)]) async throws -> [T] {
        try JSONDecoder().decode([T].self, from: await send(request("rest/v1/\(table)", query)))
    }

    static let columns = "id,round_id,round_slug,tour_id,board_nr,fen,players,last_move,status,last_move_time,last_clock_white,last_clock_black"
    private static let inPlay = [
        ("is_mirror", "is.false"), ("or", "(status.is.null,status.in.(\"*\",ongoing,live))"),
    ]

    private struct LiveRounds: Decodable { let live_round_ids: [String]? }

    /// Games in play now, by the server's rule for "live" (get_live_game_ids,
    /// which guests may not call): a live round, a move within two hours, not
    /// finished, no mirror. With `followed`, only games of those players.
    /// Otherwise the strongest boards of the last half hour.
    public func liveGames(followed: [Int], now: Date = .now) async throws -> [GameRow] {
        let since = now.addingTimeInterval(followed.isEmpty ? -1800 : -7200)
        var query = Self.inPlay + [
            ("select", Self.columns), ("last_move_time", "gte.\(since.ISO8601Format())"),
        ]
        if followed.isEmpty {
            query += [("order", "last_move_time.desc.nullslast"), ("limit", "80")]
        } else {
            query += [("player_fide_ids", "ov.{\(followed.map(String.init).joined(separator: ","))}"), ("limit", "60")]
        }
        async let live: [LiveRounds] = rows("settings", [("select", "live_round_ids"), ("id", "eq.1")])
        let games: [GameRow] = try await rows("games", query)
        let rounds = Set(try await live.first?.live_round_ids ?? [])
        let inPlay = games.filter { $0.isPlaying && rounds.contains($0.roundId ?? "") }
        if followed.isEmpty {
            return Array(inPlay.sorted { ($0.strength, $1.id) > ($1.strength, $0.id) }.prefix(5))
        }
        // The order the reader follows their players in.
        let rank = Dictionary(zip(followed, 0...), uniquingKeysWith: min)
        func place(_ game: GameRow) -> Int {
            (game.players ?? []).compactMap { $0.fideId.flatMap { rank[Int($0)] } }.min() ?? .max
        }
        return inPlay.sorted { (place($0), $0.id) < (place($1), $1.id) }
    }

    public func games(_ ids: [String]) async throws -> [GameRow] {
        ids.isEmpty ? [] : try await rows("games", [
            ("select", Self.columns), ("id", Self.list(ids)), ("limit", "\(ids.count)"),
        ])
    }

    /// A tournament in the phone feed's own list.
    public struct Tournament: Decodable, Identifiable, Hashable, Sendable {
        public let id: String
        public let name: String
        public let time_control: String?
        public let date_closest_round: String?
        public var nextRound: Date? { date_closest_round.flatMap(timestamp) }
    }

    public func tournaments() async throws -> [Tournament] {
        try await rows("group_broadcasts_current", [
            ("select", "id,name,time_control,date_closest_round"), ("order", "max_avg_elo.desc.nullslast,id.asc"), ("limit", "30"),
        ])
    }

    private struct Artwork: Decodable { let image: String? }
    /// The tournament's own photo, or nil.
    public func artwork(of tournament: String) async throws -> URL? {
        let found: [Artwork] = try await rows("tours", [
            ("select", "image"), ("group_broadcast_id", "eq.\(tournament)"), ("image", "not.is.null"),
            ("order", "avg_elo.desc.nullslast,id.asc"), ("limit", "1"),
        ])
        return found.first?.image.flatMap(URL.init(string:))
    }

    /// Every page of a table, a thousand rows at a time.
    private func all<T: Decodable>(_ table: String, _ query: [(String, String)]) async throws -> [T] {
        var found = [T]()
        while true {
            let page: [T] = try await rows(table, query + [("offset", "\(found.count)"), ("limit", "1000")])
            found += page
            if page.count < 1000 { return found }
        }
    }

    /// Who plays whom in every round of a tournament, without positions.
    public func rounds(of tournament: Tournament, now: Date = .now) async throws -> [RoundBlock] {
        let sections: [EventSection] = try await all("tours", [
            ("select", "id,name,slug,avg_elo,dates,is_mirror"), ("group_broadcast_id", "eq.\(tournament.id)"), ("order", "avg_elo.desc.nullslast,id.asc"),
        ])
        guard !sections.isEmpty else { return [] }
        let ids = Self.list(sections.map(\.id))
        async let rounds: [EventRound] = all("rounds", [("select", "id,name,starts_at,tour_id"), ("tour_id", ids), ("order", "tour_id.asc,created_at.asc,id.asc")])
        async let games: [GameRow] = all("games", [
            ("select", "id,round_id,round_slug,tour_id,status,board_nr,last_move,last_move_time,players"), ("tour_id", ids), ("order", "board_nr.asc.nullslast,id.asc"),
        ])
        return eventOrder(sections: sections, rounds: try await rounds, games: try await games, event: tournament.name, now: now)
    }

    public struct Event: Decodable, Sendable {
        public let name: String
        public let players: [Standing]?
    }

    /// The event a game belongs to, with its published table.
    public func event(_ tourId: String) async throws -> Event? {
        let found: [Event] = try await rows("tours", [("select", "name,players"), ("id", "eq.\(tourId)"), ("limit", "1")])
        return found.first
    }

    /// One player's games in an event, first round first, with each round's name.
    public func scorecard(of player: Int, in tourId: String) async throws -> [(game: GameRow, round: String)] {
        async let plan: [EventRound] = rows("rounds", [("select", "id,name,starts_at,tour_id"), ("tour_id", "eq.\(tourId)"), ("order", "created_at.asc,id.asc")])
        let games: [GameRow] = try await rows("games", [("select", Self.columns), ("tour_id", "eq.\(tourId)"), ("player_fide_ids", "ov.{\(player)}"), ("order", "id.asc"), ("limit", "100")])
        let rounds = try await plan, order = Dictionary(rounds.enumerated().map { ($0.element.id, $0.offset) }) { a, _ in a }
        return games.map { g in (g, rounds.first { $0.id == g.roundId }?.title ?? roundName(slug: g.roundSlug ?? "")) }
            .sorted { (order[$0.game.roundId ?? ""] ?? .max, $0.game.id) < (order[$1.game.roundId ?? ""] ?? .max, $1.game.id) }
    }

    private struct Pgn: Decodable { let pgn: String? }

    /// The moves, only when someone turns the Crown.
    public func replay(_ id: String) async throws -> [ReplayPosition] {
        let found: [Pgn] = try await rows("games", [("select", "pgn"), ("id", "eq.\(id)"), ("limit", "1")])
        return replayPositions(pgn: found.first?.pgn)
    }

    public struct NextRound: Codable, Equatable, Sendable {
        struct Tour: Codable, Equatable, Sendable {
            let name: String?, group_broadcast_id: String?, avg_elo: Double?, is_mirror: Bool?
        }
        public let name: String
        let starts_at: String
        let tours: Tour?
        public var event: String { tours?.name ?? "" }
        public var start: Date? { timestamp(starts_at) }
    }

    /// For a day without live games: the next round of a followed event, else
    /// the strongest event that starts within a day of the first one.
    public func nextRound(followedEvents: [String], now: Date = .now) async throws -> NextRound? {
        let rounds: [NextRound] = try await rows("rounds", [
            ("select", "name,starts_at,tours(name,group_broadcast_id,avg_elo,is_mirror)"),
            ("starts_at", "gt.\(now.ISO8601Format())"), ("order", "starts_at.asc"), ("limit", "100"),
        ])
        let open = rounds.filter { $0.start != nil && $0.tours?.is_mirror != true }
        let followed = Set(followedEvents)
        if let own = open.first(where: { followed.contains($0.tours?.group_broadcast_id ?? "") }) { return own }
        guard let first = open.first?.start else { return nil }
        return open.filter { $0.start! < first.addingTimeInterval(86_400) }
            .max { ($0.tours?.avg_elo ?? 0, $1.start!) < ($1.tours?.avg_elo ?? 0, $0.start!) }
    }

    private struct EvalAnswer: Decodable {
        struct Data: Decodable {
            struct Line: Decodable { let cp: Double?, mate: Int?, whitePerspective: Bool? }
            let pvs: [Line]?
        }
        let data: Data?
    }

    /// ChessEver's stored evaluation; nil while there is none.
    public func evaluation(of fen: String) async throws -> Evaluation? {
        // The server knows nothing about a finished position.
        if let winner = Position(fen: fen)?.winner { return .won(winner) }
        return try await lines(of: fen).first
    }

    private func lines(of fen: String) async throws -> [Evaluation] {
        let position = fen.split(separator: " ").prefix(4).joined(separator: " ")
        do {
            let data = try await send(request("functions/v1/gamebase-proxy/api/eval", [("fen", position)], timeout: 4))
            return (try JSONDecoder().decode(EvalAnswer.self, from: data).data?.pvs ?? []).compactMap { line in
                // Older rows are written from the side to move.
                let sign = line.whitePerspective == false && position.contains(" b ") ? -1 : 1
                if let mate = line.mate, mate != 0 { return .mate(mate * sign) }
                return line.cp.map { .centipawns(Int($0) * sign) }
            }
        } catch FeedError.status(404) { return [] }
    }

    static func list(_ ids: [String]) -> String {
        "in.(" + ids.map { "\"" + $0.replacingOccurrences(of: "\"", with: "\\\"") + "\"" }.joined(separator: ",") + ")"
    }
}

extension GameRow {
    var strength: Double { (players ?? []).compactMap(\.rating).max() ?? 0 }
}
