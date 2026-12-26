import SwiftUI

@main
struct ChessEverWatchApp: App {
    @WKApplicationDelegateAdaptor(AlertTaps.self) private var taps
    @State private var model = WatchModel()

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if let part = UserDefaults.standard.string(forKey: "part") { PartsPage(part: part) } else { root }
            #else
            root
            #endif
        }
        WKNotificationScene(controller: BoardAlertController.self, category: BoardAlertController.category)
    }

    private var root: some View { RootView().environment(model).environment(\.boardLook, model.look)
            .environment(\.feedIsOffline, model.live?.isOffline == true) }
}

/// Listens while the wrist is up, whichever screen shows.
private struct RootView: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @Environment(\.isLuminanceReduced) private var dimmed

    private struct Run: Equatable { let awake: Bool, revision: Int?, asked: String? }

    var body: some View {
        HomeView()
            .task(id: Run(awake: phase == .active && !dimmed, revision: model.phone.account?.revision, asked: model.asked?.id)) {
                if phase == .active && !dimmed { await model.listen() }
            }
            .onAppear { AlertTaps.open = { model.ask(for: $0) } }
    }
}

extension View {
    /// `-down YES` shows a screen as with the wrist down; debug builds only.
    @ViewBuilder func testWristDown() -> some View {
        #if DEBUG
        transformEnvironment(\.isLuminanceReduced) { $0 = $0 || UserDefaults.standard.bool(forKey: "down") }
        #else
        self
        #endif
    }
}
