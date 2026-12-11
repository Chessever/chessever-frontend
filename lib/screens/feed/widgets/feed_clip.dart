import 'dart:async';
import 'dart:math' as math;

import 'package:chessever2/repository/liked_games/game_like_count_provider.dart';
import 'package:chessever2/repository/liked_games/liked_games_provider.dart';
import 'package:chessever2/screens/board_editor/board_editor_screen.dart';
import 'package:chessever2/screens/chessboard/classification_fx/move_class.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/chessboard/widgets/evaluation_bar_widget.dart';
import 'package:chessever2/screens/chessboard/widgets/heart_burst.dart';
import 'package:chessever2/screens/chessboard/widgets/like_tag_chip.dart';
import 'package:chessever2/screens/chessboard/widgets/like_tag_offer.dart';
import 'package:chessever2/screens/chessboard/widgets/player_first_row_detail_widget.dart';
import 'package:chessever2/screens/feed/feed_visibility.dart';
import 'package:chessever2/screens/feed/logic/feed_analysis.dart';
import 'package:chessever2/screens/feed/logic/feed_exploration.dart';
import 'package:chessever2/screens/feed/logic/feed_opening.dart';
import 'package:chessever2/screens/feed/models/feed_entry.dart';
import 'package:chessever2/screens/feed/models/feed_models.dart';
import 'package:chessever2/screens/feed/providers/feed_eval_provider.dart';
import 'package:chessever2/screens/feed/widgets/feed_action_row.dart';
import 'package:chessever2/screens/feed/widgets/feed_bars_on_tap.dart';
import 'package:chessever2/screens/feed/widgets/feed_board.dart';
import 'package:chessever2/screens/feed/widgets/feed_classification.dart';
import 'package:chessever2/screens/feed/widgets/feed_end_card.dart';
import 'package:chessever2/screens/feed/widgets/feed_format.dart';
import 'package:chessever2/screens/feed/widgets/feed_glyphs.dart';
import 'package:chessever2/screens/feed/widgets/feed_layout.dart';
import 'package:chessever2/screens/feed/widgets/feed_page_viewport.dart';
import 'package:chessever2/screens/feed/widgets/feed_live_board.dart';
import 'package:chessever2/screens/feed/widgets/feed_move_sound.dart';
import 'package:chessever2/screens/feed/widgets/feed_move_strip.dart';
import 'package:chessever2/screens/feed/widgets/feed_playback.dart';
import 'package:chessever2/screens/feed/widgets/feed_post_header.dart';
import 'package:chessever2/screens/feed/widgets/feed_save.dart';
import 'package:chessever2/screens/feed/widgets/feed_scrub.dart';
import 'package:chessever2/screens/feed/logic/feed_taste.dart';
import 'package:chessever2/screens/feed/providers/feed_provider.dart';
import 'package:chessever2/screens/feed/widgets/feed_sfx_provider.dart';
import 'package:chessever2/screens/feed/widgets/feed_share.dart';
import 'package:chessever2/screens/feed/widgets/feed_states.dart';
import 'package:chessever2/screens/library/twic_contents_screen.dart';
import 'package:chessever2/screens/library/widgets/library_context_menu.dart';
import 'package:chessever2/screens/my_space/actions/space_menu_action.dart';
import 'package:chessever2/screens/my_space/models/space_shortcut.dart';
import 'package:chessever2/screens/my_space/widgets/pixel_flame.dart';
import 'package:chessever2/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/game_space_shortcut.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/game_card_wrapper_provider.dart';
import 'package:chessever2/services/deep_link_service.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/consultation_pair_registry.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/png_asset.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/time_control_bonus.dart';
import 'package:chessever2/utils/user_error_message.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/time_control_glyph.dart';
import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';

/// One page of the Feed: a finished game replaying itself on a playable
/// board, laid out like the app's game cards (the same
/// [PlayerFirstRowDetailWidget] rows over and under the board, the board
/// screen's [EvaluationBarWidget] beside it), the board as large as the
/// screen allows. Over it ([FeedLayout]) the post's one-line header
/// ([FeedPostHeader]); under it the evaluation chart, as wide as the eval
/// bar and the board together, and the scrub line, with the action rail
/// ([FeedActionRail]) on its frosted backing over the chart's right end.
///
/// Gestures belong to the parts they sit on. The header's event and
/// opening open the event and the board editor; the player names open the
/// scorecard (long-press: the player's focus menu). Over the board and its
/// eval bar:
/// * tap a piece of the side to move, then its square, to play a legal move.
///   Playback holds while a piece is in hand; a move that differs from the
///   game starts the viewer's own line (autoplay waits, "Back to game"
///   returns), and the game's own next move simply steps the game on. The
///   final position plays too: on a decisive ending a touch on a playable
///   piece stands the tipped king back up
/// * once the viewer has the board (paused, stepping, at the end, or in
///   their own line) pieces also drag, and the feed holds still under them
/// * tap anywhere else: stop, with a play control centred on the dimmed
///   board (resolved after the double-tap window). The control plays on; a
///   tap elsewhere takes it down so the board is clear to play, and the next
///   tap brings it back. In the viewer's own line the control returns to the
///   game and plays on. Once the clip has ended, a tap moves the result card
///   off the board and back
/// * double-tap: like, with the board screen's heart burst flying into Like
///   (the Like button plays the same heart, and the heartbreak to unlike)
/// * hold the right third 280ms: 2x while held
/// * long-press the rest of the board: Open game / Share / My Space menu
/// * the evaluation graph: tap to choose a move
/// * drag the bottom line: scrub, with the report chart when evals exist;
///   the button at its end steps the playback speed (1× to 2×)
///
/// While the clip plays, a swipe always belongs to the feed's PageView: a
/// swipe that starts on a piece puts it back down. Holding 2x locks the feed
/// so a wobble of the thumb cannot throw the viewer onwards.
class FeedClip extends ConsumerStatefulWidget {
  const FeedClip({
    required this.item,
    required this.isCurrent,
    required this.isVisible,
    required this.onRequestNext,
    required this.onScrollLock,
    this.hasNext = true,
    this.keepsPlace = true,
    this.onOpenGame,
    super.key,
  });

  final FeedItem item;

  /// This page is the feed's settled page.
  final bool isCurrent;

  /// Feed itself is on screen: tab selected, app resumed, no route on top.
  final bool isVisible;
  final VoidCallback onRequestNext;
  final ValueChanged<bool> onScrollLock;

  /// There is a game to move on to: a page after this one, or more still
  /// coming. False on the last post of a feed that has ended, where the
  /// result card offers no "Next game" and runs no countdown to one.
  final bool hasNext;

  /// Whether the clip keeps its place for Feed's return
  /// ([FeedClipResumeStore]). Watch's lead does not: it is not a place in
  /// Feed, so it starts afresh and leaves what Feed kept alone.
  final bool keepsPlace;

  /// What Analyze and Open game do in place of opening the game on a new
  /// board: Watch's lead goes back to the board it was opened from, which
  /// holds that game already.
  final VoidCallback? onOpenGame;

  @override
  ConsumerState<FeedClip> createState() => _FeedClipState();
}

/// Where the settled Feed clip was left when its page was torn down.
@immutable
class FeedClipResume {
  const FeedClipResume({
    required this.entryKey,
    required this.ply,
    this.userPaused = false,
    this.manual = false,
    this.ended = false,
    this.line,
    this.kingUp = false,
    this.cardAside = false,
    this.countdown = 0,
  });

  /// The [FeedEntry.key] of the page it belongs to.
  final String entryKey;
  final int ply;
  final bool userPaused;
  final bool manual;
  final bool ended;
  final FeedExploration? line;
  final bool kingUp;
  final bool cardAside;

  /// How far the "Next game" fill had run.
  final double countdown;
}

/// Holds the settled clip's [FeedClipResume] across a Feed rebuild. Home
/// mounts only the selected tab, so leaving Feed disposes every clip; the
/// page comes back through `feedCurrentEntryKeyProvider`, the playback
/// through this. A plain holder, not provider state: it is written from
/// dispose and must not notify anyone.
class FeedClipResumeStore {
  FeedClipResume? _saved;

  void save(FeedClipResume resume) => _saved = resume;

  /// The saved state for [entryKey], if any. Taking it empties the store
  /// either way, so an old one never resurfaces on a later visit.
  FeedClipResume? take(String entryKey) {
    final saved = _saved;
    _saved = null;
    return saved?.entryKey == entryKey ? saved : null;
  }

  void clear() => _saved = null;
}

final feedClipResumeProvider = Provider<FeedClipResumeStore>(
  (ref) => FeedClipResumeStore(),
);

/// What the board shows right now, on the game line or the viewer's own.
@immutable
class _BoardView {
  const _BoardView({
    required this.fen,
    required this.position,
    required this.lastMove,
    this.before,
    this.badgeClass,
    this.fallenSquare,
    this.fallenSide,
  });

  /// The FEN handed to the board (the loser's king lifted off on a decisive
  /// ending, so it can be redrawn tipped over).
  final String fen;
  final Position? position;
  final Move? lastMove;

  /// The position [lastMove] was played from, so its landing square can tell
  /// castling from a rook sliding along the back rank.
  final Position? before;
  final MoveClass? badgeClass;
  final Square? fallenSquare;
  final Side? fallenSide;
}

/// The board's state at the instant a finger landed on a square, captured
/// before chessground acts on it.
class _BoardTouch {
  const _BoardTouch({
    required this.selected,
    required this.promoting,
    required this.userMoves,
  });

  final Square? selected;
  final bool promoting;
  final int userMoves;
}

