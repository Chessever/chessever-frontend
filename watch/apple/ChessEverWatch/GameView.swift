import ChessEverCore
import ChessEverLive
import SwiftUI

/// The boards side by side: swipe for the next one.
struct GamePager: View {
    let boards: RoundBoards
    @State private var shown: String
    /// The board alone, or the whole page with arrows and clocks.
    @State private var alone = true
    @Environment(WatchModel.self) private var model

    init(boards: RoundBoards, first: String) { self.boards = boards; _shown = State(initialValue: first) }

    var body: some View {
        // Only the neighbours exist: a round can have hundreds of boards.
        let ids = boards.ids, i = ids.firstIndex(of: shown) ?? 0
        TabView(selection: $shown) {
            ForEach(ids.isEmpty ? [shown] : Array(ids[max(0, i - 1)...min(ids.count - 1, i + 1)]), id: \.self) { id in
                if let game = boards.game(id) {
                    GameView(game: game, active: id == shown, alone: $alone).onAppear { boards.need(id) }.tag(id)
                } else { ProgressView().tag(id) }
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never)).ignoresSafeArea().background(.black)
        .whileAwake { await boards.run(followed: model.followed) }
        .environment(\.feedIsOffline, boards.live.isOffline)
    }
}

/// A game as the board itself. It opens on the board alone; a touch or the Crown
/// brings clocks and arrows, and everything else is a finger scroll below.
struct GameView: View {
    let game: GameRow
    let active: Bool
    @Binding var alone: Bool
    @State private var replay = Replay()
    @State private var flipped = false
    @State private var answer: String?
    @Environment(WatchModel.self) private var model
    @Environment(\.glass) private var glass
    @Environment(\.displayScale) private var scale
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var still

    private var reviewing: Bool { !replay.followsGame }
    private var fen: String { (reviewing ? replay.shown?.fen : nil) ?? game.fen ?? "8/8/8/8/8/8/8/8 w - - 0 1" }
    /// Nil at the newest move, so the phone goes on following the game.
    private var shownFen: String? { reviewing ? replay.shown?.fen : nil }

    /// Both views' sizes, the board always on whole pixels.
    private struct Plan {
        let board: CGFloat, gutter: CGFloat, top: CGFloat, foot: CGFloat
        init(_ glass: Glass, alone: Bool, scale: CGFloat) {
            foot = max(glass.foot + 4, 12)
            let room = glass.size.height - glass.band - foot - 32 - 6 - 4, rise = max(0, min(19, glass.band - 4))
            let full = min(glass.size.width - 40, max(88, room))
            let wide = max(full, min(glass.size.width - 26, max(88, room + rise)))
            board = BoardView.side(fitting: alone ? wide : full, scale: scale)
            gutter = (glass.size.width - 10 - board) / 2
            top = glass.band + 2 - (alone ? rise : 0)
        }
    }

    var body: some View {
        let evaluation = (reviewing ? replay.shown?.eval : nil) ?? model.evaluation(of: fen)
        let plan = Plan(glass, alone: alone, scale: scale), inset = isTiny ? 14 : max(plan.gutter, 12)
        ScrollView {
            VStack(spacing: 0) {
                VStack(spacing: 3) {
                    PlayerLine(game: game, side: flipped ? .white : .black, flagWidth: 16, showsClock: !alone)
                        .padding(.leading, inset).padding(.trailing, alone ? max(inset, glass.size.width * 0.36) : inset)
                    HStack(spacing: 4) {
                        EngineBar(evaluation: evaluation, flipped: flipped).frame(width: 6, height: plan.board)
                        BoardView(fen: fen, lastMove: reviewing ? replay.shown?.uci : game.lastMove, flipped: flipped).frame(width: plan.board, height: plan.board)
                    }
                    .frame(maxWidth: .infinity).overlay { arrows(plan.gutter).opacity(alone ? 0 : 1) }
                    PlayerLine(game: game, side: flipped ? .black : .white, flagWidth: 16, showsClock: !alone).padding(.horizontal, inset)
                }
                .padding(.top, plan.top).frame(height: glass.size.height, alignment: .top)
                .contentShape(Rectangle()).onTapGesture { alone.toggle() }
                .accessibilityAction(named: "Open on iPhone") { openOnPhone() }
                below
            }
            .modifier(CrownReplay(replay: $replay, active: active))
        }
        .scrollDisabled(alone).scrollIndicators(.hidden).ignoresSafeArea()
        .animation(still ? nil : .smooth(duration: 0.42), value: alone)
        .overlay { if !alone { ClockVeil().ignoresSafeArea() } }
        .simultaneousGesture(DragGesture(minimumDistance: 20).onEnded { if alone, abs($0.translation.height) > abs($0.translation.width) { alone = false } })
        .onChange(of: replay.index) { if alone, reviewing { alone = false } }
        .task(id: fen) { if active { await model.evaluate(fen) } }
        .task(id: "\(active) \(game.fen ?? "")") { if active { await model.catchUp(game) } }
        .onChange(of: model.histories[game.id]?.positions.count, initial: true) {
            if let moves = model.histories[game.id]?.positions { replay.update(moves) }
        }
        .userActivity(NSUserActivityTypeBrowsingWeb, isActive: active) { $0.webpageURL = gameLink(game.id, fen: shownFen) }
    }

