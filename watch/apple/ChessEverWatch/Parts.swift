import ChessEverCore
import SwiftUI

/// Who stands better, as the phone's bar draws it: White's share grows from
/// White's side. Unknown is an empty rail, never a guess.
struct EvalBar: View {
    let evaluation: Evaluation?
    var flipped = false
    @Environment(\.isLuminanceReduced) private var dimmed
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        GeometryReader { box in
            Capsule().fill(Color.rail.opacity(dimmed ? 0.5 : 1)).overlay(alignment: flipped ? .top : .bottom) {
                if let evaluation {
                    Rectangle().fill(.white.opacity(dimmed ? 0.55 : 1))
                        .frame(height: box.size.height * evaluation.whiteShare)
                }
            }
        }
        .clipShape(Capsule())
        .animation(still ? nil : .spring(duration: 0.5), value: evaluation)
        .accessibilityElement()
        .accessibilityLabel("Evaluation")
        .accessibilityValue(evaluation?.label ?? "Unknown")
    }
}

/// The same bar along the edge of the glass.
struct EvalEdge: View {
    let evaluation: Evaluation?
    var flipped = false
    var width: CGFloat = 3.5
    @Environment(\.isLuminanceReduced) private var dimmed

    private struct Half: Shape {
        let left: Bool
        func path(in r: CGRect) -> Path {
            let radius = min(r.width, r.height) * 0.24, sign: CGFloat = left ? -1 : 1
            let side = left ? r.minX : r.maxX
            var p = Path()
            p.move(to: CGPoint(x: r.midX, y: r.maxY))
            p.addArc(tangent1End: CGPoint(x: side, y: r.maxY), tangent2End: CGPoint(x: side, y: r.midY), radius: radius)
            p.addArc(tangent1End: CGPoint(x: side, y: r.minY), tangent2End: CGPoint(x: r.midX - sign, y: r.minY), radius: radius)
            p.addLine(to: CGPoint(x: r.midX, y: r.minY))
            return p
        }
    }

    var body: some View {
        ZStack {
            ForEach([true, false], id: \.self) { left in
                Half(left: left).stroke(Color.rail.opacity(dimmed ? 0.5 : 1), lineWidth: width)
                if let share = evaluation?.whiteShare {
                    Half(left: left).trim(from: 0, to: share).stroke(.white.opacity(dimmed ? 0.55 : 1), lineWidth: width)
                }
            }
        }
        .rotationEffect(flipped ? .degrees(180) : .zero)
        .padding(width / 2 + 1)
        .accessibilityHidden(true)
    }
}

/// One player's clock. Only the running one ticks, and only with the wrist
/// up; with it down whole minutes are all the system can keep true.
struct PlayerClock: View {
    let game: GameRow
    let side: Side
    var size: CGFloat = 15
    @Environment(\.isLuminanceReduced) private var dimmed

    private var runs: Bool { game.isPlaying && game.sideToMove == side && game.lastMoveTime != nil }

    var body: some View {
        TimelineView(.periodic(from: .now, by: !runs ? 3600 : dimmed ? 60 : 1)) { time in
            if let seconds = game.remainingSeconds(side, now: time.date) {
                Text(dimmed ? calmClockText(seconds) : clockText(seconds))
                    .font(.system(size: dimmed ? size * 0.85 : size, weight: .bold).monospacedDigit())
                    .foregroundStyle(dimmed ? Color(white: 0.75) : runs ? .brand : .white.opacity(0.7))
                    .accessibilityLabel(side == .white ? "White's clock" : "Black's clock")
                    .accessibilityValue(seconds < 60 && dimmed ? "under 1 minute"
                        : Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide)))
            }
        }
    }
}

/// Turns the Crown through a game. Each move clicks; a move that changed the
/// game taps harder. VoiceOver steps with a swipe up or down.
struct CrownReplay: ViewModifier {
    @Binding var replay: Replay
    @State private var crown = 0.0

    func body(content: Content) -> some View {
        content
            .focusable()
            .digitalCrownRotation($crown, from: 0, through: Double(max(1, replay.last)), by: 1,
                                  sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
            .onChange(of: crown) { replay.go(to: Int(crown.rounded())) }
            .onChange(of: replay.index, initial: true) {
                if Int(crown.rounded()) != replay.index { crown = Double(replay.index) }
            }
            .sensoryFeedback(trigger: replay.index) { _, _ in replay.isTurningPoint ? .impact(weight: .heavy) : nil }
            .accessibilityAdjustableAction { direction in
                replay.go(to: replay.index + (direction == .increment ? 1 : -1))
            }
    }
}

/// The whole game's evaluation with the shown move marked.
struct EvalGraph: View {
    let replay: Replay

    var body: some View {
        Canvas { context, size in
            let points = replay.positions.enumerated().compactMap { i, p in
                p.eval.map { CGPoint(x: size.width * CGFloat(i) / CGFloat(max(1, replay.last)), y: size.height * (1 - $0.whiteShare)) }
            }
            guard let first = points.first, let end = points.last else { return }
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.rail))
            var area = Path()
            area.move(to: CGPoint(x: 0, y: size.height))
            area.addLine(to: CGPoint(x: 0, y: first.y))
            points.forEach { area.addLine(to: $0) }
            area.addLine(to: CGPoint(x: size.width, y: end.y))
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            context.fill(area, with: .color(.white))
            let x = size.width * CGFloat(replay.index) / CGFloat(max(1, replay.last))
            context.fill(Path(CGRect(x: min(max(0, x - 1.5), size.width - 3), y: 0, width: 3, height: size.height)), with: .color(.brand))
        }
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .accessibilityHidden(true)
    }
}
