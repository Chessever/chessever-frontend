import ChessEverCore
import Foundation

/// A section of a tournament: "Open", "Women", "Group A".
public struct EventSection: Decodable, Sendable {
    let id: String
    let name: String?
    let slug: String?
    let avg_elo: Double?
    let dates: [String?]?
    let is_mirror: Bool?
    var start: Date? { dates?.first.flatMap { $0 }.flatMap(timestamp) }
}

public struct EventRound: Decodable, Sendable {
    let id: String
    let name: String?
    let starts_at: String?
    let tour_id: String?
    var title: String { name ?? "Round" }
    var start: Date? { starts_at.flatMap(timestamp) }
}

/// One round of one section with its boards.
public struct RoundBlock: Identifiable, Sendable {
    public var id: String { round.id }
    public let tourId: String
    /// Strongest section first.
    public let rank: Int
    /// The section as the phone's picker names it.
    public let label: String
    let round: EventRound
    /// Numbered boards first, the others after them in the feed's order.
    public let games: [GameRow]
    /// Its schedule, or its boards' latest move when that is missing.
    public let start: Date?
    public let hasStarted: Bool
    public let isFullyPlayed: Bool

    public var name: String { round.title }
    /// "R9" for "Round 9".
    public var short: String { name.firstMatch(of: /^(?i)round\s+(\d+)\b/).map { "R\($0.1)" } ?? name }
}

/// Every section's rounds as one list, in the order of the phone's Combined view.
/// The twin of `watchEventSections` in lib/watch/core/watch_event_layout.dart,
/// which explains each rule; watch/fixtures/rules.json holds both to it.
public func eventOrder(sections: [EventSection], rounds: [EventRound], games: [GameRow], event: String?, now: Date) -> [RoundBlock] {
    let real = sections.filter { $0.is_mirror != true && !"\($0.name ?? "") \($0.slug ?? "")".lowercased().contains(/\bcombined\b/) }
    let ranked = (real.isEmpty ? sections : real).enumerated().sorted { a, b in
        let x = a.element.avg_elo.map { Int($0) } ?? -1, y = b.element.avg_elo.map { Int($0) } ?? -1
        if x != y { return x > y }
        return before(a.element.start, b.element.start, latestFirst: true) ?? (a.offset < b.offset)
    }.map(\.element)
    let byId = Dictionary(rounds.map { ($0.id, $0) }) { $1 }
    let roundsOf = Dictionary(grouping: rounds) { $0.tour_id ?? "" }, gamesOf = Dictionary(grouping: games) { $0.tourId ?? "" }
    let copies = mirrors(ranked.map(\.id), gamesOf, roundsOf)
    var bySection = [[RoundBlock]]()
    for (rank, section) in ranked.enumerated() where !copies.contains(section.id) {
        guard let own = gamesOf[section.id], !own.isEmpty else { continue }
        var seen = [String](), byRound = [String: [GameRow]]()
        for game in own {
            let id = game.roundId ?? ""
            if byRound[id] == nil { seen.append(id) }
            byRound[id, default: []].append(game)
        }
        let blocks = seen.map { id in
            let boards = byRound[id]!.enumerated().sorted { a, b in
                switch (a.element.boardNr, b.element.boardNr) {
                case (let x?, let y?) where x != y: x < y
                case (nil, _?): false
                case (_?, nil): true
                default: a.offset < b.offset
                }
            }.map(\.element)
            let round = byId[id] ?? EventRound(id: id, name: roundName(slug: boards[0].roundSlug ?? ""), starts_at: nil, tour_id: section.id)
            return RoundBlock(tourId: section.id, rank: rank, label: categoryLabel(section.name ?? "Section", event: event), round: round, games: boards,
                              start: round.start ?? boards.compactMap(\.moved).max(),
                              hasStarted: boards.contains(where: \.hasStarted) || (round.start.map { $0 <= now } ?? false),
                              isFullyPlayed: boards.allSatisfy(\.isFinished))
        }
        bySection.append(regularOrder(blocks, now))
    }
    let groups = groupsSharingARound(bySection).map { members in
        let own = members.map { bySection[$0] }
        return Group(blocks: merged(own, now), isOpen: hasMoreToPlay(own, roundsOf, now), now: now)
    }
    return ordered(groups).flatMap(\.blocks)
}

private extension GameRow {
    var hasStarted: Bool { isFinished || !(lastMove ?? "").trimmingCharacters(in: .whitespaces).isEmpty || moved != nil }
    var moved: Date? { lastMoveTime.flatMap(timestamp) }
}

