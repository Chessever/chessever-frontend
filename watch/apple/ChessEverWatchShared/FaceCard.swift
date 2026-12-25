import ChessEverCore
import ChessEverLive
import SwiftUI
import WidgetKit

/// One moment on a watch face or in the Smart Stack.
struct FaceEntry: TimelineEntry {
    let date: Date
    let content: FaceState.Content
    let followed: Set<Int>
    var relevance: TimelineEntryRelevance? {
        switch content {
        case .game(let game, _): .init(score: game.isPlaying ? 100 : 40)
        case .round(let round): .init(score: (round.start ?? .distantFuture).timeIntervalSince(date) < 3600 ? 60 : 10)
        case .nothing: .init(score: 0)
        }
    }

    /// The followed player stands on top, whichever colour they have.
    func top(_ game: GameRow) -> Side { side(of: followed, in: game) ?? .white }

    var countdownText: String? {
        guard case .round(let round) = content, let start = round.start else { return nil }
        let seconds = Int(start.timeIntervalSince(date))
        return seconds < 60 ? "now" : seconds < 3600 ? "\(seconds / 60) min" : countdown(seconds)
    }
}

/// The large card: both players with the evaluation between them.
struct FaceCard: View {
    let entry: FaceEntry

    var body: some View {
        switch entry.content {
        case .game(let game, let evaluation): GameCard(entry: entry, game: game, evaluation: evaluation)
        case .round(let round):
            VStack(alignment: .leading, spacing: 1) {
                FadingText(text: round.event).font(.inter(15, .bold))
                Text("\(round.name) starts in").font(.inter(12)).foregroundStyle(.secondary).lineLimit(1)
                Text(entry.countdownText ?? "").font(.inter(20, .bold)).foregroundStyle(Color.brand).widgetAccentable()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        case .nothing:
            VStack(alignment: .leading, spacing: 2) {
                Text("ChessEver").font(.inter(15, .bold))
                Text(entry.followed.isEmpty ? "Follow players on your iPhone" : "No connection yet").font(.inter(12)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct GameCard: View {
    let entry: FaceEntry
    let game: GameRow
    let evaluation: Evaluation?

    private enum Fit { case all, noFlags, fading }
    /// A flag without its colours is an empty block, so one-colour faces show none.
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        // The flags give way, on both lines together, before a name loses a letter.
        ViewThatFits(in: .horizontal) {
            if mode == .fullColor { card(.all) }
            card(.noFlags)
            card(.fading)
        }
        .accessibilityElement(children: .combine)
    }

    private func card(_ fit: Fit) -> some View {
        let top = entry.top(game), stale = FaceState.isStale(game, now: entry.date)
        return VStack(spacing: 0) {
            line(top, bright: true, fit)
            Spacer(minLength: 2)
            HStack(spacing: 6) {
                // White's share is white and starts at White's end of the card,
                // the number is White's too: as on the phone's board.
                GeometryReader { box in
                    Capsule().fill(.white.opacity(0.25)).overlay(alignment: .leading) {
                        if let share = shownShare {
                            Rectangle().fill(.white).frame(width: box.size.width * share).widgetAccentable()
                        }
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 6)
                if game.isPlaying { Text(evaluation?.label ?? "").font(.inter(14, .bold)).fixedSize() }
            }
            .opacity(stale ? 0.55 : 1)
            Spacer(minLength: 2)
            line(top.opposite, bright: false, fit)
        }
    }

    /// After the game the bar tells the result.
    private var shownShare: Double? {
        switch game.score(.white) {
        case "1": 1
        case "0": 0
        case "½": 0.5
        default: evaluation?.whiteShare
        }
    }

    private func line(_ side: Side, bright: Bool, _ fit: Fit) -> some View {
        let player = game.player(side), score = game.score(side)
        let strong = score.map { $0 == "1" } ?? bright
        let stale = FaceState.isStale(game, now: entry.date)
        let style = Font.inter(15, strong ? .bold : .medium), name = surname(player?.name ?? "")
        return HStack(spacing: 5) {
            ColorMark(side: side)
            if fit == .all { Flag(federation: player?.fed, height: 10) }
            if fit == .fading { FadingText(text: name).font(style) } else { Text(name).font(style).lineLimit(1).fixedSize() }
            Spacer(minLength: 4)
            time(score, side, strong, stale)
        }
        .foregroundStyle(.white.opacity(strong ? 1 : 0.7))
    }

    private func time(_ score: String?, _ side: Side, _ strong: Bool, _ stale: Bool) -> some View {
        Text(score ?? FaceState.clock(game, side) ?? "").font(.inter(14.5, strong ? .bold : .medium))
            .foregroundStyle(.white.opacity(stale ? 0.45 : strong ? 1 : 0.7)).fixedSize()
    }
}

/// The small round slot: evaluation during a game, the result after it, the
/// time to the next round otherwise.
struct FaceDot: View {
    let entry: FaceEntry
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        switch entry.content {
        case .game(let game, let evaluation):
            let top = entry.top(game)
            if let score = game.score(top) {
                VStack(spacing: 2) {
                    Text(score).font(.inter(22, .bold)).widgetAccentable()
                    if mode == .fullColor { Flag(federation: game.player(top)?.fed, height: 9) }
                }
                .accessibilityLabel("\(surname(game.player(top)?.name ?? "")) scored \(score)")
            } else {
                // White's share fills from the left, like the bar on the card.
                Ring(share: evaluation?.whiteShare ?? 0) {
                    Text(evaluation?.label ?? "–").font(.inter(14, .bold)).minimumScaleFactor(0.8)
                } foot: {
                    HStack(spacing: 3) { ColorMark(side: top); if mode == .fullColor { Flag(federation: game.player(top)?.fed, height: 7) } }
                }
                .accessibilityLabel("Evaluation").accessibilityValue(evaluation?.label ?? "Unknown")
            }
        case .round(let round):
            // The last day before the round fills the ring.
            let left = (round.start ?? .distantFuture).timeIntervalSince(entry.date)
            Gauge(value: 1 - min(max(left / 86_400, 0), 1)) { Text("") } currentValueLabel: {
                Text(short(left)).font(.inter(14, .bold))
            }
            .gaugeStyle(.accessoryCircularCapacity).tint(.brand).widgetAccentable()
            .accessibilityLabel("Next round").accessibilityValue(entry.countdownText ?? "")
        case .nothing: Image(systemName: "checkerboard.rectangle")
        }
    }

    private func short(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        return s >= 86_400 ? "\(s / 86_400)d" : s >= 3600 ? "\(s / 3600)h" : "\(s / 60)m"
    }
}

/// An open ring that fills clockwise, with a line of its own at the opening.
private struct Ring<Middle: View, Foot: View>: View {
    let share: Double
    @ViewBuilder var middle: Middle
    @ViewBuilder var foot: Foot

    var body: some View {
        GeometryReader { box in
            let line = box.size.width * 0.1
            ZStack {
                Circle().trim(from: 0, to: 0.75).stroke(.white.opacity(0.25), style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(135))
                Circle().trim(from: 0, to: 0.75 * share).stroke(.white, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(135)).widgetAccentable()
                middle.padding(line * 1.5)
                foot.frame(maxHeight: .infinity, alignment: .bottom)
            }
            .padding(line / 2)
        }
    }
}

/// One line of text beside the time.
struct FaceLine: View {
    let entry: FaceEntry

    var body: some View {
        switch entry.content {
        case .game(let game, let evaluation):
            let top = entry.top(game)
            Text("\(surname(game.player(top)?.name ?? "")) \(game.score(top) ?? evaluation?.label ?? "")")
        case .round(let round): Text("\(round.name) in \(entry.countdownText ?? "")")
        case .nothing: Text("ChessEver")
        }
    }
}
