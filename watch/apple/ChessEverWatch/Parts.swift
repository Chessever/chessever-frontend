import ChessEverCore
import SwiftUI
import WatchKit

extension EnvironmentValues {
    /// The games shown are the last known ones: no clock may claim to run.
    @Entry var feedIsOffline = false
}

/// 40 and 41 mm: SE and Series 6 to 9.
@MainActor let isTiny = WKInterfaceDevice.current().screenBounds.width < 180
/// The middle of the line on which the system writes the time.
@MainActor let timeLine = WKInterfaceDevice.current().screenBounds.height * 0.107

/// Turns the Crown through a game. Each move clicks; a move that changed the
/// game taps harder. VoiceOver steps with a swipe up or down.
struct CrownReplay: ViewModifier {
    @Binding var replay: Replay
    /// Only the game in front listens to the Crown.
    var active = true
    @FocusState private var focused: Bool
    @State private var crown = 0.0

    func body(content: Content) -> some View {
        content
            .focusable(active)
            .focused($focused)
            .onChange(of: active, initial: true) { focused = active }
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
