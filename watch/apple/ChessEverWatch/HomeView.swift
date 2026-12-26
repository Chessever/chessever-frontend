import ChessEverCore
import SwiftUI
import WatchKit

/// Every live game at a glance, the reader's own players first.
struct HomeView: View {
    @Environment(WatchModel.self) private var model
    @State private var open = [String]()
    @Namespace private var boards

    var body: some View {
        NavigationStack(path: $open) {
            ScrollView {
                TitleLine(text: model.live?.isOffline == true ? "Offline" : "Live")
                LazyVStack(spacing: GameRowMetrics.gap) {
                    ForEach(model.games) { game in
                        NavigationLink(value: game.id) { GameRowView(game: game, boards: boards) }.buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 5)
                if model.followed.isEmpty {
                    Text("Follow players on your iPhone to see them first").font(.inter(12)).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center).padding(.top, 10).padding(.horizontal, 12)
                }
            }
            .ignoresSafeArea(edges: .top)
            .toolbar(.hidden, for: .navigationBar)
            .overlay { if model.games.isEmpty { QuietView().background(.black) } }
            .testWristDown()
            .navigationDestination(for: String.self) { id in
                GamePager(first: id).navigationTransition(.zoom(sourceID: id, in: boards))
            }
        }
        .onOpenURL { url in
            if url.host() == "game" { model.ask(for: url.lastPathComponent) } else { open = [] }
        }
        .onChange(of: model.askedGame, initial: true) { if let id = model.askedGame?.id { open = [id] } }
        #if DEBUG
        .onChange(of: model.games.isEmpty) {
            if let i = UserDefaults.standard.object(forKey: "open").flatMap({ Int("\($0)") }), open.isEmpty, model.games.count > i {
                open = [model.games[i].id]
            }
        }
        #endif
    }
}

/// A page's name on the same line as the time; it scrolls away with the page.
struct TitleLine: View {
    let text: String

    var body: some View {
        Text(text).font(.inter(15, .bold))
            .frame(maxWidth: .infinity, alignment: .leading)
            .containerRelativeFrame(.horizontal) { width, _ in width * 0.79 }
            .frame(height: 24).padding(.top, timeLine - 12)
            .accessibilityAddTraits(.isHeader)
    }
}

/// What a list row is made of. Where it goes is `GameRowLayout`'s business.
private struct GameRowView: View {
    let game: GameRow
    let boards: Namespace.ID
    @Environment(WatchModel.self) private var model

    var body: some View {
        let fen = game.fen ?? "8/8/8/8/8/8/8/8 w - - 0 1"
        let evaluation = model.evaluation(of: fen)
        GameRowLayout {
            BoardView(fen: fen, lastMove: game.lastMove).matchedTransitionSource(id: game.id, in: boards)
        } bar: {
            EvalBar(evaluation: evaluation)
        } top: {
            line(.black)
        } middle: {
            HStack {
                Text(model.lastMove(of: game) ?? "")
                Spacer(minLength: 4)
                Text(game.isFinished ? "" : evaluation?.label ?? "")
            }
            .font(.inter(11)).foregroundStyle(.secondary).lineLimit(1)
        } bottom: {
            line(.white)
        }
        .task(id: fen) {
            async let score: Void = model.evaluate(fen)
            await model.catchUp(game)
            await score
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the game")
    }

    private func line(_ side: Side) -> some View {
        HStack(spacing: 4) {
            PlayerName(game: game, side: side, followed: Set(model.followed), showsFlag: false)
            Spacer(minLength: 0)
            PlayerClock(game: game, side: side, size: 12.5)
        }
    }
}

/// Three rows fit under the title on every watch, clear of the corners.
@MainActor private enum GameRowMetrics {
    static let gap: CGFloat = 8
    static let side = min(60, (WKInterfaceDevice.current().screenBounds.height - timeLine - 12 - gap * 2 - 13) / 3)
}

/// A row: board, bar, and three lines beside them.
private struct GameRowLayout<Board: View, Bar: View, Top: View, Middle: View, Bottom: View>: View {
    @ViewBuilder var board: Board
    @ViewBuilder var bar: Bar
    @ViewBuilder var top: Top
    @ViewBuilder var middle: Middle
    @ViewBuilder var bottom: Bottom
    @Environment(\.displayScale) private var scale

    var body: some View {
        let side = BoardView.side(fitting: GameRowMetrics.side, scale: scale)
        HStack(spacing: 0) {
            board.frame(width: side, height: side)
            bar.frame(width: 3, height: side).padding(.horizontal, 3)
            VStack(alignment: .leading, spacing: 0) {
                top
                Spacer(minLength: 0)
                middle
                Spacer(minLength: 0)
                bottom
            }
            .padding(.leading, 3).frame(minHeight: side)
        }
        .contentShape(Rectangle())
    }
}
