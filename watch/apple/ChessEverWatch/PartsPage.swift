#if DEBUG
import ChessEverCore
import ChessEverLive
import SwiftUI
import WatchKit
import WidgetKit

/// The face cards in their real sizes, one state below the other.
private struct FacePart: View {
    let feed: Feed
    @State private var entries = [FaceEntry]()
    /// Apple's card sizes for 42, 46 and 49 mm.
    private var size: CGSize {
        let width = WKInterfaceDevice.current().screenBounds.width
        return width < 200 ? CGSize(width: 176, height: 72.5) : width < 210 ? CGSize(width: 194, height: 80.5) : CGSize(width: 198, height: 81.5)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                ForEach(Array(entries.dropFirst(UserDefaults.standard.integer(forKey: "skip")).enumerated()), id: \.offset) { _, entry in
                    FaceCard(entry: entry).padding(.horizontal, 13).padding(.vertical, 11).frame(width: size.width, height: size.height)
                        .background(Color(rgb: 0x1A1A1C), in: RoundedRectangle(cornerRadius: 22))
                }
                HStack(spacing: 6) { ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in FaceDot(entry: entry).frame(width: 46, height: 46) } }
            }
        }
        .task {
            guard let game = try? await feed.games(["stub0"]).first else { return }
            let evaluation = try? await feed.evaluation(of: game.fen ?? ""), round = try? await feed.nextRound(followedEvents: [])
            func entry(_ content: FaceState.Content, _ followed: Int = 44_599_790) -> FaceEntry { FaceEntry(date: .now, content: content, followed: [followed]) }
            entries = [entry(.game(game.withTestClocks(4330, 2890), evaluation)), entry(.game(game.withTestClocks(4330, 2890), evaluation), 2_093_596),
                       entry(.game(game.withTestClocks(4330, 2890, status: "1-0"), nil))] + (round.map { [entry(.round($0))] } ?? [])
        }
    }
}

/// Shows the building blocks one at a time, for the Simulator only:
/// `-part live|replay|edge|boards|face`, with `-down YES` as with the wrist
/// down. Not a layout proposal.
struct PartsPage: View {
    let part: String
    @State private var phone = Phone()
    @State private var live: LiveGames?
    @State private var evaluation: Evaluation?
    @State private var replay = Replay()
    @State private var note = "Loading"
    @Environment(\.scenePhase) private var phase
    @Environment(\.isLuminanceReduced) private var dimmed

    private var feed: Feed { SharedStore.feed() }
    private var awake: Bool { phase == .active && !dimmed }

    var body: some View {
        Group {
            switch part {
            case "replay": replayPart
            case "face": FacePart(feed: feed)
            case "boards": boards
            default: livePart
            }
        }
        .testWristDown()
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
