#if DEBUG
import ChessEverCore
import ChessEverLive
import SwiftUI
import WatchKit
import WidgetKit

/// `-part face`, for the Simulator only: the face cards in their real sizes, one state below the other.
struct FacePart: View {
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
#endif
