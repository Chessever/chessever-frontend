import ChessEverCore
import ChessEverLive
import SwiftUI
import WatchKit

/// The phone's photo of a player, or their initial while there is none.
struct PlayerPhoto: View {
    let fide: Int?
    let name: String
    let size: CGFloat
    @Environment(WatchModel.self) private var model
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        ZStack {
            Circle().fill(.white.opacity(0.1))
            if let photo = fide.flatMap({ model.photos[$0] }) {
                Image(decorative: photo, scale: 1).resizable().scaledToFill().frame(width: size, height: size, alignment: .top)
            } else {
                Text(surname(name).prefix(1)).font(.inter(size * 0.45, .bold)).foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size).clipShape(Circle()).opacity(dimmed ? 0.6 : 1).accessibilityHidden(true)
        .task(id: fide) { if let fide { await model.loadPhoto(fide) } }
    }
}

/// The smallest watches, where a line of text needs the room of a picture.
@MainActor private let isSmall = WKInterfaceDevice.current().screenBounds.width < 195

private extension View {
    /// No system blur under the clock: it would lie on the photo.
    @ViewBuilder func sharpTop() -> some View {
        if #available(watchOS 26, *) { scrollEdgeEffectHidden(true, for: .top) } else { self }
    }
}

/// How one player's event is going.
struct PlayerPage: View {
    let name: String
    let fide: Int
    let federation: String?
    let tourId: String
    @State private var games: [GameRow]?
    @Environment(WatchModel.self) private var model

    var body: some View {
        let table = table(model.events[tourId]?.players ?? []), index = table.firstIndex { $0.fideId == fide }
        ScrollView {
            VStack(spacing: 5) {
                PlayerPhoto(fide: fide, name: name, size: isSmall ? 58 : 74)
                HStack(spacing: 5) {
                    Flag(federation: federation, height: 12)
                    Text(surname(name)).font(.inter(18, .bold)).lineLimit(1).minimumScaleFactor(0.8)
                }
                if let event = model.events[tourId] { FadingText(text: event.name).font(.inter(12)).foregroundStyle(.secondary) }
                if let index, let score = table[index].score {
                    Text(scoreText(score) + (table[index].played.map { " / \($0)" } ?? "")).font(.inter(28, .bold)).padding(.top, 2)
                }
                if let games { results(games) }
                if let index { Text(placeText(index, table)).font(.inter(12)).foregroundStyle(.secondary) }
            }
            // The photo fits between the back button and the time.
            .frame(maxWidth: .infinity).padding(.horizontal, 8).padding(.top, 28)
        }
        .ignoresSafeArea(edges: .top).sharpTop()
        .task {
            if model.events[tourId] == nil { await model.loadEvent(tourId) }
            games = (try? await model.feed.games(of: fide, in: tourId)) ?? games
        }
    }

    /// One mark a round, first round first; a game in play is a blue dot.
    private func results(_ games: [GameRow]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(isTiny ? 13 : 15), spacing: 2), count: min(10, max(1, games.count))), spacing: 4) {
            ForEach(games) { game in
                let side: Side = game.player(.white)?.fideId.map { Int($0) } == fide ? .white : .black
                if let score = game.score(side) {
                    Text(score).font(.inter(isTiny ? 12 : 13.5, .bold))
                        .foregroundStyle(score == "1" ? Color(rgb: 0x45C86E) : score == "0" ? Color(rgb: 0xF5453A) : .white.opacity(0.7))
                } else {
                    Circle().fill(game.isPlaying ? Color.brand : .white.opacity(0.25)).frame(width: 6, height: 6)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Results")
        .accessibilityValue(games.compactMap { g in
            g.score(g.player(.white)?.fideId.map { Int($0) } == fide ? .white : .black).map { $0 == "1" ? "win" : $0 == "0" ? "loss" : "draw" }
        }.joined(separator: ", "))
    }

    private func placeText(_ index: Int, _ table: [Standing]) -> String {
        let place = place(of: index, in: table)
        let ordinal = place.formatted(OrdinalStyle())
        return table.filter { $0.score == table[index].score }.count > 1 && !table.allSatisfy { $0.rank != nil } ? "Shared \(ordinal)" : ordinal
    }

    private struct OrdinalStyle: FormatStyle {
        func format(_ value: Int) -> String {
            let formatter = NumberFormatter()
            formatter.numberStyle = .ordinal
            formatter.locale = Locale(identifier: "en")
            return formatter.string(from: value as NSNumber) ?? "\(value)"
        }
    }
}

/// An event's table, opened where the reader's player stands.
struct TablePage: View {
    let tourId: String
    @Environment(WatchModel.self) private var model

    var body: some View {
        let table = table(model.events[tourId]?.players ?? []), followed = Set(model.followed)
        ScrollViewReader { list in
            ScrollView {
                if table.isEmpty { ProgressView().padding(.top, 40) }
                LazyVStack(spacing: 8) {
                    ForEach(Array(table.enumerated()), id: \.element.id) { index, player in
                        let own = player.fideId.map(followed.contains) ?? false
                        NavigationLink {
                            PlayerPage(name: player.name, fide: player.fideId ?? 0, federation: player.fed, tourId: tourId)
                        } label: {
                            HStack(spacing: isSmall ? 5 : 7) {
                                Text("\(place(of: index, in: table))").font(.inter(12)).foregroundStyle(.secondary)
                                    .frame(minWidth: 14, alignment: .trailing)
                                // Faces for a closed field; an open with hundreds would only load pictures.
                                if table.count <= 16 {
                                    PlayerPhoto(fide: player.fideId, name: player.name, size: isSmall ? 22 : 26)
                                }
                                Flag(federation: player.fed)
                                FadingText(text: surname(player.name)).font(.inter(isSmall ? 13 : 14, own ? .bold : .medium)).foregroundStyle(.white.opacity(own ? 1 : 0.7))
                                Spacer(minLength: 2)
                                Text(player.score.map(scoreText) ?? "").font(.inter(15, .bold)).fixedSize()
                            }
                            .frame(minHeight: 28).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).disabled(player.fideId == nil)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.horizontal, isSmall ? 2 : 6)
            }
            .onChange(of: table.count, initial: true) {
                if let own = table.firstIndex(where: { $0.fideId.map(followed.contains) ?? false }), own > 4 { list.scrollTo(table[own].id, anchor: .center) }
            }
        }
        .navigationTitle("Standings")
        .task { await model.loadEvent(tourId) }
    }
}
