import ChessEverCore
import ChessEverLive
import SwiftUI

/// The boards of one tournament, round by round, or a single game. Lists read
/// who plays whom at once and each position when its board comes near the glass;
/// the boards in play then follow live.
@MainActor @Observable
final class RoundBoards: Hashable {
    let tournament: Feed.Tournament?
    let live: LiveGames
    private(set) var rounds = [RoundBlock]()
    /// Of team rounds only: the matches, and the boards that belong to none.
    private(set) var matches = [String: [TeamMatch]]()
    private(set) var withoutMatch = [String: [GameRow]]()
    private var several: Bool { Set(rounds.map(\.tourId)).count > 1 }
    private(set) var hasLoaded = false
    private(set) var hasFailed = false
    private var read = [String: GameRow]()
    /// The boards in play near the one on screen: only these are followed live.
    private(set) var listening = [String]()
    @ObservationIgnored private var center: String?
    @ObservationIgnored private var wanted = Set<String>()
    @ObservationIgnored private var asking = false
    @ObservationIgnored private var loaded = Date.distantPast
    private let feed: Feed
    private let only: String?

    init(tournament: Feed.Tournament?, only: String? = nil, feed: Feed) {
        self.tournament = tournament; self.only = only; self.feed = feed
        live = LiveGames(feed: feed)
        listening = only.map { [$0] } ?? []
    }

    /// The board on screen. The live ones around it change only when it comes close
    /// to the edge of what is followed, not with every board that scrolls by.
    func look(at id: String?) {
        guard only == nil, let id, ids.contains(id) else { return }
        center = id
        listen()
    }

    private func listen() {
        let ids = ids, at = center.flatMap(ids.firstIndex(of:)) ?? 0
        func playing(within reach: Int) -> [String] { ids[max(0, at - reach)..<min(ids.count, at + reach + 1)].filter { game($0)?.isPlaying == true } }
        guard !ids.isEmpty, listening.isEmpty || !Set(playing(within: 2)).isSubset(of: listening) else { return }
        listening = playing(within: 6)
    }

    /// Every board in the order of the list, for swiping from one to the next.
    var ids: [String] { only.map { [$0] } ?? rounds.flatMap { r in ((matches[r.id] ?? []).flatMap(\.games) + (withoutMatch[r.id] ?? r.games)).map(\.id) } }

    /// "Women · Round 9" when the tournament has several sections.
    func title(of round: RoundBlock) -> String { several ? "\(round.label) · \(round.name)" : round.name }
    func short(_ round: RoundBlock) -> String { several ? "\(round.label) · \(round.short)" : round.short }

    /// The sections with boards, strongest first.
    var sections: [(id: String, label: String)]? {
        var seen = Set<String>()
        return rounds.sorted { $0.rank < $1.rank }.filter { seen.insert($0.tourId).inserted }.map { ($0.tourId, $0.label) }
    }

    func game(_ id: String) -> GameRow? {
        live.games.first { $0.id == id } ?? read[id] ?? rounds.lazy.flatMap(\.games).first { $0.id == id }
    }

    /// Runs while the page is up, and starts again when `listening` changes. The taps
    /// for followed players come from the app's own stream, or each would come twice.
    func run() async {
        if let tournament, Date.now.timeIntervalSince(loaded) > 60 {
            do {
                let found = try await feed.rounds(of: tournament)
                (matches, withoutMatch) = ([:], [:])
                for round in found {
                    guard let own = teamMatches(round.games) else { continue }
                    let inside = Set(own.flatMap(\.games).map(\.id))
                    (matches[round.id], withoutMatch[round.id]) = (own, round.games.filter { !inside.contains($0.id) })
                }
                rounds = found
                loaded = .now
                hasFailed = false
            } catch { hasFailed = !Task.isCancelled }
            hasLoaded = true
        }
        let before = listening
        listen()
        guard listening == before else { return }
        // What was followed so far stays on its board when the list moves on.
        for row in live.games { read[row.id] = row }
        if !live.games.isEmpty { try? await Task.sleep(for: .milliseconds(300)) }
        let near = listening
        if !near.isEmpty, !Task.isCancelled { await live.run(followed: []) { try await $0.games(near) } }
    }

    /// Boards that come on screen together are asked for together.
    func need(_ id: String) {
        guard read[id] == nil, !live.games.contains(where: { $0.id == id }) else { return }
        wanted.insert(id)
        guard !asking else { return }
        asking = true
        Task {
            try? await Task.sleep(for: .milliseconds(60))
            let ids = wanted
            (wanted, asking) = ([], false)
            for row in (try? await feed.games(Array(ids))) ?? [] { read[row.id] = row }
        }
    }

    nonisolated static func == (a: RoundBoards, b: RoundBoards) -> Bool { a === b }
    nonisolated func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}
