import ChessEverCore
import ChessEverLive
import SwiftUI

enum Route: Hashable {
    case tournament(RoundBoards)
    case game(RoundBoards, String)
}

/// The tournaments being played, in the phone feed's order.
struct HomeView: View {
    @Environment(WatchModel.self) private var model
    @State private var path = [Route]()
    @State private var glass = Glass()
    @State private var onlyFollowed = false

    var body: some View {
        NavigationStack(path: $path) {
            list.toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: Route.self) { route in
                    Group {
                        switch route {
                        case .tournament(let boards): TournamentPage(boards: boards) { path.append(.game(boards, $0)) }
                        case .game(let boards, let id): GamePager(boards: boards, first: id)
                        }
                    }
                    .toolbar(.hidden, for: .navigationBar).environment(\.glass, glass)
                }
        }
        .environment(\.glass, glass)
        .background {
            GeometryReader { box in
                let edge = box.safeAreaInsets, size = CGSize(width: box.size.width + edge.leading + edge.trailing, height: box.size.height + edge.top + edge.bottom)
                Color.black.onChange(of: size, initial: true) { glass = Glass(size: size) }
            }
        }
        .onOpenURL { url in if url.host() == "game" { model.ask(for: url.lastPathComponent) } else { path = [] } }
        .onChange(of: model.asked, initial: true) { if let id = model.asked?.id { path = [.game(model.boards(ofGame: id), id)] } }
        #if DEBUG
        .onChange(of: model.tournaments.count) {
            if let i = UserDefaults.standard.object(forKey: "event").flatMap({ Int("\($0)") }), path.isEmpty, model.tournaments.count > i {
                path = [.tournament(model.boards(of: model.tournaments[i]))]
            }
        }
        #endif
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text("Current").type(21, .bold).foregroundStyle(Color.ink).padding(.leading, 11).padding(.bottom, 6)
                    .accessibilityAddTraits(.isHeader)
                let shown = onlyFollowed ? model.tournaments.filter(model.follows) : model.tournaments
                ForEach(shown) { t in
                    Button { path.append(.tournament(model.boards(of: t))) } label: { TournamentCard(tournament: t, followed: model.follows(t)) }
                        .buttonStyle(Press(fills: false))
                }
                if shown.isEmpty {
                    if model.tournamentsFailed, model.tournaments.isEmpty { Note("No connection. ChessEver tries again by itself.") }
                    else if model.tournamentsLoaded { Note(onlyFollowed ? "No followed events on this page." : "No current events.") }
                    else { ProgressView().frame(maxWidth: .infinity) }
                }
                NavigationLink { MyPhonePage() } label: { RowLabel("My iPhone", icon: "iphone") }.buttonStyle(Press())
                if model.phone.account?.userId != nil {
                    Button { onlyFollowed.toggle() } label: {
                        RowLabel(onlyFollowed ? "Show all current events" : "Show followed events", icon: onlyFollowed ? "list.bullet" : "star", leads: false)
                    }
                    .buttonStyle(Press())
                }
            }
            .padding(.horizontal, 5).padding(.top, glass.band + 4).padding(.bottom, 16)
        }
        .ignoresSafeArea()
        .overlay { ClockVeil().ignoresSafeArea() }
        .whileAwake { await model.followTournaments() }
    }
}

struct Note: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).type(12).foregroundStyle(Color.quiet).padding(.horizontal, 11).padding(.vertical, 6) }
}

/// Runs only while someone looks: the wrist is up and the app is in front.
private struct WhileAwake: ViewModifier {
    let subject: [String]
    let work: () async -> Void
    @Environment(\.scenePhase) private var phase
    @Environment(\.isLuminanceReduced) private var dimmed
    private struct Look: Equatable { let awake: Bool, subject: [String] }

    func body(content: Content) -> some View {
        let awake = phase == .active && !dimmed
        content.task(id: Look(awake: awake, subject: subject)) { if awake { await work() } }
    }
}

