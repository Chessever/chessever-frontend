# Vendored chessground — ChessEver patch

This is the **verbatim** `chessground` pub package, vendored only so we can carry a
tiny patch. It is wired in via the app's `pubspec.yaml`:

```yaml
dependency_overrides:
  chessground:
    path: third_party/chessground
```

The app's normal dependency stays on the newest published version
(`chessground: ^10.1.1`); this copy must always be re-vendored from that same
newest version so we never fall behind upstream.

## Current vendored version

`10.1.1` (copied verbatim from `~/.pub-cache/hosted/pub.dev/chessground-10.1.1`).

## The patches — the only changes vs. upstream

The patches are marked `CHESSEVER PATCH` in the source.

## Patch 1: detached-controller guard

**File:** `lib/src/widgets/board_controller.dart`
**Fixes:** fatal Sentry **CHESSEVER-1N2** — `ChessboardController.fadeAnimation`
"Null check operator used on a null value", phone/Android, on live/game-card
scrolling, board navigation, and Android PiP resume.

### Root cause

The interactive `Chessboard` reads `controller.fadeAnimation` and
`controller.translationAnimation` on **every `build()`**. chessground wires the
controller's `detach()` (which disposes and nulls those animations) into
`_BoardState.deactivate()`. On phone, reparent/remount timing — Android
predictive-back, PiP surface recovery, list/page recycling — can run a board
`build()` while its controller is momentarily detached. Upstream's getters then
do `return _fadeAnimation!`, whose null-check is only an `assert` in debug but a
hard throw in release → fatal.

### The change

Both getters return a settled fallback instead of throwing when detached:

```dart
@internal
Animation<double> get translationAnimation {
  return _translationAnimation ?? kAlwaysCompleteAnimation;
}

@internal
Animation<double> get fadeAnimation {
  return _fadeAnimation ?? kAlwaysCompleteAnimation;
}
```

