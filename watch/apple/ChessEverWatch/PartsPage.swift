#if DEBUG
import ChessEverCore
import ChessEverLive
import SwiftUI

/// Shows the building blocks one at a time, for the Simulator only:
/// `-part live|replay|quiet|edge|boards`, with `-down YES` as with the wrist
/// down. Not a layout proposal.
struct PartsPage: View {
    let part: String
    @State private var phone = Phone()
    @State private var live: LiveGames?
    @State private var evaluation: Evaluation?
    @State private var replay = Replay()
    @State private var next: Feed.NextRound?
    @State private var quiet: Feed.QuietPosition?
    @State private var note = "Loading"
    @Environment(\.scenePhase) private var phase
    @Environment(\.isLuminanceReduced) private var dimmed

    private var feed: Feed { .make(phone.account) }
    private var awake: Bool { phase == .active && !dimmed }

    var body: some View {
        Group {
            switch part {
            case "replay": replayPart
            case "quiet": quietPart
            case "boards": boards
            default: livePart
            }
        }
        .transformEnvironment(\.isLuminanceReduced) { $0 = $0 || UserDefaults.standard.bool(forKey: "down") }
        .environment(\.boardLook, BoardLook(theme: phone.account?.boardThemeIndex, pieces: phone.account?.pieceStyleIndex))
    }

    @ViewBuilder private var livePart: some View {
        ZStack {
            if part == "edge" { EvalEdge(evaluation: evaluation).ignoresSafeArea() }
            if let game = live?.games.first, let fen = game.fen {
                VStack(spacing: 2) {
                    PlayerClock(game: game, side: .black)
                    HStack(spacing: 3) {
                        if part != "edge" { EvalBar(evaluation: evaluation).frame(width: 4) }
                        BoardView(fen: fen, lastMove: game.lastMove)
                    }
                    PlayerClock(game: game, side: .white)
                    Text(live?.isCurrent == true ? "current" : "last known").font(.system(size: 9)).foregroundStyle(.secondary)
                }
                .task(id: fen) { evaluation = try? await feed.evaluation(of: fen) }
            } else {
                Text(live?.hasLoaded == true ? "No live game" : note)
            }
        }
        // Up: listen. Down: stop at once and keep the last position.
        .task(id: awake) {
            guard awake else { return }
            let games = live ?? LiveGames(feed: feed)
            games.onSignal = { $0.play() }
            live = games
            await games.run(followed: phone.account?.followed ?? [])
        }
    }

    @ViewBuilder private var replayPart: some View {
        VStack(spacing: 4) {
            if let shown = replay.shown {
                Text(shown.label).font(.system(size: 13, weight: .bold))
                BoardView(fen: shown.fen, lastMove: shown.uci).modifier(CrownReplay(replay: $replay))
                EvalGraph(replay: replay).frame(height: 24)
            } else { Text(note) }
        }
        .task {
            do {
                let game = try await feed.liveGames(followed: phone.account?.followed ?? []).first
                replay.update(try await feed.replay(game?.id ?? ""))
            } catch { note = "\(error)" }
        }
    }

    @ViewBuilder private var quietPart: some View {
        VStack(spacing: 4) {
            if let next, let start = next.start {
                Text(start, style: .relative).font(.system(size: 20, weight: .bold))
                Text("\(next.event), \(next.name)").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            if let quiet {
                BoardView(fen: quiet.position.fen, lastMove: quiet.position.uci, flipped: quiet.position.fen.contains(" b "))
                Text(quiet.position.fen.contains(" w ") ? "White to move" : "Black to move").font(.system(size: 12, weight: .bold))
            } else { Text(note).font(.system(size: 10)) }
        }
        .task {
            do {
                next = try await feed.nextRound(followedEvents: phone.account?.eventIds ?? [])
                quiet = try await feed.quietPosition()
                note = "No position"
            } catch { note = "\(error)" }
        }
    }

    private var boards: some View {
        let fen = "1n1rr1k1/p2b1pbp/Pq4p1/1Bppp3/Q7/2P1PNBP/1P3PP1/R2R2K1 w - - 4 21"
        return LazyVGrid(columns: [GridItem(), GridItem()], spacing: 6) {
            ForEach([(9, 0), (0, 1), (2, 24), (7, 28)], id: \.0) { theme, pieces in
                BoardView(fen: fen, lastMove: "d6b6", look: BoardLook(theme: theme, pieces: pieces))
            }
        }
    }
}
#endif
