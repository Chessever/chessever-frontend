import ChessEverCore
import SwiftUI

/// The look of the watch app: the board gives the colours. Rows are a green-black
/// lifted off the black glass toward the dark square, and quiet text carries the
/// same faint green. The watch's own typeface, numbers in even widths.
extension Color {
    static let surface = Color(rgb: 0x151A14)
    static let pressed = Color(rgb: 0x222A20)
    static let ink = Color(rgb: 0xF5F5F5)
    static let quiet = Color(rgb: 0xADB5A8)
    static let lost = Color(rgb: 0xF5453A)
    static let drawn = Color(rgb: 0x868C97)
}

private struct Type: ViewModifier {
    let size: CGFloat
    let weight: Font.Weight
    /// Grows with the reader's text size.
    @ScaledMetric(relativeTo: .body) private var scale = 1.0

    func body(content: Content) -> some View { content.font(.system(size: size * scale, weight: weight).monospacedDigit()) }
}

extension View {
    func type(_ size: CGFloat, _ weight: Font.Weight = .regular) -> some View { modifier(Type(size: size, weight: weight)) }
}

/// A rounded row that answers the finger: lighter, and a little smaller.
struct Press: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var still
    var fills = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(fills ? (configuration.isPressed ? Color.pressed : .surface) : .clear, in: RoundedRectangle(cornerRadius: 14))
            .scaleEffect(configuration.isPressed && !still ? 0.97 : 1)
            .animation(.snappy(duration: 0.22), value: configuration.isPressed)
    }
}

/// The space the clock needs at the top and the glass at the bottom.
struct Glass: Equatable {
    var size = CGSize(width: 208, height: 248)
    /// Just under the time: the system's own inset leaves a third more, which the
    /// board needs.
    var band: CGFloat { (size.height * 0.15).rounded() }
    var foot: CGFloat { (size.height * 0.04).rounded() }
}

extension EnvironmentValues {
    @Entry var glass = Glass()
}

/// Lists fade out under the clock instead of running into it.
struct ClockVeil: View {
    @Environment(\.glass) private var glass
    var body: some View {
        LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
                       startPoint: .top, endPoint: .bottom)
            .frame(height: glass.band + 6).frame(maxHeight: .infinity, alignment: .top).allowsHitTesting(false)
    }
}

/// Flag, title, name and clock, as the old scoresheet line: the whole name when
/// it fits, else the first name's letter.
struct PlayerLine: View {
    let game: GameRow
    let side: Side
    var flagWidth: CGFloat = 21
    var showsClock = true
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        let player = game.player(side), score = game.score(side)
        HStack(spacing: 5) {
            Flag(federation: player?.fed, height: flagWidth * 2 / 3)
            name(player?.name ?? (side == .white ? "White" : "Black"), title: player?.title ?? "")
                .foregroundStyle(score == "0" || dimmed ? Color.quiet : .ink).frame(maxWidth: .infinity, alignment: .leading)
            if let score {
                Text(score).type(15.5, .heavy).foregroundStyle(score == "1" ? Color.brand : score == "0" ? .lost : .drawn)
            } else if showsClock { ScoreClock(game: game, side: side).transition(.opacity) }
        }
        .frame(height: 16)
    }

    private func name(_ name: String, title: String) -> some View {
        let parts = name.split(separator: ",", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        let short = parts.count == 2 ? "\(parts[0]), \(parts[1].prefix(1))." : name
        func line(_ shown: String) -> Text {
            title.isEmpty ? Text(shown) : Text("\(Text(title).foregroundStyle(Color.quiet).fontWeight(.semibold)) \(shown)")
        }
        return ViewThatFits(in: .horizontal) {
            line(name).lineLimit(1).fixedSize()
            line(short).lineLimit(1).fixedSize()
            line(parts.first ?? name).lineLimit(1).fixedSize()
            Text(parts.first ?? name).lineLimit(1)
        }
        .type(12).accessibilityLabel(name)
    }
}

/// Bold for the side to move. Only that one ticks, and only with the wrist up.
struct ScoreClock: View {
    let game: GameRow
    let side: Side
    @Environment(\.isLuminanceReduced) private var dimmed
    @Environment(\.feedIsOffline) private var offline

    var body: some View {
        let toMove = game.isPlaying && game.sideToMove == side
        TimelineView(.periodic(from: .now, by: !toMove ? 3600 : dimmed ? 60 : 1)) { time in
            let late = game.clockHasRunOut(side, now: time.date) || offline
            if let seconds = late ? game.reportedSeconds(side) : game.remainingSeconds(side, now: time.date) {
                Text(dimmed ? calmClockText(seconds) : clockText(seconds)).type(12, toMove ? .semibold : .regular)
                    .foregroundStyle(toMove ? Color.ink : .quiet).lineLimit(1).fixedSize()
                    .accessibilityLabel(side == .white ? "White's clock" : "Black's clock")
            }
        }
    }
}
