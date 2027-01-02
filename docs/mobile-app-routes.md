# Editorial attachment routes

Use the same HTTPS address in News, Inbox, Stories, nudge messages and push
notifications. For Feed use `https://chessever.com/app/feed`. On the phone it
selects the Feed dock tab, including when the reader is inside a message or
article. A pushed detail page opens over the current page when followed in-app.
A dock destination returns to the shell and selects that tab.

Push payloads can use a path such as `{"route":"/app/feed"}` inside `data`.
A valid explicit route takes precedence over an Inbox message ID. Without one,
an Inbox push opens its attached publication. Canceling an access prompt
consumes the tap. Dedicated favorite-player News pushes use their article ID.

The canonical origin is `https://chessever.com`. Mobile also recognizes
`www.chessever.com` over HTTPS, explicit port 443, and the
`com.chessever.app://app/...` scheme. Use HTTPS in published copy so the same
link also works from a browser or desktop.

## Where attachments land

The December 2026 audit exercised all 82 mobile presets from the publisher.
The website served 77 pages and redirected five to their canonical destination.
Desktop routes 53 presets to workspace views and 29 to public pages or phone
handoffs. Editors can also paste links with an entity ID, tab, date or position.

| Surface | Phone | Desktop and browser |
| --- | --- | --- |
| Feed | Feed in the dock | The public page offers the exact Feed link for a phone, including a QR code. |
| News and individual articles | Native catalog or the published article | The public News page or the same article. Partner links retain the publisher and article ID. |
| Home, Today, Discovery, My Space | Selects the corresponding Home page | Home and Today open the desktop broadcast workspace. Discovery opens the public Discovery page. My Space has a phone handoff. Its Prep, Library and Likes components open the matching workspace. |
| Events, broadcasts, games and players | Opens the chosen list, event, round, game, scorecard or player view | Opens the corresponding workspace or public detail where available. Upcoming Events and phone-only views retain their exact mobile link. |
| Likes, Miniatures and Reports | Opens the requested tab, period or day. Reports asks for Premium. | Likes and Reports select the supported period or report. The current Flutter web Miniatures route lands on Home. |
| Library, Collections, Prep and Smart Events | Opens the hub, selected tab or identified item | Workspace views are offered where the selection is implemented. A phone-only filter, component or account uses the mobile handoff. Private data still requires the recipient's own access. |
| Inbox, Profile, Search, Board, Rankings, How to and Settings | Opens the named page or selected section | Workspace routes cover matching pages, including an identified Inbox message. Phone-specific subsections keep the full address in the handoff. |
| Botvinnik, Head to Head and Countrymen | Opens the selected feature or tab subject to availability | Botvinnik and Countrymen have workspace views. Head to Head uses the phone handoff. |
| Play, board editor, game search and broadcast search in the web app | Opens the HTTPS workspace URL | Older presets still use `app.chessever.com`, which redirects to the same path on `chessever.com`. |

The public handoff keeps the full mobile destination in its QR code and phone
action. In addition to Feed and Reports, it serves the mobile My Space overview,
Head to Head, Upcoming Events, account details, the Openings and Smart Events
search sections, date-specific Calendar links, Prep Games or Players lists,
account-filtered Prep profiles, a single event in the Library database, and
mobile-only settings sections. An unfiltered Calendar link can open the public
calendar. The desktop Watch placeholder and the disabled mobile Streaks feature
are omitted from the publisher presets.

Nudge **placement** identifies a control in the mobile UI. The **destination**
of its See action is a separate link. A marker on the dock's Feed tab can link
to a particular article, for example. See [Discovery Nudges](discovery_nudges.md)
for placement IDs and compatibility with previously published campaigns.

## Catalog

### In-app web pages

Use `com.chessever.app://webview?url=<encoded-url>` or
`https://chessever.com/app/webview?url=<encoded-url>` to open a web page inside
the mobile app. Encode the complete target with `encodeURIComponent` (including
its query string and fragment). Example:

```text
com.chessever.app://webview?url=https%3A%2F%2Fchessever.com%2Faccount
```

Notification payloads can set `data.route` to a plain HTTP(S) URL or one of the
WebView wrappers. An explicit route takes precedence over `inbox_message_id`.
`data.url` also opens ordinary web URLs in the WebView, while existing native
ChessEver destinations (games, events, news, `/app/...`, etc.) retain their native
routing, including when supplied as `data.route`. Use an explicit WebView wrapper
to open a recognized native page as web content. An Inbox publication without
an explicit route still opens its message, regardless of its article action URL.

