import ChessEverCore
import ChessEverLive
import SwiftUI
import UserNotifications
import WatchKit

/// A push about a game, forwarded by the iPhone, with its position.
final class BoardAlertController: WKUserNotificationHostingController<BoardAlertView> {
    /// `ios_category` in supabase/functions/onesignal-dispatch.
    static let category = "game"
    private var view = BoardAlertView(title: "", detail: "", alert: nil)

    override var body: BoardAlertView { view }

    override func didReceive(_ notification: UNNotification) {
        let content = notification.request.content, alert = BoardAlert(content.userInfo)
        view = BoardAlertView(title: content.title, detail: alert?.event ?? content.body, alert: alert)
    }
}

struct BoardAlertView: View {
    let title: String
    let detail: String
    let alert: BoardAlert?
    /// Newer than the push, if the watch reaches the feed while the alert shows.
    @State private var newest: GameRow?

    /// The whole board shows under the system's header without scrolling.
    private static let side = min(WKInterfaceDevice.current().screenBounds.height * 0.47, WKInterfaceDevice.current().screenBounds.height - 113)
    private static let start = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.inter(17, .bold)).lineLimit(1).minimumScaleFactor(0.62)
            FadingText(text: detail).font(.inter(12)).foregroundStyle(.secondary)
            if let alert {
                BoardView(fen: newest?.fen ?? alert.fen ?? Self.start, lastMove: newest?.lastMove ?? alert.lastMove)
                    .frame(width: Self.side, height: Self.side).frame(maxWidth: .infinity).padding(.top, 2)
            }
        }
        .environment(\.boardLook, BoardLook(theme: SharedStore.account?.boardThemeIndex, pieces: SharedStore.account?.pieceStyleIndex))
        .task(id: alert) {
            // The end of a game is final; a running one has moved on.
            if let alert, !alert.isOver, let row = try? await SharedStore.feed().games([alert.gameId]).first, row.fen != nil { newest = row }
        }
    }
}

/// A tap on an alert opens its game.
final class AlertTaps: NSObject, WKApplicationDelegate, UNUserNotificationCenterDelegate {
    @MainActor static var open: ((String) -> Void)? {
        didSet { if let id = waiting, let open { waiting = nil; open(id) } }
    }
    /// A tap that started the app arrives before its first screen.
    @MainActor private static var waiting: String?

    func applicationDidFinishLaunching() {
        UNUserNotificationCenter.current().delegate = self
        #if DEBUG
        // A real watch shows the iPhone's pushes without asking; a push made with
        // `simctl push` needs the permission.
        if UserDefaults.standard.bool(forKey: "alerts") {
            Task { try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
        }
        #endif
    }

    // The variants with a completion handler: after the `async` ones the system
    // is told "done" on a background thread, and it ends the app for that.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler done: @escaping () -> Void) {
        let tapped = response.actionIdentifier == UNNotificationDefaultActionIdentifier
        let id = tapped ? BoardAlert(response.notification.request.content.userInfo)?.gameId : nil
        nonisolated(unsafe) let done = done
        DispatchQueue.main.async {
            if let id { if let open = Self.open { open(id) } else { Self.waiting = id } }
            done()
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .sound])
    }
}
