# Discovery Nudges and editorial destinations

Publish from Content > Nudges in the web admin. An empty marker label keeps the
breathing dot. A label such as `NEW` or `New` becomes a small word marker. Labels
preserve case and allow one word of up to 8 Unicode code points.
Icon-sized controls keep the circle when a whole word cannot fit; the word
remains available to screen readers. Words never shrink or cover a neighbour's
tap target.

Each campaign supports up to 5 tooltip messages, each containing 1-140 Unicode
code points and an optional HTTPS `See` destination. A silent campaign has no
messages. Reaching the target opens the stack with a `1/2`, `2/2` counter,
previous/next controls and an icon + See action for the current message. Messages
from different active campaigns on the same target also stack in publication
order. Reaching a trail hop only clears that hop and shows no tooltip.

The highlighted control retains its normal behavior. The message stack is shown
above the destination that control opens, and survives a drawer being removed.
Close, Back or tapping outside dismisses the tooltip. Interactive stacks do not
expire while the user is reading. A campaign is acknowledged once on reaching its
target, as before; Show again increments its revision to show it again.

Remote Config remains one production parameter, `discovery_dots`, in
`chessever-53078`. Publish the whole list after Add, Edit, Pause, Resume, Show
again or Remove. Example (illustrative, not published):

```json
{"dots":[{"id":"feature-launch","rev":1,"target":"home.tab.discovery","trail":["home.nav.home"],"label":"NEW","message":"Read the Feed.","messages":[{"body":"Read the Feed.","action_url":"https://chessever.com/app/feed"},{"body":"See your game reports.","action_url":"https://chessever.com/app/reports"}],"enabled":true,"name":"Feature launch"}]}
```

## Audiences

A Nudge for everyone is published under `dots`. A Nudge with an audience is
published under `targeted`, each row carrying only `"audience_id"`: the id of
the admin portal's audience filters in `editorial_private.audiences`. Filters
can list chosen user ids, and every install can read Remote Config, so they
never leave the database. Builds before 36.9.6 read only `dots`, so they never
show a targeted Nudge. Newer builds send `{dot id: audience_id}` to
`match_editorial_audiences`, which checks the signed-in account only, and light
the ids it returns. No account, no answer, an unknown id or an error shows no
targeted Nudge; Nudges for everyone are unaffected. The check repeats when the
account or the published audiences change.

## Floating only: no layout change

A Nudge never moves, resizes, remounts or re-hit-tests the app. Every anchor is
always wrapped the same way whether or not a Nudge is live, so publishing,
pausing or removing one only paints or stops painting. The dot/word marker paints
in a zero-size positioned layer above its surface, ignores touches, and reports
no text baseline, so even a baseline-aligned row stays put
(`test/discovery_dots_test.dart`). Tooltips and bubbles are separate overlays
above the route. A marker can be clipped by a clipping ancestor, but it never
takes space.

## On, off and remove

Everything is driven by the `discovery_dots` Remote Config parameter, with no
app release required. In admin, Pause (`enabled: false`) hides a Nudge and
Resume shows it again to anyone who has not yet reached it. Remove deletes it
from the parameter. Show again raises `rev` so it returns for everyone. A new
Nudge starts at a timestamp revision, so a recreated name is never hidden by an
old dismissal. Open apps apply a publish within seconds through the Remote
Config real-time listener. Other apps apply it when they next return to the
foreground or launch. An empty or invalid value shows no Nudges at all.

`message` retains the first tooltip's text for older app builds. Older campaigns
with only `message` continue working. Unsupported/unsafe action URLs are omitted
by the phone; publication rejects them in admin.

## Placements in the current app

The publisher catalogs 85 placements, including two from earlier shells.
The mobile regression checks the published IDs against the dock, pages and
tab controls that draw their markers.

| Area | Controls editors can mark |
| --- | --- |
| Dock | Home, Events, Botvinnik when enabled, Feed, Profile |
| Home | My Space, Today, Discovery and the Search button |
| Discovery | News, Likes ("Most liked"), Collections, Reports ("Analysis"), Head to Head |
| My Space | Prep, Library and Likes |
| Search | Top players, Openings, Smart events, Coming up, Collections and News |
| Profile | My account, Inbox, Board, Calendar, Rankings, How to, Settings, Feedback, Rate, About and Free plan for eligible readers |
| Page tabs | Events lists, Rankings, broadcasts, Smart Events, players, Collections, individual collections and authors, Prep and profiles, Miniatures, Likes, Most liked, Head to Head and Countrymen |
| Game board | Explorer and Engine controls |

The current Feed placement is `home.nav.feed`. A Search-section campaign goes
through `home.nav.home` and `home.search`. Editors can mark a tab inside a specific
type of page. The marker appears on eligible instances of that page.

Stored campaigns for the former Search dock slot now lead to Home's Search
button. The former Collections dock slot leads through Home and Discovery.
Discovery's former Miniatures tile leads to its Analysis section, its former
Events and Feed tiles to the dock's Events and Feed slots (from 40.18.3).
The former Prep tabs My games, Opponents and Favorites resolve to Games,
Profiles and Players. A campaign for the removed Desktop drawer row or Head to
Head About tab is skipped so the next eligible campaign can appear.
On mobile 39.20.3 and later, a reader with Botvinnik switched off, a subscriber
without a Free plan row, or a reader whose Inbox row is unavailable can still
receive the next eligible campaign, including a Feed nudge. An unavailable
placement keeps its original delivery timestamp.

Search placements and the My account placement require mobile 39.20.3 or later.

## Attaching a destination

Use the destination picker for a nudge's See action, an Inbox link or button, a
Story link, or a push. For a News article, use the same canonical URL in an
inline link. For example, `https://chessever.com/app/feed` selects the phone's
Feed dock tab. A nudge can be placed on one control and link to another page.

The [attachment route catalog](mobile-app-routes.md) lists addressable pages,
entity IDs, tab and date syntax, access requirements and desktop handoffs.
Existing HTTPS game, player, broadcast, book and database shares remain valid.
The destination screen applies its normal access rules. Dismissing a Premium
prompt consumes the tap.

## Device verification (user-owned)

After deploying the admin change and installing the mobile version:

1. Publish a NEW marker with two tooltip messages and different See destinations.
   Confirm case, full label, 1/2 and 2/2, previous/next, Close and outside dismissal.
2. Try a tab, a tile and a drawer row. The ordinary tap still works; the tooltip
   stays above the resulting page and the link for the current message opens.
3. As a free user, try an Inbox button and Nudge See to Reports and a Premium
   collection. Dismiss the prompt: neither destination opens. Unlock: the exact
   destination opens once. Repeat with Premium already active: no prompt.
4. Check large text, small phones, both themes and reduced motion. The tooltip
   text may scroll, but its action/navigation controls stay visible and tappable.
5. Check an older single-message campaign and a silent dot, then Show again.
6. Open `https://chessever.com/app/feed` from a News paragraph, Inbox button,
   Story and nudge. Tap a push to the same path with the app closed and open.
   Each tap should select Feed in the existing dock. Scan the desktop handoff
   on a phone and verify the same tab.
7. With the app open on the target screen, publish Pause, then Resume, then
   Remove. The marker disappears and reappears within seconds, and nothing on
   the screen moves at any point.

No production configuration, migration or notification is changed by the local
implementation or tests. The existing rich Inbox migration is still required
for the rich admin composer.