(Return type widened `CurvedAnimation` → `Animation<double>`; the only consumers
are the board's two piece painters, which already accept `Animation<double>`.)
`kAlwaysCompleteAnimation` is a non-ticking, fully-settled animation — the
correct semantic for "no controller attached": the static position renders with
no animation, no crash.

## Patch 2: landing settle (classified moves)

**Files:** `lib/src/widgets/board.dart`, `lib/src/widgets/board_painter.dart`
**Why:** a classified move (brilliant, blunder, ...) gets a small landing moment
on its destination square. The app draws the colour effect as an overlay
(`lib/screens/chessboard/classification_fx/classification_landing.dart`); this
patch lets the landed PIECE itself settle, which an overlay cannot do.

### The change (purely additive — defaults reproduce upstream exactly)

- `Chessboard` gains two optional parameters, `landingSquare` (`Square?`) and
  `landingKey` (`Object?`). When `landingKey` changes and `landingSquare` is
  set, the piece on that square springs from scale 1.08 back to 1.0 (~300 ms,
  `SpringSimulation`, damping ratio 0.7) once its move animation has committed.
- `_BoardState` waits for the square to leave `translatingPiecesNotifier`
  (post-frame, then a listener), runs the spring on its own unbounded
  `AnimationController`, and cancels on any later position change, controller
  swap, `landingSquare` → null, deactivate or dispose. Skipped when
  `animationDuration` is zero or `MediaQuery.disableAnimations` is set.
- `PiecesPainter` gains an optional `landingSquareNotifier`; it skips that
  square while set (and repaints when it changes).
- New `LandingPiecePainter` draws just that piece, scaled around the square
  centre, in its own `CustomPaint` layer right above the translating pieces —
  added to the stack only when `landingSquare != null`, so boards that never
  pass it render and cost exactly what they did before.

Wire it from the app by passing the classified move's destination square and a
per-ply key (the same `trigger` given to `ClassificationLanding`).

## Patch 4: performance (no visual or behavioural change)

**Files:** `lib/src/widgets/background.dart`, `lib/src/widgets/static_board.dart`,
`lib/src/widgets/board_painter.dart`
**Why:** boards are on almost every screen, many at once in scrolling lists.
Each item below removes work that produced the same pixels as before. All are
candidates to send upstream.

- **Coordinate labels are laid out once** (`background.dart`, `_coordPainter`).
  Upstream built and laid out 16 `TextPainter`s inside every `paint()` of the
  board background (both the solid and the image background) and never disposed
  them. That ran on each frame of a piece animation and each time a board
  entered a list. They are now cached by `(text, colour)` and dropped when the
  system fonts change.
- **`StaticChessboard` no longer polls during a fling** (`static_board.dart`).
  Upstream checked `Scrollable.recommendDeferredLoadingForContext` every frame
  of a fast fling and called `setState` on every mounted board when it slowed.
  The flag only fed `PiecesPainter.imagesLoaded`, which `paint()` never reads,
  so nothing was deferred. The override, the poll and the flag are deleted.
- **Highlights repaint only when they change** (`static_board.dart`,
  `board_painter.dart`). `StaticChessboard` passes one shared empty map when
  there are no square highlights, `HighlightsPainter.shouldRepaint` compares the
  map by content (`mapEquals`), and `BoardHighlightNotifier.update` returns
  early when all seven fields are unchanged. Before, every parent rebuild
  repainted the whole board layer.
- **Static pieces ignore the game notifier unless they need it**
  (`board_painter.dart`, `PiecesPainter`). The painter reads the game only for
  `sideToMove`, used only by `PieceOrientationBehavior.sideToPlay`; it listens
  to `gameNotifier` only in that mode. `updatePosition` assigns a new `GameData`
  on every call, so the other modes repainted all pieces on each call.

Checked with `flutter test` in this directory (202 tests).

## Patch 5: failed piece loads can be retried

**File:** `lib/src/images.dart`


In `lib/src/images.dart`, callers and the cache share the same image future.
On failure, a later board load may retry the asset. An in-flight eviction
disposes only successful images. The original caller still gets the error.
Keep these guards when updating the vendored copy until upstream handles
both failure paths. Run `test/startup_piece_cache_test.dart` from the app.

## How to bump to a newer chessground (keep at newest)

1. `flutter pub get` with `chessground: ^<newest>` so the new version lands in
   the pub cache.
2. `rm -rf third_party/chessground && cp -R ~/.pub-cache/hosted/pub.dev/chessground-<newest> third_party/chessground && chmod -R u+w third_party/chessground`
3. Reapply both patches above (`board_controller.dart`; `board.dart` +
   `board_painter.dart`). `grep -rn "CHESSEVER PATCH"` in the old copy lists
   every hunk.
4. Update the "Current vendored version" line here.
5. `flutter pub get` && `flutter analyze` (app + this package).

When upstream ships an equivalent detached-getter guard AND a landing hook (or
the app drops the settle), drop this override entirely and depend on the plain
pub package.

## Patch 3: board long-press callback

**File:** `lib/src/widgets/board.dart`

`Chessboard.onLongPress` optionally reports a stationary primary-pointer hold
on any square using Flutter's long-press timeout and device hit slop. The
recognizer claims the gesture arena on recognition, preventing the held finger
from becoming a parent page swipe after the menu opens. Boards
without the callback retain their original pointer-down move timing. With the
callback, tap destinations use the existing move-on-release path, so a hold on a
legal destination never plays a move. A recognized hold clears temporary
selection/drag/drawing state and consumes the release. Movement, native piece
drags, multi-touch, pointer cancellation, position/orientation/size changes,
deactivation, and disposal cancel pending holds. Two-finger drawing still takes
priority when the second finger arrives before the hold deadline.

The production game board uses this callback for its shared overflow menu;
static list/grid cards and the position editor do not opt in. App-level swipe
handlers ignore a consumed hold, and double-tap-to-like counts released taps
rather than pointer-down events. Regression coverage is in
`test/board_long_press_test.dart` and `test/board_watch_surfaces_test.dart` at the
app root.

## Story board taps

`Chessboard.onSquarePointerDown` exposes the primary pointer, the touched
square and the current selection before tap-to-move updates the position.
Stories uses that snapshot to keep piece taps and legal moves on the board
and route other taps to the story viewer. The app covers both board
orientations in `test/collection_stories_test.dart`.
