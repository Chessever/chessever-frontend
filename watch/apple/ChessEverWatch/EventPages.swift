import ChessEverCore
import ChessEverLive
import SwiftUI

/// A page with a title and rows, and a way back above it.
struct RowsPage<Rows: View>: View {
    let title: String
    @ViewBuilder var rows: Rows
    @Environment(\.glass) private var glass
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                Button { dismiss() } label: {
                    HStack(spacing: 4) { Image(systemName: "chevron.backward").font(.system(size: 15)); Text("Back").type(16) }
                        .foregroundStyle(Color.ink).frame(minHeight: 36, alignment: .leading).padding(.trailing, 20).contentShape(Rectangle())
                }
                .buttonStyle(Press(fills: false)).padding(.leading, 11).padding(.bottom, -6)
                Text(title).type(21, .bold).foregroundStyle(Color.ink).padding(.horizontal, 11).padding(.bottom, 6).accessibilityAddTraits(.isHeader)
                rows
            }
            .padding(.horizontal, 5).padding(.top, glass.band + 4).padding(.bottom, 16)
        }
        .ignoresSafeArea().overlay { ClockVeil().ignoresSafeArea() }.background(.black).toolbar(.hidden, for: .navigationBar)
    }
}

/// Everybody in a section with rank, rating and score.
struct TablePage: View {
    let tourId: String
    @State private var onlyFollowed = false
    @Environment(WatchModel.self) private var model

    var body: some View {
        let event = model.events[tourId], table = table(event?.players ?? []), followed = Set(model.followed)
        let shown = onlyFollowed ? table.filter { $0.fideId.map(followed.contains) ?? false } : table
        RowsPage(title: "Players & scores") {
            if model.phone.account?.userId != nil, !table.isEmpty {
                Button { onlyFollowed.toggle() } label: { RowLabel(onlyFollowed ? "Show all players" : "Show followed players", leads: false) }.buttonStyle(Press())
            }
            if event == nil { ProgressView().frame(maxWidth: .infinity) } else if table.isEmpty { Note("Standings have not been published yet.") }
            else if shown.isEmpty { Note("No followed players in this section.") }
            ForEach(shown) { player in
                NavigationLink { PlayerPage(name: player.name, fide: player.fideId ?? 0, tourId: tourId) } label: {
                    HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(player.name).type(16, .medium).foregroundStyle(Color.ink).lineLimit(2)
                            HStack(spacing: 6) {
                                Flag(federation: player.fed, height: 14)
                                Text(details(player)).type(12).foregroundStyle(Color.quiet).lineLimit(1).minimumScaleFactor(0.75)
                            }
                        }
                        .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                        if player.fideId.map(followed.contains) ?? false { Image(systemName: "star.fill").font(.system(size: 12)).foregroundStyle(Color.ink) }
                        else { Chevron() }
                    }
                    .padding(11).frame(minHeight: 48).contentShape(Rectangle()).accessibilityElement(children: .combine)
                }
                .buttonStyle(Press()).disabled(player.fideId == nil)
            }
        }
        .whileAwake { await model.loadEvent(tourId) }
    }

    private func details(_ p: Standing) -> String {
        [p.rank.map { "#\($0)" }, p.title.flatMap { $0.isEmpty ? nil : $0 }, p.rating.map(String.init), p.score == nil ? nil : standingScore(p)]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

/// `8½ / 11`.
private func standingScore(_ p: Standing) -> String { (p.score.map(scoreText) ?? "") + (p.played.map { " / \($0)" } ?? "") }

/// One player's tournament: the score large, then game by game.
struct PlayerPage: View {
    let name: String
    let fide: Int
    let tourId: String
    @State private var games: [(game: GameRow, round: String)]?
    @Environment(WatchModel.self) private var model

    var body: some View {
        let player = model.events[tourId]?.players?.first { $0.fideId == fide }
        RowsPage(title: name) {
            if let player {
                Text(player.score == nil ? "Score unavailable" : standingScore(player)).type(32, .semibold).foregroundStyle(Color.ink)
                    .lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 11).padding(.bottom, 6)
                if let rank = player.rank { Note("Rank \(rank)") }
                let figures = [player.performance.map { "Performance \($0)" }, player.ratingDiff.map { "Rating \($0 >= 0 ? "+" : "")\($0)" }].compactMap { $0 }
                if !figures.isEmpty { Note(figures.joined(separator: "\n")) }
            }
            if let games {
                if games.isEmpty { Note("No individual games have been published.") }
                ForEach(games, id: \.game.id) { entry in
                    let side: Side = entry.game.player(.white)?.fideId.map { Int($0) } == fide ? .white : .black
                    NavigationLink { GamePager(boards: model.boards(ofGame: entry.game.id), first: entry.game.id).toolbar(.hidden, for: .navigationBar) } label: {
                        HStack(spacing: 9) {
                            ResultMark(game: entry.game, side: side).frame(width: 30)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(entry.game.player(side.opposite)?.name ?? "Opponent unavailable").type(16, .medium).foregroundStyle(Color.ink).lineLimit(2)
                                Text("\(entry.round) · \(side == .white ? "White" : "Black")").type(12).foregroundStyle(Color.quiet).lineLimit(1)
                            }
                            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                            Chevron()
                        }
                        .padding(11).frame(minHeight: 48).contentShape(Rectangle()).accessibilityElement(children: .combine)
                    }
                    .buttonStyle(Press())
                }
            } else { ProgressView().frame(maxWidth: .infinity) }
        }
        .whileAwake {
            if model.events[tourId] == nil { await model.loadEvent(tourId) }
            games = (try? await model.feed.scorecard(of: fide, in: tourId)) ?? games
        }
    }
}

