import SwiftUI

/// The home and live screens follow once the design is chosen.
@main
struct ChessEverWatchApp: App {
    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if let part = UserDefaults.standard.string(forKey: "part") { PartsPage(part: part) } else { Text("ChessEver") }
            #else
            Text("ChessEver")
            #endif
        }
    }
}
