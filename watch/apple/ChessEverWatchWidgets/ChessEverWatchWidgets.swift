import ChessEverCore
import ChessEverLive
import SwiftUI
import WidgetKit

@main
struct ChessEverWatchWidgets: WidgetBundle {
    var body: some Widget { LiveGameWidget() }
}

/// The followed player's game, its result, or the next round.
struct LiveGameWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "live-game", provider: Provider()) { entry in
            FaceView(entry: entry).containerBackground(Color(rgb: 0x1A1A1C), for: .widget)
        }
        .configurationDisplayName("Live game")
        .description("Your player's game, its result, or the next round.")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryCorner, .accessoryInline])
    }
}

private struct FaceView: View {
    let entry: FaceEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular: FaceDot(entry: entry)
            case .accessoryCorner: corner
            case .accessoryInline: FaceLine(entry: entry)
            default: FaceCard(entry: entry)
            }
        }
        .widgetURL(url)
    }

    private var url: URL? {
        if case .game(let game, _) = entry.content { return URL(string: "chessever://game/\(game.id)") }
        return URL(string: "chessever://home")
    }

    @ViewBuilder private var corner: some View {
        switch entry.content {
        case .game(let game, let evaluation):
            let top = entry.top(game)
            Text(game.score(top) ?? evaluation?.label ?? "–").font(.inter(18, .bold)).widgetCurvesContent()
                .widgetLabel { Text(surname(game.player(top)?.name ?? "")) }
        case .round(let round):
            Image(systemName: "checkerboard.rectangle").widgetLabel { Text("\(round.name) in \(entry.countdownText ?? "")") }
        case .nothing: Image(systemName: "checkerboard.rectangle")
        }
    }
}

private struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> FaceEntry { FaceEntry(date: .now, content: .nothing, followed: []) }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (FaceEntry) -> Void) {
        Task { completion(await load().0) }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<FaceEntry>) -> Void) {
        Task {
            let (entry, refresh) = await load()
            var entries = [entry]
            // The countdown moves by itself: one entry a minute costs no refresh.
            if case .round = entry.content {
                let minute = Calendar.current.dateInterval(of: .minute, for: entry.date)?.end ?? entry.date
                entries += stride(from: 0, to: refresh.timeIntervalSince(minute), by: 60).prefix(240)
                    .map { FaceEntry(date: minute + $0, content: entry.content, followed: entry.followed) }
            }
            completion(Timeline(entries: entries, policy: .after(refresh)))
        }
    }

    private func load() async -> (FaceEntry, Date) {
        let followed = SharedStore.followed, feed = SharedStore.feed()
        do {
            var last: GameRow?
            if let id = SharedStore.lastGameId { last = try? await feed.games([id]).first }
            let state = try await FaceState.load(feed, followed: followed, events: SharedStore.account?.eventIds ?? [], last: last)
            if case .game(let game, _) = state.content { SharedStore.lastGameId = game.id }
            SharedStore.lastState = state
            return (FaceEntry(date: .now, content: state.content, followed: Set(followed)), state.refresh)
        } catch {
            return (FaceEntry(date: .now, content: SharedStore.lastState?.content ?? .nothing, followed: Set(followed)), .now + 15 * 60)
        }
    }
}
