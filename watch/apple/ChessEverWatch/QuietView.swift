import ChessEverCore
import ChessEverLive
import SwiftUI

/// No live game: when the next round starts, and one position to solve.
struct QuietView: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.isLuminanceReduced) private var dimmed
    @State private var solved = false
    @State private var loaded = false

    var body: some View {
        content
            .task(id: model.live?.hasLoaded) {
                guard model.live?.hasLoaded == true else { return }
                await model.loadQuietDay()
                loaded = true
            }
            // The round has begun: look for its games.
            .task(id: model.nextRound?.start) {
                guard let start = model.nextRound?.start else { return }
                try? await Task.sleep(for: .seconds(max(1, start.timeIntervalSinceNow + 60)))
                if !Task.isCancelled { await model.listen() }
            }
    }

    @ViewBuilder private var content: some View {
        if model.nextRound != nil || model.quiet != nil {
            QuietLayout(title: title) {
                if let round = model.nextRound, let start = round.start { RoundCountdown(round: round, start: start) }
            } board: {
                if let quiet = model.quiet {
                    let shown = solved ? quiet.solution : quiet.position
                    BoardView(fen: shown.fen, lastMove: shown.uci, flipped: quiet.position.fen.contains(" b "))
                }
            } bottom: {
                if let quiet = model.quiet {
                    Button { solved.toggle() } label: {
                        Text(solved ? quiet.solution.label : quiet.position.fen.contains(" w ") ? "White to move. Find it." : "Black to move. Find it.")
                            .font(.inter(13, .bold)).foregroundStyle(.white.opacity(dimmed ? 0.7 : 1)).lineLimit(1).minimumScaleFactor(0.85)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .buttonStyle(.plain)
                    .handGestureShortcut(.primaryAction)
                    .accessibilityHint(solved ? "Hides the move" : "Shows the winning move")
                }
            }
        } else if model.live?.isOffline == true {
            message("No connection", "ChessEver tries again by itself.")
        } else if loaded {
            message("No live games", "Raise your wrist again later.")
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var title: String {
        guard let start = model.nextRound?.start else { return "Today" }
        let calendar = Calendar.current
        if calendar.isDateInToday(start) { return "Today" }
        return calendar.isDateInTomorrow(start) ? "Tomorrow" : start.formatted(.dateTime.weekday(.wide))
    }

    private func message(_ title: String, _ detail: String) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.inter(16, .bold))
            Text(detail).font(.inter(12)).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center).padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct RoundCountdown: View {
    let round: Feed.NextRound
    let start: Date
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        let ticks = start.timeIntervalSinceNow < 3700 && !dimmed
        VStack(spacing: 1) {
            TimelineView(.periodic(from: .now, by: ticks ? 1 : 60)) { time in
                Text(countdown(Int(start.timeIntervalSince(time.date)))).font(.inter(24, .bold))
                    .foregroundStyle(.white.opacity(dimmed ? 0.7 : 1))
            }
            FadingText(text: "\(round.event), \(round.name)").font(.inter(12)).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Swap this to change how a quiet day looks.
private struct QuietLayout<Head: View, Board: View, Bottom: View>: View {
    let title: String
    @ViewBuilder var head: Head
    @ViewBuilder var board: Board
    @ViewBuilder var bottom: Bottom
    @Environment(\.displayScale) private var scale

    var body: some View {
        GeometryReader { glass in
            let size = glass.size
            VStack(spacing: 2) {
                TitleLine(text: title)
                head.padding(.horizontal, 14)
                board.frame(maxWidth: size.width * 0.76, maxHeight: .infinity)
                bottom.frame(height: 20).padding(.horizontal, 18)
            }
            .padding(.bottom, 7)
            .frame(width: size.width, height: size.height)
        }
        .ignoresSafeArea()
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}
