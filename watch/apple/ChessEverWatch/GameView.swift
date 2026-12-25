import ChessEverCore
import SwiftUI

/// The live games side by side: swipe for the next one.
struct GamePager: View {
    @State private var shown: String
    @Environment(WatchModel.self) private var model

    init(first: String) { _shown = State(initialValue: first) }

    var body: some View {
        TabView(selection: $shown) {
            ForEach(model.games) { game in
                GameView(game: game, active: game.id == shown) { shown = next(after: game.id) }.tag(game.id)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .ignoresSafeArea()
        .toolbar(.hidden, for: .navigationBar)
    }

    private func next(after id: String) -> String {
        let ids = model.games.map(\.id)
        return ids.firstIndex(of: id).map { ids[($0 + 1) % ids.count] } ?? id
    }
}

/// One game: live at its last move, or gone through with the Crown.
struct GameView: View {
    let game: GameRow
    let active: Bool
    let showNext: () -> Void
    @State private var replay = Replay()
    @Environment(WatchModel.self) private var model

    private var reviewing: Bool { !replay.followsGame }
    private var fen: String { (reviewing ? replay.shown?.fen : nil) ?? game.fen ?? "8/8/8/8/8/8/8/8 w - - 0 1" }

    var body: some View {
        let evaluation = (reviewing ? replay.shown?.eval : nil) ?? model.evaluation(of: fen)
        LiveBoardLayout {
            if reviewing {
                Text(replay.shown?.label ?? "").font(.inter(14, .bold))
            } else {
                HStack(spacing: 6) { PlayerName(game: game, side: .black, followed: followed); PlayerClock(game: game, side: .black, size: 13) }
            }
        } bar: {
            EvalBar(evaluation: evaluation)
        } board: {
            BoardView(fen: fen, lastMove: reviewing ? replay.shown?.uci : game.lastMove)
                .overlay { steps }
        } bottom: {
            // Tap, or tap two fingers together: back to the newest move, and
            // from there to the next game.
            Button(action: { if reviewing { replay.go(to: replay.last) } else { showNext() } }) {
                if reviewing {
                    EvalGraph(replay: replay)
                } else {
                    HStack { PlayerName(game: game, side: .white, followed: followed); Spacer(minLength: 4); PlayerClock(game: game, side: .white) }
                }
            }
            .buttonStyle(.plain)
            .handGestureShortcut(.primaryAction, isEnabled: active)
            .accessibilityHint(reviewing ? "Shows the newest move" : "Shows the next game")
        }
        .modifier(CrownReplay(replay: $replay, active: active))
        .testWristDown()
        .task(id: fen) { if active { await model.evaluate(fen) } }
        .task(id: active) { if active, replay.positions.isEmpty { await load() } }
        .onChange(of: game.fen) { if !replay.positions.isEmpty, !replay.follow(game) { Task { await load() } } }
    }

    private var followed: Set<Int> { Set(model.followed) }

    /// The halves of the board step back and forward, for hands off the Crown.
    private var steps: some View {
        HStack(spacing: 0) {
            ForEach([-1, 1], id: \.self) { step in
                Color.clear.contentShape(Rectangle()).onTapGesture { replay.go(to: replay.index + step) }
            }
        }
        .accessibilityHidden(true)
    }

    private func load() async {
        guard let moves = try? await model.feed.replay(game.id) else { return }
        replay.update(moves)
        _ = replay.follow(game)
    }
}

/// Board as large as the glass allows, one line above it beside the time and
/// one below. Swap this to change how a game looks.
struct LiveBoardLayout<Top: View, Bar: View, Board: View, Bottom: View>: View {
    @ViewBuilder var top: Top
    @ViewBuilder var bar: Bar
    @ViewBuilder var board: Board
    @ViewBuilder var bottom: Bottom
    @Environment(\.displayScale) private var scale

    var body: some View {
        GeometryReader { glass in
            let size = glass.size, line = size.height * 0.143, foot = size.height * 0.117
            let side = BoardView.side(fitting: min(size.width - 14, size.height - line - foot), scale: scale)
            let left = (size.width - side - 7) / 2
            // The rounded corners take this much from both lines.
            let inset = size.width * 0.105
            ZStack(alignment: .topLeading) {
                top.frame(width: size.width - inset - size.width * 0.32, height: 20, alignment: .leading)
                    .position(x: inset + (size.width - inset - size.width * 0.32) / 2, y: timeLine)
                bar.frame(width: 4, height: side).offset(x: left, y: line)
                board.frame(width: side, height: side).offset(x: left + 7, y: line)
                bottom.frame(width: size.width - inset * 2, height: foot - 5)
                    .position(x: size.width / 2, y: line + side + (size.height - line - side) / 2 - 1)
            }
        }
        .ignoresSafeArea()
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}
