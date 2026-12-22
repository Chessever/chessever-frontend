# ChessEver mobile link compatibility

19 December 2026 • Local review against native stable `8ddee5a0`, website main `982c9b31` and desktop main `4baf6164`. The desktop Worker owns dispatch on the apex. Next still supplies association assets, backend pages and install helpers. The [attachment catalog](mobile-app-routes.md) lists the exact mobile parameters. The [earlier audit](deep_links.md) documents the underlying transports.

**The public iPhone tournament gap is still open.** Both public hosts, their root and well-known files, and both Apple CDN copies omitted `/events` and `/event`. The US App Store lookup and listing showed 40.5.0. The US Play page exposed 40.5.0 in version metadata, which cannot establish the installed version or every rollout cohort. The associated domains already exist on older iPhones. Keep the website behavior until a separate release decision.

## Reading the matrix

- Each row compares the base with the local branches. **A single outcome is unchanged before and after.** Arrows show a difference. The browser column applies without an app, on a declined launch and on normal desktop visits. Unless stated otherwise, use HTTPS on chessever.com or www.chessever.com. HTTP redirects do not guarantee a second chance for OS dispatch.
- **Browser** means no matching OS claim. **Return to web** means the OS may deliver the tap to Flutter, which then uses a browser view with the URL. **Handoff** means an explicit mobile action or QR rather than a desktop equivalent. **Same native** means the identical Flutter destination and change shown in the Android column. A native result assumes a verified installation and normal link preferences.
- **Guest** means a restored guest or signed-in account can enter. With no session, a native content link can wait for onboarding. **Public** means ordinary web browsing without login. No Premium requirement applies at entry unless noted. Access to private data, purchases and specific games is checked separately. No reader inherits the sender’s permissions.
- **T** means automated routing, widget, provider or URL tests for that behavior. **S** means source or configuration review. **H** means read-only public HTTP evidence. These are evidence for the indicated layer only. **Every Android and iPhone result requires physical verification.** The unshipped website fixes and any later association changes require separate approved deployments. No OS claims changed locally.

## Public routes and tournament identity

| Route | Browser before → local | Android before → local | iPhone before → local | Access, fidelity and evidence |
|---|---|---|---|---|
| `/`, `/home`, bare `/broadcast` | Home, broadcast normalizes to current | Browser | Browser | Public. Home tabs can normalize. S T |
| `/app`, `/app/` | Bare /app redirects to /mobile | Native Home | Browser | Guest. Prefer /app/home for both phones. S T |
| `/events`, `/event` and trailing slash | Event directory | Events dock | Browser | Public, guest. Direct Android claim starts with 40.6.3. S T H |
| Directory with `status` or `tab` current, past or upcoming | Selected period | Default list → selected period | Browser | Also recognized when delivered to the iOS router by an attachment. S T |
| Directory with `filter=fide`, date, month, q or page | Filtered list | Filters lost → return to web with selection | Browser | Public. Default filter=all can use Events. S T |
| `/calendar`, `/broadcasts`, filtered `/broadcast` | FIDE or event directory | Browser | Browser | Public aliases. A deliberately addressed /app/calendar is different. S T |
| `/events/{slug}`, `/event/{slug}`, optional `~tourId` | Event workspace | Detail by tour or unambiguous slug, otherwise return to web | Browser | Public, guest. Existing past-event shortcuts and gated games keep their own checks. S T H |
| Event `/about`, plural `/home`, legacy `?tab=about` or `home` | About | About | Browser | Public, guest. Singular /event/{slug}/home has no browser handler in reviewed sources. Avoid that spelling. S T |
| Event `/games`, coverage `?tab=` | Games, bracket, standings, players, board prizes or about | Nearest supported tournament panel | Browser | Guest. Format controls which panels exist. No guarantee of an identical subpanel. S T |
| Event `/players`, `/results` | Players or results | Standings | Browser | Guest. Roster and table detail have no exact mobile equivalent. S T |
| Event `/news`, `/schedule` | News or schedule | About or Games respectively | Browser | Guest. Intentional approximation. S T |
| Event `?tour=T&round=R`, round alone or explicit expired selection | Resolves edition and round | Could trust a conflicting ID or fall back to another tour → verify parent, preselect exact round or return original URL to web | Browser | Guest. Populated rounds verified at router and provider boundaries. Empty rounds can auto-select a playable one. T S |
| Event with edition alone or `combined=1` | Selected edition or combined coverage | Could guess one category → return to web | Browser | Full query retained. An explicit valid tour or round can identify an edition. T |
| `/calendar/{slug}/{key}`, `/events/calendar~…`, `/events/chesscom/…` | Calendar entry or archive | Browser for calendar path, return to web under event prefix | Browser | Public, intentionally web-only. T S |
| Event assets, double separators, unknown sections, deeper paths | Website or missing resource | Some images and empty components treated as events → return to web for rejected paths | Browser | Known image extensions, missing interior segments and unsupported sections tested. T |
| `/broadcast/{slug}/{id}`, `/broadcast/{id}` | Canonical resolution, original workspace if lookup fails | Resolve known tour, group or legacy round ID | Same native | Public, guest. Standings and bracket shares keep their requested mode where available. S T |
| `/broadcast/{slug}/{id}/round/{R}`, `?round=R` on slug and ID | Selected round | Query lost or stale identity accepted → validate tour or group against round, exact selection or return to web | Same native | Explicit path takes priority. Legacy PGN round and game forms also supported. T |
| Legacy broadcast with `?game=G` | Spectator game, embedded board stays web | Tournament instead of game → exact game, embed returns to web | Same native | Guest, normal board gates. T |
| Broadcast suffix `/player/{fide}` or `/team/{name}` | Scorecard | Parent event then standings entry | Same native | Valid roster required. Distinct from the teams directory. S T |
| Broadcast signin, editor, settings, hubs, teams index, game search | Browser tools | Existing prefixes can launch app, then return to web | Browser for explicit exclusions, hub-slug aliases may return to web | Tool authorization unchanged. T S |