Signed-in production users automatically share their Supabase session with
`https://chessever.com`, `https://www.chessever.com`, and
`https://broadcast.chessever.com` on port 443. A hidden, inert same-origin
`/favicon.ico` document seeds the web client's Supabase localStorage key before
loading the target. The origin is checked inside the same JavaScript invocation
that writes storage. Access/refresh tokens never enter URLs, request headers or
logs; OAuth provider tokens are excluded. Other hosts, arbitrary subdomains,
HTTP pages and alternate ports receive no mobile credentials. Signed-out users
have any previous session removed before the trusted page loads. This relies on
the web client's `sb-oelbsuggrzyqwzmvidju-auth-token` storage contract.

Both URL schemes reject embedded username/password credentials and non-web
targets such as `javascript:`, `data:`, and `file:`. The screen supports Back,
Close, and retry after a load failure.

### Native destinations

Every path component is meaningful. Unknown suffixes and unknown query keys are
rejected, including suffixes after an otherwise supported parent. A single
trailing slash is allowed. Values shown as `<id>` are percent-encoded path
segments; a FIDE ID is a positive integer of at most 12 digits.

| Route | Landing page | Optional query |
| --- | --- | --- |
| `/app`, `/app/home` | Home, Today | None |
| `/app/home/today` | Home, Today | None |
| `/app/home/my-space`, `/app/my-space` | Home, My Space | None |
| `/app/my-space/prep` | My Space Prep component | None |
| `/app/my-space/library` | My Space Library component (databases only) | None |
| `/app/my-space/likes` | My Space Likes component | None |
| `/app/home/discovery` | Home, Discovery | None |
| `/app/events`, `/app/events/<current, past or upcoming>` | Events dock tab and selected list | None |
| `/app/profile`, `/app/profile/account` | Profile dock tab or My Profile | None |
| `/app/botvinnik` | Botvinnik dock tab when available and enabled | None |
| `/app/search`, `/app/search/openings`, `/app/search/smart-events` | Search or its full section | None |
| `/app/board`, `/app/rankings`, `/app/learn` | Board (sign-in guard), Rankings, How to | None |
| `/app/versus`, `/app/versus/players`, `/app/versus/countries` | Head to Head (players only; the old Countries link opens it too) | None |
| `/app/countrymen[/<events, games or rankings>]` | Countrymen on the selected tab | `country`, a recognized country code |
| `/app/smart-events/<preset>` | Smart Event | `tab=about\|games\|events` |
| `/app/collection-authors/<author-id>` | Published collection author | `tab=about\|collections` |
| `/app/inbox` | Inbox list | None |
| `/app/inbox/<message-id>` | Exact visible inbox publication | None |
| `/app/feed` | Feed | None |
| `/app/news` | Discovery News | None |
| `/app/news/<id>[/<slug>]` | Published ChessEver article in the shared reader | None |
| `/app/news/partners/<source>/<id>[/<slug>]` | Published partner article in the shared reader | None |
| `/app/likes`, `/app/likes/<about, games or players>` | Public most-liked games and hub tabs | None |
| `/app/likes/<period>` | Likes on `today`, `week`, `month`, or `year` | `date=YYYY-MM-DD`, `view=games` or `players` |
| `/app/my-likes` | The reader's liked games | None |
| `/app/miniatures` | Miniatures | None |
| `/app/miniatures/about`, `/app/miniatures/players` | Selected Miniatures tab | None |
| `/app/miniatures/games` | Miniatures Games, optionally filtered to one PGN calendar day | `date=YYYY-MM-DD` |
| `/app/reports` | Game Reports, behind its existing Premium gate | None |
| `/app/reports/<type>` | Selected report-type tab, with the same Premium gate | `date=YYYY-MM-DD` |
| `/app/my-prep` | My Prep | `tab=games\|profiles\|players` |
| `/app/my-prep/<profile-id>` | Existing local Prep profile | `account`, `tab=about\|games\|build-tree` |
| `/app/library` | Library | None |
| `/app/library/database` | ChessEver Database | `event`, exact database event name |
| `/app/collections` | Published collections | `tab=about\|collections\|authors` |
| `/app/collections/<collection-id>` | Published collection with fresh access information | `tab=about\|games\|players` |
| `/app/calendar` | Calendar, optionally on one day | `date=YYYY-MM-DD` |
| `/app/favorites` | Favorites: Games while a favorite is playing, otherwise the Favorites list | None |
| `/app/favorites/games` | Favorites games | None |
| `/app/favorites/list`, `/app/favorites/events` | Saved Favorites list | None |
| `/app/favorites/players` | Players to follow | None |
| `/app/settings` | Settings | None |
| `/app/settings/board` | Settings with Board expanded | None |
| `/app/settings/engine` | Settings with Engine expanded | None |
| `/app/settings/botvinnik` | Settings with Botvinnik expanded | None |
| `/app/settings/notifications` | Settings with Notifications expanded | None |
| `/app/settings/customization` | Settings with Customization expanded | None |
| `/app/players/<fide-id>` | Player About | `name` |
| `/app/players/<fide-id>/about` | Player About | `name` |
| `/app/players/<fide-id>/games` | Player Games | `name` |
| `/app/players/<fide-id>/events` | Player Events | `name` |
| `/app/players/<fide-id>/openings` | Player opening tree, behind its existing Premium gate | `name`, `color`, `fen`, `moves` |
| `/app/streaks` | Streaks wall | `tc` |
| `/app/streaks/<fide-id>` | Player streak card | `tc` |
| `/app/explorer` | Isolated board and opening explorer | `fen`, `moves` |
| `/app/positions` | Explorer at a position | **Required** `fen`; optional `moves` |
| `/app/openings/<ECO>` | Explorer on the catalog opening line | None |
| `/app/games/<game-id>` | Existing game resolver | `fen`, `ply`, `src=gamebase` |
| `/app/books/<share-token>` | Existing book preview resolver | None |
| `/app/databases/<folder-id>`, `/app/folders/<folder-id>` | Existing database resolver | None |
| `/app/player/<route-id>` | Existing FIDE or Memorial profile resolver | None |
| `/app/player/<name-slug>/<route-id>` | Existing FIDE or Memorial profile resolver | None |
| `/app/broadcast/<event-id>` | Existing broadcast resolver | `tab` |
| `/app/broadcast/<slug>/<event-id>` | Existing broadcast resolver | `tab`, `round` |
| `/app/broadcast/<slug>/<event-id>/round/<round-id>` | The specified broadcast round | None |
| `/app/broadcast/<slug>/<event-id>/player/<fide-id>` | Event player scorecard | None |
| `/app/broadcast/<slug>/<event-id>/team/<team-name>` | Event team scorecard | None |