/// Undated sinks below dated either way; nil when the two are equal.
private func before(_ a: Date?, _ b: Date?, latestFirst: Bool) -> Bool? {
    switch (a, b) {
    case (nil, nil): nil
    case (nil, _): false
    case (_, nil): true
    case (let a?, let b?): a == b ? nil : latestFirst ? a > b : a < b
    }
}

// MARK: One section, as the phone's own Games tab orders its rounds.

private enum Status { case live, ongoing, completed, upcoming }

private func status(_ block: RoundBlock, _ now: Date) -> Status {
    if block.games.contains(where: \.isPlaying) { return .live }
    guard let start = block.round.start, start <= now else { return .upcoming }
    return now.timeIntervalSince(start) < 86_400 ? .ongoing : .completed
}

/// An open round with no board the phone's list would show as played.
private func isPairingOnly(_ block: RoundBlock, _ now: Date) -> Bool {
    status(block, now) != .completed && !block.games.contains(where: \.hasStarted)
}

private func number(_ block: RoundBlock) -> Int? {
    block.name.trimmingCharacters(in: .whitespaces).wholeMatch(of: /(?i)round\s+(\d+)/).flatMap { Int($0.1) }
}

private func byNumber(_ a: RoundBlock, _ b: RoundBlock, ascending: Bool = false) -> Bool? {
    switch (number(a), number(b)) {
    case (let x?, let y?) where x != y: ascending ? x < y : x > y
    case (nil, _?): false
    case (_?, nil): true
    default: a.name == b.name ? nil : a.name < b.name
    }
}

private func byStart(_ a: RoundBlock, _ b: RoundBlock, ascending: Bool) -> Bool {
    before(a.start, b.start, latestFirst: !ascending) ?? byNumber(a, b, ascending: ascending) ?? false
}

private func regularOrder(_ blocks: [RoundBlock], _ now: Date) -> [RoundBlock] {
    let pairings = Set(blocks.filter { isPairingOnly($0, now) }.map(\.id))
    let source = blocks.filter { !pairings.contains($0.id) }
    let states = source.map { status($0, now) }
    let next = source.filter { status($0, now) == .upcoming }.min {
        before($0.round.start, $1.round.start, latestFirst: false) ?? ($0.name < $1.name)
    }
    let visible = source.filter { block in
        if source.allSatisfy({ $0.round.start != nil }) || states.allSatisfy({ $0 == .upcoming }) { return true }
        let upcoming = status(block, now) == .upcoming
        if states.contains(.live) || states.contains(.ongoing) { return !upcoming }
        if states.contains(.completed), upcoming { return next?.id == block.id }
        return !upcoming
    }
    let all = visible + blocks.filter { pairings.contains($0.id) }
    guard all.count > 1 else { return all }
    func started(_ b: RoundBlock) -> Bool {
        !pairings.contains(b.id) || status(b, now) != .upcoming || (b.round.start.map { $0 <= now } ?? false)
    }
    let numbered = !all.allSatisfy { status($0, now) == .upcoming } && all.allSatisfy { number($0) != nil }
    let begun = all.filter(started).sorted { a, b in
        let x = status(a, now) == .live, y = status(b, now) == .live
        if x != y { return x }
        if numbered, let first = byNumber(a, b) { return first }
        return byStart(a, b, ascending: false)
    }
    let future = all.filter { !started($0) }.sorted { byStart($0, $1, ascending: true) }
    // The next round leads once everything begun is played out.
    var promoted: RoundBlock?
    let active = all.filter { !pairings.contains($0.id) }
    if !all.contains(where: { status($0, now) == .live }), !active.isEmpty, active.allSatisfy({ status($0, now) == .completed || $0.isFullyPlayed }) {
        promoted = all.filter { pairings.contains($0.id) }.sorted { byStart($0, $1, ascending: true) }.first
    }
    return (promoted.map { [$0] } ?? []) + (begun + future).filter { $0.id != promoted?.id }
}

// MARK: Sections merged into one list.

private struct Group {
    let blocks: [RoundBlock]
    let isOpen: Bool
    let hasStarted: Bool
    let latest: Date?
    let earliest: Date?

    init(blocks: [RoundBlock], isOpen: Bool, now: Date) {
        let begun = blocks.filter { !isPairingOnly($0, now) }
        (self.blocks, self.isOpen, hasStarted) = (blocks, isOpen, !begun.isEmpty)
        (latest, earliest) = (begun.compactMap(\.start).max(), blocks.compactMap(\.start).min())
    }
}