## Games, discovery and personal destinations

| Route | Browser before → local | Android before → local | iPhone before → local | Access, fidelity and evidence |
|---|---|---|---|---|
| `/games/{id}` live | Board with source context | Canonical ID then Lichess ID, derive actual round → also prevent stale context writes | Same native | Guest. Ordinary current games free subject to web viewing allowance. T S |
| Same link, finished | Replay | Same game and normal replay start | Same native | Finished game in ongoing event differs from archived event. Existing archive access applies. T S |
| Game UUID with `src=gamebase` | Archive board | Direct archive lookup. Plain UUID miss can try archive | Same native | Archive access prompt before lookup. Denial never grants access. T S |
| Game `?fen=` or `?ply=` including `/app/games/{id}` | Seek position | Incomplete parsing or old position reused → valid FEN first, bounded half-moves otherwise, seek loaded board | Same native | Same game gate. Zero means starting position. Both sources tested live and finished. A valid unmatched FEN cannot invent a move. Flip, POV and combined UI are separate. T |
| Extra game path or unrelated host | Website or missing resource | Wrong board possible → reject foreign host or return unsupported path to web | Same native if delivered | No general host claim. Malformed escapes rejected. T |
| `/player/[slug/]{identity}`, About, Overview | Profile | Numeric FIDE, reused or Memorial identity, About | Same native | Public, guest. Arbitrary archive UUID support unverified, prefer website. S T |
| Player Games, Events or News | Corresponding activity | Games, Events or About for News | Same native | Public, guest. A Games link keeps `time`, `result`, `color` and `eco` (more than one filter needs Premium, as in the app); the site's sort and page are not carried. Opening tree and games have separate gates. S T |
| `/rankings`, `/chess-players[/{category}]` | Rankings | Browser | Browser | Public. /app/rankings is a separate phone catalog entry. S |
| `/chess-players/country/{slug}[/news]` | Country rankings or country news | Browser | Browser | Public. Preserve filters and pagination on site. No mapping to Countrymen. S |
| `/news`, `/news/{id}/{slug}`, partner `/news/partners/rookreview/{id}/{slug}` | Catalog or article | Exact published article by source and ID | Same native | Public, guest. Slug decorative. Auxiliary publication web pages may show the list. S T |
| `/collections`, `/collections/{slug}?tab=…` | Catalog or selected tab | Some paths defaulted to Games → About, Games or Players | Same native | Public catalog. Locked content keeps its entitlement or purchase check. Editorial flow checks access before opening. T |
| `/books/{share}` | Valid share preview or revoked state | Shared book preview | Same native | Guest entry, valid share and recipient rights required. No subscription transfer. S T |
| `/databases/{folder}` | Recipient’s library | Folder if accessible, failure otherwise | Same native | Web account. Native session and ownership or subscription required. S T |
| `/folders/{folder}` | Folder alias | Same folder | Browser | Same rights. Use /databases/{id} or /app/folders/{id} for direct iPhone routing. S |
| `/databases/twic[?event=…]` and advanced search | Database search | Private folder lookup → database with event, advanced search returns to web | Same native | Normal database and archive checks. S T |
| `/library`, `/my-likes`, `/my-prep` | Library, liked games or Prep | Corresponding hub | Same native | Guest hub entry. Personal data tied to recipient, account or local device. S T |
| `/favorites`, `/analysis`, `/board` | Favorites or analysis | Browser | Browser | Personal favorites require account on web. Basic web analysis free. Phone Board catalog requires full login. S |
| `/feed`, `/likes`, `/miniatures`, `/reports`, `/inbox` | Handoff or feature alias. Web Miniatures can land on Home | Native hub | Same native | Guest, Inbox scoped, Reports requires Premium. Use catalog paths for selected date or section. S T |
| `/premium`, `/pricing`, gift, checkout, payment, thank-you | Marketing or web transaction page | Browser | Browser | Public marketing. Payment and subscription management retain their own authorization. S T |
| Account, admin, API, legal, update, unknown site routes | Website, authorization or 404 | Browser | Browser | No broad claim. Explicit trusted WebView actions are a separate transport. S T |

