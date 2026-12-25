import ChessEverCore
import SwiftUI
import WidgetKit

/// Skeleton: proves the extension builds and ships inside the watch app.
@main
struct ChessEverWatchWidgets: WidgetBundle {
    var body: some Widget { LiveGameWidget() }
}

struct LiveGameWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "live-game", provider: Provider()) { _ in
            Text("ChessEver").containerBackground(.black, for: .widget)
        }
        .configurationDisplayName("Live game")
        .description("The game of a player you follow.")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryCorner, .accessoryInline])
    }

    struct Entry: TimelineEntry { let date: Date }

    struct Provider: TimelineProvider {
        func placeholder(in context: Context) -> Entry { Entry(date: .now) }
        func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
            completion(Entry(date: .now))
        }
        func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
            completion(Timeline(entries: [Entry(date: .now)], policy: .never))
        }
    }
}