/// A result as a scoresheet has it, in the phone's result colours.
struct ResultMark: View {
    let game: GameRow
    let side: Side
    var size: CGFloat = 30

    var body: some View {
        if let score = game.score(side) {
            Text(score).type(size, .bold).foregroundStyle(score == "1" ? Color.brand : score == "0" ? .lost : .drawn).lineLimit(1)
                .accessibilityLabel(score == "1" ? "Won" : score == "0" ? "Lost" : "Drew")
        } else if game.isPlaying { Text("Live").type(12, .bold).foregroundStyle(Color.ink).lineLimit(1).fixedSize() }
        else { Text("–").type(size, .bold).foregroundStyle(Color(rgb: 0x4F584C)).accessibilityLabel("Scheduled") }
    }
}

struct Chevron: View {
    var body: some View { Image(systemName: "chevron.forward").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.quiet) }
}

/// Who is signed in on the phone, and what it told the watch.
struct MyPhonePage: View {
    @State private var message: String?
    @Environment(WatchModel.self) private var model

    var body: some View {
        let account = model.phone.account, signedIn = account?.userId != nil
        RowsPage(title: "My iPhone") {
            Note(signedIn ? account?.name ?? "Signed in" : "Sign in to ChessEver on iPhone.")
            RowLabel(model.phone.isReachable ? "iPhone connected" : "iPhone unavailable", leads: false).background(Color.surface, in: RoundedRectangle(cornerRadius: 14))
            if signedIn {
                fact("Favorites from iPhone", "\(account?.playerNames?.count ?? account?.playerIds?.count ?? 0) followed players")
                ForEach([("favorite_event_alerts", "Event alerts"), ("favorite_player_alerts", "Player alerts"), ("heads_up_alerts", "Round reminders")], id: \.0) { key, label in
                    fact(label, account?.preferences?[key].map { $0 ? "On" : "Off" })
                }
            }
            Button {
                message = model.phone.isReachable ? "Sync requested" : "Open ChessEver on your iPhone, then try again."
                model.phone.askForNews()
            } label: { RowLabel("Sync with iPhone", icon: "arrow.clockwise", leads: false) }.buttonStyle(Press())
            if let message { Note(message) }
        }
    }

    private func fact(_ label: String, _ detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).type(16, .medium).foregroundStyle(Color.ink)
            if let detail { Text(detail).type(12).foregroundStyle(Color.quiet) }
        }
        .padding(11).frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 14)).accessibilityElement(children: .combine)
    }
}