## Explicit mobile handoffs

The following paths are relative to `/app/`. Named phone destinations are an explicit catalog. Android's existing prefix can also deliver invalid leaves. iOS lists specific paths and some families, so a valid-looking new leaf is never automatically safe to publish. The browser column describes the apex resolver or the fallback handoff. Fine-grained platform decisions still depend on the URL, data availability and OS settings.

| Catalog leaf | Browser before → local | Android before → local | iPhone before → local | Access, fidelity and evidence |
|---|---|---|---|---|
| home, home/today, home/discovery | Home or Discovery | Corresponding Home page | Same native | Public, guest. T S |
| home/my-space, my-space, my-space/{prep,library,likes} | Handoff for overview, corresponding personal workspace for components | My Space or exact component | Same native | Recipient’s local or account data only. T S |
| events, events/{current,past,upcoming} | Directory | Selected Events dock list | Same native | Guest. Existing iOS claims are independent of /events. T H |
| broadcast/{id}, broadcast/{slug}/{id}, round, player, team suffixes | Event or scorecard | Corresponding legacy resolver, slug and ID round query rejected → passed through | Same native | Guest. Validated identifiers, tab retained where supported. T |
| games/{id}, books/{share}, databases/{id}, folders/{id}, player/[slug/]{id} | Corresponding workspace or share | Native resolver, game ply rejected → accepted | Same native | Same gates as public forms. Strict catalog validation. T |
| players/{fide}[/about,games,events] | Player, relevant section | Exact tab, optional name | Same native | Public, guest. T S |
| players/{fide}/openings | Handoff | Player tree with color, line and FEN | Same native | Premium required. T |
| rankings, favorites/players | Rankings | Player rankings | Same native | Guest. Not a country-specific website ranking. T |
| countrymen[/games,events,rankings] | Countrymen | Requested tab and valid country code | Same native | Guest. Separate from public country SEO pages. T |
| versus[/players,countries] | Handoff | Head to Head tab | Same native | Guest. T S |
| favorites[/games,list,events] | Personal favorites | Games or saved list, Events maps to list | Same native | Web account, mobile session, protected content separately gated. T |
| feed, news, news/{id}[/{slug}], news/partners/{source}/{id}[/{slug}] | Feed handoff or News workspace | Feed dock, News catalog or exact published article | Same native | Public, guest. T |
| collections[/{slug}], collection-authors/{id} | Catalog, detail or author | Requested catalog, collection or author tab | Same native | Guest, game-specific rights. T |
| library, library/database | Library or database, filtered handoff where applicable | Library or database with exact event name | Same native | Recipient access, game gates and quotas remain. T S |
| likes[/about,games,players,today,week,month,year], my-likes | Workspace | Selected period, date and view or recipient's liked games | Same native | Public Likes vs private My Likes. T |
| miniatures[/about,games,players] | Flutter web intentionally lands on Home | Selected tab and optional Games day | Same native | Guest. Web loses this selection by design. S T |
| reports[/{type}] | Report workspace where supported | Type and optional date | Same native | Premium. Declined access consumes the tap. T |
| my-prep[/{profile}] | Workspace or handoff for phone filters | Tab or profile with local account match | Same native | Local profile and feature permissions required. No private filters added to attribution. T S |
| calendar | FIDE directory | Calendar, optional valid day | Same native | Guest. Does not claim individual calendar-only event pages. T |
| search[/openings,smart-events], smart-events/{preset} | Search or selected feature, phone-only sections use handoff | Section or named Smart Event and valid tab | Same native | Guest. Invalid preset rejected. T |
| board | Analysis or editor | Full sign-in guard then Board | Same native | Existing mobile login required. T |
| explorer, positions, openings/{ECO} | Explorer or board | Legal line, position or catalog opening | Same native | Guest entry, existing advanced feature gates. Positions requires FEN. T |
| profile, profile/account | Workspace or mobile action for account | Profile dock or My Profile | Same native | Guest profile, own account actions require authorization. No public /account takeover. T |
| settings[/board,engine,botvinnik,notifications,customization] | Settings or phone handoff | Settings with chosen section | Same native | Session, protected operations unchanged. T |
| botvinnik, learn | Workspace or How to | Enabled assistant dock or How to | Same native | Feature availability and quotas unchanged. T S |
| inbox[/{message}] | Recipient’s Inbox | Inbox list or exact visible publication | Same native | Session and recipient match. Expired item cannot substitute another message. T |
| webview and bare /webview | Validated wrapper | External own-site HTTPS in WebView, untrusted other sites go to browser | Same native | No automatic account access. Trusted editorial target rules differ. T |
| streaks[/{fide}] | Handoff | Feature disabled in audited source | Same native | Do not promote while disabled. Standalone streaks host stays on web. S T |
| repertoire, unknown leaves | Repertoire workspace or missing page | Existing prefix can deliver, unsupported catalog leaf returns to web | Browser unless covered by an existing family | Signed-in Repertoire. Push-specific support is separate. S |