    /// In the gutters beside the board, covering no square. A hold goes to the
    /// first or the newest move.
    private func arrows(_ gutter: CGFloat) -> some View {
        HStack {
            arrow("chevron.left", "Previous move", gutter, enabled: replay.index > 0) { replay.go(to: $0 ? 0 : replay.index - 1) }
            Spacer()
            arrow("chevron.right", "Next move", gutter, enabled: replay.index < replay.last) { replay.go(to: $0 ? replay.last : replay.index + 1) }
        }
    }

    private func arrow(_ icon: String, _ label: String, _ gutter: CGFloat, enabled: Bool, go: @escaping (_ far: Bool) -> Void) -> some View {
        Image(systemName: icon).font(.system(size: 15, weight: .medium)).foregroundStyle(Color.ink.opacity(enabled ? 0.85 : 0.3))
            .frame(width: gutter).frame(width: max(44, gutter + 22), alignment: icon == "chevron.left" ? .leading : .trailing).frame(maxHeight: .infinity)
            .contentShape(Rectangle()).onTapGesture { go(false) }.onLongPressGesture { go(true) }
            .allowsHitTesting(!alone).accessibilityLabel(label).accessibilityAddTraits(.isButton)
    }

    private var below: some View {
        VStack(spacing: 6) {
            Text([(reviewing ? replay.shown?.label : model.lastMove(of: game)) ?? "", reviewing ? "" : game.isFinished ? (game.status ?? "").replacingOccurrences(of: "1/2", with: "½") : "Live"]
                .filter { !$0.isEmpty }.joined(separator: " · ")).type(12, .semibold).foregroundStyle(Color.ink).padding(.bottom, 2)
            ForEach(flipped ? [Side.white, .black] : [.black, .white], id: \.self) { side in
                if let player = game.player(side) {
                    NavigationLink {
                        PlayerPage(name: player.name ?? "", fide: player.fideId.map { Int($0) } ?? 0, federation: player.fed, tourId: game.tourId ?? "")
                    } label: { PlayerRow(game: game, side: side) }
                    .buttonStyle(Press()).disabled((player.fideId ?? 0) <= 0 || game.tourId == nil)
                }
            }
            Button { flipped.toggle() } label: { RowLabel(flipped ? "White at bottom" : "Black at bottom", icon: "arrow.up.arrow.down", leads: false) }.buttonStyle(Press())
            Button { openOnPhone() } label: { RowLabel("Open on iPhone", icon: "iphone", leads: false) }.buttonStyle(Press())
            if let answer { Note(answer) }
            Button { dismiss() } label: { RowLabel("Back to boards", icon: "chevron.backward", leads: false) }.buttonStyle(Press())
        }
        .padding(.horizontal, 12).padding(.bottom, 20)
    }

    private func openOnPhone() {
        Task { answer = await model.phone.open(game.id, fen: shownFen) ? "Open on your iPhone." : "Not reached. Look for ChessEver in your iPhone's app switcher." }
    }
}

/// A player with their side, flag, rating and clock.
private struct PlayerRow: View {
    let game: GameRow
    let side: Side
    @Environment(\.glass) private var glass

    var body: some View {
        let player = game.player(side)
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 3) {
                Text(player?.name ?? "").type(16, .medium).foregroundStyle(Color.ink).lineLimit(2)
                HStack(spacing: glass.size.width < 180 ? 4 : 6) {
                    if let piece = Piece(letter: side == .white ? 75 : 107), let king = Pictures.piece(pieceSet(at: nil), piece, pixels: 45) { Image(decorative: king, scale: 1).resizable().frame(width: 15, height: 15) }
                    Flag(federation: player?.fed, height: 14)
                    if let rating = player?.rating, rating > 0 { Text(String(Int(rating))).type(12).foregroundStyle(Color.quiet).lineLimit(1).fixedSize() }
                    Spacer(minLength: 0)
                    ScoreClock(game: game, side: side)
                }
            }
            Image(systemName: "chevron.forward").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.quiet)
        }
        .multilineTextAlignment(.leading).padding(11).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
}

/// White's share grows from White's side; a notch marks an even game. Unknown is an empty track.
struct EngineBar: View {
    let evaluation: Evaluation?
    var flipped = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        GeometryReader { box in
            Color(rgb: 0x36402F).overlay(alignment: flipped ? .top : .bottom) {
                if let evaluation { Color(rgb: 0xDCE3D7).frame(height: box.size.height * evaluation.whiteShare) }
            }
            .overlay { if evaluation != nil { Color(rgb: 0x7D8778).frame(height: 1) } }
        }
        .clipShape(RoundedRectangle(cornerRadius: 3)).animation(still ? nil : .smooth(duration: 0.3), value: evaluation)
        .accessibilityElement().accessibilityLabel("Engine").accessibilityValue(evaluation?.label ?? "Unknown")
    }
}
