import ChessEverCore
import ChessEverLive
import SwiftUI

/// One tournament as a list of boards, one to a screen, round after round.
struct TournamentPage: View {
    let boards: RoundBoards
    let open: (String) -> Void
    @State private var at: String?
    @Environment(WatchModel.self) private var model
    @Environment(\.glass) private var glass
    @Environment(\.displayScale) private var scale
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let round = at.flatMap { at in boards.rounds.first { $0.id == at || $0.games.contains { $0.id == at } } }
        ScrollView {
            LazyVStack(spacing: 0) {
                if let tournament = boards.tournament { TournamentCard(tournament: tournament, isHeading: true).padding(.bottom, 6).id("top") }
                if boards.rounds.isEmpty {
                    if boards.hasFailed { Note("No connection. ChessEver tries again by itself.") }
                    else if boards.hasLoaded { Note("Boards have not been published yet.") } else { ProgressView().padding(12) }
                }
                ForEach(boards.rounds) { round in
                    RoundHeading(round: round, playing: round.games.count { boards.game($0.id)?.isPlaying == true }).padding(.bottom, 6).id(round.id)
                    ForEach(round.games) { game in
                        Button { open(game.id) } label: { BoardTile(game: boards.game(game.id) ?? game, side: side) }
                            .buttonStyle(Press(fills: false)).padding(.bottom, 16)
                            .onAppear { boards.need(game.id) }.id(game.id)
                    }
                }
                if let tour = boards.rounds.first?.tourId {
                    NavigationLink { TablePage(tourId: tour) } label: { RowLabel("Standings", icon: "person.2") }.buttonStyle(Press()).padding(.bottom, 6)
                }
                Button { dismiss() } label: { RowLabel("Back to Current", icon: "chevron.backward", leads: false) }.buttonStyle(Press())
            }
            .scrollTargetLayout()
            .padding(.horizontal, 5)
        }
        .contentMargins(.top, glass.band + 4, for: .scrollContent).contentMargins(.bottom, 16, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned).scrollPosition(id: $at, anchor: .top).scrollIndicators(.hidden)
        .ignoresSafeArea()
        .overlay { ClockVeil().ignoresSafeArea() }
        .overlay(alignment: .topLeading) {
            // Clear of the glass's round corner.
            Text(round?.short ?? "").type(13, .semibold).foregroundStyle(Color.ink).lineLimit(1)
                .frame(width: glass.size.width * 0.5, height: 20, alignment: .leading)
                .position(x: 20 + glass.size.width * 0.25, y: timeLine).opacity(at == "top" ? 0 : 1).ignoresSafeArea().allowsHitTesting(false)
        }
        .overlay {
            if let round, let at { Spine(games: round.games.map { ($0.id == at, boards.game($0.id)?.isPlaying == true) }).ignoresSafeArea() }
        }
        .background(.black)
        .whileAwake { await boards.run(followed: model.followed) }
        .environment(\.feedIsOffline, boards.live.isOffline)
    }

    /// One whole game fits the glass: two lines and the board.
    private var side: CGFloat {
        let room = glass.size.height - glass.band - glass.foot - 6 - 32 - 8
        return BoardView.side(fitting: min(glass.size.width - 10, max(72, room)), scale: scale)
    }
}

/// Which round follows and where it stands.
private struct RoundHeading: View {
    let round: Feed.Round
    let playing: Int

    var body: some View {
        let total = round.games.count, done = round.games.count { $0.isFinished }
        VStack(alignment: .leading, spacing: 1) {
            Text(round.title).type(15, .bold).foregroundStyle(Color.ink).lineLimit(2)
            Text(playing > 0 ? (playing == total ? "\(playing) live" : "\(playing) of \(total) live") : done == total ? "Finished"
                 : done > 0 ? "\(done) of \(total) finished" : round.start.flatMap(nextRoundText)?.replacingOccurrences(of: "Next round", with: "Starts") ?? "Pairings")
                .type(12, playing > 0 ? .semibold : .regular).foregroundStyle(playing > 0 ? Color.ink : .quiet)
        }
        .padding(.horizontal, 11).padding(.vertical, 7).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 14)).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }
}

private struct BoardTile: View {
    let game: GameRow
    let side: CGFloat
    @Environment(\.glass) private var glass

    var body: some View {
        // On the smallest glass a name needs more than the board's width.
        let line = max(side, min(glass.size.width - 32, 134))
        VStack(spacing: 4) {
            PlayerLine(game: game, side: .black).frame(width: line)
            BoardView(fen: game.fen ?? "8/8/8/8/8/8/8/8 w - - 0 1", lastMove: game.lastMove).frame(width: side, height: side)
            PlayerLine(game: game, side: .white).frame(width: line)
        }
        .frame(maxWidth: .infinity).contentShape(Rectangle())
        .accessibilityElement(children: .combine).accessibilityHint("Opens the game")
    }
}

/// The index by the Crown: a mark for each board of the round, the live ones
/// lit, the one in view white and wider.
private struct Spine: View {
    let games: [(here: Bool, live: Bool)]
    @Environment(\.glass) private var glass

    var body: some View {
        Canvas { context, size in
            guard games.count > 1 else { return }
            let gap: CGFloat = games.count > 40 ? 1 : 2, n = CGFloat(games.count)
            let tick = min(7, max(2, (size.height - gap * (n - 1)) / n))
            var y = (size.height - tick * n - gap * (n - 1)) / 2
            for game in games {
                let width: CGFloat = game.here ? 8 : 4
                context.fill(Path(roundedRect: CGRect(x: size.width - width, y: y, width: width, height: tick), cornerRadius: tick / 2),
                             with: .color(game.here ? .ink : Color(rgb: game.live ? 0x6F8A5B : 0x3A4237)))
                y += tick + gap
            }
        }
        .frame(width: 10).padding(.top, glass.band + 4).padding(.bottom, glass.foot + 10).padding(.trailing, 2)
        .frame(maxWidth: .infinity, alignment: .trailing).allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// What a row says: an icon, one line, and an arrow when it leads somewhere.
struct RowLabel: View {
    let text: String
    let icon: String
    var leads = true
    init(_ text: String, icon: String, leads: Bool = true) { self.text = text; self.icon = icon; self.leads = leads }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 15)).foregroundStyle(Color.quiet).frame(width: 20)
            Text(text).type(16, .medium).foregroundStyle(Color.ink).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            if leads { Image(systemName: "chevron.forward").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.quiet) }
        }
        .padding(11).frame(minHeight: 48).contentShape(Rectangle())
    }
}