## Other transports and startup

| Source | Browser or absent app | Android before → local | iPhone before → local | Access, fidelity and evidence |
|---|---|---|---|---|
| app.chessever.com or www | 301 or 308 to apex preserving tested path and query | app host unclaimed. Delivered legacy HTTPS values now normalize to apex. www uses normal claims | Same, subject to iOS exclusions | Redirect alone does not guarantee a native open. H T |
| Legacy broadcast hosts and /webapp/ | Resolve to apex, possibly via event resolver | Browser first | Browser first | No additional domain claimed. Missing resolver cannot guarantee exact round. S T |
| com.chessever.app:// | No automatic web fallback | Registered scheme for catalog, game, event, broadcast, player, collection, book, folder and WebView actions | Same native | Destination gates apply. Empty restart ignored. Use HTTPS for shares. S T |
| Direct OneLink click | Provider landing or store | Existing host filters, signing verification still needed | No matching applinks details at either provider host | High-impact iOS association gap. H S |
| Attributed store URL | Some destinations became /learn → listed public destinations and safe parameters retained | SDK may deliver approved path | Same native if SDK delivers | No guaranteed replay for direct store visits. Provider delivery untested. T |
| Install conversion callback | No native callback without install | Replayed cached tap → first-launch value only, without waiting for cache write | Same native | Live unified deep links still route. T |
| Embedded automatic launch | Could retry with blocked storage → require saved guard, manual action remains | Intent guard | Alternate-host guard | Explicit user tap stays available. Simulated browser only. T |
| Push route, URL, legacy OneSignal launch URL | No dispatch without installed app | Supported event could land at Home, Inbox or web → event detail with round | Same native | Same guest and content gates. Explicit wrapper stays web. T |
| Game or round push, Watch game action | App only | Duplicate delivery could cancel game → one open, newer context wins | Same native, Watch specific to Apple | Typed IDs and per-message deduplication remain. T S |
| Favorite-player News, generic hintless push | App only | Invalid article could displace pending game, Home could interrupt sign-in → ignore invalid identity and respect onboarding | Same native | Published article by ID and source. T |
| Inbox, in-app message, Story, nudge, News action | App only | Event browser and collection default tab → exact supported detail in place | Same native | Existing gate first. Back to origin, dock destinations select shell. T |
| Collection, book, Smart Event, repertoire and Prep pushes | App only | Collection, parent folder, Games tab, matched game or local Prep target | Same native | Account and local availability govern fallbacks. T S |
| PGN file or annotated historical links | Site or local file | Android share intake, linked games and rounds resolved | iOS file intake, same link resolver | No new file handling. S T |

## Check before release

Validate real Android domain verification and Play signing, iOS signed entitlements and cached association updates. Exercise absent, fresh, upgraded and retained older installations. Test cold, foreground, resumed and offline cases, guest upgrade, free and Premium, canceled access, delayed startup, stale/deleted targets, repeated taps, competing actions, returning from a browser and Back. Include an empty round and a second position on a board loading its PGN or previewing an engine line. The provider tests cover a loaded mainline, a board still loading, a board behind the live game and an engine-line preview. No device behavior is inferred from OS eligibility alone.

Do not activate public event claims until compatible binaries are verified available, older-install risk is explicitly accepted and the final path rules pass physical tests. The separate website fixture is a path model only. OneLink association repair is a separate provider decision.