class _FeedClipState extends ConsumerState<FeedClip>
    with SingleTickerProviderStateMixin {
  static const Duration _holdDelay = Duration(milliseconds: 280);
  static const Duration _menuDelay = Duration(milliseconds: 500);
  static const Duration _tapMaxDuration = Duration(milliseconds: 300);
  static const Duration _doubleTapWindow = Duration(milliseconds: 260);
  static const Duration _autoAdvance = Duration(seconds: 4);
  static const double _holdZoneStart = 0.62;
  static const double _moveSlop = 12;

  late final FeedPlayback _playback;
  late final FeedMoveSound _moveSound;
  late final FeedClipResumeStore _resume;
  late final ChessboardController _board;

  /// Whether Feed is seen this instant ([FeedSeen]); null outside a Feed.
  ValueListenable<bool>? _seen;
  late final AnimationController _countdown;
  final HeartBurstController _burst = HeartBurstController();
  final GlobalKey _likeIconKey = GlobalKey();
  final GlobalKey _boardKey = GlobalKey();
  final GlobalKey _zoneKey = GlobalKey();

  /// The board's [RepaintBoundary]: Share reuses its pixels, like the board
  /// screen's share does.
  final GlobalKey _shareBoundaryKey = GlobalKey();

  // Gesture-zone state. Everything is timer-driven so it behaves identically
  // under a real clock and a test's fake one.
  int? _pointer;
  Offset _downLocal = Offset.zero;
  bool _moved = false;
  bool _holding = false;
  bool _menuTriggered = false;
  Timer? _holdTimer;
  Timer? _menuTimer;
  Timer? _tapWindow;
  Timer? _singleTap;
  Offset? _ripple;
  int _rippleSeq = 0;
  bool _menuOpen = false;

  /// Save's sheet is up (or being opened): the clip holds until it closes.
  bool _saveOpen = false;
  OverlayEntry? _flight;

  // Like state: the board screen's heart, played on this board.
  /// A like or an unlike is playing out (its burst, its flight, its write).
  /// Held for the board screen's own floors, so a quick second tap can
  /// neither stack the animation nor undo a like before it has landed.
  bool _likeBusy = false;
  int _likeToken = 0;
  Timer? _likeFloor;

  /// A heart is on its way to the Like button: the button keeps its outline
  /// until the heart docks, and fills as it lands.
  bool _heartInbound = false;

  /// Counts the hearts that docked; the button's heart pops at each.
  int _heartDocks = 0;

  /// Marks the playing like as played out when its heart docks; see
  /// [_playLike].
  VoidCallback? _onHeartDocked;

  /// What the viewer last asked Like to be while a write of it is still on
  /// its way: the button shows it and the next tap reads it. Null once every
  /// write has landed, and the likes are the truth again (a failed write has
  /// rolled them back, and said so).
  bool? _likeIntent;

  /// The viewer's like writes, one after the other; see [_writeLike].
  Future<void> _likeWrites = Future<void>.value();
  int _likeWritesOut = 0;

  // Local to this post: Feed must never open a board toolbar's tag offer.
  TagOffer? _tagOffer;
  int? _tagLikeToken;
  Timer? _tagDelay;

  // Board-play state.
  /// The viewer's own line, while they are playing one.
  FeedExploration? _line;

  /// Set by chessground's square callback, read by the zone handler that
  /// runs right after it for the same pointer-down.
  _BoardTouch? _pendingTouch;

  /// Moves the viewer has played on this board; lets the zone tell that the
  /// pointer-down it is handling was itself a (tap-tap) move.
  int _userMoves = 0;

  /// The pointer currently playing on the board, not driving the zone.
  int? _boardPointer;

  /// A piece is in hand on a board the viewer has, so it may be dragged:
  /// the feed is locked still until the finger lifts.
  bool _dragLock = false;

  /// The viewer touched a playable piece on a decisive final position: the
  /// loser's king stands back up and the board is theirs.
  bool _kingUp = false;

  /// The result card is off the board: the viewer took the final position,
  /// or tapped the card (or the board) to see what lies under it.
  bool _cardAside = false;

  /// The play control is up over the viewer's own line (a tap on the board
  /// toggles it; its triangle returns to the game).
  bool _lineControls = false;

  String? _pushedKey;
  bool _pushingBoard = false;
  bool _boardDirty = false;
  bool _userMoveInFlight = false;
  final Map<int, Position?> _positions = {};

  // Landing animation for classified moves arriving on the game line.
  int _lastShown = 0;
  int _landingSeq = 0;
  MoveClass? _landingClass;
  Square? _landingSquare;

  List<FeedStripToken>? _tokens;

  /// The header opening's board-editor position, worked out on first use.
  String? _openingFenValue;
  bool _openingFenResolved = false;

  /// The number on the eval bar at the last build, handed to Share.
  FeedEval? _shownEval;

  /// Suppresses setState while the playback is poked from initState or
  /// didUpdateWidget, which rebuild anyway.
  bool _syncing = false;

  /// A screen reader is on: the result card waits for "Next game" instead
  /// of moving the page on mid-read.
  bool _screenReader = false;

  // Zone geometry from the last layout, in zone-local coordinates.
  double _zoneWidth = 0;
  Rect _boardRect = Rect.zero;

  /// The board screen's heart: its [HeartBurstLayer] default on a board
  /// this size, which the flight also starts at.
  double _heartSize = 150;

  FeedItem get _item => widget.item;
  GamesTourModel get _game => widget.item.game;
  String get _entryKey => FeedGameEntry(_item).key;

  @override
  void initState() {
    super.initState();
    _moveSound = ref.read(feedMoveSoundProvider);
    _resume = ref.read(feedClipResumeProvider);
    _playback = FeedPlayback(
      item: _item,
      sfx: ref.read(feedSfxProvider),
      moveSound: _moveSound,
    )..setSpeed(ref.read(feedPlaybackSpeedProvider));
    _lastShown = _playback.shownPly;
    // Back on Feed from another tab: the settled clip carries on where the
    // viewer left it, before the board is first drawn.
    final resumed = widget.isCurrent && widget.keepsPlace
        ? _resume.take(_entryKey)
        : null;
    if (resumed != null) _restore(resumed);
    final initial = _gameDataFor(_view());
    _board = ChessboardController(game: initial);
    _pushedKey = _keyOf(_view());
    // chessground keeps selection and promotion off its public API; the
    // board screen reads the promotion notifier the same way.
    // ignore: invalid_use_of_internal_member
    _board.highlightNotifier.addListener(_syncHeld);
    // ignore: invalid_use_of_internal_member
    _board.pendingPromotionNotifier.addListener(_syncHeld);
    _playback.addListener(_onPlayback);
    _countdown = AnimationController(vsync: this, duration: _autoAdvance)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          widget.onRequestNext();
        }
      });
    // A spent countdown must not fire again mid-build: it starts over.
    if (resumed != null && resumed.countdown < 1) {
      _countdown.value = resumed.countdown;
    }
    // Listened to, not just read at build: leaving Feed has to stop the
    // clip before its next timer, not at the next frame.
    _seen = FeedSeen.maybeOf(context)?..addListener(_onSeenChanged);
    _syncing = true;
    if (widget.isCurrent && resumed == null) _restartPlayback();
    _syncSuspended();
    _syncing = false;
  }

  /// Puts back a [FeedClipResume]: the ply, the viewer's pause or stepping,
  /// their own line and the ending as they had it. Runs before the playback
  /// listener is attached, so nothing lands or sounds.
  void _restore(FeedClipResume resumed) {
    final line = resumed.line;
    _line = line != null && line.forkPly <= _playback.lastPly ? line : null;
    _kingUp = resumed.kingUp;
    _cardAside = resumed.cardAside;
    _playback.restoreTo(
      resumed.ply,
      userPaused: resumed.userPaused,
      manual: resumed.manual || _line != null,
      ended: resumed.ended,
    );
    _lastShown = _playback.shownPly;
  }

  /// What [_restore] needs to bring this clip back.
  FeedClipResume _snapshot() {
    final p = _playback;
    return FeedClipResume(
      entryKey: _entryKey,
      ply: p.shownPly,
      // A scrub in progress lands and plays on, as its release would.
      userPaused: p.isUserPaused && !p.isScrubbing,
      manual: p.isManual && !p.isScrubbing,
      ended: p.isEnded && !p.isScrubbing,
      line: _line,
      kingUp: _kingUp,
      cardAside: _cardAside,
      countdown: _countdown.value,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final screenReader = MediaQuery.accessibleNavigationOf(context);
    if (screenReader != _screenReader) {
      _screenReader = screenReader;
      _syncCountdown();
    }
  }

  @override
  void didUpdateWidget(covariant FeedClip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.item.plies, widget.item.plies)) {
      _tokens = null;
      _moveClocks = null;
    }
    if (!identical(oldWidget.item, widget.item)) _openingFenResolved = false;
    _syncing = true;
    // Back on Feed (from the board, say): what was saved meanwhile shows.
    if (widget.isCurrent && widget.isVisible && !oldWidget.isVisible) {
      ref.invalidate(feedGameSavedProvider(_game.likeId));
    }
    if (widget.isCurrent != oldWidget.isCurrent) {
      _cancelGestures();
      _line = null;
      _lineControls = false;
      _landingClass = null;
      _kingUp = false;
      _cardAside = false;
      if (widget.isCurrent) {
        // Swiped onto: a fresh start, and whatever an earlier Feed left
        // behind no longer applies.
        if (widget.keepsPlace) _resume.clear();
        _countdown.value = 0;
        _restartPlayback();
      }
    }
    _syncSuspended();
    _pushBoard();
    _syncing = false;
  }

  @override
  void dispose() {
    _seen?.removeListener(_onSeenChanged);
    // Leaving Feed (another tab) tears the settled clip down; keep its place
    // for the return. A neighbour page restarts when swiped onto anyway.
    if (widget.isCurrent && widget.keepsPlace) _resume.save(_snapshot());
    _cancelTimers();
    if (_holding || _dragLock) {
      _holding = false;
      _dragLock = false;
      widget.onScrollLock(false);
    }
    _flight?.remove();
    _flight = null;
    _likeFloor?.cancel();
    _tagDelay?.cancel();
    _playback
      ..removeListener(_onPlayback)
      ..dispose();
    // ignore: invalid_use_of_internal_member
    _board.highlightNotifier.removeListener(_syncHeld);
    // ignore: invalid_use_of_internal_member
    _board.pendingPromotionNotifier.removeListener(_syncHeld);
    _board.dispose();
    _countdown.dispose();
    _burst.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- playback

  void _syncSuspended() {
    final seen = _seen?.value ?? true;
    final visible = widget.isCurrent && widget.isVisible && seen;
    if (!visible) _retireTagOffer();
    _playback.setSuspended(
      !visible || _menuOpen || _saveOpen || _tagLikeToken != null,
    );
    _syncCountdown();
  }

  /// Feed was left or came back: the clip holds (or plays on) right away,
  /// where it is, so nothing it had coming sounds after the viewer left.
  void _onSeenChanged() {
    if (!mounted) return;
    _syncSuspended();
    _rebuild();
  }

  void _onPlayback() {
    // The raised king and the card set aside belong to the ending the viewer
    // took over; anywhere else the game's own view is back.
    if (_playback.shownPly != _playback.lastPly) _kingUp = false;
    if (!_playback.isEnded) _cardAside = false;
    _syncCountdown();
    _trackLanding();
    _pushBoard();
    _rebuild();
    _noteProgress();
  }

  /// Tells the Feed how much of the game has played, for learning what the
  /// viewer enjoys: watched from where the clip opens to the end is 1.
  void _noteProgress() {
    final span = _playback.lastPly - _playback.startPly;
    if (span <= 0) return;
    final played = (_playback.shownPly - _playback.startPly) / span;
    // Never builds the Feed: a clip shown anywhere else has no one to tell.
    if (!ref.exists(feedProvider)) return;
    ref.read(feedProvider.notifier).noteProgress(_game.gameId, played);
  }

  /// Tells the Feed what the viewer did with this post.
  void _note(FeedAction action) {
    if (!ref.exists(feedProvider)) return;
    ref.read(feedProvider.notifier).noteAction(_game.gameId, action);
  }

  /// setState, unless a rebuild is already coming (initState and
  /// didUpdateWidget) or a board listener fired mid-frame, where it waits
  /// for the frame to finish.
  void _rebuild() {
    if (!mounted || _syncing) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
      return;
    }
    setState(() {});
  }

  /// The "Next game" fill runs only while the result card is actually seen
  /// and nobody's hand is on the board. With a screen reader on it never
  /// runs: the viewer moves on with "Next game" (WCAG 2.2.1).
  void _syncCountdown() {
    if (!_playback.isEnded) {
      if (_countdown.value != 0 || _countdown.isAnimating) {
        _countdown.stop();
        _countdown.value = 0;
      }
      return;
    }
    // The card is on the board only while the viewer has not taken it.
    final seen = !_cardAside && !_playback.isHeld && _line == null;
    final run =
        seen &&
        widget.hasNext &&
        !_screenReader &&
        !_playback.isSuspended &&
        !_playback.isScrubbing &&
        !_playback.isManual;
    if (run) {
      if (!_countdown.isAnimating && !_countdown.isCompleted) {
        _countdown.forward();
      }
      return;
    }
    if (_countdown.isAnimating) _countdown.stop();
    // The viewer took the board: the wait for "Next game" starts over once
    // the card comes back. A screen reader gets no half-run fill either, nor
    // does a card with no next game to fill towards.
    if ((!seen || _screenReader || !widget.hasNext) && _countdown.value != 0) {
      _countdown.value = 0;
    }
  }

  void _setCardAside(bool value) {
    if (_cardAside == value) return;
    _cardAside = value;
    _syncCountdown();
    _rebuild();
  }

  /// Plays the clip again from [FeedPlayback.startPly]. The clip opens on
  /// that position rather than playing its move, so the move gets no landing.
  void _restartPlayback() {
    _landingClass = null;
    _lastShown = _playback.startPly;
    _playback.restart();
  }

  /// A classified game move that just arrived (autoplay, a step, a scrub
  /// forward, or the viewer finding it) gets its landing; anything else
  /// clears it.
  void _trackLanding() {
    final shown = _playback.shownPly;
    if (shown == _lastShown) return;
    final forward = shown > _lastShown;
    _lastShown = shown;
    final plies = _item.plies;
    if (_line != null || !forward || shown <= 0 || shown >= plies.length) {
      _landingClass = null;
      return;
    }
    final ply = plies[shown];
    final moveClass = ply.effectiveClass;
    if (moveClass == null) {
      _landingClass = null;
      return;
    }
    _landingClass = moveClass;
    _landingSquare = feedLandingSquare(_moveOf(ply), _positionAt(shown - 1));
    _landingSeq++;
  }

  // ------------------------------------------------------------------ board

  Position? _positionAt(int ply) {
    return _positions.putIfAbsent(ply, () {
      final plies = _item.plies;
      if (ply < 0 || ply >= plies.length) return null;
      try {
        return Chess.fromSetup(Setup.parseFen(plies[ply].fen));
      } catch (_) {
        return null;
      }
    });
  }

  /// The loser, when [shown] is the final position of a decisive game.
  Side? _loserAt(int shown) {
    final last = _playback.lastPly;
    if (shown != last || last <= 0) return null;
    return switch (feedResultStatus(_item)) {
      GameStatus.whiteWins => Side.black,
      GameStatus.blackWins => Side.white,
      _ => null,
    };
  }

  _BoardView _view() {
    final plies = _item.plies;
    if (plies.isEmpty) {
      return const _BoardView(fen: kInitialFEN, position: null, lastMove: null);
    }
    final line = _line;
    if (line != null) {
      final current = line.current;
      final fork = plies[line.forkPly.clamp(0, plies.length - 1)];
      return _BoardView(
        fen: line.position.fen,
        position: line.position,
        lastMove: current?.move ?? _moveOf(fork),
        before: current != null
            ? (line.cursor > 0 ? line.moves[line.cursor - 1].after : line.start)
            : _positionAt(line.forkPly - 1),
        // At the fork itself the game's move is still the one on the board.
        badgeClass: current == null && line.forkPly > 0
            ? fork.effectiveClass
            : null,
      );
    }
    final shown = _playback.shownPly.clamp(0, plies.length - 1);
    final ply = plies[shown];
    var fen = ply.fen;
    Square? fallenSquare;
    Side? fallenSide;
    final loser = _kingUp ? null : _loserAt(shown);
    if (loser != null) {
      final removed = feedWithoutKing(fen, loser);
      if (removed != null) {
        fen = removed.fen;
        fallenSquare = removed.square;
        fallenSide = loser;
      }
    }
    return _BoardView(
      fen: fen,
      position: _positionAt(shown),
      lastMove: _moveOf(ply),
      before: _positionAt(shown - 1),
      badgeClass: shown > 0 ? ply.effectiveClass : null,
      fallenSquare: fallenSquare,
      fallenSide: fallenSide,
    );
  }

  /// Whether the viewer may move pieces on [view].
  bool _interactive(_BoardView view) =>
      view.position != null &&
      view.fallenSquare == null &&
      widget.isCurrent &&
      !_menuOpen &&
      !_playback.isScrubbing;

  Square? _checkSquare(_BoardView view) {
    final position = view.position;
    if (position == null || view.fallenSquare != null) return null;
    return position.isCheck ? position.board.kingOf(position.turn) : null;
  }

  String _keyOf(_BoardView view) =>
      '${view.fen}|${view.lastMove?.uci}|${_interactive(view)}';

  GameData _gameDataFor(_BoardView view, {bool forceStatic = false}) {
    final position = view.position;
    final interactive = !forceStatic && _interactive(view);
    return GameData(
      fen: view.fen,
      playerSide: interactive
          ? (position!.turn == Side.white ? PlayerSide.white : PlayerSide.black)
          : PlayerSide.none,
      sideToMove: position?.turn ?? Side.white,
      validMoves: interactive ? makeLegalMoves(position!) : const {},
      lastMove: view.lastMove,
      kingSquareInCheck: _checkSquare(view),
    );
  }

  // ignore: invalid_use_of_internal_member
  Square? get _boardSelection => _board.highlightNotifier.selected;

  /// Brings the board in line with what should be on it. Re-entrant calls
  /// (a board listener firing mid-update) are folded into the running one.
  void _pushBoard() {
    if (_pushingBoard) {
      _boardDirty = true;
      return;
    }
    _pushingBoard = true;
    try {
      for (var pass = 0; pass < 3; pass++) {
        _boardDirty = false;
        final view = _view();
        final key = _keyOf(view);
        if (key != _pushedKey) {
          _pushedKey = key;
          final target = _gameDataFor(view);
          // A piece selected on the old position must not survive onto a new
          // one; a non-interactive beat is how chessground drops it.
          if (!_userMoveInFlight &&
              target.playerSide != PlayerSide.none &&
              target.fen != _board.fen &&
              _boardSelection != null) {
            _board.updatePosition(_gameDataFor(view, forceStatic: true));
          }
          _board.updatePosition(target, resetPremove: true);
        }
        if (!_boardDirty) break;
      }
    } finally {
      _pushingBoard = false;
    }
  }

  /// Playback holds while a piece is in hand or the promotion picker is up.
  void _syncHeld() {
    final held =
        _boardSelection != null ||
        _board.pendingPromotion != null ||
        _boardPointer != null;
    _playback.setHeld(held);
  }

  void _onTouchedSquare(Square square) {
    _pendingTouch = _BoardTouch(
      selected: _boardSelection,
      promoting: _board.pendingPromotion != null,
      userMoves: _userMoves,
    );
    _raiseKingFor(square);
  }

  /// A decisive game's final position is playable too. The loser's king lies
  /// tipped over there, which freezes the board; a touch on a piece the side
  /// to move can play stands the king back up and hands the board over, in
  /// time for chessground to pick that piece up on this same pointer-down.
  /// A mate has nothing to play, so it stays as it fell.
  void _raiseKingFor(Square square) {
    if (_kingUp || _line != null) return;
    if (!widget.isCurrent || _menuOpen || _playback.isScrubbing) return;
    final view = _view();
    final position = view.position;
    if (view.fallenSquare == null || position == null) return;
    final piece = position.board.pieceAt(square);
    if (piece == null || piece.color != position.turn) return;
    if (position.legalMovesOf(square).isEmpty) return;
    _kingUp = true;
    _pushBoard();
    _rebuild();
  }

  /// Puts a picked-up piece back down and closes the promotion picker; a
  /// non-interactive beat is how chessground drops them.
  void _dropSelection() {
    if (_boardSelection == null && _board.pendingPromotion == null) return;
    final view = _view();
    _board.updatePosition(_gameDataFor(view, forceStatic: true));
    _board.updatePosition(_gameDataFor(view), resetPremove: true);
  }

  void _onUserMove(Move move, {bool? viaDragAndDrop}) {
    _userMoves++;
    _userMoveInFlight = true;
    try {
      HapticFeedbackService.chessPieceMove();
      var line = _line;
      if (line == null) {
        final shown = _playback.shownPly;
        final from = _positionAt(shown);
        if (from == null || !from.isLegal(move)) {
          _pushedKey = null;
          _pushBoard();
          return;
        }
        final played = move is NormalMove ? from.normalizeMove(move) : move;
        final plies = _item.plies;
        if (shown < _playback.lastPly && plies[shown + 1].uci == played.uci) {
          // The viewer found the game's move: the game steps on, with that
          // move's own class sound and landing.
          _playback.stepTo(shown + 1);
          return;
        }
        line = FeedExploration(forkPly: shown, start: from);
      }
      final result = line.play(move);
      if (result == null) {
        _pushedKey = null;
        _pushBoard();
        return;
      }
      final (next, played) = result;
      if (_line == null) _note(FeedAction.explore);
      _line = next;
      _lineControls = false;
      _landingClass = null;
      // Their own moves are unclassified: the board's ordinary sounds.
      feedSfxSafely(() => _moveSound.play(san: played.san));
      _playback.takeManual();
      _pushBoard();
      _rebuild();
    } finally {
      _userMoveInFlight = false;
    }
  }

  void _backToGame() {
    if (_line == null) return;
    HapticFeedbackService.buttonPress();
    _line = null;
    _lineControls = false;
    _landingClass = null;
    // A line from the final position returns to the ending as it was: the
    // king back down, the result card back up.
    _kingUp = false;
    _cardAside = false;
    _playback.resume();
    _syncCountdown();
    _pushBoard();
    _rebuild();
  }

  void _jumpInLine(int index) {
    final line = _line;
    if (line == null) return;
    HapticFeedbackService.selection();
    final forward = index > line.cursor;
    _line = line.jumpTo(index);
    if (forward && index >= 0) {
      final san = line.moves[index].san;
      feedSfxSafely(() => _moveSound.play(san: san));
    }
    _pushBoard();
    setState(() {});
  }

  void _stepTo(int ply) {
    if (_item.plies.isEmpty) return;
    HapticFeedbackService.selection();
    _playback.stepTo(ply);
  }

  /// The speed button: the next step, for this clip and every one after it.
  void _cycleSpeed() {
    HapticFeedbackService.selection();
    ref.read(feedPlaybackSpeedProvider.notifier).state = FeedPlayback.nextSpeed(
      _playback.speed,
    );
  }

  void _togglePlay() {
    HapticFeedbackService.buttonPress();
    if (_playback.isEnded) {
      _countdown.value = 0;
      _restartPlayback();
    } else if (_playback.isHeld) {
      // A piece in hand holds the clip and the button shows Play: the piece
      // goes back down and the game plays on.
      _dropSelection();
      _playback.resume();
    } else if (_playback.isPlaying) {
      _playback.togglePause();
    } else {
      _playback.resume();
    }
  }

  // ----------------------------------------------------------- gesture zone

  void _cancelTimers() {
    _holdTimer?.cancel();
    _menuTimer?.cancel();
    _tapWindow?.cancel();
    _singleTap?.cancel();
    _holdTimer = _menuTimer = _tapWindow = _singleTap = null;
  }

  void _cancelGestures() {
    _cancelTimers();
    _pointer = null;
    if (_boardPointer != null) {
      _boardPointer = null;
      _syncHeld();
    }
    _releaseDragLock();
    if (_holding) _endHold();
  }

  /// Whether the viewer has the board, so pieces drag as well as tap-tap:
  /// paused by them, stepping by hand, at the end, or in their own line.
  /// While the clip plays by itself the board stays tap-tap and a travelling
  /// finger is the feed's swipe.
  bool get _dragAllowed =>
      _line != null ||
      _playback.isUserPaused ||
      _playback.isManual ||
      _playback.isEnded;

  void _releaseDragLock() {
    if (!_dragLock) return;
    _dragLock = false;
    widget.onScrollLock(false);
  }

  /// Whether the pointer-down just handled by chessground was play on the
  /// board rather than a tap on it: a piece picked up, a move made, a
  /// selection dropped, the promotion picker answered.
  bool _isBoardPlay(_BoardTouch touch) {
    final moved = _userMoves != touch.userMoves;
    return moved ||
        touch.promoting ||
        _board.pendingPromotion != null ||
        touch.selected != null ||
        _boardSelection != null;
  }

  void _onZoneDown(PointerDownEvent e) {
    final touch = _pendingTouch;
    _pendingTouch = null;
    if (_pointer != null) return; // one finger drives the zone

    if (touch != null && _isBoardPlay(touch)) {
      _pointer = e.pointer;
      _boardPointer = e.pointer;
      _downLocal = e.localPosition;
      _moved = false;
      // A pause tap waiting on the double-tap window yields to play.
      _singleTap?.cancel();
      _singleTap = null;
      // Play on the final position takes the board: the result card steps
      // aside until a plain tap brings it back.
      if (_playback.isEnded) _setCardAside(true);
      // Play on a stopped board takes the play control down, as a tap away
      // from it would.
      _playback.dismissGlyph();
      if (_lineControls) {
        _lineControls = false;
        _rebuild();
      }
      // A piece in hand on a board the viewer has may be dragged: the feed
      // holds still under it, the same lock the 2x hold uses.
      if (_dragAllowed && _boardSelection != null && !_dragLock) {
        _dragLock = true;
        widget.onScrollLock(true);
      }
      _syncHeld();
      return;
    }

    _pointer = e.pointer;
    _downLocal = e.localPosition;
    _moved = false;
    _menuTriggered = false;
    _holdTimer?.cancel();
    _menuTimer?.cancel();
    _tapWindow?.cancel();
    _tapWindow = Timer(_tapMaxDuration, () => _tapWindow = null);

    if (_playback.isEnded) return;
    final inHoldZone =
        _zoneWidth > 0 && e.localPosition.dx / _zoneWidth > _holdZoneStart;
    if (inHoldZone && _line == null) {
      _holdTimer = Timer(_holdDelay, _startHold);
    } else if (_boardRect.contains(e.localPosition)) {
      _menuTimer = Timer(_menuDelay, () {
        _menuTimer = null;
        _menuTriggered = true;
        unawaited(_showMenu());
      });
    }
  }

  void _onZoneMove(PointerMoveEvent e) {
    if (e.pointer != _pointer || _holding || _moved) return;
    final onBoard = e.pointer == _boardPointer;
    final slop = onBoard ? kTouchSlop : _moveSlop;
    if ((e.localPosition - _downLocal).distance <= slop) return;
    _moved = true;
    if (onBoard) {
      // A drag on a board the viewer has carries the piece.
      if (_dragLock) return;
      // While the clip plays pieces move tap-tap, so a finger that travels
      // is the feed's swipe: the piece it picked up goes back down instead
      // of riding the page away and holding the clip. The promotion picker
      // stays up.
      if (_board.pendingPromotion == null) _dropSelection();
      return;
    }
    _holdTimer?.cancel();
    _menuTimer?.cancel();
    _holdTimer = _menuTimer = null;
  }

  void _onZoneUp(PointerUpEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    if (e.pointer == _boardPointer) {
      _boardPointer = null;
      _releaseDragLock();
      _syncHeld();
      return;
    }
    _holdTimer?.cancel();
    _menuTimer?.cancel();
    _holdTimer = _menuTimer = null;
    final wasTap = _tapWindow != null;
    _tapWindow?.cancel();
    _tapWindow = null;

    if (_holding) {
      _endHold();
      return;
    }
    if (_menuTriggered || _moved || !wasTap) return;

    if (_singleTap != null) {
      // Second tap inside the window: a like, not two pauses.
      _singleTap!.cancel();
      _singleTap = null;
      _doubleTapLike(e.localPosition);
      return;
    }
    _singleTap = Timer(_doubleTapWindow, () {
      _singleTap = null;
      if (!mounted) return;
      // A stray tap never throws away the viewer's own line; it puts up (or
      // takes down) the play control, whose triangle returns to the game.
      if (_line != null) {
        HapticFeedbackService.selection();
        setState(() => _lineControls = !_lineControls);
        return;
      }
      if (_playback.isEnded) {
        // Nothing left to pause: the tap moves the result card off the
        // board, so the whole final position can be seen and played, or
        // brings it back over the ending as it fell (the king back down).
        HapticFeedbackService.selection();
        if (_cardAside && _kingUp) {
          _kingUp = false;
          _pushBoard();
        }
        _setCardAside(!_cardAside);
        return;
      }
      _playback.boardTap();
    });
  }

  void _onZoneCancel(PointerCancelEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    if (e.pointer == _boardPointer) {
      _boardPointer = null;
      _releaseDragLock();
      _syncHeld();
      return;
    }
    _holdTimer?.cancel();
    _menuTimer?.cancel();
    _tapWindow?.cancel();
    _holdTimer = _menuTimer = _tapWindow = null;
    if (_holding) _endHold();
  }

  /// A control inside the zone (the result card or its buttons) handled this
  /// tap itself, so the zone must not also read it as pause.
  void _consumeZoneTap() {
    _singleTap?.cancel();
    _singleTap = null;
  }

  void _startHold() {
    _holdTimer = null;
    if (!mounted ||
        _playback.isEnded ||
        !widget.isCurrent ||
        _line != null ||
        _playback.isHeld) {
      return;
    }
    _holding = true;
    _ripple = _downLocal;
    _rippleSeq++;
    widget.onScrollLock(true);
    HapticFeedbackService.selection();
    _playback.setFast(true);
    setState(() {});
  }

  void _endHold() {
    _holding = false;
    _ripple = null;
    widget.onScrollLock(false);
    _playback.setFast(false);
    if (!_syncing && mounted) setState(() {});
  }

  // ------------------------------------------------------------------ likes

  /// The board screen's floors: how long a like and an unlike take to play
  /// out ([_likeBusy]). A like's heart docks well before its floor, and the
  /// like counts as played out from then.
  static const Duration _likeFloorDuration = Duration(milliseconds: 1650);
  static const Duration _unlikeFloorDuration = Duration(milliseconds: 900);

  /// The heart's flight into the button, the board screen's.
  static const Duration _flightDuration = Duration(milliseconds: 470);

  /// How far into its flight the heart is on the button to the eye:
  /// [FlyingHeart]'s spring (its 0.1 bounce over [_flightDuration]) within
  /// 0.2% of the way, some 420ms before the spring settles inside its own
  /// tolerance and calls `onArrived`. The heart docks here, so the fill, the
  /// pop, the click and the next tap all meet the landing the viewer saw.
  static final Duration _flightHome = _springHome(_flightDuration, bounce: 0.1);

  static Duration _springHome(Duration duration, {required double bounce}) {
    final spring = SpringSimulation(
      SpringDescription.withDurationAndBounce(
        duration: duration,
        bounce: bounce,
      ),
      0,
      1,
      0,
    );
    for (var ms = 0; ms < duration.inMilliseconds * 4; ms++) {
      if (spring.x(ms / 1000) >= 0.998) return Duration(milliseconds: ms);
    }
    return duration * 2;
  }

  /// Double-tap: a heart bursts where the finger landed and flies into Like.
  /// It only ever likes; a double-tap on a liked game plays the heart again
  /// and changes nothing.
  void _doubleTapLike(Offset zoneLocal) =>
      _playLike(at: zoneLocal, fromButton: false);

  /// The Like button plays the double-tap's heart over the middle of the
  /// board and flies it into the button. On a liked game it plays the board
  /// screen's heartbreak there instead, and unlikes.
  void _likeFromButton() => _playLike(at: _boardRect.center, fromButton: true);

  /// Whether the game is liked as far as the viewer can tell: what they last
  /// asked for, until its write has landed.
  bool get _likedNow =>
      _likeIntent ?? ref.read(isGameLikedProvider(_game.likeId));

  /// The board screen's like choreography (`_handleDoubleTapLike`): the
  /// burst at [at] in the zone, then the flight into the button for a like;
  /// the heartbreak for an unlike, with no flight and, as there, no haptic.
  ///
  /// Only the animation holds the next tap ([_likeBusy]), never the write:
  /// once the heart is on the button the next tap is the unlike, and its
  /// write waits its turn behind the like's.
  void _playLike({required Offset at, required bool fromButton}) {
    if (_likeBusy || !_item.likeable) return;
    final wasLiked = _likedNow;
    final unlike = fromButton && wasLiked;
    final writes = fromButton || !wasLiked;
    final token = ++_likeToken;
    if (writes) {
      _retireTagOffer();
      if (!wasLiked) _tagLikeToken = token;
      _syncSuspended();
    }
    _likeBusy = true;
    _flight?.remove();
    _flight = null;

    final zoneBox = _zoneKey.currentContext?.findRenderObject() as RenderBox?;
    final from = zoneBox != null && zoneBox.hasSize
        ? zoneBox.localToGlobal(at)
        : null;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    // A fresh like fills the button when the heart lands on it, not before.
    final inbound = !wasLiked && !reduceMotion && from != null;
    if (inbound != _heartInbound) setState(() => _heartInbound = inbound);
    if (!unlike) {
      HapticFeedbackService.medium();
      _note(FeedAction.like);
    }

    _burst.spawn(
      position: at,
      isUnlike: unlike,
      onFinished: () {
        if (!mounted || token != _likeToken || unlike) return;
        if (from != null && !reduceMotion) {
          _flyHeart(from, token);
        } else {
          _dockHeart(token);
        }
      },
    );

    void playedOut() {
      if (token == _likeToken) _likeBusy = false;
    }

    // A like has played out once its heart is on the button: from then the
    // button looks liked, so the next tap is the unlike, not a dead one.
    _onHeartDocked = unlike ? null : playedOut;
    _likeFloor?.cancel();
    _likeFloor = Timer(unlike ? _unlikeFloorDuration : _likeFloorDuration, () {
      // Whatever happened to the flight, the button shows the truth now.
      if (mounted && _heartInbound && token == _likeToken) {
        setState(() => _heartInbound = false);
      }
      playedOut();
    });
    if (writes) _writeLike(liked: !wasLiked);
  }

  void _flyHeart(Offset from, int token) {
    if (!mounted) return;
    final target =
        _likeIconKey.currentContext?.findRenderObject() as RenderBox?;
    if (target == null || !target.attached || !target.hasSize) {
      _dockHeart(token);
      return;
    }
    final overlay = Overlay.of(context, rootOverlay: true);
    final overlayBox = overlay.context.findRenderObject() as RenderBox;
    final flightFrom = overlayBox.globalToLocal(from);
    final to = overlayBox.globalToLocal(
      target.localToGlobal(target.size.center(Offset.zero)),
    );
    _flight?.remove();
    late final OverlayEntry entry;
    // Home: the flight gives way to the button's own heart. Once, whichever
    // comes first: the eye's landing, or the spring's settling.
    void land() {
      if (_flight != entry) return;
      entry.remove();
      _flight = null;
      if (!mounted) return;
      // The board screen's "click into place".
      HapticFeedbackService.selection();
      _dockHeart(token);
    }

    entry = OverlayEntry(
      builder: (_) => _FlightClock(
        home: _flightHome,
        onHome: land,
        child: FlyingHeart(
          from: flightFrom,
          to: to,
          color: context.colors.danger,
          // Where the burst left off: 55% of the board, as on the board
          // screen.
          startSize: _boardRect.width * 0.55,
          // The glyph's own heart: it draws the same heart in a box as wide
          // as the flight's 24-unit one, so the heart lands at its size.
          endSize: target.size.width,
          duration: _flightDuration,
          onArrived: land,
        ),
      ),
    );
    _flight = entry;
    overlay.insert(entry);
  }

  /// The heart reached the button: it fills, with a small pop.
  void _dockHeart(int token) {
    if (!mounted || token != _likeToken) return;
    setState(() {
      _heartInbound = false;
      _heartDocks++;
    });
    final docked = _onHeartDocked;
    _onHeartDocked = null;
    docked?.call();
    if (_tagLikeToken == token && _tagOffer == null) {
      _tagDelay?.cancel();
      // The same short beat as the board: let the heart land, then offer tags.
      _tagDelay = Timer(const Duration(milliseconds: 280), () {
        if (!mounted || _tagLikeToken != token || !_likedNow) return;
        setState(() {
          _tagOffer = TagOffer(
            likeId: _game.likeId,
            initialTags: ref.read(likedGameTagsProvider(_game.likeId)),
            token: token,
          );
        });
      });
    }
  }

  void _retireTagOffer() {
    _tagDelay?.cancel();
    _tagDelay = null;
    _tagLikeToken = null;
    _tagOffer = null;
  }

  void _dismissTagOffer(int token) {
    if (_tagOffer?.token != token) return;
    setState(_retireTagOffer);
    _syncSuspended();
  }

  /// Likes ([liked]) or unlikes the game once every write before it has
  /// landed: the notifier drops a toggle while one for the game is still
  /// out, so a quick unlike would otherwise be lost. Each write is the
  /// notifier's own (optimistic, rolled back on failure), and the viewer is
  /// told when one fails. Captures what it needs, so a write outlives the
  /// post being paged away.
  void _writeLike({required bool liked}) {
    final notifier = ref.read(likedGamesProvider.notifier);
    final game = _item.boardGame ?? _game;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _likeIntent = liked);
    _likeWritesOut++;
    final write = _likeWrites.then((_) async {
      // Already so (an earlier write failed and rolled back, say).
      if (notifier.isLiked(game.likeId) == liked) return;
      var written = false;
      Object? error;
      try {
        // The notifier answers with the state it left, rolled back or not.
        written = await notifier.toggle(game) == liked;
      } catch (thrown) {
        error = thrown;
      }
      if (written) return;
      debugPrint('[Feed] like toggle failed: ${error ?? 'rolled back'}');
      if (messenger != null && messenger.mounted) {
        showAppSnackOn(
          messenger,
          userFacingError(error, fallback: "Couldn't update your like."),
          tone: AppSnackTone.danger,
        );
      }
    });
    _likeWrites = write;
    unawaited(
      write.whenComplete(() {
        if (--_likeWritesOut == 0 && mounted) {
          setState(() {
            _likeIntent = null;
            if (!notifier.isLiked(game.likeId)) _retireTagOffer();
          });
          _syncSuspended();
        }
      }),
    );
  }

  // --------------------------------------------------------------- actions

  SpaceShortcut? get _spaceDraft =>
      gameSpaceShortcutDraft(_game, subtitle: _item.eventLabel);

  void _openGame() {
    _note(FeedAction.analyze);
    final open = widget.onOpenGame;
    if (open != null) {
      HapticFeedbackService.cardTap();
      open();
      return;
    }
    final snapshot = feedAnalysisSnapshot(
      item: _item,
      shownPly: _playback.shownPly,
      exploration: _line,
    );
    HapticFeedbackService.cardTap();
    Telemetry.log(TelemetryEvents.contentCardOpened, {
      'card_type': 'game',
      'list': 'feed',
      'game_id': _game.gameId,
    });
    final fromArchive = _game.source != GameSource.supabase;
    ref
        .read(gameCardWrapperProvider)
        .navigateToChessBoard(
          context: context,
          orderedGames: [_game],
          gameIndex: 0,
          onReturnFromChessboard: null,
          viewSource: ChessboardView.forYou,
          playerProfileDataSource: fromArchive
              ? PlayerProfileDataSource.twic
              : PlayerProfileDataSource.supabase,
          showClock: !fromArchive,
          savedAnalysisData: snapshot,
        );
  }

  /// The board screen's own share flow, pinned to the position on the
  /// board. In the viewer's own line the game is shared where the line left
  /// it (the board's pixels show the line, so they are not reused then).
  void _share() {
    if (!_item.shareable) return;
    _note(FeedAction.share);
    HapticFeedbackService.buttonPress();
    final line = _line;
    final shown = line?.forkPly ?? _playback.shownPly;
    unawaited(
      shareFeedGame(
        context,
        ref,
        item: _item,
        shownPly: shown,
        boardBoundary: line == null ? _shareBoundaryKey : null,
        eval: line == null ? _shownEval : null,
      ),
    );
  }

  /// Save: the board screen's own Save sheet for this game (its databases,
  /// a new one, tags). The clip holds from the tap until the sheet has
  /// closed, then plays on where it was.
  Future<void> _save() async {
    if (_saveOpen) return;
    _note(FeedAction.save);
    HapticFeedbackService.buttonPress();
    setState(() => _saveOpen = true);
    _syncSuspended();
    try {
      await openFeedSaveSheet(context: context, ref: ref, game: _game);
    } catch (error) {
      debugPrint('[Feed] save failed: $error');
      if (mounted) {
        showAppSnack(
          context,
          userFacingError(error, fallback: "Couldn't open Save."),
          tone: AppSnackTone.danger,
        );
      }
    } finally {
      if (mounted) {
        ref.invalidate(feedGameSavedProvider(_game.likeId));
        setState(() => _saveOpen = false);
        _syncSuspended();
      }
    }
  }

  /// Whether the header's event opens somewhere: a broadcast or an archive
  /// game, or a saved copy of a broadcast game (a like keeps its tour id). A
  /// game Watch brought from the user's own analysis or the board editor
  /// names an event in its PGN with no page behind it.
  bool get _opensEvent => switch (_game.source) {
    GameSource.supabase || GameSource.gamebase || GameSource.twic => true,
    GameSource.savedAnalysis => _savedFromTour,
    _ => false,
  };

  /// A saved analysis whose tourId is a broadcast tour's id rather than the
  /// event name it falls back to.
  bool get _savedFromTour =>
      _game.source == GameSource.savedAnalysis &&
      _tourIdPattern.hasMatch(_game.tourId.trim());

  static final RegExp _tourIdPattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    caseSensitive: false,
  );

  /// The event the game was played in: a broadcast opens its event page, an
  /// archive game (a miniature) opens the ChessEver Database on that event.
  Future<void> _openEvent() async {
    _note(FeedAction.event);
    HapticFeedbackService.navigation();
    final game = _game;
    if (game.source == GameSource.supabase || _savedFromTour) {
      final opened = await DeepLinkService.instance.openEventForShortcut(
        tourId: game.tourId,
        // A saved copy's round is its PGN's Round text, not a round id.
        roundId: game.source == GameSource.supabase ? game.roundId : null,
      );
      if (!opened && mounted) {
        showAppSnack(
          context,
          "Couldn't open this event",
          tone: AppSnackTone.danger,
        );
      }
      return;
    }
    // Archive rows carry the gamebase event name in tourId; "Miniatures" is
    // only the fallback label for rows with no event.
    final archiveEvent = game.tourId.trim();
    final event = archiveEvent.isNotEmpty && archiveEvent != 'Miniatures'
        ? archiveEvent
        : (_item.eventLabel?.trim() ?? '');
    if (event.isEmpty || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TwicContentsScreen(initialEvent: event),
      ),
    );
  }

  /// The opening's position, set up in the board editor.
  void _openOpening(String fen) {
    HapticFeedbackService.navigation();
    unawaited(
      Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => boardEditorAt(fen))),
    );
  }

  Future<void> _showMenu() async {
    final boardContext = _boardKey.currentContext;
    if (_menuOpen || boardContext == null || !mounted) return;
    final draft = _spaceDraft;
    final view = _view();
    final size = _boardRect.width;
    setState(() => _menuOpen = true);
    Telemetry.log(TelemetryEvents.contextMenuOpened, {
      'target': 'game_card',
      'method': 'long_press',
      'list': 'feed',
    });
    _syncSuspended();
    _pushBoard();
    try {
      await showLibraryContextMenu(
        context: boardContext,
        previewBuilder: (_) => FeedBoard(
          size: size,
          fen: view.position?.fen ?? view.fen,
          lastMove: view.lastMove,
        ),
        actions: [
          LibraryMenuAction(
            icon: Icons.north_east_rounded,
            label: 'Open game',
            onSelected: _openGame,
          ),
          if (_item.shareable)
            LibraryMenuAction(
              icon: Icons.ios_share_rounded,
              label: 'Share',
              onSelected: _share,
            ),
          if (draft != null)
            spaceMenuAction(context: context, ref: ref, draft: draft),
        ],
      );
    } finally {
      if (mounted) {
        setState(() => _menuOpen = false);
        _syncSuspended();
        _pushBoard();
      }
    }
  }

  // ---------------------------------------------------------------- scrub

  void _onScrubStart(double f) {
    if (_item.plyCount <= 0) return;
    _cancelGestures();
    _note(FeedAction.explore);
    // Scrubbing is the game line; the viewer's own line gives way.
    _line = null;
    final target = (f * _item.plyCount).round();
    if (target != _playback.shownPly) _scrubTick();
    _playback.beginScrub(target);
  }

  void _onScrubUpdate(double f) {
    if (!_playback.isScrubbing) return;
    final target = (f * _item.plyCount).round();
    if (target == _playback.shownPly) return;
    _scrubTick();
    _playback.scrubTo(target);
  }

  /// Let go: the game plays on from the move it was let go on.
  void _onScrubEnd() => _playback.endScrub();

  /// A tap on the line: the game jumps to that move and plays on from it,
  /// as a scrub let go there does.
  void _onScrubTap(double f) {
    if (_item.plyCount <= 0) return;
    _cancelGestures();
    _line = null;
    final target = (f * _item.plyCount).round();
    if (target != _playback.shownPly) _scrubTick();
    _playback.jumpTo(target);
  }

  /// One selection tick when the scrub lands on another move: at most one
  /// per pointer event, never one per frame, and none while the finger
  /// stays within a move.
  void _scrubTick() => HapticFeedbackService.selection();

  // ----------------------------------------------------------------- build

  static Move? _moveOf(FeedPly ply) {
    final uci = ply.uci;
    if (uci == null || uci.isEmpty) return null;
    try {
      return Move.parse(uci);
    } catch (_) {
      return null;
    }
  }

  /// "Start", then every game move: "1." before White's moves (and before
  /// Black's when the game starts with Black), the class on each.
  List<FeedStripToken> _gameTokens() {
    return _tokens ??= [
      const FeedStripToken(san: 'Start'),
      for (var i = 1; i < _item.plies.length; i++)
        FeedStripToken(
          number: feedMoveNumberLabel(_item, i, opensRun: i == 1),
          san: _item.plies[i].san ?? '',
          moveClass: _item.plies[i].effectiveClass,
        ),
    ];
  }

  /// "Your line" first, the way the game's own strip opens on "Start": it
  /// is the fork position the line branches from. Then the viewer's moves,
  /// so token `i` is line cursor `i - 1`.
  List<FeedStripToken> _lineTokens(FeedExploration line) => [
    const FeedStripToken(san: 'Your line'),
    for (var j = 0; j < line.moves.length; j++)
      FeedStripToken(number: line.numberAt(j), san: line.moves[j].san),
  ];

  /// The move strip in the evaluation graph's slot while the viewer plays
  /// their own line: its moves, the steps and "Back to game". With no line
  /// it falls back to the game's own strip, where the number beside the
  /// transport is the eval bar's value in words.
  Widget _buildStrip(FeedLayout l, int shown) {
    final stripHeight = _line == null
        ? l.infoHeight
        : FeedLayout.moveStripHeightFor(MediaQuery.textScalerOf(context));
    final colors = context.colors;
    final line = _line;
    if (line != null) {
      final cursor = line.cursor;
      return FeedMoveStrip(
        tokens: _lineTokens(line),
        current: cursor + 1,
        height: stripHeight,
        onTokenTap: (i) => _jumpInLine(i - 1),
        trailing: [
          FeedStepButton(
            glyph: FeedGlyphs.stepBack,
            semanticsLabel: 'Previous move',
            onTap: cursor >= 0 ? () => _jumpInLine(cursor - 1) : null,
          ),
          FeedStepButton(
            glyph: FeedGlyphs.stepForward,
            semanticsLabel: 'Next move',
            onTap: cursor < line.moves.length - 1
                ? () => _jumpInLine(cursor + 1)
                : null,
          ),
          const SizedBox(width: 4),
          FeedBackToGameButton(onTap: _backToGame, height: stripHeight),
        ],
      );
    }

    final p = _playback;
    final evalText = feedEvalText(_item, shown);
    final playing = p.isPlaying;
    return FeedMoveStrip(
      tokens: _gameTokens(),
      current: shown,
      height: stripHeight,
      follow: p.isScrubbing,
      onTokenTap: _stepTo,
      trailing: [
        if (evalText.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 6, right: 2),
            child: Text(
              evalText,
              maxLines: 1,
              style: AppTypography.textXsBold.copyWith(
                fontSize: 13,
                height: 1.2,
                fontWeight: FontWeight.w600,
                color: colors.textPrimaryMuted,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        FeedStepButton(
          glyph: FeedGlyphs.stepBack,
          semanticsLabel: 'Previous move',
          onTap: shown > 0 ? () => _stepTo(shown - 1) : null,
        ),
        FeedStepButton(
          key: const ValueKey('feed_play_toggle'),
          glyph: playing ? FeedGlyphs.pause : FeedGlyphs.playSmall,
          semanticsLabel: playing ? 'Pause' : 'Play',
          onTap: _togglePlay,
        ),
        FeedStepButton(
          glyph: FeedGlyphs.stepForward,
          semanticsLabel: 'Next move',
          onTap: shown < p.lastPly ? () => _stepTo(shown + 1) : null,
        ),
      ],
    );
  }

  // --------------------------------------------------------------- header

  /// The header's opening as a board-editor position; worked out once per
  /// item.
  String? get _openingFen {
    if (!_openingFenResolved) {
      _openingFenResolved = true;
      _openingFenValue = feedOpeningFen(_game, _item.plies);
    }
    return _openingFenValue;
  }

  /// The post's one line, at its top: time control, the signal that earned
  /// the game its place, the event and the opening's name (both tappable).
  /// No ECO code: the opening is named in words or not at all. The event
  /// keeps its words longest: the opening leaves the line whole before the
  /// event gives up any of its width.
  Widget _buildHeader(FeedLayout l) {
    final game = _game;
    final parts = <FeedHeaderPart>[];

    final signal = _item.signal;
    final type = _item.reportType;
    final signalPart = type != null
        ? FeedHeaderPart(
            id: 'report_type',
            pieces: [
              FeedHeaderPiece.text(type.label, tone: FeedHeaderTone.strong),
            ],
            shrinkable: true,
            semanticsLabel: '${type.label}. ${type.description}',
          )
        : signal == null
        ? null
        : _signalPart(signal);
    final signalAt = signalPart == null ? null : parts.length;
    if (signalPart != null) parts.add(signalPart);

    final event = _item.eventLabel?.trim() ?? '';
    final eventAt = event.isEmpty ? null : parts.length;
    if (event.isNotEmpty) {
      parts.add(
        FeedHeaderPart(
          id: 'event',
          pieces: [FeedHeaderPiece.text(event)],
          shrinkable: true,
          onTap: _opensEvent ? () => unawaited(_openEvent()) : null,
          semanticsLabel: _opensEvent ? 'Open event $event' : event,
        ),
      );
    }

    final name = game.openingName?.trim() ?? '';
    final openingAt = name.isEmpty ? null : parts.length;
    if (name.isNotEmpty) {
      final fen = _openingFen;
      parts.add(
        FeedHeaderPart(
          id: 'opening',
          pieces: [FeedHeaderPiece.text(name, tone: FeedHeaderTone.secondary)],
          shrinkable: true,
          onTap: fen == null ? null : () => _openOpening(fen),
          semanticsLabel: fen == null ? name : 'Open $name in the board editor',
        ),
      );
    }

    final timeControl = feedTimeControlOf(game, event);
    return FeedPostHeader(
      key: const ValueKey('feed_post_header'),
      height: l.headerHeight,
      // The app's shared time-control mark: light mode draws its baked
      // paper twins, dark the original art.
      leading: timeControl == null
          ? null
          : TimeControlGlyph(
              timeControl.asset,
              size: 16,
              semanticLabel: timeControl.label,
            ),
      leadingWidth: 16,
      parts: parts,
      compactOrder: [?signalAt],
      yieldOrder: [?openingAt],
      shrinkOrder: [?eventAt, ?signalAt],
      dropOrder: [?signalAt],
    );
  }

  FeedHeaderPart? _signalPart(FeedSignal signal) {
    final colors = context.colors;
    switch (signal.kind) {
      case FeedSignalKind.favorite:
        final raw = signal.name?.trim() ?? '';
        if (raw.isEmpty) return null;
        // A pair side of this game's tour (`tours.info.consultationPairs`)
        // reads "GM Nihal Sarin & Etan Ilfeld", "Sarin & Ilfeld" compact.
        final pair = ConsultationPairRegistry.instance.lookup(
          _game.tourId,
          raw,
        );
        final name = pair?.fullLabel ?? raw;
        final heart = FeedHeaderPiece.glyph(
          FeedGlyph(
            FeedGlyphs.heartFilled,
            width: 12,
            height: 11,
            color: colors.danger,
          ),
          width: 12,
        );
        return FeedHeaderPart(
          id: 'signal',
          pieces: [
            const FeedHeaderPiece.text(
              'Your favorite',
              tone: FeedHeaderTone.secondary,
            ),
            const FeedHeaderPiece.gap(5),
            heart,
            const FeedHeaderPiece.gap(5),
            FeedHeaderPiece.text(name, tone: FeedHeaderTone.strong),
          ],
          compact: [
            heart,
            const FeedHeaderPiece.gap(5),
            FeedHeaderPiece.text(
              pair?.shortLabel ?? feedSurname(raw),
              tone: FeedHeaderTone.strong,
            ),
          ],
          shrinkable: true,
          semanticsLabel: 'Your favorite $name',
        );
      case FeedSignalKind.streak:
        final raw = signal.name?.trim() ?? '';
        final count = signal.count ?? 0;
        if (raw.isEmpty || count <= 0) return null;
        final pair = ConsultationPairRegistry.instance.lookup(
          _game.tourId,
          raw,
        );
        final name = pair?.fullLabel ?? raw;
        final flame = FeedHeaderPiece.glyph(
          PixelFlame(streak: count, size: 14),
          width: 9,
        );
        final run = FeedHeaderPiece.text(
          ' $count in a row',
          tone: FeedHeaderTone.secondary,
        );
        return FeedHeaderPart(
          id: 'signal',
          pieces: [
            flame,
            const FeedHeaderPiece.gap(6),
            FeedHeaderPiece.text(name, tone: FeedHeaderTone.strong),
            run,
          ],
          compact: [
            flame,
            const FeedHeaderPiece.gap(6),
            FeedHeaderPiece.text(
              pair?.shortLabel ?? feedSurname(raw),
              tone: FeedHeaderTone.strong,
            ),
            run,
          ],
          shrinkable: true,
          semanticsLabel: '$name, $count wins in a row',
        );
      case FeedSignalKind.miniature:
        return const FeedHeaderPart(
          id: 'signal',
          pieces: [
            FeedHeaderPiece.text('Miniature', tone: FeedHeaderTone.secondary),
          ],
        );
      case FeedSignalKind.liked:
        final count = signal.count ?? 0;
        if (count <= 0) return null;
        final heart = FeedHeaderPiece.glyph(
          FeedGlyph(
            FeedGlyphs.heartOutline,
            width: 12,
            height: 11,
            color: colors.textSecondary,
          ),
          width: 12,
        );
        return FeedHeaderPart(
          id: 'signal',
          pieces: [
            heart,
            const FeedHeaderPiece.gap(5),
            FeedHeaderPiece.text('$count', tone: FeedHeaderTone.strong),
            const FeedHeaderPiece.text(
              ' today',
              tone: FeedHeaderTone.secondary,
            ),
          ],
          compact: [
            heart,
            const FeedHeaderPiece.gap(5),
            FeedHeaderPiece.text('$count', tone: FeedHeaderTone.strong),
          ],
          semanticsLabel: count == 1
              ? 'Liked once today'
              : 'Liked $count times today',
        );
    }
  }

  // ------------------------------------------------------------------ rows

  /// The game's per-move clocks as the board screen builds them: the PGN's
  /// own, with the move-40 block of time the relay has not credited yet.
  List<String>? _moveClocks;

  List<String> get _clocks => _moveClocks ??= applySecondaryBonusToMoveClocks(
    _item.moveClocks,
    _game.secondaryTimePeriod,
  );

  /// A player row, the game cards' own: the same widget, the same model,
  /// so titles, ratings, flags, clocks and the result match a card exactly.
  /// The result waits for [revealResult] (the replay's last move, on the
  /// game's own line) so the clip never prints the outcome up front.
  Widget _playerRow(
    FeedLayout l, {
    required bool white,
    required bool revealResult,
  }) {
    final game = _game;
    final side = white ? Side.white : Side.black;
    // The clocks and the side to move belong to the position on the board,
    // as on the board screen. In the viewer's own line the clocks stay where
    // the game was left; the turn follows the line.
    final line = _line;
    final shown = (line?.forkPly ?? _playback.shownPly).clamp(
      0,
      _item.plies.length - 1,
    );
    final turn =
        line?.position.turn ??
        (_item.plies[shown].fen.split(' ').elementAtOrNull(1) == 'b'
            ? Side.black
            : Side.white);
    return SizedBox(
      height: l.rowHeight,
      child: Align(
        alignment: Alignment.centerLeft,
        child: PlayerFirstRowDetailWidget(
          key: ValueKey(white ? 'feed_row_white' : 'feed_row_black'),
          gamesTourModel: game,
          isWhitePlayer: white,
          isCurrentPlayer: turn == side,
          playerView: PlayerView.listView,
          showClock: game.hasStarted,
          replayMoveTimes: _clocks,
          replayMoveIndex: shown - 1,
          scoreCardViewSource: ChessboardView.forYou,
          scoreCardGamesContext: [game],
          playerProfileDataSource: game.source == GameSource.supabase
              ? PlayerProfileDataSource.supabase
              : PlayerProfileDataSource.twic,
          nameMenu: true,
          fontSizeOverride: FeedLayout.playerFontSize,
          revealResult: revealResult,
          // The Feed shows every game's outcome and evaluation itself, so the
          // event's No Spoilers preference does not reach its rows either.
          ignoreNoSpoilers: true,
        ),
      ),
    );
  }

  // ------------------------------------------------------------ eval bar

  /// Whether the viewer had liked the game when the post was first built,
  /// so a like or unlike here moves the loaded count by one.
  bool? _likedAtOpen;

  /// Prefer the live count. The feed snapshot keeps the rail populated while
  /// the active clip connects or when the viewer is offline.
  int _likesShown({
    required bool liked,
    required bool likedStored,
    required int? live,
  }) {
    final base = live ?? widget.item.likes;
    final countIncludesViewer = live == null ? _likedAtOpen ?? liked : likedStored;
    final delta = (liked ? 1 : 0) - (countIncludesViewer ? 1 : 0);
    return (base + delta).clamp(0, 1 << 30).toInt();
  }

  /// The number for the position on the board, whatever the viewer's engine
  /// or No Spoilers settings say elsewhere: a post always shows its
  /// evaluation. A finished position speaks for itself (mate, or a drawn
  /// end, as the board screen scores them); the game line uses the PGN's own
  /// evals; anything else asks [feedPositionEvalProvider]: the cache while
  /// the clip plays, the engine once the viewer has the board.
  FeedEval _watchEval(_BoardView view, {required bool exploring}) {
    if (_item.hideEvaluation) return FeedEval.none;
    final position = view.position;
    if (position == null) return FeedEval.none;
    if (position.isCheckmate) {
      return FeedEval(pawns: position.turn == Side.white ? -100 : 100);
    }
    if (position.isGameOver) return const FeedEval(pawns: 0);
    if (!exploring && _item.hasEvals) {
      final e = feedEvalAt(_item, _playback.shownPly);
      if (e != null) {
        final mate = e.mate;
        return mate != null && mate != 0
            ? FeedEval(mate: mate)
            : FeedEval(pawns: e.cp! / 100);
      }
    }
    if (!(widget.isCurrent && widget.isVisible)) return FeedEval.none;
    final request = FeedEvalRequest(
      position.fen,
      allowEngine: _dragAllowed && !_playback.isScrubbing,
    );
    final value = ref.watch(feedPositionEvalProvider(request));
    return value.valueOrNull ?? FeedEval.pending;
  }

  @override
  Widget build(BuildContext context) {
    if (_item.plies.isEmpty) {
      return FeedMessage(
        title: 'This game has no moves',
        body: 'It will play here once its moves come in.',
        actionLabel: 'Next game',
        onAction: widget.onRequestNext,
      );
    }

    // Every clip plays at the speed last chosen, including the ones already
    // built either side of this one.
    ref.listen(feedPlaybackSpeedProvider, (_, speed) {
      _playback.setSpeed(speed);
    });
    final colors = context.colors;
    final likedStored = ref.watch(isGameLikedProvider(_game.likeId));
    _likedAtOpen ??= likedStored;
    final liked = _likeIntent ?? likedStored;
    final liveLikes = widget.isVisible && widget.isCurrent && _item.likeable
        ? ref.watch(gameLikeCountProvider(_game.likeId)).valueOrNull
        : null;
    final tagOffer = _tagOffer;
    final saved =
        ref.watch(feedGameSavedProvider(_game.likeId)).valueOrNull ?? false;

    final p = _playback;
    final line = _line;
    final exploring = line != null;
    final shown = p.shownPly.clamp(0, _item.plies.length - 1);
    final ply = _item.plies[shown];
    // The rows print the result only on the game's final position, and not
    // at all while No Spoilers holds it back.
    final revealResult =
        !_item.hideResult && !exploring && shown >= _item.plies.length - 1;
    // The report chart carries the move while scrubbing; only a game with no
    // recorded evaluations has no chart, and its scrub shows the move bubble.
    final showBubble = p.isScrubbing && !_item.hasEvals;
    // The result card steps aside while the viewer plays the final position.
    final showEndCard =
        p.isEnded && !p.isScrubbing && !exploring && !_cardAside && !p.isHeld;
    final view = _view();
    final eval = _watchEval(view, exploring: exploring);
    _shownEval = eval.hasValue ? eval : null;

    final moment = shown > 0 ? ply.moment : null;
    final caption =
        (moment?.isHeadline ?? false) &&
            !p.isEnded &&
            !p.isScrubbing &&
            !exploring
        ? moment
        : null;

    final String boardLabel;
    if (line != null) {
      final where = line.cursor < 0
          ? feedMoveLabel(_item, line.forkPly)
          : line.labelAt(line.cursor);
      boardLabel = 'Board, your line, $where';
    } else {
      boardLabel = 'Board, ${feedMoveLabel(_item, shown)}';
    }

    return FeedPageViewport(
      builder: (context, constraints) {
        // One geometry whether or not the viewer is playing their own line:
        // the board never shrinks or moves when they start moving pieces.
        // The line's move strip takes the evaluation graph's slot instead
        // (see below), so nothing else on the page moves either.
        final l = FeedLayout.resolve(
          constraints,
          MediaQuery.textScalerOf(context),
          evalWidth: 20.w,
        );
        _zoneWidth = l.contentWidth;
        _boardRect = Rect.fromLTWH(l.evalWidth, 0, l.board, l.board);
        _heartSize = l.board.clamp(160.0, 480.0) * 0.55;

        final n = math.max(1, _item.plyCount);
        final progress = _item.plyCount <= 0 ? 1.0 : shown / n;
        // A narrow column can leave the zone's left column narrower than
        // the line's controls. The strip then borrows the page gutter, so
        // the graph slot, the board and the rail keep their places.
        final stripLeft =
            exploring &&
                l.leftColumnWidth <
                    FeedBackToGameButton.minimumWidth(context) + 44 * 3 + 4
            ? 0.0
            : l.contentLeft;

        final board = SizedBox.square(
          key: _boardKey,
          dimension: l.board,
          // The pointer zone is a raw Listener, so screen readers get the same
          // two board actions here explicitly.
          child: Semantics(
            label: boardLabel,
            onTapHint: p.isPlaying ? 'pause' : 'play',
            onTap: p.isEnded || exploring ? null : _togglePlay,
            onLongPressHint: 'game actions',
            onLongPress: () => unawaited(_showMenu()),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // What Share captures: the board with its badges, as seen.
                RepaintBoundary(
                  key: _shareBoundaryKey,
                  child: FeedLiveBoard(
                    controller: _board,
                    size: l.board,
                    allowDrag: _dragAllowed,
                    onMove: _onUserMove,
                    onTouchedSquare: _onTouchedSquare,
                    badgeSquare: feedLandingSquare(view.lastMove, view.before),
                    badgeClass: view.badgeClass,
                    badgeTrigger: exploring ? 'line' : shown,
                    landingSquare: _landingSquare,
                    landingClass: _landingClass,
                    landingTrigger: _landingSeq,
                    fallenSquare: view.fallenSquare,
                    fallenSide: view.fallenSide,
                  ),
                ),
                if (caption != null)
                  Positioned(
                    left: 8,
                    right: 8,
                    top: l.board * 0.3 - 16,
                    child: Center(
                      child: FeedCaption(
                        label: caption.label,
                        color: feedJudgmentColor(caption) ?? kFeedOnBoardInk,
                      ),
                    ),
                  ),
                // Mounted for the whole stop so it fades in and out as it is
                // taken down and brought back; hidden while a piece is in
                // hand or a scrub runs.
                if (exploring)
                  Positioned.fill(
                    child: FeedPausedOverlay(
                      visible: _lineControls && !p.isHeld && !p.isScrubbing,
                      onPlay: () {
                        _consumeZoneTap();
                        _backToGame();
                      },
                    ),
                  )
                else if (p.isUserPaused && !p.isEnded && !p.isManual)
                  Positioned.fill(
                    child: FeedPausedOverlay(
                      visible: p.showsPauseGlyph,
                      onPlay: () {
                        _consumeZoneTap();
                        _togglePlay();
                      },
                    ),
                  ),
                if (p.isFast && !p.isScrubbing)
                  const Positioned.fill(child: FeedFastOverlay()),
                if (showEndCard)
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: 16,
                    // A tap on the card itself (its buttons answer their own)
                    // moves it off the board, so the pieces under it can be
                    // seen and played; a tap on the board brings it back.
                    child: GestureDetector(
                      excludeFromSemantics: true,
                      onTap: () {
                        _consumeZoneTap();
                        HapticFeedbackService.selection();
                        _setCardAside(true);
                      },
                      child: FeedEndCard(
                        result: feedResultLabel(_item),
                        detail: feedResultDetail(_item),
                        countdown: _countdown,
                        onReplay: () {
                          _consumeZoneTap();
                          HapticFeedbackService.buttonPress();
                          _countdown.value = 0;
                          _restartPlayback();
                        },
                        onNext: widget.hasNext
                            ? () {
                                _consumeZoneTap();
                                HapticFeedbackService.buttonPress();
                                widget.onRequestNext();
                              }
                            : null,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );

        // The board and its eval bar are the gesture zone; the header and
        // the player rows keep their own taps.
        final zone = Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onZoneDown,
          onPointerMove: _onZoneMove,
          onPointerUp: _onZoneUp,
          onPointerCancel: _onZoneCancel,
          child: Stack(
            key: _zoneKey,
            clipBehavior: Clip.none,
            children: [
              Row(
                children: [
                  // Under No Spoilers (a Watch post) the bar's column stays,
                  // empty, so the board sits where every post's does.
                  if (_item.hideEvaluation)
                    SizedBox(width: l.evalWidth, height: l.board)
                  else
                    EvaluationBarWidget(
                      key: const ValueKey('feed_eval_bar'),
                      width: l.evalWidth,
                      height: l.board,
                      isFlipped: false,
                      evaluation: _barEvaluation(eval),
                      mate: eval.mate,
                      isEvaluating: eval.evaluating,
                      isWhiteToMove: view.position?.turn != Side.black,
                      positionKey: view.position?.fen ?? view.fen,
                      // "#", as the game card and the move strip say, not
                      // the ±100 the bar is filled with.
                      isCheckmate: view.position?.isCheckmate ?? false,
                    ),
                  board,
                ],
              ),
              Positioned.fill(
                child: HeartBurstLayer(
                  controller: _burst,
                  color: colors.danger,
                  heartSize: _heartSize,
                  reduceMotion: MediaQuery.disableAnimationsOf(context),
                ),
              ),
              if (_ripple != null)
                FeedHoldRipple(key: ValueKey(_rippleSeq), center: _ripple!),
            ],
          ),
        );

        // The post, placed on its geometry: its header, the board block,
        // then the zone (the chart across the column, the scrub line under
        // it, the rail over their right end) on the deck that rises under
        // the pages ([FeedLayout.deckTop]).
        return Stack(
          children: [
            Positioned(
              left: l.contentLeft,
              top: l.headerTop,
              width: l.contentWidth,
              height: l.headerHeight,
              child: _buildHeader(l),
            ),
            Positioned(
              left: l.contentLeft,
              top: l.blackRowTop,
              width: l.contentWidth,
              height: l.rowHeight,
              child: _playerRow(l, white: false, revealResult: revealResult),
            ),
            Positioned(
              left: l.contentLeft,
              top: l.boardTop,
              width: l.contentWidth,
              height: l.board,
              child: FeedKeepsBars(child: zone),
            ),
            Positioned(
              left: l.contentLeft,
              top: l.whiteRowTop,
              width: l.contentWidth,
              height: l.rowHeight,
              child: _playerRow(l, white: true, revealResult: revealResult),
            ),
            // The graph, under the board block, as wide as the eval bar and
            // the board: the rail stands over its right end. While the
            // viewer plays their own line, its move strip (steps, "Back to
            // game") stands in the graph's slot, beside the rail: the game's
            // curve says nothing about the line, and swapping within a fixed
            // slot keeps the board and every row where they were.
            Positioned(
              left: exploring ? stripLeft : l.contentLeft,
              top: l.graphTop,
              width: exploring ? l.leftColumnRight - stripLeft : l.contentWidth,
              height: l.graphHeight,
              child: FeedKeepsBars(
                child: exploring
                    ? Align(
                        child: RepaintBoundary(child: _buildStrip(l, shown)),
                      )
                    : FeedEvaluationGraph(
                        item: _item,
                        ply: shown,
                        height: l.graphHeight,
                        runEndInset: l.railReserve,
                        onSeek: _onScrubTap,
                        onStart: _onScrubStart,
                        onUpdate: _onScrubUpdate,
                        onEnd: _onScrubEnd,
                      ),
              ),
            ),
            // The timeline shares its row with the playback speed, the row
            // running from the screen's edge (its target) to the rail's gap.
            Positioned(
              left: 0,
              top: l.scrubTop,
              width: l.leftColumnRight,
              height: FeedLayout.scrubHeight,
              child: FeedKeepsBars(
                child: Row(
                  children: [
                    Expanded(
                      child: FeedScrubStrip(
                        progress: progress,
                        scrubbing: p.isScrubbing,
                        inset: l.contentLeft,
                        semanticsValue: feedPlyText(_item, shown),
                        semanticsIncreased: feedPlyText(
                          _item,
                          math.min(shown + 1, _item.plyCount),
                        ),
                        semanticsDecreased: feedPlyText(
                          _item,
                          math.max(shown - 1, 0),
                        ),
                        // The report chart carries the move itself.
                        bubble: showBubble
                            ? FeedMoveBubble(item: _item, ply: shown)
                            : null,
                        onStart: _onScrubStart,
                        onUpdate: _onScrubUpdate,
                        onEnd: _onScrubEnd,
                        onSeek: _onScrubTap,
                        onStep: (delta) => _stepTo(shown + delta),
                      ),
                    ),
                    FeedSpeedButton(
                      key: const ValueKey('feed_speed_button'),
                      labelOffset: const Offset(
                        0,
                        FeedLayout.scrubTrackCenter -
                            FeedLayout.scrubHeight / 2,
                      ),
                      speed: p.speed,
                      onTap: _cycleSpeed,
                    ),
                  ],
                ),
              ),
            ),
            // The rail, over the chart's right end, from the zone's top to
            // its foot.
            Positioned(
              left: l.railLeft,
              top: l.railTop,
              width: FeedLayout.railWidth,
              height: l.railHeight,
              // A tap on the rail answers at once (a heart, a save): the
              // bars stay where they are, so the post never slides under it.
              child: FeedKeepsBars(
                child: FeedActionRail(
                  cellHeight: l.railCell,
                  liked: liked,
                  likes: _likesShown(
                    liked: liked,
                    likedStored: likedStored,
                    live: liveLikes,
                  ),
                  // Until an incoming heart lands, the button shows the game
                  // as it was.
                  shownLiked: liked && !_heartInbound,
                  heartPop: _heartDocks,
                  saved: saved,
                  // The backing frosts the chart under the marks; while the
                  // viewer's line stands beside the rail in the chart's
                  // place there is no chart under them to frost.
                  backing: !exploring,
                  likeIconKey: _likeIconKey,
                  onLike: _item.likeable ? _likeFromButton : null,
                  onShare: _item.shareable ? _share : null,
                  onSave: _item.exportable ? () => unawaited(_save()) : null,
                  onAnalyze: _openGame,
                ),
              ),
            ),
            // A like's tag picker stands beside Like, over the scrub line,
            // so it can be answered or undone at once.
            if (tagOffer != null)
              Positioned(
                left: l.contentLeft,
                width: math.max(0, l.leftColumnWidth - 4),
                top: l.railLastCellTop,
                height: l.railCell,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: LikeTagChip(
                    key: ValueKey(tagOffer.token),
                    offer: tagOffer,
                    onDismiss: () => _dismissTagOffer(tagOffer.token),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// What the bar's number is: pawns, or ±10 for a mate so the bar fills
  /// and reads "#N" the way the board screen's does.
  static double? _barEvaluation(FeedEval eval) {
    final mate = eval.mate;
    if (mate != null && mate != 0) return mate > 0 ? 10.0 : -10.0;
    return eval.pawns;
  }
}

/// The time-control mark for [game]: its recorded time control first, then
/// the event's own words ("Blitz", "Rapid", "Titled Tuesday"). Null when
/// neither says, never a guess.
({String asset, String label})? feedTimeControlOf(
  GamesTourModel game,
  String event,
) {
  final recorded = game.timeControl?.trim().toLowerCase() ?? '';
  switch (recorded) {
    case 'standard':
    case 'classical':
      return (asset: PngAsset.classicalIcon, label: 'Classical');
    case 'rapid':
      return (asset: PngAsset.rapidIcon, label: 'Rapid');
    case 'blitz':
    case 'bullet':
      return (asset: PngAsset.blitzIcon, label: 'Blitz');
  }
  final words = '$event ${game.tourSlug ?? ''}'.toLowerCase();
  if (words.contains('blitz') ||
      words.contains('bullet') ||
      words.contains('titled') ||
      words.contains('speed chess')) {
    return (asset: PngAsset.blitzIcon, label: 'Blitz');
  }
  if (words.contains('rapid')) {
    return (asset: PngAsset.rapidIcon, label: 'Rapid');
  }
  if (words.contains('classical')) {
    return (asset: PngAsset.classicalIcon, label: 'Classical');
  }
  return null;
}

/// Calls [onHome] once [home] into the flight of the [FlyingHeart] it holds,
/// frame for frame with it: both clocks start in the frame the flight is
/// built in.
class _FlightClock extends StatefulWidget {
  const _FlightClock({
    required this.home,
    required this.onHome,
    required this.child,
  });

  final Duration home;
  final VoidCallback onHome;
  final Widget child;

  @override
  State<_FlightClock> createState() => _FlightClockState();
}

class _FlightClockState extends State<_FlightClock>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);

  @override
  void initState() {
    super.initState();
    _ticker.start();
  }

  void _tick(Duration elapsed) {
    if (elapsed < widget.home) return;
    _ticker.stop();
    widget.onHome();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