/// The same name on the same day.
private func key(_ block: RoundBlock) -> String {
    let name = block.name.trimmingCharacters(in: .whitespaces).lowercased().replacing(/\s+/, with: " ")
    return block.start.map { "\(name)@\(Int(($0.timeIntervalSince1970 / 86_400).rounded(.down)))" } ?? name
}

private func groupsSharingARound(_ sections: [[RoundBlock]]) -> [[Int]] {
    var groups = [(members: [Int], keys: Set<String>)]()
    for (i, blocks) in sections.enumerated() where !blocks.isEmpty {
        let own = Set(blocks.map(key)), shared = groups.indices.filter { !groups[$0].keys.isDisjoint(with: own) }
        guard let first = shared.first else { groups.append(([i], own)); continue }
        for other in shared.dropFirst().reversed() {
            groups[first].members += groups[other].members
            groups[first].keys.formUnion(groups[other].keys)
            groups.remove(at: other)
        }
        groups[first].members.append(i)
        groups[first].keys.formUnion(own)
    }
    return groups.map { $0.members.sorted() }
}

/// A round another section already listed joins it. A new one goes right after the
/// previous round of its own section or, with none placed yet, by date.
private func merged(_ sections: [[RoundBlock]], _ now: Date) -> [RoundBlock] {
    var keys = [String](), byKey = [String: [RoundBlock]](), dates = [String: Date](), future = Set<String>()
    func position(_ date: Date?) -> Int {
        var tail = keys.count
        while tail > 0, future.contains(keys[tail - 1]) { tail -= 1 }
        guard let date else { return tail }
        return (0..<tail).first { i in !future.contains(keys[i]) && (dates[keys[i]].map { $0 < date } ?? true) } ?? tail
    }
    for blocks in sections {
        var previous: Int?
        for block in blocks {
            let k = key(block)
            if let known = keys.firstIndex(of: k) { previous = known } else {
                let at = previous.map { $0 + 1 } ?? position(block.start)
                keys.insert(k, at: at)
                dates[k] = block.start
                if isPairingOnly(block, now) { future.insert(k) }
                previous = at
            }
            byKey[k, default: []].append(block)
        }
    }
    return keys.flatMap { byKey[$0]! }
}

private func hasMoreToPlay(_ sections: [[RoundBlock]], _ rounds: [String: [EventRound]], _ now: Date) -> Bool {
    sections.contains { blocks in
        blocks.contains { status($0, now) != .completed && !$0.isFullyPlayed }
            || (rounds[blocks.first?.tourId ?? ""] ?? []).contains { $0.start.map { $0 > now } ?? false }
    }
}

/// Being played first, the latest on top; with none, the next to start; then what is over.
private func ordered(_ groups: [Group]) -> [Group] {
    func sorted(_ list: [Group], _ date: (Group) -> Date?, latestFirst: Bool) -> [Group] {
        list.enumerated().sorted { before(date($0.element), date($1.element), latestFirst: latestFirst) ?? ($0.offset < $1.offset) }.map(\.element)
    }
    let playing = sorted(groups.filter { $0.hasStarted && $0.isOpen }, \.latest, latestFirst: true)
    let over = sorted(groups.filter { $0.hasStarted && !$0.isOpen }, \.latest, latestFirst: true)
    let coming = sorted(groups.filter { !$0.hasStarted }, \.earliest, latestFirst: false)
    return playing.isEmpty && groups.count > 1 ? Array(coming.prefix(1)) + over + coming.dropFirst() : playing + over + coming
}

