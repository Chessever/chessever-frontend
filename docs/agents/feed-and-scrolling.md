# Feed Shorts and nested scroll handoff

## Feed Shorts

- Shorts play in at most three warm YouTube players held by the Feed screen (`FeedShortPlayers`); never give each page its own web view or load a page per Short, because that opened every Short black and reloaded it on the way back.
- Never put the dock, app gestures or loading UI over the YouTube player; taps and links belong to the embed.
- Give a player an order once; a repeat restarts a Short the viewer paused.
- The autoplay page script is tested under Node by `test/feed_short_page_script_test.dart`; change both together.
- Feed's record of Shorts and card order belong to the server; nothing here changes them.
- Covers are `i.ytimg.com/vi/<id>/oar2.jpg`, else `hqdefault.jpg`; the feed's `thumbnailUrl` is empty on purpose because the ingest (`chessever-admin-portal` `worker/youtube-shorts.ts`) refuses `i1`-`i4` hosts.

## Nested scrolls

- A scrollable inside a Feed page wins every vertical drag that starts on it, so wrap it in `ScrollDragHandoff` (`lib/widgets/scroll_drag_handoff.dart`) or it blocks page turns.
- Engine lines and the notation or explorer under them scroll as one page (`EngineAnalysisPage`) while the board stays still; a new vertical scroll inside the lines must pass on what it cannot use, or it swallows the page's drag.
