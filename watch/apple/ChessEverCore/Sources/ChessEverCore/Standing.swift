import Foundation

/// One line of an event's table, as the feed publishes it.
public struct Standing: Decodable, Identifiable, Sendable {
    public let name: String
    public let fideId: Int?
    public let rank: Int?
    public let score: Double?
    public let played: Int?
    public let rating: Int?
    public let title: String?
    public let fed: String?
    public let performance: Int?
    public let ratingDiff: Int?
    public var id: String { fideId.map(String.init) ?? name }

    enum CodingKeys: String, CodingKey { case name, fideId, rank, score, played, rating, title, fed, performance, performances, ratingDiff, ratingDiffs }

    /// Numbers arrive as numbers or as text.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func number(_ key: CodingKeys) -> Double? {
            (try? c.decodeIfPresent(Double.self, forKey: key)) ?? (try? c.decodeIfPresent(String.self, forKey: key)).flatMap(Double.init)
        }
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "Player"
        fideId = number(.fideId).map { Int($0) }.flatMap { $0 > 0 ? $0 : nil }
        rank = number(.rank).map { Int($0) }
        score = number(.score)
        played = number(.played).map { Int($0) }
        rating = number(.rating).map { Int($0) }
        title = try? c.decodeIfPresent(String.self, forKey: .title)
        fed = try? c.decodeIfPresent(String.self, forKey: .fed)
        // Newer rows keep one figure for each time control.
        func metric(_ flat: CodingKeys, _ nested: CodingKeys) -> Int? {
            if let direct = number(flat) { return Int(direct) }
            let kinds = (try? c.decodeIfPresent([String: Double?].self, forKey: nested)) ?? nil
            return ["standard", "classical", "rapid", "blitz"].lazy.compactMap { kinds?[$0] ?? nil }.first.map { Int($0) }
        }
        performance = metric(.performance, .performances)
        ratingDiff = metric(.ratingDiff, .ratingDiffs)
    }
}

/// Published ranks win. Without a rank for everyone only the score orders, and
/// equal scores keep the feed's order: nothing is invented.
public func table(_ players: [Standing]) -> [Standing] {
    let ranked = !players.isEmpty && players.allSatisfy { $0.rank != nil }
    return players.enumerated().sorted { a, b in
        if ranked, a.element.rank! != b.element.rank! { return a.element.rank! < b.element.rank! }
        let x = a.element.score ?? -1, y = b.element.score ?? -1
        return ranked || x == y ? a.offset < b.offset : x > y
    }.map(\.element)
}

/// The place shown beside a name: shared when the scores are equal and no
/// ranks are published.
public func place(of index: Int, in table: [Standing]) -> Int {
    if table.allSatisfy({ $0.rank != nil }) { return table[index].rank! }
    return (table.firstIndex { $0.score == table[index].score } ?? index) + 1
}

/// `5½`, `6`; other fractions as they are.
public func scoreText(_ value: Double) -> String {
    let whole = value.rounded(.down)
    if value == whole { return String(Int(whole)) }
    if value - whole == 0.5 { return whole == 0 ? "½" : "\(Int(whole))½" }
    return String(value)
}