/// Sections most of whose boards are copies of boards elsewhere: the same players
/// with the same colours, starting within half an hour of each other.
private func mirrors(_ ids: [String], _ games: [String: [GameRow]], _ rounds: [String: [EventRound]]) -> Set<String> {
    struct Board { let pairing: String, start: Date?, slug: String }
    func same(_ a: Board, _ b: Board) -> Bool {
        if let x = a.start, let y = b.start { return abs(x.timeIntervalSince(y)) <= 1800 }
        return !a.slug.isEmpty && a.slug == b.slug
    }
    var boards = [String: [Board]]()
    for id in ids {
        guard let own = games[id], own.count > 1 else { continue }
        let starts = Dictionary((rounds[id] ?? []).map { ($0.id, $0.start) }) { $1 }
        boards[id] = own.map { g in
            let names = (0..<2).map { i in (g.players.flatMap { $0.count > i ? $0[i].name : nil } ?? "").trimmingCharacters(in: .whitespaces).lowercased() }
            return Board(pairing: names.joined(separator: "|"), start: starts[g.roundId ?? ""] ?? nil, slug: g.roundSlug ?? "")
        }
    }
    var found = Set<String>()
    while true {
        let left = ids.filter { boards[$0] != nil && !found.contains($0) }
        guard left.count > 1 else { return found }
        var byPairing = [String: [(String, Board)]]()
        for id in left { for b in boards[id]! { byPairing[b.pairing, default: []].append((id, b)) } }
        var worst: String?, size = 0
        for id in left.reversed() {
            let own = boards[id]!, copies = own.count { b in byPairing[b.pairing]!.contains { $0.0 != id && same(b, $0.1) } }
            if copies * 2 > own.count, own.count > size { (worst, size) = (id, own.count) }
        }
        guard let worst else { return found }
        found.insert(worst)
    }
}

/// "Open | Group A" under the event "Open" → "Group A".
func categoryLabel(_ full: String, event: String?) -> String {
    var name = full.trimmingCharacters(in: .whitespaces)
    let parent = (event ?? "").trimmingCharacters(in: .whitespaces).replacing(/[\s|:\-–—―−\/•]+$/, with: "")
    if !parent.isEmpty, name.count > parent.count, name.lowercased().hasPrefix(parent.lowercased()),
       let child = name.dropFirst(parent.count).firstMatch(of: /^\s*[|:\-–—―−\/•]\s*(.+)$/)?.1.trimmingCharacters(in: .whitespaces), !child.isEmpty { name = child }
    for mark in ["|", ":"] where name.contains(mark) { return name.components(separatedBy: mark).last!.trimmingCharacters(in: .whitespaces) }
    if let boards = name.firstMatch(of: /(?i)(Boards?\s+\d+[\-\+]?\d*\+?)$/) { return String(boards.1) }
    if let group = name.firstMatch(of: /(?i)((?:Group|Section|Division|Category)\s+\w+)$/) { return String(group.1) }
    return name
}

/// "quarter-final-2" reads "Quarter Final 2" until the schedule has the real name.
func roundName(slug: String) -> String {
    let words = slug.split { "-_ ".contains($0) }
    return words.isEmpty ? "Round" : words.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
}

/// Two teams, their score and their boards.
public struct TeamMatch: Identifiable, Sendable {
    public let id: String
    public let home: String
    public let away: String
    public private(set) var games = [GameRow]()

    /// The home team's colour in a game.
    public func side(_ game: GameRow) -> Side { team(game, .white)?.lowercased() == home.lowercased() ? .white : .black }
    public func score(home wanted: Bool) -> Double {
        games.reduce(0) { sum, g in
            let score = g.score(wanted ? side(g) : side(g).opposite)
            return sum + (score == "1" ? 1 : score == "½" ? 0.5 : 0)
        }
    }

    /// The same match with each game as it stands now.
    public func updated(_ now: (GameRow) -> GameRow) -> TeamMatch {
        var copy = self
        copy.games = games.map(now)
        return copy
    }

    fileprivate init(_ home: String, _ away: String, _ id: String) { (self.home, self.away, self.id) = (home, away, id) }
    fileprivate mutating func add(_ game: GameRow) { games.append(game) }
}

private func team(_ game: GameRow, _ side: Side) -> String? {
    game.player(side)?.team.map { $0.trimmingCharacters(in: .whitespaces) }.flatMap { $0.isEmpty ? nil : $0 }
}

/// A round's team matches, or nil when fewer than three in four boards name two teams.
public func teamMatches(_ games: [GameRow]) -> [TeamMatch]? {
    let teamed = games.filter { g in team(g, .white).flatMap { w in team(g, .black).map { $0.lowercased() != w.lowercased() } } ?? false }
    guard !games.isEmpty, teamed.count * 4 >= games.count * 3 else { return nil }
    var order = [String](), found = [String: TeamMatch]()
    for game in teamed.enumerated().sorted(by: { ($0.element.boardNr ?? .max, $0.offset) < ($1.element.boardNr ?? .max, $1.offset) }).map(\.element) {
        let w = team(game, .white)!, b = team(game, .black)!, key = [w.lowercased(), b.lowercased()].sorted().joined(separator: "\u{0}")
        if found[key] == nil { found[key] = TeamMatch(w, b, key); order.append(key) }
        found[key]!.add(game)
    }
    return order.map { found[$0]! }
}