extension View {
    /// Starts again when `subject` changes, and ends when the page closes.
    func whileAwake(_ subject: [String] = [], _ work: @escaping () async -> Void) -> some View { modifier(WhileAwake(subject: subject, work: work)) }
}

/// A tournament as its own photo with the name on it. Without a photo the card
/// is the green-black surface, so nothing waits for the network to be readable.
struct TournamentCard: View {
    let tournament: Feed.Tournament
    var followed = false
    /// The heading inside a tournament is the same card, lower.
    var isHeading = false
    @Environment(WatchModel.self) private var model
    @ScaledMetric(relativeTo: .body) private var scale = 1.0

    var body: some View {
        let next = isHeading ? nil : tournament.nextRound.flatMap(nextRoundText)
        VStack(alignment: .leading, spacing: 2) {
            Text(tournament.name).type(15, isHeading ? .bold : .semibold).foregroundStyle(Color.ink).lineLimit(isHeading ? 3 : 2).minimumScaleFactor(0.85)
                .shadow(color: .black.opacity(0.7), radius: 2)
            if let next { Text(next).type(12).foregroundStyle(Color(rgb: 0xDCE3D7)) } else { TimeControl(name: tournament.time_control) }
        }
        .multilineTextAlignment(.leading)
        .padding(.top, (isHeading ? 14 : 30) * scale).padding(.horizontal, 11).padding(.bottom, 9)
        .frame(maxWidth: .infinity, minHeight: (isHeading ? 64 : 92) * scale, alignment: .bottomLeading)
        .background {
            // Darkest behind the text, clear at the top.
            LinearGradient(stops: [.init(color: .black.opacity(0.94), location: 0), .init(color: .black.opacity(0.78), location: 0.4),
                                   .init(color: .black.opacity(0.55), location: 0.68), .init(color: .black.opacity(0.08), location: 1)],
                           startPoint: .bottom, endPoint: .top)
        }
        // Clipping does not stop touches: the parts of a photo beyond its card would
        // take the taps of the card above.
        .background { if let photo = model.artwork[tournament.id] { Image(decorative: photo, scale: 1).resizable().scaledToFill().allowsHitTesting(false) } }
        .background(Color.surface)
        .clipShape(RoundedRectangle(cornerRadius: 14)).contentShape(RoundedRectangle(cornerRadius: 14))
        .overlay(alignment: .topTrailing) { if followed { Image(systemName: "star.fill").font(.system(size: 11)).foregroundStyle(Color.ink).padding(9) } }
        .task { await model.loadArtwork(tournament.id) }
        .accessibilityElement(children: .combine)
    }
}

/// The phone's own mark for the time control: owl, rabbit or bolt.
private struct TimeControl: View {
    let name: String?

    var body: some View {
        if let name, !name.isEmpty {
            let shown = name.lowercased() == "standard" ? "Classical" : name.prefix(1).uppercased() + name.dropFirst()
            HStack(spacing: 4) {
                if let mark = Pictures.timeControl(shown.lowercased()) { Image(decorative: mark, scale: 1).resizable().scaledToFit().frame(width: 13, height: 13) }
                Text(shown).type(12).foregroundStyle(Color(rgb: 0xDCE3D7))
            }
        }
    }
}

/// "Next round 14:00", "Next round tomorrow 14:00", "Next round Fri 16:15"; nil once it has begun.
func nextRoundText(_ start: Date) -> String? {
    guard start > .now else { return nil }
    let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: .now), to: Calendar.current.startOfDay(for: start)).day ?? 0
    let time = start.formatted(date: .omitted, time: .shortened)
    return switch days {
    case 0: "Next round \(time)"
    case 1: "Next round tomorrow \(time)"
    case 2..<7: "Next round \(start.formatted(.dateTime.weekday(.abbreviated))) \(time)"
    default: "Next round \(start.formatted(.dateTime.month(.abbreviated).day()))"
    }
}