The Smart Event presets are `super-gm`, `gm`, `im`, `fm`, `cm`, `classical`,
`rapid` and `blitz`. A collection author ID starts with `account:` or `credit:`
and ends in its 32-character hexadecimal catalog identifier.

`account` is the exact existing Prep account key, such as `lichess:username`;
the profile and account must exist on the receiving device. These local IDs
are appropriate for a known recipient, not a general campaign.

`color` is `white`, `black`, or `all`. `tc` is `standard`, `rapid`, or `blitz`.
`tab` is `about`, `games`, `standings`, `bracket`, or `players`; the existing
event screen normalizes tabs to the selected event's actual layout. Streaks
links are reserved for builds with the Streaks feature enabled. The current mobile
release has it switched off and the publisher omits it from the presets.

`ECO` is an uppercase code from A00 to E99 with a playable bundled catalog
line. `fen` must describe a valid standard-chess position. `moves` is a
space-separated SAN or UCI line played from the standard start. Move numbers
are accepted. Every move must be legal; when both `fen` and `moves` are given,
the entire line must reach that FEN. Invalid lines never open a partial position.

## Validation and routing boundary

News shares use `https://chessever.com/news/<id>/<slug>` or
`https://chessever.com/news/partners/<source>/<id>/<slug>`. The same paths work
with `www.chessever.com` and `com.chessever.app://news/...`. The id and publisher
resolve the article; an absent or stale slug does not break it. Cold links wait
for startup/session restoration and open above Home. Warm News links
close the pages over Home and open Discovery, News and the article, so Back leads
through them. `/news` and paginated index links open the News catalog.

News, news posts in Feed, article links and incoming shares open the same
unrestricted reader. On supported mobile platforms, readers without a paid
subscription see Feed's swipeable ad pages between articles, at positions
3, 8, 13…; the News grid stays article-only. No ad-or-subscription prompt gates
reading. Pulling up past the bottom of an article fills an indicator; releasing
past its threshold advances one page, including an ad when due. The footer can
also be tapped. Short pulls and momentum scrolling do not turn pages.
Only published records are resolved, including articles outside the latest Feed
batch. Partner original URLs remain separate from ChessEver share URLs.

`test/fixtures/news-links.json` is mirrored in `chessever_web_frontend`; both
test suites verify the same identity and slug contract. The website owns the
iOS association file and the `/api/og/news` previews. Android claims the app namespace and selected public content and hub paths
on both ChessEver HTTPS hosts. The public site serves a fallback when the OS
does not open an installed app.

