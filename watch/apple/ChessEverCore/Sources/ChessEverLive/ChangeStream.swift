import ChessEverCore
import Foundation

public enum FeedChange: Sendable {
    /// Listening. Whatever happened before this was missed, so read once.
    case joined
    case game(GameRow)
    /// Something moved whose row did not fit into the message.
    case reload
}

/// Where live moves come from. Kept apart from `LiveGames` so a purpose-made
/// server stream can take over without touching anything else.
public protocol ChangeSource: Sendable {
    func changes(gameIds: [String]) -> AsyncThrowingStream<FeedChange, Error>
}

/// Supabase Realtime over held HTTPS requests (Phoenix long polling): the
/// server keeps each request open and answers when a move arrives, or empty
/// after about ten seconds. The WebSocket the phone uses is not available to
/// a watch app.
public struct HeldRequests: ChangeSource {
    let feed: Feed
    public init(feed: Feed) { self.feed = feed }

    private struct Answer: Decodable {
        let status: Int
        let token: String?
        let messages: [String]?
    }

    private struct Event: Decodable {
        struct Payload: Decodable {
            struct Change: Decodable { let table: String?, record: GameRow?, errors: [String]? }
            let status: String?
            let data: Change?
        }
        let event: String
        let payload: Payload?
    }

    public func changes(gameIds: [String]) -> AsyncThrowingStream<FeedChange, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let opened = try await call(token: nil)
                    guard let token = opened.token else { throw FeedError.status(opened.status) }
                    let posted = try await call(token: token, body: Self.join(gameIds, key: feed.key))
                    guard posted.status == 200 else { throw FeedError.status(posted.status) }
                    var token2 = token
                    while !Task.isCancelled {
                        let answer = try await call(token: token2)
                        token2 = answer.token ?? token2
                        switch answer.status {
                        case 200:
                            for text in answer.messages ?? [] {
                                if let change = try Self.read(text) { continuation.yield(change) }
                            }
                        case 204: continue
                        // The session is gone: start over with a fresh read.
                        default: throw FeedError.status(answer.status)
                        }
                    }
                    continuation.finish()
                } catch { continuation.finish(throwing: error) }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func call(token: String?, body: Data? = nil) async throws -> Answer {
        var query = [("apikey", feed.key), ("vsn", "1.0.0")]
        if let token { query.append(("token", token)) }
        var request = try feed.request("realtime/v1/longpoll", query, timeout: 30)
        if let token { request.setValue(token, forHTTPHeaderField: "X-Phoenix-Longpoll-Token") }
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
            // As `application/x-ndjson` the server would read a message that starts with
            // `{` as base64, and answer 500.
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return try JSONDecoder().decode(Answer.self, from: await feed.send(request))
    }

    static func join(_ ids: [String], key: String) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "topic": "realtime:watch", "event": "phx_join", "ref": "1", "join_ref": "1",
            "payload": [
                "access_token": key,
                "config": [
                    "broadcast": ["ack": false, "self": false], "presence": ["key": ""], "private": false,
                    "postgres_changes": [[
                        "event": "*", "schema": "public", "table": "games",
                        "filter": "id=in.(\(ids.joined(separator: ",")))",
                        // Without this every move carries the whole game text.
                        "select": Feed.columns.split(separator: ",").map(String.init),
                    ]],
                ],
            ],
        ], options: .sortedKeys)
    }

    /// `system ok` arrives once the database side listens; the join's own
    /// reply comes earlier and would leave a gap.
    static func read(_ text: String) throws -> FeedChange? {
        let event = try JSONDecoder().decode(Event.self, from: Data(text.utf8))
        switch event.event {
        case "system", "phx_reply":
            if event.payload?.status == "error" { throw FeedError.refused(String(text.prefix(300))) }
            return event.event == "system" ? .joined : nil
        case "phx_error", "phx_close": throw FeedError.status(410)
        case "postgres_changes":
            guard let change = event.payload?.data else { return .reload }
            guard change.errors?.isEmpty ?? true, let game = change.record else { return .reload }
            return .game(game)
        default: return nil
        }
    }
}