The whole route is limited to 4,096 characters and each decoded path segment
to 200. Empty segments, dot traversal, backslashes, decoded slashes, controls,
malformed percent escapes, fragments, credentials, external hosts, non-HTTPS
web URLs, duplicate query keys and empty query values are rejected. An internal
path is a supported route schema, never an arbitrary Flutter named route.

The parser lives in `lib/services/app_destination.dart`. The executor in
`lib/services/app_destination_service.dart` constructs real screens and retains
their access checks. It delegates exact Inbox loading and existing content
resolution back to DeepLinkService. Adding a destination requires an explicit
parser branch, executor, tests, and a matching admin validator/catalog change.

## Release and device verification

Ship the phone, desktop workspace and website routes before publishing campaigns
that rely on new destinations. The published content can use a single HTTPS
link across platforms. Older clients can only open routes they implement. A
specific Prep profile requires local data, and Botvinnik requires an enabled
tab. Real device verification covers OS link association, cold start, warm
taps and cancellation of access prompts.

## Examples

```json
{"type":"inbox_message","inbox_message_id":"published-message-id"}
```

```json
{"type":"inbox_message","inbox_message_id":"published-message-id","route":"/app/settings/notifications"}
```

```json
{"type":"call_to_action","route":"/app/players/1503014/games"}
```

```json
{"type":"call_to_action","route":"/app/broadcast/olympiad/event-id/team/United%20States"}
```

For device verification, tap a default Inbox push on a terminated app, then an
Inbox push with `/app/settings/notifications`, then a standalone push targeting
a player Games tab or event scorecard. Confirm the exact target and Back to Home.
Repeat a Premium destination as a free reader and cancel its prompt; there must
be no unexpected fallback navigation. Live-app testing is performed by the user.

Switching between Today, Week, Month and Year resets to the latest range.
Likes section links follow the current calendar period when `date` is absent.
With `date`, the ranking opens the day, Monday-based week, month or year
containing that date. Long-press a period or the date label, then choose Share.
These URLs also work as notification `data.route` or `data.url` values.

## Likes ranking pagination

Likes reads 12 games at a time and loads another page when its footer enters the
scroll cache. Boards use lazy slivers in board, grid and compact-row views.
Games and Players share the loaded pages for the selected calendar window;
Players aggregates those loaded games. Changing the period/date or refreshing
starts a new ranking. Failed pages retain earlier games and offer Retry.

The additive migration `20261028150850_likes_ranking_pagination.sql` installs
`most_liked_ranking_page` in production project `oelbsuggrzyqwzmvidju`. It keeps
the older `most_liked_ranking_preview` API intact. Until the new RPC is deployed,
the app falls back to that preview and its existing cap.

Pages use `(like_count DESC, source_game_id ASC)` keyset cursors and fetch one
extra aggregate row to detect the next page. Only games with at least two distinct
likes qualify. Cursors advance over unresolved games, and appended IDs are
deduplicated if the live ranking changes. Ranks reflect the positions read;
pull-to-refresh gets a fresh ordering. Only authenticated callers may read the
aggregate IDs/counts; individual game access retains its existing Premium guard.

`supabase/tests/likes_ranking_pagination.sql` verifies the actual migration in an
empty disposable PostgreSQL database, including more than 50 results, ties,
window boundaries, distinct-user likes, page caps, cursors and authentication.
It is a local fixture, never a production SQL script.

## Miniatures sharing

Long-press any Miniatures tab or a dated heading in Games, then choose Share.
Tab links open that tab with the default Games filters. A Games date link sets
both date bounds to the shared PGN calendar day and opens Games. Other search
and filter settings are reset in the linked screen's own scope. These routes
work through HTTPS links, the app scheme and notification `data.route`/`data.url`.

## Reports sharing

Long-press a Reports type chip or date heading, then choose Share. `<type>` is
`all`, `missed_chance`, `upside_down`, `comeback`, `one_blunder`, `great_escape`, `domination`,
`squeeze`, `brilliant`, `miniature` or `marathon`. Legacy `deadlock` links open All
Reports and retain the date. A date link preserves the type
and filters the paginated query to that UTC calendar day, using inclusive
midnight and exclusive next midnight. Undated type links browse all days.
The linked screen owns its type/date state, preserving an already-open Reports
screen. HTTPS, app-scheme and notification routes use the same Premium guard.

My Space: hold Prep, Library, or Likes outside Edit and choose Share. These
links open the recipient's own workspace; they do not publish private data.

Discovery: hold Feed, Likes, News, Reports, or Miniatures and choose Share
to share that component's `/app/...` landing page. Normal taps still open it.
