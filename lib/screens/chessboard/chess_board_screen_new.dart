import 'package:chessever2/screens/settings/widgets/engine_settings_body.dart';
import 'package:chessever2/services/toby/toby_board_request.dart';
import 'package:chessever2/screens/chessboard/video/game_video_submission_screen.dart';
import 'package:chessever2/providers/game_video_sources_provider.dart';
import 'video/game_analysis_sources.dart';
import 'package:chessever2/screens/chessboard/widgets/board_game_menu_host.dart';
import 'package:chessever2/screens/chessboard/board_edge_guard.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_category.dart';
import 'package:chessever2/widgets/paywall/game_report_access.dart';
import 'package:chessever2/config/feature_flags.dart';
import 'package:chessever2/providers/country_dropdown_provider.dart';
import 'widgets/notation_scroll.dart';
import 'dart:async';
import 'contextual_swipe_coaching.dart';
import 'package:chessever2/screens/chessboard/widgets/stream_scroll_coaching_host.dart';
import 'dart:developer' as developer;
// import 'dart:io'; // UNUSED: Removed with old dialog approach
import 'dart:math' as math;
import 'dart:ui';
import 'package:chessever2/screens/chessboard/utils/game_list_snapshot.dart';
import 'package:chessever2/e2e/e2e_ids.dart';
import 'package:chessever2/providers/for_you_games_provider.dart';
import 'package:chessever2/screens/standings/score_card_screen.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/card_context_menu.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
// DISABLED: Local move impact calculation - we get move impact from Supabase edge function
// This prevents phone from heating up by avoiding local Stockfish calculations for move impact
// import 'package:chessever2/screens/chessboard/analysis/move_impact_analyzer.dart';
// import 'package:chessever2/screens/chessboard/analysis/simple_move_impact.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game_navigator.dart';
import 'package:chessever2/screens/chessboard/classification_fx/classification_fx.dart';
import 'package:chessever2/screens/chessboard/classification_fx/move_class.dart';
import 'package:chessever2/screens/chessboard/game_review/classification_style.dart';
import 'package:chessever2/screens/chessboard/game_review/game_analysis_report.dart';
import 'package:chessever2/screens/chessboard/provider/analysis_view_session.dart';
import 'package:chessever2/screens/chessboard/game_review/game_review_provider.dart';
import 'package:chessever2/screens/chessboard/game_review/game_review_sheet.dart';
import 'package:chessever2/screens/chessboard/game_review/game_review_sheet_host.dart';
import 'package:chessever2/screens/chessboard/provider/board_eval_restart_policy.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever2/screens/chessboard/provider/lichess_move_annotations_provider.dart';
import 'package:chessever2/screens/chessboard/notation/next_move_options.dart';
import 'package:chessever2/screens/chessboard/notation/notation_cache.dart';
import 'package:chessever2/screens/chessboard/notation/notation_token_builder.dart';
import 'package:chessever2/screens/chessboard/notation/notation_pointer.dart';
import 'package:chessever2/screens/chessboard/notation/notation_tree.dart';
import 'package:chessever2/screens/chessboard/view_model/chess_board_state_new.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/providers/board_engine_lines_visibility_provider.dart';
import 'package:chessever2/screens/chessboard/utils/engine_pv_arrows.dart';
import 'package:chessever2/screens/chessboard/utils/pgn_comment_annotations.dart'
    show pgnCommentShapes;
import 'package:chessever2/providers/gamebase_overlay_settings_provider.dart';
import 'package:chessever2/screens/chessboard/widgets/chess_board_bottom_nav_bar.dart';
import 'package:chessever2/screens/chessboard/widgets/board_pinch_coachmark.dart';
import 'package:chessever2/screens/chessboard/widgets/chess_board_context_menu.dart';
import 'package:chessever2/screens/chessboard/widgets/board_focus_menus.dart';
import 'package:chessever2/screens/library/widgets/library_context_menu.dart';
import 'package:chessever2/screens/library/widgets/menu_preview_surface.dart';
import 'package:chessever2/screens/my_space/actions/space_menu_action.dart';
import 'package:chessever2/screens/feed/feed_screen.dart';
import 'package:chessever2/screens/feed/providers/feed_provider.dart'
    show feedRecordedPgn, feedWatchItem;
import 'package:chessever2/screens/my_space/providers/space_shortcuts_provider.dart';
import 'package:chessever2/widgets/smooth_bottom_sheet.dart'
    show showGlassModalBottomSheet;
import 'package:chessever2/widgets/space_shortcut_drafts.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/game_space_shortcut.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/round_space_shortcut.dart'
    show spaceRoundLabelName, tournamentEventSpaceDraft;
import 'package:chessever2/screens/chessboard/widgets/chess_board_from_fen_new.dart'
    show GameCardChessboard, showGameShareOverlay;
import 'package:chessever2/screens/chessboard/widgets/engine_pv_layouts.dart';
import 'package:chessever2/screens/chessboard/video/video_widgets.dart';
import 'package:chessever2/screens/chessboard/video/video_session.dart'
    show EventVideoSession;
import 'package:chessever2/screens/chessboard/board_page_route.dart';
import 'package:chessever2/providers/event_video_provider.dart';
import 'package:chessever2/screens/chessboard/widgets/evaluation_bar_widget.dart';
import 'package:chessever2/screens/chessboard/widgets/rest_aware_opacity.dart';
// DISABLED: Move annotation overlay (requires move impact analysis)
// import 'package:chessever2/screens/chessboard/widgets/move_annotation_overlay.dart';
import 'package:chessever2/screens/chessboard/widgets/share_game_screen.dart';
import 'package:chessever2/screens/chessboard/widgets/switch_views_tutorial_overlay.dart'
    show TutorialStepIndicator;
import 'package:chessever2/screens/settings/settings_page.dart';
import 'package:chessever2/screens/chessboard/widgets/smooth_sheet_config.dart';
import 'package:chessever2/screens/chessboard/widgets/save_analysis_sheet.dart';
import 'package:chessever2/screens/chessboard/widgets/nag_display.dart';
import 'package:chessever2/screens/chessboard/utils/chess_board_teaching_eligibility.dart';
import 'package:chessever2/screens/chessboard/utils/board_feature_teaching_tracker.dart';
import 'package:chessever2/screens/chessboard/utils/board_learn_demo.dart';
import 'package:chessever2/widgets/glass_dialog_route.dart';
import 'package:chessever2/screens/chessboard/widgets/board_feature_teaching_host.dart';
import 'package:chessever2/screens/group_event/providers/countryman_games_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/event_no_spoilers_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/live_game_card_provider.dart'
    show baseGameProvider, watchLiveGamePosition, liveBatchKeysForGames;
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/screens/chessboard/widgets/player_first_row_detail_widget.dart';
import 'package:chessever2/screens/player_profile/utils/twic_event_identity.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/utils/audio_player_service.dart';
import 'package:chessever2/utils/foreground_task_scheduler.dart';
import 'package:chessever2/services/pip_service.dart';
import 'package:chessever2/providers/pip_mode_provider.dart';
// import 'package:chessever2/utils/keyboard_animation_builder.dart'; // UNUSED: Removed with old dialog
// import 'package:chessever2/providers/keyboard_total_height_provider.dart'; // UNUSED: Removed with old dialog
import 'package:chessever2/utils/figurine_notation.dart';
import 'package:chessever2/utils/pgn_export_utils.dart';
import 'package:chessever2/utils/adaptive_window.dart';
import 'package:chessever2/screens/chessboard/utils/board_workspace_layout.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/share_card.dart';
import 'package:chessever2/utils/string_utils.dart';
import 'package:chessever2/utils/tablet_safe_menu.dart';
import 'package:chessever2/utils/text_scale.dart';
import 'package:chessever2/utils/user_error_message.dart';
import 'package:chessground/chessground.dart';
import 'package:collection/collection.dart';
import 'package:dartchess/dartchess.dart';
import 'package:fast_immutable_collections/fast_immutable_collections.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_animate/flutter_animate.dart' hide ShimmerEffect;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever2/widgets/alert_dialog/alert_modal.dart';
import 'package:chessever2/widgets/auth/auth_upgrade_sheet.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:chessever2/widgets/generic_error_widget.dart';
import 'package:chessever2/widgets/logo_pattern_fallback.dart';
import 'package:chessever2/widgets/screenshot_share_nudge.dart';
import 'package:chessever2/widgets/search_mode/search_mode.dart'
    show PageBackButton, SearchHeaderMetrics;
// import 'package:chessever2/widgets/smooth_dialog.dart'; // UNUSED: Removed with old dialog
import 'package:smooth_sheets/smooth_sheets.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:country_flags/country_flags.dart' hide Shape, Circle;
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/screens/group_event/model/about_tour_model.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/repository/supabase/tour/tour_repository.dart';
import 'package:chessever2/utils/location_service_provider.dart';
import 'package:chessever2/utils/url_launcher_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:motor/motor.dart';
import 'package:chessever2/widgets/popup_glass.dart';
import 'package:chessever2/repository/liked_games/liked_games_provider.dart';
import 'package:chessever2/repository/library/models/saved_analysis.dart';
import 'package:chessever2/screens/chessboard/widgets/heart_burst.dart';
import 'package:chessever2/screens/chessboard/widgets/like_flight.dart';
import 'package:chessever2/screens/chessboard/widgets/like_tag_chip.dart';
import 'package:chessever2/screens/chessboard/widgets/like_tag_offer.dart';
import 'package:chessever2/screens/chessboard/widgets/like_nudge.dart';
import 'package:chessever2/screens/chessboard/widgets/notation_footer_actions.dart';
import 'package:chessever2/screens/chessboard/widgets/toby_live_prediction.dart';
import 'package:chessever2/screens/chessboard/utils/toby_palette.dart';
import 'package:chessever2/services/toby/toby_prediction.dart'
    show TobyQuery, TobyStatus, tobyReadingProvider, tobyReaderHasPremiumProvider;
import 'package:chessever2/screens/chessboard/utils/like_learning_prompt_tracker.dart';
import 'package:chessever2/providers/auth_state_provider.dart';
import 'package:chessever2/screens/gamebase/utils/explorer_move_line.dart';
import 'package:chessever2/screens/gamebase/widgets/board_opening_explorer_panel.dart';
import 'package:chessever2/screens/gamebase/providers/explorer_game_focus_provider.dart';
import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/screens/chessboard/utils/game_share_utils.dart';
import 'package:chessever2/screens/library/utils/gamebase_pgn_builder.dart';
import 'package:chessever2/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:showcaseview/showcaseview.dart';
import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/services/lichess_move_annotations_service.dart';
import 'package:chessever2/main.dart' show routeObserver, pageRouteObserver;
import 'package:chessever2/screens/chessboard/utils/legible_ink.dart';
import 'package:chessever2/widgets/paywall/pgn_copy_access.dart';
import 'package:chessever2/widgets/paywall/past_event_access.dart';
import 'package:chessever2/widgets/paywall/premium_paywall_sheet.dart';

const Color kGameEndingRedColor = Color(0xCCF53236);

/// Stable widget-test handle for the games PageView. The board also contains
/// an analysis PageView, so `find.byType(PageView)` cannot identify the swipe
/// surface unambiguously.
@visibleForTesting
const boardGamesPageViewTestKey = ValueKey<String>(
  'board-games-page-view-test',
);

/// Never part of a tour id.
const String _eventTourIdSeparator = ',';

/// The tours whose pages share [game]'s event stream: every category of the
/// open event when [game] is one of its games, otherwise none.
///
/// [openEventTourIds] is the open event's tour ids joined by a comma, or null
/// when no event is open (a board reached from For You, a link, the library).
///
/// [boardEvents] are events a board pages through in Combined without their
/// screen being open (see [combinedBoardEventsProvider]); they answer for a
/// game the open event does not hold.
@visibleForTesting
Set<String> eventTourIdsForVideo({
  required GamesTourModel game,
  required String? openEventTourIds,
  List<CombinedCategories> boardEvents = const <CombinedCategories>[],
}) {
  if (game.source != GameSource.supabase) return const <String>{};
  if (openEventTourIds != null && openEventTourIds.isNotEmpty) {
    final ids = openEventTourIds.split(_eventTourIdSeparator).toSet();
    if (ids.length > 1 && ids.contains(game.tourId)) return ids;
  }
  // A game of some other event keeps to its own tour.
  return combinedEventForTour(boardEvents, game.tourId)?.tourIds.toSet() ??
      const <String>{};
}

/// Stable widget-test handle for the game-switcher content.
@visibleForTesting
const boardGameDropdownContentTestKey = ValueKey<String>(
  'board-game-dropdown-content-test',
);

@visibleForTesting
Key boardGameDropdownCardTestKey(String gameId) =>
    ValueKey<String>('board-game-dropdown-card-$gameId');

/// Counter bumped by [_ChessBoardScreenNewState] once the "Swipe to Browse"
/// walkthrough (step 1/2) is dismissed, so the chained "Pinch to Resize"
/// teaching (step 2/2) runs right after — in order and without overlapping
/// the previous card.
final boardPinchTutorialRequestProvider = StateProvider<int>((_) => 0);

final boardSelectionClearRequestProvider = StateProvider.family<int, String>(
  (_, _) => 0,
);

/// [GlobalKey] on the live board's [RepaintBoundary], so the app bar's "Share
/// Image" can snapshot the board the user is actually looking at (see
/// [captureBoundaryPng]) instead of rebuilding one from the FEN. Reusing those
/// pixels is what keeps annotation badges (`??`, `!`), arrows, square
/// highlights, coordinates, orientation, theme and piece set identical in the
/// share card — a reconstructed [StaticChessboard] silently drops all of them.
///
/// Overridden per page by [_BoardShareBoundaryScope] rather than being a single
/// root key like `bracketShareBoundaryKeyProvider`: the games `PageView` keeps
/// ±1 neighbours mounted, so one shared key would mount the same [GlobalKey] on
/// two boards at once and throw. The root instance is never attached to a
/// boundary — reads from outside a board page (the loading screen's app bar)
/// resolve it, get null bytes back, and fall through to the reconstructed board.
final boardShareBoundaryKeyProvider = Provider<GlobalKey>(
  (ref) => GlobalKey(debugLabel: 'board-share-boundary'),
);

/// Gives one games-`PageView` page its own [boardShareBoundaryKeyProvider] key.
///
/// Scoping by subtree instead of by a `family` id keyed off `game`/`index` is
/// deliberate: the app bar and the board resolve the same key by construction,
/// so the two can never disagree about which board the share captured.
class _BoardShareBoundaryScope extends StatefulWidget {
  const _BoardShareBoundaryScope({required this.child});

  final Widget child;

  @override
  State<_BoardShareBoundaryScope> createState() =>
      _BoardShareBoundaryScopeState();
}

class _BoardShareBoundaryScopeState extends State<_BoardShareBoundaryScope> {
  // Built once: the key must survive every rebuild of this page, and a stable
  // override list keeps ProviderScope from re-running updateOverrides.
  late final List<Override> _overrides = [
    boardShareBoundaryKeyProvider.overrideWithValue(
      GlobalKey(debugLabel: 'board-share-boundary'),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return ProviderScope(overrides: _overrides, child: widget.child);
  }
}

/// Whether the page's game takes a like
/// ([ChessBoardScreenNew.allowGameLike]), for the widgets below the app bar
/// that like it: the board's double tap, its like nudge and the Like under
/// the notation. With no scope a board likes as it always did.
class _BoardLikeScope extends InheritedWidget {
  const _BoardLikeScope({required this.allowLike, required super.child});

  final bool allowLike;

  /// For a build: rebuilds when the answer changes.
  static bool watch(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_BoardLikeScope>()
          ?.allowLike ??
      true;

  /// For a tap or a check outside build.
  static bool read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_BoardLikeScope>()?.allowLike ??
      true;

  @override
  bool updateShouldNotify(_BoardLikeScope oldWidget) =>
      oldWidget.allowLike != allowLike;
}

/// Shares one pinch size across the game pages in this board route. Keeping
/// the notifier above the PageView lets an adjacent board resize before the
/// swipe reveals it, without keeping the size after the route is closed.
class _BoardZoomScope extends InheritedNotifier<ValueNotifier<double?>> {
  const _BoardZoomScope({required super.notifier, required super.child});

  static ValueNotifier<double?> of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_BoardZoomScope>()!.notifier!;
}

/// True while the board notation↔explorer PageView is on the explorer page
/// (left-swipe). Drives a light translucent bottom nav so games under the bar
/// stay faintly visible — not the persisted gamebase toggle preference.
final boardExplorerPanelVisibleProvider = StateProvider<bool>((_) => false);

// The board button pauses engine display for this app session without
// changing the saved lines or gauge choices (or stopping evaluation).
final _boardEngineDisplayEnabledProvider = StateProvider<bool>((_) => true);

/// Whether the board shows its engines: the engine icon's choice, unless a
/// free reader's Toby choice is locked ([boardTobyLockedProvider]).
final _boardEngineDisplayOnProvider = Provider.family<bool, bool>(
  (ref, supportsBoth) =>
      ref.watch(_boardEngineDisplayEnabledProvider) &&
      !ref.watch(boardTobyLockedProvider(supportsBoth)),
);

// Board-local command: stored standalone Explorer preferences do not choose
// the opening surface of a game. Only an explicit book-button tap toggles it.
final boardExplorerToggleRequestProvider = StateProvider.autoDispose
    .family<int, String>((ref, gameId) => 0);

final _androidPipBoardRecoveryEpochProvider = StateProvider.family<int, String>(
  (_, _) => 0,
);

String _boardSelectionClearKey(GamesTourModel game, int index) =>
    '${game.gameId}#$index';

String _androidPipBoardRecoveryKey(GamesTourModel game, int index) =>
    '${game.gameId}#$index';

/// Spring-based curve that mimics iOS snappy motion
/// Quick, precise animation with subtle natural settling
class SnappySpringCurve extends Curve {
  const SnappySpringCurve();

  @override
  double transform(double t) {
    // Approximates CupertinoMotion.snappy() using damped spring physics
    // This creates a quick, responsive motion with minimal overshoot
    final damping = 0.85; // High damping for snappy feel
    final frequency = 3.5; // High frequency for quick response

    final omega = frequency * 2 * math.pi;
    final dampingRatio = damping;
    final dampedFreq = omega * math.sqrt(1 - dampingRatio * dampingRatio);

    final envelope = math.exp(-dampingRatio * omega * t);
    final oscillation = math.cos(dampedFreq * t);

    return 1 - envelope * oscillation;
  }
}

/// Spring-based curve that mimics iOS bouncy motion
/// Playful animation with natural bounce and overshoot
class BouncySpringCurve extends Curve {
  const BouncySpringCurve();

  @override
  double transform(double t) {
    // Approximates CupertinoMotion.bouncy() with pronounced spring effect
    // Lower damping creates visible bounce and overshoot
    final damping = 0.55; // Lower damping for bouncy feel
    final frequency = 2.8; // Medium frequency for natural bounce

    final omega = frequency * 2 * math.pi;
    final dampingRatio = damping;
    final dampedFreq = omega * math.sqrt(1 - dampingRatio * dampingRatio);

    final envelope = math.exp(-dampingRatio * omega * t);
    final oscillation = math.cos(dampedFreq * t);

    return 1 - envelope * oscillation;
  }
}

// DISABLED: Local move impact calculation - we get move impact from Supabase edge function
// This prevents phone from heating up by avoiding local Stockfish calculations for move impact
// /// Cached move impact results keyed by game id/signature to avoid recomputation
// class CachedMoveImpact {
//   final String signature;
//   final Map<int, MoveImpactAnalysis> impacts;
//
//   const CachedMoveImpact({required this.signature, required this.impacts});
// }
//
// class MoveImpactCacheNotifier
//     extends StateNotifier<Map<String, CachedMoveImpact>> {
//   MoveImpactCacheNotifier() : super(<String, CachedMoveImpact>{});
//   static const int _maxEntries = 12;
//
//   CachedMoveImpact? lookup(String gameId) => state[gameId];
//
//   void store(String gameId, CachedMoveImpact cached) {
//     final next = Map<String, CachedMoveImpact>.from(state);
//     next.remove(gameId);
//     next[gameId] = cached;
//     while (next.length > _maxEntries) {
//       next.remove(next.keys.first);
//     }
//     state = next;
//   }
//
//   void invalidate(String gameId) {
//     if (!state.containsKey(gameId)) return;
//     final copy = {...state};
//     copy.remove(gameId);
//     state = copy;
//   }
// }
//
// final moveImpactCacheProvider = StateNotifierProvider<
//   MoveImpactCacheNotifier,
//   Map<String, CachedMoveImpact>
// >((ref) => MoveImpactCacheNotifier());

extension LichessMoveAnnotationTypeX on LichessMoveAnnotationType {
  String get symbol {
    switch (this) {
      case LichessMoveAnnotationType.brilliant:
        return '!!';
      case LichessMoveAnnotationType.missedWin:
        return '??';
      case LichessMoveAnnotationType.goodMove:
        return '!';
      case LichessMoveAnnotationType.bestMove:
        return '!';
      case LichessMoveAnnotationType.forced:
        return '■';
      case LichessMoveAnnotationType.bookMove:
        return '';
      case LichessMoveAnnotationType.inaccuracy:
        return '?!';
      case LichessMoveAnnotationType.mistake:
        return '?';
      case LichessMoveAnnotationType.blunder:
        return '??';
    }
  }

  /// Both resolve through the shared palette in `classification_style.dart` so
  /// the board, the notation list and the Game Review recap stay in step.
  String get iconAssetPath => moveAnnotationIconAsset(this);

  Color get color => moveAnnotationColor(this);
}

LichessMoveAnnotationType _annotationTypeForGameReport(
  GameMoveClassification classification,
) => annotationTypeForClassification(classification);

/// Classification badges the PGN itself carries — the `$240`–`$247` ChessEver
/// block, or the legacy `[%chessever_annotation …]` directive.
///
/// This is how a report crosses devices. The report store is local, so a saved
/// analysis synced from desktop (or a share PGN pasted back in) has no report
/// here; the moves still know what our analysis called them, and these badges
/// are that knowledge. A live local report always wins on the plies it covers.
Map<int, LichessMoveAnnotation> pgnClassificationAnnotations(ChessGame? game) {
  if (game == null) return const <int, LichessMoveAnnotation>{};
  final classifications = chesseverClassificationsFromMainline(game);
  if (classifications.isEmpty) return const <int, LichessMoveAnnotation>{};
  return <int, LichessMoveAnnotation>{
    for (final entry in classifications.entries)
      entry.key: LichessMoveAnnotation(
        type: annotationTypeForClassification(entry.value),
        comment: '',
        useClassificationIcon: true,
      ),
  };
}

/// PGN NAGs that answer the same question our own report answers: how good was
/// this move. These are the ones our report displaces.
///
/// $7 (□, only move) and every evaluation ($10–$44) and observation ($32+) glyph
/// make a *different* claim — how the position stands, or what the idea was —
/// so they survive a report and keep rendering beside its verdict.
const Set<int> kMoveVerdictNags = <int>{1, 2, 3, 4, 5, 6};

/// Merge NAGs baked into the PGN with NAGs the user has applied locally.
/// PGN NAGs come first (preserving authoring order), user NAGs append after —
/// the SAN/badge resolvers dedupe and re-sort by category at render time.
///
/// [reportJudgedMove] drops the PGN's move-quality verdicts ([kMoveVerdictNags])
/// from the result. Broadcast games arrive from the Lichess database with those
/// glyphs already baked into the moves, on and off between snapshots, and they
/// contradict our own report: the move text reads `?!` while the badge beside it
/// reads Best. Our report is the later and deeper answer to that same question,
/// so once it has looked at the move it owns the verdict — including when it
/// decided the move deserved no symbol at all. The reader's own in-app NAGs are
/// never filtered: an annotation they applied themselves is intent, not imported
/// data.
List<int> mergeMoveNags({
  required List<int>? pgnNags,
  required List<int> userNags,
  bool reportJudgedMove = false,
}) {
  var pgn = pgnNags ?? const <int>[];
  // A move carrying a ChessEver classification code was judged by a report of
  // ours, wherever that PGN came from — so the same displacement applies as for
  // a live local report, and the badge speaks for the verdict. The block codes
  // themselves are never rendered: they are the badge's identity, not a glyph.
  final carriesChesseverClassification = pgn.any(isChesseverClassificationNag);
  // The reader's own quality glyph answers the same question the PGN's does,
  // and theirs is the later, deliberate one — so it replaces rather than stacks
  // beside it. Without this a broadcast `!` outranks the `?` they just applied
  // (both survive the merge, and the lower code wins the badge slot), and the
  // move keeps showing the imported verdict they were trying to overrule.
  final userOverridesVerdict = userNags.any(
    (nag) =>
        kMoveVerdictNags.contains(nag) ||
        classificationForQualityNag(nag) != null,
  );
  if (pgn.isNotEmpty) {
    final dropVerdicts =
        reportJudgedMove ||
        carriesChesseverClassification ||
        userOverridesVerdict;
    pgn = pgn
        .where(
          (nag) =>
              !isChesseverClassificationNag(nag) &&
              !(dropVerdicts && kMoveVerdictNags.contains(nag)),
        )
        .toList(growable: false);
  }
  if (userNags.isEmpty) return pgn;
  if (pgn.isEmpty) return userNags;
  return <int>[...pgn, ...userNags];
}

List<int> _mergeUserNags(
  List<int>? pgnNags,
  String? pointerId,
  Map<String, List<int>> userMoveNags, {
  bool reportJudgedMove = false,
}) {
  return mergeMoveNags(
    pgnNags: pgnNags,
    userNags: pointerId == null
        ? const <int>[]
        : (userMoveNags[pointerId] ?? const <int>[]),
    reportJudgedMove: reportJudgedMove,
  );
}

/// Whether a finished report has judged the mainline move at [moveIndex] —
/// **including the moves it deliberately left unlabelled**.
///
/// This is the gate for displacing imported annotations, and it is coverage, not
/// verdict presence, on purpose. Our report looks at every mainline move and
/// labels only the ones worth a chip; a move it left bare is its answer, not a
/// gap for the Lichess PGN's `?!` to fill. Judging that by "did we tag this
/// move" would let the imported glyph survive on exactly the moves we decided
/// were ordinary.
///
/// [reportedMoveCount] is the analysed mainline length, or 0 when no completed
/// report covers this game. Variations are never analysed, so a non-mainline
/// token keeps whatever its PGN gave it.
bool reportJudgedMainlineMove({
  required bool isMainline,
  required int? moveIndex,
  required int? pointerIndex,
  required int reportedMoveCount,
}) {
  if (!isMainline || reportedMoveCount <= 0) return false;
  final index = moveIndex ?? pointerIndex;
  if (index == null) return false;
  return index >= 0 && index < reportedMoveCount;
}

/// The NAGs the reader applied to [movePointer] themselves, with no PGN NAGs
/// mixed in. Used where the two sources must be told apart.
List<int> userNagsForMovePointer(
  List<Number>? movePointer,
  Map<String, List<int>> userMoveNags,
) {
  if (movePointer == null || movePointer.isEmpty) return const <int>[];
  return userMoveNags[NotationPointer.encode(movePointer)] ?? const <int>[];
}

List<int> _mergeUserNagsForMovePointer(
  ChessMove? move,
  List<Number>? movePointer,
  Map<String, List<int>> userMoveNags, {
  bool reportJudgedMove = false,
}) {
  final pointerId = (movePointer == null || movePointer.isEmpty)
      ? null
      : NotationPointer.encode(movePointer);
  return _mergeUserNags(
    move?.nags,
    pointerId,
    userMoveNags,
    reportJudgedMove: reportJudgedMove,
  );
}

ChessMove? _moveForPointer(ChessGame? game, ChessMovePointer? pointer) {
  if (game == null || pointer == null || pointer.isEmpty) return null;

  ChessLine? line = game.mainline;
  ChessMove? move;

  for (var depth = 0; depth < pointer.length; depth++) {
    final index = pointer[depth].toInt();
    if (index < 0) return null;

    if (depth.isEven) {
      if (line == null || index >= line.length) return null;
      move = line[index];
    } else {
      final variations = move?.variations;
      if (variations == null || index >= variations.length) return null;
      line = variations[index];
    }
  }

  return move;
}

/// Resolves the played move whose annotations may be drawn on the board.
///
/// A principal-variation preview advances only the displayed position. Its
/// move pointer intentionally remains anchored to the played game so the
/// preview can be discarded without mutating notation history. That anchor
/// must not leak the base move's NAGs or comment shapes onto every previewed
/// engine move.
@visibleForTesting
ChessMove? resolveBoardMoveForAnnotations({
  required ChessGame? game,
  required ChessMovePointer? pointer,
  required bool isPvPreviewActive,
}) {
  if (isPvPreviewActive) return null;
  return _moveForPointer(game, pointer);
}

/// Pointer counterpart of [resolveBoardMoveForAnnotations]: user-applied NAGs
/// are keyed by the encoded move pointer, which also stays anchored to the
/// played game during a PV preview — so it must not resolve the base move's
/// user NAGs onto previewed engine positions either.
@visibleForTesting
ChessMovePointer? resolveBoardMovePointerForAnnotations({
  required ChessMovePointer? pointer,
  required bool isPvPreviewActive,
}) {
  if (isPvPreviewActive) return null;
  return pointer;
}

/// Which of the board's annotation sources are on screen for this visit.
///
/// The board badge and the classified-move sound both read this, so the sound
/// can never announce a verdict the board is hiding (raw PGN mode, a cleared
/// analysis, hidden source symbols).
({bool source, bool report, bool local}) boardAnnotationVisibility({
  required AnalysisViewSession viewSession,
  required bool rawPgnMode,
  required bool analysisCleared,
}) {
  final source = viewSession.showSourceAnnotations(
    rawPgn: rawPgnMode,
    analysisCleared: analysisCleared,
  );
  final report = viewSession.showReport(
    rawPgn: rawPgnMode,
    analysisCleared: analysisCleared,
  );
  // The cleared tree contains only new edits. Keep Annotate usable while
  // imported/cached annotations remain suppressed.
  final local = source || (analysisCleared && !rawPgnMode);
  return (source: source, report: report, local: local);
}

/// What the board draws on the displayed move: a classification badge, a
/// literal glyph badge, or nothing.
///
/// One resolution feeds the badge, the classified-move sound and the landing
/// animation, so the three can never disagree about a move.
@immutable
class BoardMoveBadge {
  const BoardMoveBadge({this.annotation, this.glyphNag});

  static const BoardMoveBadge none = BoardMoveBadge();

  /// Path A: a classification badge. Our report's verdict (live, or carried by
  /// the PGN's `$240`–`$247` block), Lichess's analysis, or a quality NAG
  /// (`$1`–`$4`, `$6`) that stands for one.
  final LichessMoveAnnotation? annotation;

  /// Path B: a NAG drawn as its literal glyph because no classification badge
  /// stands for it (`!?`, `□`, evaluation and observation symbols). Only set
  /// when [annotation] is null.
  final int? glyphNag;

  /// The classification this badge announces, or null for an ordinary move.
  MoveClass? get moveClass => moveClassForBoardBadge(
    annotationType: annotation?.type,
    glyphNag: glyphNag,
  );
}

/// Badge → move class.
///
/// A classification badge resolves back through the report verdict it draws
/// ([moveClassFromClassification]), so a hand-applied `?`, a PGN `$245` and a
/// live report's Mistake all land on the same class. `forced` (□) is the one
/// badge with no class: it says how many moves there were, not how good this
/// one was. Of the glyph badges only `!?` carries a class.
MoveClass? moveClassForBoardBadge({
  LichessMoveAnnotationType? annotationType,
  int? glyphNag,
}) {
  if (annotationType != null) {
    for (final classification in GameMoveClassification.values) {
      if (annotationTypeForClassification(classification) == annotationType) {
        return moveClassFromClassification(classification);
      }
    }
    return null;
  }
  return glyphNag == null ? null : moveClassFromGlyphNag(glyphNag);
}

/// Resolves the badge for the move at [movePointer], in the board's order of
/// precedence.
///
/// The reader's own NAGs and the PGN's NAGs come first (a PGN verdict yields
/// once our report has judged the move), then our report's verdict on the
/// mainline moves it judged, otherwise Lichess's analysis. A NAG with no
/// classification badge falls through to its literal glyph.
///
/// The two sources that live in providers are read through callbacks, which
/// are only called when that source is on screen: the board passes
/// `ref.watch`, a one-off lookup passes a read that never spins a provider up.
/// A null [reviewStateFor] result means no report covers this game.
BoardMoveBadge resolveBoardMoveBadge({
  required ChessGame? analysisGame,
  required ChessMovePointer movePointer,
  required bool isPvPreviewActive,
  required Map<String, List<int>> userMoveNags,
  required bool showReportAnnotations,
  required bool showSourceAnnotations,
  required bool showLocalAnnotations,
  required Map<int, LichessMoveAnnotation> Function(ChessGame analysisGame)
  lichessAnnotationsFor,
  required MobileGameReviewState? Function() reviewStateFor,
}) {
  final activeMove = resolveBoardMoveForAnnotations(
    game: analysisGame,
    pointer: movePointer,
    isPvPreviewActive: isPvPreviewActive,
  );
  final annotationMovePointer = resolveBoardMovePointerForAnnotations(
    pointer: movePointer,
    isPvPreviewActive: isPvPreviewActive,
  );

  // Assigned by the resolver below so the Unicode-glyph fallback (Path B) can
  // tell whether our own report has judged this move — a move we analysed and
  // left unlabelled included.
  var moveIsReportJudged = false;
  final annotation = (() {
    if (analysisGame == null || isPvPreviewActive) {
      return null;
    }
    if (!showReportAnnotations) {
      if (!showLocalAnnotations) return null;
      final nags = _mergeUserNagsForMovePointer(
        activeMove,
        annotationMovePointer,
        userMoveNags,
      );
      final nag = primaryBoardNag(nags);
      final type = nag == null ? null : annotationTypeForQualityNag(nag);
      return type == null
          ? null
          : LichessMoveAnnotation(type: type, comment: '');
    }
    final lichessAnnotations = lichessAnnotationsFor(analysisGame);
    final reviewState = reviewStateFor();
    final boardFingerprint = gameReportFingerprint(analysisGame);
    final reportClassifications = reviewState == null
        ? const <int, GameMoveClassification>{}
        : reportClassificationsForNotationAttach(
            reviewState: reviewState,
            boardGameFingerprint: boardFingerprint,
          );
    final reportAnnotations = <int, LichessMoveAnnotation>{
      // PGN-carried classifications first: a live report on the same
      // plies is fresher and overwrites them.
      ...pgnClassificationAnnotations(analysisGame),
      for (final entry in reportClassifications.entries)
        entry.key: LichessMoveAnnotation(
          type: _annotationTypeForGameReport(entry.value),
          comment: '',
          useClassificationIcon: true,
        ),
    };
    final isOnMainline = movePointer.isEmpty || movePointer.length == 1;
    final currentMoveIndex = (isOnMainline && movePointer.isNotEmpty)
        ? movePointer[0].toInt()
        : -1;
    // Whether our report has looked at this move at all — a move it
    // analysed and left unlabelled included. Within that reach the report
    // *replaces* the imported annotations rather than layering over them:
    // on a move we deliberately gave no symbol, Lichess's opinion of it
    // must not show through the hole.
    final reportJudgedThisMove = reportJudgedMainlineMove(
      isMainline: isOnMainline,
      moveIndex: currentMoveIndex >= 0 ? currentMoveIndex : null,
      pointerIndex: null,
      reportedMoveCount: reviewState == null
          ? 0
          : reportClassificationCoverage(
              reviewState: reviewState,
              boardGameFingerprint: boardFingerprint,
            ),
    );
    moveIsReportJudged = reportJudgedThisMove;
    final moveAnnotations = reportJudgedThisMove
        ? reportAnnotations
        : <int, LichessMoveAnnotation>{
            if (showSourceAnnotations) ...lichessAnnotations,
            ...reportAnnotations,
          };
    final reportVerdict = currentMoveIndex >= 0
        ? reportAnnotations[currentMoveIndex]
        : null;
    if (!showLocalAnnotations) return reportVerdict;
    final userNags = userNagsForMovePointer(
      annotationMovePointer,
      userMoveNags,
    );

    // 1. Author/user NAGs win — they reflect explicit intent and must
    // override Lichess analysis classifications. Quality NAGs ($1–$4)
    // get the high-fidelity SVG badge here; non-mappable NAGs ($5–$7,
    // $10+) return null so Path B renders the Unicode glyph badge.
    //
    // The exception is the PGN's own move verdict once our report has
    // judged the move: a broadcast PGN's baked-in `?!` is the Lichess
    // database's opinion, not the reader's, and our report supersedes it.
    final mergedNags = _mergeUserNagsForMovePointer(
      activeMove,
      annotationMovePointer,
      userMoveNags,
      reportJudgedMove: reportJudgedThisMove,
    );
    if (mergedNags.isNotEmpty) {
      final nag = primaryBoardNag(mergedNags) ?? mergedNags.first;
      final type = annotationTypeForQualityNag(nag);
      if (type != null) {
        return LichessMoveAnnotation(type: type, comment: '');
      }
      // Non-mappable NAG. A glyph the reader applied themselves keeps the
      // badge (Path B draws it); one that only came from the PGN yields to
      // our report — to its verdict if it gave one, and to a bare square
      // if it judged the move unremarkable.
      if (reportJudgedThisMove && userNags.isEmpty) return reportVerdict;
      return null;
    }

    // 2. No explicit NAGs → our report verdict on the moves it judged,
    // otherwise the Lichess fetched analysis, on mainline only.
    if (currentMoveIndex >= 0 && moveAnnotations.isNotEmpty) {
      final annotation = moveAnnotations[currentMoveIndex];
      if (annotation != null) return annotation;
    }

    return null;
  })();
  if (annotation != null) return BoardMoveBadge(annotation: annotation);
  if (!showLocalAnnotations) return BoardMoveBadge.none;

  // Path B: any other NAG ($7, $10, $13–$22, $32, $36, $40, $44, $132, $138,
  // $140, $146) → the literal Unicode glyph. Includes user-applied NAGs. The
  // PGN's own move verdicts are filtered out once our report has judged the
  // move, so a broadcast `?!` cannot come back as a text badge here after
  // Path A stepped aside for our verdict — or for our silence.
  final mergedNags = _mergeUserNagsForMovePointer(
    activeMove,
    annotationMovePointer,
    userMoveNags,
    reportJudgedMove: moveIsReportJudged,
  );
  final nag = primaryBoardNag(mergedNags);
  if (nag == null) return BoardMoveBadge.none;
  // Skip if it would have been an SVG type (already handled above).
  if (annotationTypeForQualityNag(nag) != null) return BoardMoveBadge.none;
  if (getNagDisplay(nag) == null) return BoardMoveBadge.none;
  return BoardMoveBadge(glyphNag: nag);
}

String _moveSansSignature(List<String> moveSans) {
  // Normalize: strip check indicators (+, #) for consistent signature matching
  // Different PGN parsers may or may not include these symbols
  final normalized = moveSans
      .map((san) => san.replaceAll(RegExp(r'[+#]'), ''))
      .toList();
  return '${normalized.length}:${normalized.join('|')}';
}

// Figurine notation helpers: see `buildFigurineSpans` in figurine_notation.dart

String? _extractLichessSiteUrl(ChessGame game) {
  final candidates = <String?>[
    game.metadata['Site']?.toString(),
    game.metadata['LichessURL']?.toString(),
    game.metadata['SiteUrl']?.toString(),
    game.metadata['Source']?.toString(),
  ];

  for (final candidate in candidates) {
    if (candidate == null || candidate.isEmpty) continue;
    final trimmed = candidate.trim();
    if (trimmed.contains('lichess.org')) {
      return trimmed;
    }
  }
  return null;
}

String? _extractLichessGameId(ChessGame game) {
  final candidates = <String?>[
    game.metadata['Site']?.toString(),
    game.metadata['LichessId']?.toString(),
    game.metadata['LichessGameId']?.toString(),
    game.metadata['LichessURL']?.toString(),
    game.metadata['SiteUrl']?.toString(),
    game.metadata['Source']?.toString(),
  ];

  // Lichess game IDs are exactly 8 characters. (See /game/export/{gameId})
  final idRegex = RegExp(r'^[a-zA-Z0-9]{8}$');
  // Match direct game URLs like https://lichess.org/abcdefgh or /abcdefgh/white
  final urlRegex = RegExp(r'lichess\.org/([a-zA-Z0-9]{8})(?:[/?#]|$)');
  // Match broadcast URLs: lichess.org/broadcast/{slug}/{roundSlug}/{roundId}/{gameId}
  final broadcastRegex = RegExp(
    r'lichess\.org/broadcast/[^/]+/[^/]+/[a-zA-Z0-9]{8}/([a-zA-Z0-9]{8})',
  );

  for (final candidate in candidates) {
    if (candidate == null || candidate.isEmpty) continue;
    final trimmed = candidate.trim();

    // Check broadcast URL first (more specific pattern)
    final broadcastMatch = broadcastRegex.firstMatch(trimmed);
    if (broadcastMatch != null) {
      return broadcastMatch.group(1);
    }

    if (idRegex.hasMatch(trimmed)) {
      return trimmed;
    }
    final match = urlRegex.firstMatch(trimmed);
    if (match != null) {
      return match.group(1);
    }
  }

  final fallbackId = game.gameId.trim();
  if (idRegex.hasMatch(fallbackId)) {
    return fallbackId;
  }

  return null;
}

/// The Lichess-analysis lookup for [game]'s mainline, shared by the board
/// badge and the classified-move sound so both read the same provider entry.
LichessMoveAnnotationsParams _lichessAnnotationsParamsFor(ChessGame game) {
  final mainlineSans = game.mainline.map((move) => move.san).toList();
  return LichessMoveAnnotationsParams(
    lichessGameId: _extractLichessGameId(game),
    siteUrl: _extractLichessSiteUrl(game),
    signature: _moveSansSignature(mainlineSans),
    moveSans: mainlineSans,
    isLiveGame: game.isLiveGame,
  );
}

// DISABLED: Local move impact calculation - we get move impact from Supabase edge function
// This prevents phone from heating up by avoiding local Stockfish calculations for move impact
// /// LAZY move impact provider - calculates impact for a SINGLE move only when needed
// /// This is the NEW approach that doesn't block the eval bar
// /// Returns the impact analysis for a specific move index in a game
// class LazyMoveImpactParams {
//   final ChessBoardProviderParams boardParams;
//   final int moveIndex; // Which move to calculate impact for
//
//   const LazyMoveImpactParams({
//     required this.boardParams,
//     required this.moveIndex,
//   });
//
//   @override
//   bool operator ==(Object other) =>
//       identical(this, other) ||
//       other is LazyMoveImpactParams &&
//           boardParams == other.boardParams &&
//           moveIndex == other.moveIndex;
//
//   @override
//   int get hashCode => boardParams.hashCode ^ moveIndex.hashCode;
// }

// DISABLED: Local move impact calculation - we get move impact from Supabase edge function
// This prevents phone from heating up by avoiding local Stockfish calculations for move impact
// final lazyMoveImpactProvider = FutureProvider.family
//     .autoDispose<MoveImpactAnalysis?, LazyMoveImpactParams>((
//       ref,
//       params,
//     ) async {
//       // Get the board state to access position FENs
//       final boardStateAsync = ref.watch(
//         chessBoardScreenProviderNew(params.boardParams),
//       );
//       final boardState = boardStateAsync.valueOrNull;
//       if (boardState == null) {
//         return null;
//       }
//
//       final allMoves = boardState.allMoves;
//       final moveSans = boardState.moveSans;
//       final startingPosition = boardState.startingPosition;
//
//       if (allMoves.isEmpty ||
//           moveSans.isEmpty ||
//           params.moveIndex >= moveSans.length) {
//         return null;
//       }
//
//       // Generate position FENs for this specific move only
//       final fensParams = PositionFensParams(
//         allMoves: allMoves,
//         startingPosition: startingPosition,
//         gameId: params.boardParams.game.gameId,
//       );
//       final positionFens = ref.watch(positionFensProvider(fensParams));
//
//       if (params.moveIndex >= positionFens.length - 1) {
//         return null; // Invalid move index
//       }
//
//       // Create single move params
//       final singleParams = SingleMoveImpactParams(
//         fenBefore: positionFens[params.moveIndex],
//         fenAfter: positionFens[params.moveIndex + 1],
//         moveSan: moveSans[params.moveIndex],
//         moveIndex: params.moveIndex,
//         gameId: params.boardParams.game.gameId,
//       );
//
//       // Use the new lazy provider that doesn't block eval bar
//       return ref.watch(singleMoveImpactProvider(singleParams).future);
//     });
//
// /// DEPRECATED: Provider that calculates move impacts - BULK ANALYSIS
// /// This approach blocks the eval bar and should not be used
// /// Use lazyMoveImpactProvider instead for individual moves
// final gameMovesImpactProvider = FutureProvider.family.autoDispose<
//   Map<int, MoveImpactAnalysis>?,
//   ChessBoardProviderParams
// >((ref, params) async {
//   debugPrint(
//     '🎨 gameMovesImpactProvider: START for game ${params.game.gameId}',
//   );
//
//   final link = ref.keepAlive();
//   Timer? cleanupTimer;
//
//   ref.onCancel(() {
//     cleanupTimer = Timer(const Duration(seconds: 45), () {
//       debugPrint(
//         '🎨 gameMovesImpactProvider: releasing keepAlive for ${params.game.gameId}',
//       );
//       link.close();
//     });
//   });
//
//   ref.onResume(() {
//     cleanupTimer?.cancel();
//     cleanupTimer = null;
//   });
//
//   ref.onDispose(() {
//     cleanupTimer?.cancel();
//   });
//
//   // Use .select() to watch ONLY the moves data, not the entire state
//   final allMoves = ref.watch(
//     chessBoardScreenProviderNew(
//       params,
//     ).select((state) => state.valueOrNull?.allMoves),
//   );
//   final moveSans = ref.watch(
//     chessBoardScreenProviderNew(
//       params,
//     ).select((state) => state.valueOrNull?.moveSans),
//   );
//   final startingPosition = ref.watch(
//     chessBoardScreenProviderNew(
//       params,
//     ).select((state) => state.valueOrNull?.startingPosition),
//   );
//
//   if (allMoves == null || allMoves.isEmpty || moveSans == null) {
//     debugPrint('🎨 gameMovesImpactProvider: NULL - no moves yet');
//     return null;
//   }
//
//   debugPrint(
//     '🎨 gameMovesImpactProvider: Got ${allMoves.length} moves, ${moveSans.length} SANs',
//   );
//
//   final cacheSignature = '${moveSans.length}:${moveSans.join('|')}';
//   final cachedImpact = ref.read(moveImpactCacheProvider)[params.game.gameId];
//   if (cachedImpact != null && cachedImpact.signature == cacheSignature) {
//     debugPrint(
//       '🎨 gameMovesImpactProvider: Using cached impacts for ${params.game.gameId}',
//     );
//     return cachedImpact.impacts;
//   }
//
//   // Generate position FENs (starting position + after each move)
//   final fensParams = PositionFensParams(
//     allMoves: allMoves,
//     startingPosition: startingPosition,
//     gameId: params.game.gameId,
//   );
//   final positionFens = ref.watch(positionFensProvider(fensParams));
//   debugPrint(
//     '🎨 gameMovesImpactProvider: Generated ${positionFens.length} position FENs',
//   );
//
//   // Determine which moves are white's
//   final isWhiteMoves = List.generate(
//     allMoves.length,
//     (i) => i % 2 == 0, // Even indices = white's moves
//   );
//
//   // Use COMPREHENSIVE impact provider that analyzes alternatives
//   final simpleParams = SimpleMoveImpactParams(
//     positionFens: positionFens,
//     isWhiteMoves: isWhiteMoves,
//     moveSans: moveSans,
//     gameId: params.game.gameId,
//   );
//
//   debugPrint('🎨 gameMovesImpactProvider: Calling simpleMoveImpactProvider...');
//   final impacts = await ref.watch(
//     simpleMoveImpactProvider(simpleParams).future,
//   );
//   debugPrint(
//     '🎨 gameMovesImpactProvider: COMPLETE - got ${impacts.length} impacts',
//   );
//
//   ref
//       .read(moveImpactCacheProvider.notifier)
//       .store(
//         params.game.gameId,
//         CachedMoveImpact(
//           signature: cacheSignature,
//           impacts: Map.unmodifiable(impacts),
//         ),
//       );
//   return impacts;
// });

// Helper function to get move highlight color
Color getLastMoveHighlightColor(ChessBoardStateNew state) {
  return kLastMoveHighlightColor;
}

// Helper function to get move highlight color for analysis mode
Color getAnalysisLastMoveHighlightColor(ChessBoardStateNew state) {
  return kLastMoveHighlightColor;
}

// chessground v10 removed squareHighlights from the interactive board, so the
// custom dual-color last-move tint is gone — the board now highlights the last
// move natively via colorScheme.lastMove (kLastMoveHighlightColor).

Future<bool?> _showAnalysisConfirmationDialog({
  required BuildContext context,
  required String title,
  required String message,
  required String confirmLabel,
  Color? confirmColor,
}) {
  return showSmoothConfirmDialog(
    context: context,
    title: title,
    message: message,
    confirmText: confirmLabel,
    confirmColor: confirmColor,
  );
}

class ChessBoardScreenNew extends ConsumerStatefulWidget {
  final SwipeCoachingVisit? swipeCoachingVisit;
  final int currentIndex;
  final List<GamesTourModel> games;

  /// Immutable source contract for this board route. Shared navigation always
  /// supplies it so a nested board/scorecard cannot rewrite an older board by
  /// mutating the legacy global source provider while that route is covered.
  final ChessboardView viewSource;

  /// Optional saved analysis data to restore full state (variations, comments, position)
  final SavedAnalysisData? savedAnalysisData;
  final List<SavedAnalysisData>? savedAnalysesDataByIndex;

  /// When true, hides the event info button in the app bar.
  /// Use this when navigating from library for position analysis where event info is not relevant.
  final bool hideEventInfo;
  final PlayerProfileDataSource playerProfileDataSource;
  final bool showGamebaseButton;

  /// When true, the gamebase overlay will be disabled by default on screen init.
  /// Use this for library routes where games are typically past move 10.
  final bool disableGamebaseOverlayByDefault;
  final bool showClock;

  /// When true, the board starts at the last move instead of the starting position.
  /// Used when the opening explorer hands its generated PGN to the board.
  final bool startAtLastMove;

  /// Presents the existing Save Analysis sheet once the initial board state is
  /// ready. The request is consumed once for this route.
  final bool showSaveAnalysisOnLoad;

  /// Optional initial position to show (FEN).
  final String? initialFen;

  /// Per game id, the move index each game opens on (-1 is the starting
  /// position). Discovery's Missed Chance opens on the position before the
  /// miss; games without an entry keep the default.
  final Map<String, int>? initialMoveIndexByGameId;

  /// When false, the route offers no way to take the PGN out: the app-bar
  /// save button is hidden and the 3-dots menu loses Copy PGN. The default
  /// of [allowGameCopy] and [allowGameSave], which split it.
  final bool allowGameExport;

  /// Whether the reader may copy a game's PGN (the 3-dots menu's Copy PGN).
  /// Defaults to [allowGameExport]. A collection's board passes the server's
  /// `canCopy` (Collection.canCopy).
  final bool allowGameCopy;

  /// Whether the reader may save a game: the app-bar save button (Save to
  /// Library, with its like badge) and Save on the post Watch opens; when
  /// passed, likes too ([allowGameLike]). Defaults to [allowGameExport]. A
  /// collection's board passes the server's `canSave` (Collection.canSave).
  final bool allowGameSave;

  /// Whether the board takes a like (double tap, like nudge, the Like under
  /// the notation, Like on the post Watch opens). Not a parameter: it is
  /// [allowGameSave] when a caller passes one, and otherwise on, as before
  /// the rules existed. A like was never tied to [allowGameExport], so a
  /// board that only turns that off (a broadcast story) keeps its likes.
  final bool allowGameLike;

  /// Reports a user-selected PageView game to the deferred navigation host.
  /// If background event expansion omits that game, the host keeps the
  /// immediate list instead of replacing it and jumping the visible page.
  final ValueChanged<String>? onVisibleGameChanged;

  /// The last visible mainline position, used by collection readers.
  final void Function(String gameId, int moveIndex)? onStudyPositionChanged;

  /// Set when Learn's "Show me" opened this board: the lesson it runs once
  /// the board is ready, in place of the unprompted swipe/pinch teachings.
  final BoardLearnRequest? learnDemo;

  const ChessBoardScreenNew({
    this.learnDemo,
    this.swipeCoachingVisit,
    required this.currentIndex,
    required this.games,
    required this.viewSource,
    this.savedAnalysisData,
    this.savedAnalysesDataByIndex,
    this.hideEventInfo = false,
    this.playerProfileDataSource = PlayerProfileDataSource.supabase,
    this.showGamebaseButton = false,
    this.disableGamebaseOverlayByDefault = false,
    this.showClock = true,
    this.startAtLastMove = false,
    this.showSaveAnalysisOnLoad = false,
    this.initialFen,
    this.initialMoveIndexByGameId,
    this.onVisibleGameChanged,
    this.onStudyPositionChanged,
    this.allowGameExport = true,
    bool? allowGameCopy,
    bool? allowGameSave,
    super.key,
  }) : allowGameCopy = allowGameCopy ?? allowGameExport,
       allowGameSave = allowGameSave ?? allowGameExport,
       allowGameLike = allowGameSave ?? true;

  @override
  ConsumerState<ChessBoardScreenNew> createState() => _ChessBoardScreenState();
}

/// Global flag to track when any dropdown/popup is open on the chess board screen.
/// Used to defer rebuilds that would close popups unexpectedly on tablets.
class _ChessBoardPopupState {
  static bool isAnyPopupOpen = false;

  /// Call when opening a popup (dropdown, menu, etc.)
  static void markOpen() {
    isAnyPopupOpen = true;
  }

  /// Call when closing a popup
  static void markClosed() {
    isAnyPopupOpen = false;
  }
}

/// Screen-level owner of the app-bar game-switcher panel (the "popdown").
///
/// The panel used to be an [OverlayEntry] owned by the *per-page* app bar, so
/// picking a game tore it down twice over: the select handler closed it, and
/// the PageView then disposed the app bar that owned the entry (a
/// `jumpToPage` beyond the ±1 window unmounts the old page outright). Both the
/// open state and the panel itself now live above the PageView, so selecting a
/// game can navigate and dismiss in one gesture: the panel fades out from
/// screen level instead of being ripped out with a disposed page.
class _GameSwitcherController extends ChangeNotifier {
  _GameSwitcherController({required TickerProvider vsync})
    : _animationController = AnimationController(vsync: vsync) {
    _animationController.addStatusListener(_onAnimationStatus);
  }

  /// The panel opening and closing, on springs: no bounce, so the panel
  /// never grows past its slot, and each lands exactly on its end value.
  static const _openMotion = CupertinoMotion.smooth(
    duration: Duration(milliseconds: 320),
    snapToEnd: true,
  );
  static const _closeMotion = CupertinoMotion.smooth(
    duration: Duration(milliseconds: 200),
    snapToEnd: true,
  );

  /// Minimum time the panel must stay open before an unforced dismiss is
  /// honoured. Tablets rebuild the app bar aggressively enough that a stray
  /// tap/rebuild right after opening used to close it instantly.
  static const _minOpenDuration = Duration(milliseconds: 500);

  final AnimationController _animationController;

  /// 0 shut, 1 open, driven by the springs; [AnimationStatus.reverse] while
  /// the panel closes.
  Animation<double> get animation => _animationController;

  bool _isOpen = false;
  bool get isOpen => _isOpen;

  /// The panel stays in the tree through the closing animation so it fades out
  /// instead of vanishing on the frame the user dismisses it.
  bool get isPanelMounted =>
      _isOpen || _animationController.status != AnimationStatus.dismissed;

  /// The coordinate space the panel is positioned in — the screen-level Stack
  /// that hosts it. Anchor rects are measured relative to this box rather than
  /// to the raw screen, so the panel lands under the chip no matter what
  /// padding or insets sit above the Stack.
  final GlobalKey panelSpaceKey = GlobalKey(
    debugLabel: 'gameSwitcherPanelSpace',
  );

  /// Rect of the app-bar chip that opened the panel, in [panelSpaceKey]'s
  /// coordinates. Captured once on open: every page's chip sits at the same
  /// place, so the panel holds its position while pages swap underneath it.
  Rect _anchor = Rect.zero;
  Rect get anchor => _anchor;

  DateTime? _openedAt;

  void _onAnimationStatus(AnimationStatus status) {
    // Drop the panel from the tree only once it has finished fading out.
    if (status == AnimationStatus.dismissed) notifyListeners();
  }

  bool _canDismiss() {
    if (!ResponsiveHelper.isTablet) return true;
    final openedAt = _openedAt;
    if (openedAt == null) return true;
    return DateTime.now().difference(openedAt) >= _minOpenDuration;
  }

  void open(Rect anchor) {
    if (_isOpen) return;
    HapticFeedback.selectionClick();
    _anchor = anchor;
    _isOpen = true;
    _openedAt = DateTime.now();
    _ChessBoardPopupState.markOpen();
    _animationController.animateWith(
      settlingSimulation(
        _openMotion,
        start: _animationController.value,
        end: 1,
      ),
    );
    notifyListeners();
  }

  void close({bool force = false}) {
    if (!_isOpen) return;
    if (!force && !_canDismiss()) return;
    _isOpen = false;
    _openedAt = null;
    _ChessBoardPopupState.markClosed();
    _animationController.animateBackWith(
      settlingSimulation(
        _closeMotion,
        start: _animationController.value,
        end: 0,
      ),
    );
    notifyListeners();
  }

  void toggle(Rect anchor) => _isOpen ? close(force: true) : open(anchor);

  @override
  void dispose() {
    if (_isOpen) _ChessBoardPopupState.markClosed();
    _animationController.removeStatusListener(_onAnimationStatus);
    _animationController.dispose();
    super.dispose();
  }
}

/// Hands the screen-level [_GameSwitcherController] down to the per-page app
/// bar chips without threading it through
/// [_GamePage]/[_LoadingScreen]/[_AppBar].
class _GameSwitcherScope extends InheritedWidget {
  const _GameSwitcherScope({required this.controller, required super.child});

  final _GameSwitcherController controller;

  static _GameSwitcherController? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<_GameSwitcherScope>()
        ?.controller;
  }

  @override
  bool updateShouldNotify(_GameSwitcherScope oldWidget) =>
      controller != oldWidget.controller;
}

/// The board's back handling.
///
/// Back first closes what is open inside the board, one layer per press: the
/// expanded video, the game switcher, a Game Analysis report. (Provider
/// fullscreen video refuses the pop with its own [PopScope].) While none of
/// them is open the route pops like any other page, so the iOS edge swipe and
/// Android predictive back leave the board, and a [BoardPageRoute] answers
/// that pop with the last viewed index, as the chevron does.
///
/// The Game Analysis sheet has no [PopScope] of its own on purpose: two
/// handlers would both fire and pop the board out from under the sheet.
class _BoardBackScope extends StatefulWidget {
  const _BoardBackScope({
    required this.switcher,
    required this.reviewTarget,
    required this.onBlockedBack,
    required this.child,
  });

  final _GameSwitcherController switcher;
  final ValueListenable<ChessBoardProviderParams?> reviewTarget;

  /// A back press arrived while the board refused to pop.
  final void Function(EventVideoSession? video) onBlockedBack;
  final Widget child;

  /// Whether the expanded video viewer is on screen.
  static bool videoExpanded(EventVideoSession? video) =>
      video != null && video.expanded && video.showVideo;

  @override
  State<_BoardBackScope> createState() => _BoardBackScopeState();
}

class _BoardBackScopeState extends State<_BoardBackScope> {
  Listenable? _blockers;
  EventVideoSession? _blockersVideo;

  /// One merged listenable per video session, so a board rebuild does not
  /// re-subscribe. The switcher and review target live as long as the board.
  Listenable _blockersFor(EventVideoSession? video) {
    if (_blockers == null || !identical(video, _blockersVideo)) {
      _blockersVideo = video;
      _blockers = Listenable.merge([
        widget.switcher,
        widget.reviewTarget,
        video,
      ]);
    }
    return _blockers!;
  }

  bool _ownsBack(EventVideoSession? video) =>
      widget.switcher.isOpen ||
      widget.reviewTarget.value != null ||
      _BoardBackScope.videoExpanded(video);

  @override
  Widget build(BuildContext context) {
    // Read without subscribing: the session lives as long as the video host.
    // The builder below hears its changes and rebuilds only the PopScope.
    final video = EventVideoScope.sessionOf(context);
    return ListenableBuilder(
      listenable: _blockersFor(video),
      builder: (context, child) => PopScope(
        canPop: !_ownsBack(video),
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) widget.onBlockedBack(video);
        },
        child: child!,
      ),
      child: widget.child,
    );
  }
}

class _ChessBoardScreenState extends ConsumerState<ChessBoardScreenNew>
    with WidgetsBindingObserver, TickerProviderStateMixin, RouteAware {
  late PageController _pageController;

  final _eventVideoHostKey = GlobalKey<EventVideoHostState>();
  final _gameListCache = BoardGameListCache();

  /// Owns the app-bar game-switcher panel. Screen-level (above the PageView)
  /// so switching games never unmounts the panel — see
  /// [_GameSwitcherController].
  late final _GameSwitcherController _gameSwitcher;

  /// Which board page (if any) currently has the Game Analysis sheet open.
  /// Screen-level for the same reason as the switcher: the sheet is a sibling
  /// of the PageView, so a swipe between games never drags it sideways.
  final ValueNotifier<ChessBoardProviderParams?> _gameReviewTarget =
      ValueNotifier<ChessBoardProviderParams?>(null);

  /// Measured height that stops the sheet's first snap step right under the
  /// board's bottom player row. Published by [GameReviewBoardAnchor].
  final ValueNotifier<double?> _gameReviewAnchor = ValueNotifier<double?>(null);
  final ValueNotifier<double?> _sharedBoardWidth = ValueNotifier<double?>(null);

  /// Last surface size seen by [didChangeMetrics], to tell a real rotation or
  /// resize apart from inset-only metric churn.
  Size? _lastMetricsSize;
  FlutterView? _metricsView;
  // REMOVED: bool analysisMode - was causing useless full rebuilds
  int? _lastViewedIndex;

  /// The route this board answers a result-less pop for (the iOS edge swipe,
  /// Android back): it returns [_lastViewedIndex], as the chevron does.
  BoardPageRoute? _resultRoute;

  /// The route this board is on, as [_BoardRouteProbe] last reported it.
  /// Read through the probe, never `ModalRoute.of(context)` here: that would
  /// subscribe the whole screen to the route's status, and every popup
  /// pushed over the board (a menu, a sheet, a dialog) would rebuild the
  /// page under it on open and again on close.
  ModalRoute<Object?>? _route;
  int _currentPageIndex = 0;
  final Set<String> _syncedLatestPositions = <String>{};
  bool _isRevertingPage = false;

  /// When true, [PageController.jumpToPage] fired [onPageChanged] from a
  /// programmatic expand remap (not a user swipe). [_handlePageChange] must
  /// no-op — that path writes [currentlyVisiblePageIndexProvider], which
  /// Riverpod forbids during [didUpdateWidget] / element update (black screen
  /// + StateNotifierListenerError). Index / provider sync is deferred via
  /// [_syncExpandedGameProvidersAfterFrame].
  bool _isProgrammaticPageJump = false;
  ProviderSubscription<AsyncValue<ChessBoardStateNew>>? _boardKeepAliveSub;
  ChessBoardProviderParams? _keepAliveParams;
  Timer? _pageSettleTimer;
  int _pageSettleGeneration = 0;
  ProviderSubscription<AsyncValue<ChessBoardStateNew>>? _audioSub;
  ChessBoardProviderParams? _audioParams;
  Timer? _classificationWarmUpTimer;
  ProviderSubscription<AsyncValue<ChessBoardStateNew>>? _pipSub;
  ChessBoardProviderParams? _pipParams;
  bool _didInitialBoardBootstrap = false;
  bool _didScheduleSaveAnalysisOnLoad = false;
  bool _isLifecycleBackgrounded = false;
  bool _isRouteCovered = false;
  bool _pipSessionMayNeedRecovery = false;
  int _pipRecoveryGeneration = 0;

  bool _checkingWalkthrough = false;
  bool _didShowWalkthrough = false;
  final _swipeLearningGesture = SwipeLearningGesture();
  // Reserve teaching until the board-open swipe/pinch decision has been made.
  bool _walkthroughCheckPending = true;
  bool _pinchTutorialCheckPending = false;
  bool _showTutorialOverlay = false;
  // REMOVED (Trello nl3WwXwQ): PiP/Live Activity teaching dialog discontinued.
  // bool _liveWidgetsIntroShown = false;
  late AnimationController _swipeController;
  late Animation<double> _swipeFadeAnimation;
  late Animation<double> _swipeScaleAnimation;
  late Animation<double> _swipeMoveAnimation;
  final GlobalKey<_SwipeTutorialOverlayState> _tutorialOverlayKey = GlobalKey();
  // Loading/data branches reparent the route's scope. Retain one teaching
  // host so that transition cannot count a second visit or reset engagement.
  final GlobalKey _featureTeachingHostKey = GlobalKey();
  late final LikeFlightAnchor _likeFlightAnchor;

  // Independent "Pinch to Resize" requests arrive via
  // [boardPinchTutorialRequestProvider] on board opens that are not swipe-lesson
  // visits. Hosted here (not in the board subtree). Swipe dismissal never
  // requests or suppresses this lesson.
  OverlayEntry? _pinchTutorialEntry;
  int _lastPinchTutorialRequest = 0;
  bool _showPinchTutorial = false;

  @override
  void initState() {
    super.initState();
    _likeFlightAnchor = LikeFlightAnchor();
    // Defensive: Ensure currentIndex is within bounds of games list
    final safeIndex = widget.currentIndex.clamp(0, widget.games.length - 1);
    _pageController = PageController(initialPage: safeIndex);
    _gameSwitcher = _GameSwitcherController(vsync: this);
    _currentPageIndex = safeIndex;
    _keepBoardProviderAlive(_currentPageIndex);

    // Note: We'll enable streaming in didChangeDependencies when ref is available
    WidgetsBinding.instance.addObserver(this);
    PipService.instance.addListener(_handlePipModeChanged);
    _setupSwipeAnimation();
    _lastPinchTutorialRequest = ref.read(boardPinchTutorialRequestProvider);

    // Store all games for score card context (used by player name tap → score card)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_isRouteCovered) {
        ref.read(chessboardViewFromProviderNew.notifier).state =
            widget.viewSource;
        ref.read(chessBoardAllGamesProvider.notifier).state = widget.games;
      }
    });
  }

  void _setupSwipeAnimation() {
    _swipeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2500),
    );

    // Fade In/Out: 0-10% In, 90-100% Out
    _swipeFadeAnimation = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0), weight: 10),
      TweenSequenceItem(tween: ConstantTween(1.0), weight: 80),
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0), weight: 10),
    ]).animate(_swipeController);

    // Scale (Press effect): 10-20% Scale Down, 80-90% Scale Up
    _swipeScaleAnimation = TweenSequence<double>([
      TweenSequenceItem(tween: ConstantTween(1.0), weight: 10),
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.8), weight: 10),
      TweenSequenceItem(tween: ConstantTween(0.8), weight: 60),
      TweenSequenceItem(tween: Tween(begin: 0.8, end: 1.0), weight: 10),
      TweenSequenceItem(tween: ConstantTween(1.0), weight: 10),
    ]).animate(_swipeController);

    // Move: Pause at start, Move Out, Pause, Move Back, Pause
    _swipeMoveAnimation = TweenSequence<double>([
      TweenSequenceItem(tween: ConstantTween(0.0), weight: 15),
      TweenSequenceItem(
        tween: Tween(
          begin: 0.0,
          end: 1.0,
        ).chain(CurveTween(curve: Curves.easeInOutCubic)),
        weight: 35,
      ),
      TweenSequenceItem(tween: ConstantTween(1.0), weight: 10),
      TweenSequenceItem(
        tween: Tween(
          begin: 1.0,
          end: 0.0,
        ).chain(CurveTween(curve: Curves.easeInOutCubic)),
        weight: 35,
      ),
      TweenSequenceItem(tween: ConstantTween(0.0), weight: 5),
    ]).animate(_swipeController);

    _swipeController.addListener(() {
      if (!_pageController.hasClients) return;

      final width = _pageController.position.viewportDimension;
      final totalItems = widget.games.length;

      // Logic must match _SwipeTutorialOverlay to stay in sync
      bool canGoNext = _currentPageIndex < totalItems - 1;
      double direction = canGoNext ? 1.0 : -1.0;

      // Sync with overlay's maxDrag (width * 0.5)
      double maxDrag = width * 0.5;

      // Positive delta = Scroll Right = Content moves Left (matching hand moving Left)
      double delta = _swipeMoveAnimation.value * maxDrag * direction;
      double baseOffset = _currentPageIndex * width;

      // Use jumpTo to follow animation frame-by-frame without physics interference
      _pageController.position.jumpTo(baseOffset + delta);
    });
  }

  Future<void> _checkAndShowWalkthrough(BuildContext context) async {
    if (_checkingWalkthrough || _didShowWalkthrough) return;
    final learn = widget.learnDemo;
    if (learn != null) {
      // Learn's "Show me" takes the place of the unprompted lessons.
      _didShowWalkthrough = true;
      _walkthroughCheckPending = false;
      if (!_learnDemoStarted) {
        _learnDemoStarted = true;
        unawaited(_runLearnDemo(learn));
      }
      return;
    }
    final visit = widget.swipeCoachingVisit;
    if (visit?.eligible != true || visit?.active != true) {
      // Not a swipe-lesson visit: board open hands off to the once-only pinch
      // lesson, which self-gates on its own preferences.
      if (_walkthroughCheckPending) _requestPinchTutorial();
      _walkthroughCheckPending = false;
      return;
    }
    // ready() consults the host, which honours this reservation. The claim
    // rechecks readiness after its storage read, so other teachings can't race.
    _walkthroughCheckPending = false;
    bool ready() =>
        mounted &&
        context.mounted &&
        _route?.isCurrent == true &&
        !_isRouteCovered &&
        !_isLifecycleBackgrounded &&
        !_showPinchTutorial &&
        !_gameSwitcher.isOpen &&
        BoardFeatureTeachingHost.allowsContextual(context) &&
        widget.games.map((g) => g.gameId).toSet().length > 1 &&
        _resolveGameForIndex(_currentPageIndex).gameId ==
            widget.swipeCoachingVisit?.gameId &&
        _canShowTeachingsForCurrentGame() &&
        ref
            .read(
              chessBoardScreenProviderNew(
                _createParams(
                  _resolveGameForIndex(_currentPageIndex),
                  _currentPageIndex,
                ),
              ),
            )
            .hasValue;
    _checkingWalkthrough = true;
    final show = await contextualSwipeCoaching.claim(
      widget.swipeCoachingVisit,
      ready: ready,
    );
    _checkingWalkthrough = false;
    if (show && ready()) {
      _didShowWalkthrough = true;
      // Trigger local overlay instead of ShowcaseView
      setState(() {
        _showTutorialOverlay = true;
      });
      unawaited(
        ref.read(boardFeatureTeachingTrackerProvider).recordOtherTeaching(),
      );

      // Play animation 1 time
      int count = 0;
      void statusListener(AnimationStatus status) {
        if (status == AnimationStatus.completed) {
          count++;
          if (count < 1) {
            _swipeController.forward(from: 0.0);
          } else {
            _swipeController.removeStatusListener(statusListener);
            // Stop animation but keep overlay until user dismisses
            // Reset page position so it stops wiggling
            if (_pageController.hasClients) {
              _pageController.jumpToPage(_currentPageIndex);
            }
          }
        }
      }

      _swipeController.addStatusListener(statusListener);
      _swipeController.forward();
    }
  }

  // REMOVED (Trello nl3WwXwQ): PiP/Live Activity teaching dialog discontinued.
  // /// One-time intro for the live-game widgets (PiP + Live Activity). Shown only
  // /// after all three board walkthroughs are done/opted-out, so the dialog never
  // /// stacks on top of a teaching overlay.
  // Future<void> _maybeShowLiveWidgetsIntro(BuildContext context) async {
  //   if (!mounted ||
  //       _liveWidgetsIntroShown ||
  //       _showTutorialOverlay ||
  //       _showLikeTutorial ||
  //       !_canShowTeachingsForCurrentGame()) {
  //     return;
  //   }
  //
  //   final prefs = ref.read(sharedPreferencesRepository);
  //   if (await prefs.getBool(kLiveWidgetsIntroSeenKey) ?? false) return;
  //
  //   final swipeSeen =
  //       (await prefs.getBool(_kWalkthroughDontShowKey) ?? false) ||
  //       (await prefs.getInt(_kWalkthroughShownDateKey)) != null;
  //   final switchSeen =
  //       (await prefs.getBool(kSwitchViewsWalkthroughDontShowKey) ?? false) ||
  //       (await prefs.getInt(kSwitchViewsWalkthroughShownDateKey)) != null;
  //   final likeSeen =
  //       (await prefs.getBool(kLikeWalkthroughDontShowKey) ?? false) ||
  //       (await prefs.getInt(kLikeWalkthroughShownDateKey)) != null;
  //   if (!(swipeSeen && switchSeen && likeSeen)) return;
  //
  //   if (!mounted ||
  //       _liveWidgetsIntroShown ||
  //       _showTutorialOverlay ||
  //       _showLikeTutorial ||
  //       !_canShowTeachingsForCurrentGame()) {
  //     return;
  //   }
  //
  //   _liveWidgetsIntroShown = true;
  //   await prefs.setBool(kLiveWidgetsIntroSeenKey, true);
  //   if (!mounted || !context.mounted) return;
  //   await showLiveWidgetsIntroDialog(
  //     context,
  //     onOpenSettings: () {
  //       if (!context.mounted) return;
  //       Navigator.of(context).push(
  //         SettingsPage.route(initiallyExpanded: SettingsSection.notification),
  //       );
  //     },
  //   );
  // }

  bool _learnDemoStarted = false;

  bool _learnDemoReady() {
    if (!mounted ||
        _route?.isCurrent != true ||
        _isRouteCovered ||
        _isLifecycleBackgrounded ||
        widget.games.isEmpty) {
      return false;
    }
    final game = _resolveGameForIndex(_currentPageIndex);
    return ref
        .read(
          chessBoardScreenProviderNew(_createParams(game, _currentPageIndex)),
        )
        .hasValue;
  }

  /// Learn's "Show me": waits for the visible game to load, then runs the
  /// requested lesson once and names the gesture. The reader asked for it,
  /// so none of the unprompted lessons' caps apply; it still buys those a
  /// quiet week, as any shown lesson does.
  Future<void> _runLearnDemo(BoardLearnRequest request) async {
    for (var i = 0; i < 60 && !_learnDemoReady(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 150));
      if (!mounted) return;
    }
    if (!_learnDemoReady()) return;
    // A beat on the settled board first, so the reader sees what moves.
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (!_learnDemoReady()) return;
    unawaited(
      ref.read(boardFeatureTeachingTrackerProvider).recordOtherTeaching(),
    );
    switch (request.demo) {
      case BoardLearnDemo.explorer:
        ref.read(boardLearnExplorerOrderProvider.notifier).state = (
          gameId: _resolveGameForIndex(_currentPageIndex).gameId,
          serial: DateTime.now().microsecondsSinceEpoch,
        );
      case BoardLearnDemo.swipeGames:
        if (widget.games.map((g) => g.gameId).toSet().length > 1 &&
            !_showTutorialOverlay) {
          setState(() => _showTutorialOverlay = true);
          void settle(AnimationStatus status) {
            if (status != AnimationStatus.completed) return;
            _swipeController.removeStatusListener(settle);
            // The hand rests; the board goes back to the game it left.
            if (_pageController.hasClients) {
              _pageController.jumpToPage(_currentPageIndex);
            }
          }

          _swipeController.addStatusListener(settle);
          unawaited(_swipeController.forward(from: 0));
        }
      case BoardLearnDemo.pinch:
        if (!_showPinchTutorial) {
          _showPinchTutorial = true;
          _insertPinchTutorialOverlay();
        }
      case BoardLearnDemo.like:
        // Never teach a double-tap the game in front of the reader ignores.
        if (_isLikeableGameSource(
          _resolveGameForIndex(_currentPageIndex).source,
        )) {
          _showLearnLikeLesson();
        }
      case BoardLearnDemo.hint:
        break;
    }
    final hint = request.hint;
    if (hint != null && mounted) showAppSnack(context, hint);
  }

  /// The like lesson on demand: the same dialog the board shows unprompted.
  void _showLearnLikeLesson() {
    final navigator = Navigator.of(context, rootNavigator: true);
    final tracker = ref.read(boardFeatureTeachingTrackerProvider);
    late final GlassDialogRoute<void> route;
    void close() {
      if (!route.isActive) return;
      if (route.isCurrent) {
        navigator.pop();
      } else {
        navigator.removeRoute(route);
      }
    }

    route = GlassDialogRoute<void>(
      context: context,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      builder: (_) => BoardFeatureTeachingDialog(
        feature: BoardTeachingFeature.like,
        onDismiss: close,
        onDontShowAgain: () {
          unawaited(tracker.disable(BoardTeachingFeature.like));
          close();
        },
      ),
    );
    unawaited(navigator.push(route));
  }

  void _onWalkthroughFinished() {
    setState(() {
      _showTutorialOverlay = false;
    });
    _swipeController.stop();
    _swipeController.reset();
    if (_pageController.hasClients) {
      _pageController.jumpToPage(_currentPageIndex);
    }
  }

  /// Signals the independent "Pinch to Resize" lesson to run. Bumping the
  /// counter triggers the listener in [build]; the handler re-checks its own
  /// prefs guard before showing, so this is safe to call on every board open.
  void _requestPinchTutorial() {
    if (!mounted || !_canShowTeachingsForCurrentGame()) return;
    _pinchTutorialCheckPending = true;
    ref.read(boardPinchTutorialRequestProvider.notifier).update((v) => v + 1);
  }

  Future<void> _suppressWalkthrough() async {
    await contextualSwipeCoaching.disable();
  }

  /// Independently requested "Pinch to Resize" teaching, self-gated on its
  /// own preferences. Contextual stream/resize coaching remains separate.
  Future<void> _maybeStartPinchTutorial() async {
    try {
      await _checkPinchTutorialPreferences();
    } finally {
      _pinchTutorialCheckPending = false;
    }
  }

  Future<void> _checkPinchTutorialPreferences() async {
    if (!mounted ||
        _showPinchTutorial ||
        _showTutorialOverlay ||
        !_canShowTeachingsForCurrentGame()) {
      return;
    }

    final prefs = ref.read(sharedPreferencesRepository);
    final dontShow = await prefs.getBool(kPinchWalkthroughDontShowKey) ?? false;
    if (dontShow || !mounted) return;

    // Show once: if it's ever been seen, don't show it again.
    final seen = await prefs.getBool(kPinchWalkthroughShownKey) ?? false;
    if (seen) return;
    if (!mounted) return;

    _showPinchTutorial = true;
    _insertPinchTutorialOverlay();
    unawaited(
      ref.read(boardFeatureTeachingTrackerProvider).recordOtherTeaching(),
    );

    await prefs.setBool(kPinchWalkthroughShownKey, true);
  }

  void _insertPinchTutorialOverlay() {
    _pinchTutorialEntry = OverlayEntry(
      builder: (_) => BoardPinchCoachmark(
        currentStep: 1,
        totalSteps: 1,
        onDismiss: _onPinchTutorialFinished,
        onDontShowAgain: () async {
          final prefs = ref.read(sharedPreferencesRepository);
          await prefs.setBool(kPinchWalkthroughDontShowKey, true);
          _onPinchTutorialFinished();
        },
      ),
    );
    Overlay.of(context, rootOverlay: true).insert(_pinchTutorialEntry!);
  }

  void _removePinchTutorialOverlay() {
    _pinchTutorialEntry?.remove();
    _pinchTutorialEntry = null;
  }

  void _onPinchTutorialFinished() {
    _removePinchTutorialOverlay();
    _showPinchTutorial = false;
  }

  bool _canShowTeachingsForCurrentGame() {
    if (widget.games.isEmpty) return false;

    final safeIndex = _currentPageIndex.clamp(0, widget.games.length - 1);
    final fallbackGame = _resolveGameForIndex(safeIndex);
    final params = _createParams(fallbackGame, safeIndex);
    final providerGame = ref
        .read(chessBoardScreenProviderNew(params))
        .valueOrNull
        ?.game;

    return shouldShowChessBoardTeachingsForGame(providerGame ?? fallbackGame);
  }

  Set<BoardTeachingFeature> _eligibleFeatureTeachings() {
    if (_isRouteCovered ||
        _isLifecycleBackgrounded ||
        _showTutorialOverlay ||
        _showPinchTutorial ||
        _gameSwitcher.isOpen ||
        _gameReviewTarget.value != null ||
        !_canShowTeachingsForCurrentGame()) {
      return {};
    }
    final index = _currentPageIndex.clamp(0, widget.games.length - 1);
    final game = _resolveGameForIndex(index);
    final params = _createParams(game, index);
    final state = ref.read(chessBoardScreenProviderNew(params)).valueOrNull;
    if (state == null ||
        state.isPlaying ||
        state.analysisState.allMoves.length < 6 ||
        state.analysisState.currentMoveIndex < 3 ||
        state.game.gameStatus == GameStatus.ongoing ||
        ref.read(likeNudgeOfferProvider(index)) != null) {
      return {};
    }

    final features = <BoardTeachingFeature>{
      if (!ref.read(boardExplorerPanelVisibleProvider))
        BoardTeachingFeature.notationSwipe,
    };
    final likes = ref.read(likedGamesProvider).valueOrNull;
    final saved = ref
        .read(chessBoardScreenProviderNew(params).notifier)
        .savedAnalysisData;
    final ownDatabase =
        state.game.source == GameSource.savedAnalysis &&
        saved?.analysisId != null &&
        (ref.read(likedGamesFolderProvider).valueOrNull?.id == null ||
            saved!.folderId !=
                ref.read(likedGamesFolderProvider).valueOrNull?.id);
    if (ref.read(currentUserProvider) != null &&
        likes != null &&
        likes.isEmpty &&
        !ownDatabase) {
      features.add(BoardTeachingFeature.like);
    }
    return features;
  }

  GamesTourModel _preferFresherGameSnapshot({
    required GamesTourModel navigationGame,
    required GamesTourModel providerGame,
  }) {
    final navigationLastMoveTime = navigationGame.lastMoveTime;
    final providerLastMoveTime = providerGame.lastMoveTime;

    if (navigationLastMoveTime != null && providerLastMoveTime != null) {
      if (navigationLastMoveTime.isAfter(providerLastMoveTime)) {
        return navigationGame;
      }
      if (providerLastMoveTime.isAfter(navigationLastMoveTime)) {
        return providerGame;
      }
    } else if (navigationLastMoveTime != null && providerLastMoveTime == null) {
      return navigationGame;
    } else if (providerLastMoveTime != null && navigationLastMoveTime == null) {
      return providerGame;
    }

    final navigationPgnLength = navigationGame.pgn?.length ?? 0;
    final providerPgnLength = providerGame.pgn?.length ?? 0;
    if (navigationPgnLength > providerPgnLength) {
      return navigationGame;
    }
    if (providerPgnLength > navigationPgnLength) {
      return providerGame;
    }

    final navigationFen = (navigationGame.fen ?? '').trim();
    final providerFen = (providerGame.fen ?? '').trim();
    if (navigationFen.isNotEmpty && providerFen.isEmpty) {
      return navigationGame;
    }
    if (providerFen.isNotEmpty && navigationFen.isEmpty) {
      return providerGame;
    }

    final navigationLastMove = (navigationGame.lastMove ?? '').trim();
    final providerLastMove = (providerGame.lastMove ?? '').trim();
    if (navigationLastMove.isNotEmpty && providerLastMove.isEmpty) {
      return navigationGame;
    }
    if (providerLastMove.isNotEmpty && navigationLastMove.isEmpty) {
      return providerGame;
    }

    // Prefer the navigation payload on ties because it may already contain the
    // card-level realtime snapshot that opened this board.
    return navigationGame;
  }

  GamesTourModel _resolveGameForIndex(int index) {
    if (widget.games.isEmpty) {
      throw StateError('No games available to resolve');
    }

    final safeIndex = index.clamp(0, widget.games.length - 1);
    final fallbackGame = widget.games[safeIndex];
    final view = widget.viewSource;

    final AsyncValue<GamesScreenModel>? gamesAsync;
    switch (view) {
      case ChessboardView.tour:
        gamesAsync = ref.read(gamesTourScreenProvider);
        break;
      case ChessboardView.countryman:
        gamesAsync = ref.read(countrymanGamesTourScreenProvider);
        break;
      default:
        // For 'forYou', 'favScorecard', 'playerProfile':
        // We use widget.games (fallbackGame) as the primary source or handle logic elsewhere.
        // Reading countrymanGamesTourScreenProvider here was a bug for non-countryman views.
        gamesAsync = null;
    }

    if (gamesAsync == null) {
      return fallbackGame;
    }

    final liveGames = gamesAsync.valueOrNull?.gamesTourModels;
    if (liveGames == null || liveGames.isEmpty) {
      return fallbackGame;
    }

    for (final game in liveGames) {
      if (game.gameId == fallbackGame.gameId) {
        return _preferFresherGameSnapshot(
          navigationGame: fallbackGame,
          providerGame: game,
        );
      }
    }

    return fallbackGame;
  }

  /// Returns saved analysis data only for the initial page (currentIndex)
  /// This ensures variations/comments and update linkage are restored correctly.
  SavedAnalysisData? _getSavedAnalysisDataForIndex(int index) {
    final allSavedAnalyses = widget.savedAnalysesDataByIndex;
    if (allSavedAnalyses != null &&
        index >= 0 &&
        index < allSavedAnalyses.length) {
      return allSavedAnalyses[index];
    }

    // Only apply saved analysis data to the initial page
    if (index == widget.currentIndex) {
      return widget.savedAnalysisData;
    }
    return null;
  }

  /// Creates ChessBoardProviderParams with optional saved analysis data
  ChessBoardProviderParams _createParams(GamesTourModel game, int index) {
    return ChessBoardProviderParams(
      game: game,
      index: index,
      savedAnalysisData: _getSavedAnalysisDataForIndex(index),
      startAtLastMove: widget.startAtLastMove,
      initialFen: widget.initialFen,
      initialMoveIndex: widget.initialMoveIndexByGameId?[game.gameId],
    );
  }

  void _maybeShowSaveAnalysisOnLoad({
    required int pageIndex,
    required ChessBoardStateNew state,
  }) {
    if (!widget.showSaveAnalysisOnLoad ||
        _didScheduleSaveAnalysisOnLoad ||
        pageIndex != _currentPageIndex ||
        state.isLoadingMoves ||
        state.analysisState.game == null) {
      return;
    }

    _didScheduleSaveAnalysisOnLoad = true;
    final params = _createParams(state.game, pageIndex);

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;

      final allowed = await requireFullAuthGuard(context);
      if (!allowed || !mounted) return;

      final boardState = ref.read(chessBoardScreenProviderNew(params));
      final latestState = boardState.valueOrNull;
      if (latestState == null || latestState.analysisState.game == null) return;

      await showSaveAnalysisSheet(
        context: context,
        state: latestState,
        params: params,
      );
    });
  }

  void _ensureLatestMoveSelected({
    required WidgetRef ref,
    required int pageIndex,
    required ChessBoardStateNew state,
  }) {
    if (pageIndex != _currentPageIndex) return;
    if (state.isLoadingMoves) return;

    final initialMove = widget.initialMoveIndexByGameId?[state.game.gameId];
    final studyMove = widget.onStudyPositionChanged == null ? null : initialMove;
    // When opened from the opening explorer's games sheet, every page's
    // provider already navigates to the move matching widget.initialFen.
    // Skipping the default-position override preserves that target position
    // when the user swipes between games.
    if (widget.initialFen != null || (initialMove != null && studyMove == null)) {
      _syncedLatestPositions.add(state.game.gameId);
      return;
    }

    final gameId = state.game.gameId;
    if (_syncedLatestPositions.contains(gameId)) {
      return;
    }

    final totalMoves = state.analysisState.allMoves.length;
    if (totalMoves == 0) {
      // Game has no moves yet (e.g. board editor with custom FEN).
      // Mark as synced so we don't interfere when the user later adds moves.
      _syncedLatestPositions.add(gameId);
      return;
    }

    // If saved analysis data exists for this page, skip correction entirely —
    // let the provider's _initializeAnalysisBoard handle position restore.
    final hasSavedAnalysis = _getSavedAnalysisDataForIndex(pageIndex) != null;
    if (hasSavedAnalysis) {
      _syncedLatestPositions.add(gameId);
      return;
    }

    // Determine target position:
    // - Live games: latest move
    // - startAtLastMove: latest move (regardless of game status)
    // - Finished games: starting position (-1)
    final isFinished = state.game.gameStatus.isFinished;
    final int targetMoveIndex;
    if (studyMove != null) {
      targetMoveIndex = studyMove.clamp(-1, totalMoves - 1);
    } else if (isFinished && !widget.startAtLastMove) {
      targetMoveIndex = -1;
    } else {
      targetMoveIndex = totalMoves - 1;
    }
    final currentIndex = state.analysisState.currentMoveIndex;

    // Check if we're already at the target position
    if (studyMove != null) {
      if (currentIndex == targetMoveIndex &&
          state.analysisState.movePointer.length <= 1) {
        _syncedLatestPositions.add(gameId);
        return;
      }
    } else if (targetMoveIndex == -1) {
      if (currentIndex == -1) {
        _syncedLatestPositions.add(gameId);
        return;
      }
    } else {
      if (currentIndex >= totalMoves - 1) {
        _syncedLatestPositions.add(gameId);
        return;
      }
    }

    final params = ChessBoardProviderParams(game: state.game, index: pageIndex);
    final targetGameId = gameId;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_currentPageIndex != pageIndex) {
        _syncedLatestPositions.remove(targetGameId);
        return;
      }
      final notifier = ref.read(chessBoardScreenProviderNew(params).notifier);
      notifier.goToMove(targetMoveIndex);
    });

    _syncedLatestPositions.add(gameId);
  }

  /// Keep the active board provider alive even before build starts watching it.
  /// This prevents the autoDispose notifier from being disposed while we kick off
  /// early work (parseMoves / initial eval) from initState/didChangeDependencies.
  void _keepBoardProviderAlive(int pageIndex) {
    if (widget.games.isEmpty) return;

    final params = _createParams(_resolveGameForIndex(pageIndex), pageIndex);

    if (_keepAliveParams == params) return;

    _boardKeepAliveSub?.close();
    _keepAliveParams = params;
    _boardKeepAliveSub = ref.listenManual<AsyncValue<ChessBoardStateNew>>(
      chessBoardScreenProviderNew(params),
      (_, __) {},
      fireImmediately: false,
      onError: (err, st) {
        debugPrint('Error keeping chess board provider alive: $err');
      },
    );
  }

  /// Claims the shared board notifier's page index for this route's PageView.
  ///
  /// [chessBoardScreenProviderNew] is keyed by **gameId alone**, so two routes
  /// showing the same game share one notifier — and with it one mutable `index`
  /// field. That happens in production: a live board → player row tap → score
  /// card → tapping that same live game pushes a second board whose list (the
  /// player's own games) holds it at a different position, while the first
  /// board is still mounted underneath keeping the notifier alive.
  ///
  /// Every engine gate compares that field against
  /// [currentlyVisiblePageIndexProvider] — `parseMoves`, `_evaluatePosition`
  /// and the engine-released listener — so a notifier still carrying the
  /// covered route's index skips every evaluation and the engine looks dead
  /// with no error. Only the visible board route may own the field: adopt it on
  /// mount, on user page change, and on reveal ([didPopNext]).
  void _adoptBoardIndexForPage(int pageIndex) {
    if (widget.games.isEmpty) return;
    try {
      final game = _resolveGameForIndex(pageIndex);
      ref
          .read(
            chessBoardScreenProviderNew(
              _createParams(game, pageIndex),
            ).notifier,
          )
          .syncPageIndex(pageIndex);
    } catch (e) {
      debugPrint('Error adopting board page index: $e');
    }
  }

  @override
  void didUpdateWidget(covariant ChessBoardScreenNew oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Background full-event expand (For You / tournament preview open path)
    // can replace the constructor games list after the first frame. Keep the
    // user on the same gameId and jump the page controller when its index moves
    // in the expanded Games-tab order. Provider identity is gameId-only, so we
    // sync the page index onto the existing notifier — never remount analysis.
    if (identical(oldWidget.games, widget.games) &&
        oldWidget.currentIndex == widget.currentIndex) {
      return;
    }

    final oldLen = oldWidget.games.length;
    final currentId = oldLen == 0
        ? null
        : oldWidget.games[_currentPageIndex.clamp(0, oldLen - 1)].gameId;

    if (widget.games.isEmpty) {
      return;
    }

    var desiredIndex = widget.currentIndex.clamp(0, widget.games.length - 1);
    if (currentId != null) {
      final byId = widget.games.indexWhere((g) => g.gameId == currentId);
      if (byId >= 0) {
        desiredIndex = byId;
      }
    }

    final indexChanged = desiredIndex != _currentPageIndex;
    final previousIndex = _currentPageIndex;
    if (indexChanged) {
      _currentPageIndex = desiredIndex;
      // Back navigation returns this index to the screen that opened the
      // board. Once expansion reorders the current game, keep that return
      // position in the same (new) index space as the PageView.
      if (_lastViewedIndex != null) {
        _lastViewedIndex = desiredIndex;
      }
      // Jump immediately so this rebuild's PageView ±1 window matches the
      // controller page — a post-frame jump would paint a blank frame first.
      // Suppress [_handlePageChange]: jumpToPage notifies onPageChanged
      // synchronously while BuildOwner is still updating elements; writing
      // currentlyVisiblePageIndexProvider there throws and blacks the frame.
      // (Also: when itemCount is still the pre-expand length, the jump can
      // clamp and report a different page than desiredIndex — without the
      // suppress that would clobber _currentPageIndex mid-expand.)
      if (_pageController.hasClients) {
        _jumpToPageProgrammatically(desiredIndex);
      }
    }

    GamesTourModel? nextGameForId;
    if (currentId != null) {
      final candidate = widget.games[desiredIndex];
      if (candidate.gameId == currentId) {
        nextGameForId = candidate;
        final params = _createParams(candidate, desiredIndex);
        final notifier = ref.read(chessBoardScreenProviderNew(params).notifier);
        // The notifier's index is shared state (identity is gameId-only), so it
        // belongs to whichever board route is visible — the same rule the
        // global writes below follow. An expand that lands while a score card
        // or a nested board of the same game covers us must not steal it;
        // [didPopNext] adopts the retained index when this route is revealed.
        if (indexChanged && !_isRouteCovered) {
          notifier.syncPageIndex(desiredIndex);
        }
      }
    }

    _syncExpandedGameProvidersAfterFrame(
      games: widget.games,
      indexChanged: indexChanged,
      desiredIndex: desiredIndex,
    );

    // Apply fresher navigation hydrate after this frame so parse/stream state
    // updates don't re-enter during the element update phase.
    if (nextGameForId != null) {
      final snapshot = nextGameForId;
      final oldSafe = oldLen == 0 ? 0 : previousIndex.clamp(0, oldLen - 1);
      final oldGame = oldLen == 0 ? null : oldWidget.games[oldSafe];
      final needsHydrateApply =
          oldGame == null ||
          oldGame.gameId != snapshot.gameId ||
          oldGame.pgn != snapshot.pgn ||
          oldGame.fen != snapshot.fen ||
          oldGame.lastMove != snapshot.lastMove ||
          oldGame.gameStatus != snapshot.gameStatus;
      if (needsHydrateApply) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final params = _createParams(snapshot, desiredIndex);
          ref
              .read(chessBoardScreenProviderNew(params).notifier)
              .applyNavigationGameSnapshot(snapshot);
        });
      }
    }
  }

  /// Publishes the expanded games list / visible page index to global providers
  /// **after** the current frame.
  ///
  /// DO NOT inline these writes back into [didUpdateWidget]. That method runs
  /// inside `BuildOwner.buildScope`'s element-update phase, where Riverpod
  /// asserts `_debugCanModifyProviders` and throws:
  ///
  ///   "Tried to modify a provider while the widget tree was building."
  ///
  /// It reproduces every time `_ExpandingChessBoardScreen` swaps its entry
  /// subset for the full-event list (For You / tournament preview open path).
  /// [initState] and [didChangeDependencies] already
  /// defer the same writes for the same reason — keep all three consistent.
  ///
  /// Also re-applies [PageController.jumpToPage] post-frame: the didUpdateWidget
  /// jump can clamp when `itemCount` is still the pre-expand length; after this
  /// frame the PageView has the expanded count so the controller can land on
  /// [desiredIndex].
  ///
  /// Guards: bail if the widget was disposed or a newer games list already
  /// landed (identity check). The internal controller correction still runs
  /// while this route is covered: an expansion can land behind a score card,
  /// and [didPopNext] must reveal a PageView aligned with the retained index.
  /// Global provider writes remain suppressed until that route is revealed.
  void _syncExpandedGameProvidersAfterFrame({
    required List<GamesTourModel> games,
    required bool indexChanged,
    required int desiredIndex,
  }) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !identical(widget.games, games)) {
        return;
      }

      if (indexChanged &&
          _currentPageIndex == desiredIndex &&
          _pageController.hasClients) {
        final controllerPage = _pageController.page?.round();
        if (controllerPage != desiredIndex) {
          _jumpToPageProgrammatically(desiredIndex);
        }
      }

      if (_isRouteCovered) return;

      ref.read(chessBoardAllGamesProvider.notifier).state = games;
      if (indexChanged && _currentPageIndex == desiredIndex) {
        ref.read(currentlyVisiblePageIndexProvider.notifier).state =
            desiredIndex;
        _keepBoardProviderAlive(desiredIndex);
      }
    });
  }

  /// Programmatic [PageController.jumpToPage] that must not run user swipe
  /// side effects in [_handlePageChange] (provider writes, eval cancel, etc.).
  void _jumpToPageProgrammatically(int page) {
    _isProgrammaticPageJump = true;
    try {
      _pageController.jumpToPage(page);
    } finally {
      // onPageChanged is synchronous for jumpToPage; clear even if it no-ops.
      _isProgrammaticPageJump = false;
    }
  }

  /// Hands a [BoardPageRoute] the last viewed index as its result for pops
  /// that carry none. Other routes keep their own result.
  void _bindResultRoute(ModalRoute<Object?> route) {
    final boardRoute = route is BoardPageRoute ? route : null;
    if (identical(boardRoute, _resultRoute)) return;
    _resultRoute?.unbindResult(this);
    _resultRoute = boardRoute?..bindResult(this, () => _lastViewedIndex);
  }

  /// A back press the board refused to pop on, because something inside it
  /// was open ([_BoardBackScope]). Closes one layer per press, innermost first.
  void _closeInnermostOnBack(EventVideoSession? video) {
    // Provider fullscreen (Android custom view) owns the first back.
    if (_eventVideoHostKey.currentState?.closeFullscreenIfOpen() == true) {
      return;
    }
    if (_BoardBackScope.videoExpanded(video)) {
      video!.setExpanded(false);
      return;
    }
    // Back dismisses the game switcher before it leaves the board: the panel
    // outlives game changes, so it owns the first back.
    if (_gameSwitcher.isOpen) {
      _gameSwitcher.close(force: true);
      return;
    }
    // An open Game Analysis report owns the next back, so the board is never
    // yanked out from under it.
    if (_gameReviewTarget.value != null) {
      _closeGameReviewSheet();
      return;
    }
    // Nothing is open any more: the press raced a close whose rebuild has not
    // reached the scope yet. Leave, as the chevron does.
    Navigator.of(context).pop(_lastViewedIndex);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The route is bound by [_onRoute], from [_BoardRouteProbe].
    // Baseline for the rotation/resize check in [didChangeMetrics].
    _metricsView = View.of(context);
    _lastMetricsSize = _metricsView!.physicalSize;
    if (_didInitialBoardBootstrap) return;
    _didInitialBoardBootstrap = true;

    // Set the initial visible page index - delayed to avoid modifying provider during build
    Future.microtask(() {
      if (mounted && !_isRouteCovered) {
        ref.read(currentlyVisiblePageIndexProvider.notifier).state =
            _currentPageIndex;
        // A board re-opened for a game that another mounted board still holds
        // (score card → same live game) reuses that gameId-keyed notifier with
        // the other route's index. Claim it before the first parse/eval below,
        // or every evaluation is gated off as "not the visible game".
        _adoptBoardIndexForPage(_currentPageIndex);

        // Disable gamebase overlay by default for library routes (games past move 10)
        if (widget.disableGamebaseOverlayByDefault) {
          ref.read(gamebaseOverlayEnabledProvider.notifier).setEnabled(false);
        }
        // Analysis mode is already enabled by default in the provider initialization
        // No need to toggle it here
        try {
          final initialGame = _resolveGameForIndex(_currentPageIndex);
          final params = _createParams(initialGame, _currentPageIndex);
          final notifier = ref.read(
            chessBoardScreenProviderNew(params).notifier,
          );
          unawaited(
            notifier.parseMoves().whenComplete(
              notifier.evaluateCurrentPosition,
            ),
          );
        } catch (e) {
          debugPrint('Error preparing initial game evaluation: $e');
        }
      }
    });
  }

  void _onPageChanged(int newIndex) {
    unawaited(_handlePageChange(newIndex));
  }

  void _ensureAudioListener(ChessBoardProviderParams params) {
    if (_audioParams == params && _audioSub?.closed == false) return;
    _audioParams = params;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _audioParams != params) return;
      _audioSub?.close();
      _audioSub = null;
      _audioSub = ref.listenManual<AsyncValue<ChessBoardStateNew>>(
        chessBoardScreenProviderNew(params),
        (prev, next) {
          _reportStudyPosition(next.valueOrNull);
          if (prev == null) return;
          _handleAudioProviderChange(prev, next);
        },
        onError: (e, st) {
          debugPrint("Error in chessBoardScreenProviderNew listener: $e");
        },
        fireImmediately: true,
      );
      if (FeatureFlags.boardClassificationSounds) {
        _warmUpClassificationSounds();
      }
    });
  }

  ({String gameId, int moveIndex})? _lastStudyPosition;

  void _reportStudyPosition(ChessBoardStateNew? state) {
    final report = widget.onStudyPositionChanged;
    if (report == null ||
        state == null ||
        state.isLoadingMoves ||
        state.isPvPreviewActive ||
        _route?.isCurrent != true ||
        widget.games.isEmpty ||
        _resolveGameForIndex(_currentPageIndex).gameId != state.game.gameId) {
      return;
    }
    if ((widget.initialMoveIndexByGameId?.containsKey(state.game.gameId) ?? false) &&
        !_syncedLatestPositions.contains(state.game.gameId)) {
      return;
    }
    final pointer = state.analysisState.movePointer;
    final moveIndex = state.isAnalysisMode
        ? (pointer.isEmpty ? -1 : pointer.first.toInt())
        : state.currentMoveIndex;
    final position = (gameId: state.game.gameId, moveIndex: moveIndex);
    if (position == _lastStudyPosition) return;
    _lastStudyPosition = position;
    report(position.gameId, position.moveIndex);
  }

  /// Loads the classified-move sounds before the first classified move needs
  /// one (otherwise that first sound waits on a decode). Deferred past the
  /// board's opening frames, skipped while Sound is off, idempotent across
  /// page changes.
  void _warmUpClassificationSounds() {
    _classificationWarmUpTimer?.cancel();
    _classificationWarmUpTimer = Timer(const Duration(milliseconds: 600), () {
      _classificationWarmUpTimer = null;
      if (!mounted) return;
      final soundEnabled =
          ref.read(boardSettingsProviderNew).valueOrNull?.soundEnabled == true;
      if (!soundEnabled) return;
      unawaited(ClassificationSfx.warmUp());
    });
  }

  void _handleAudioProviderChange(
    AsyncValue<ChessBoardStateNew>? prev,
    AsyncValue<ChessBoardStateNew> next,
  ) {
    final prevState = prev?.valueOrNull;
    final nextState = next.valueOrNull;
    final prevIndex = prevState == null
        ? -1
        : (prevState.isAnalysisMode
              ? prevState.analysisState.currentMoveIndex
              : prevState.currentMoveIndex);
    final currentIndex = nextState == null
        ? -1
        : (nextState.isAnalysisMode
              ? nextState.analysisState.currentMoveIndex
              : nextState.currentMoveIndex);

    if (prevIndex == currentIndex || nextState == null) {
      return;
    }

    // Only play audio if this chess board screen is currently active
    final route = _route;
    if (route == null || !route.isCurrent) {
      return;
    }

    final state = nextState;

    // Verify this update is for the currently viewed game
    if (widget.games.isEmpty) {
      return;
    }

    final providerGameIndex = _currentPageIndex.clamp(
      0,
      widget.games.length - 1,
    );
    final viewGameId = widget.games[providerGameIndex].gameId;
    if (state.game.gameId != viewGameId) {
      return;
    }

    // Make sure we're viewing the correct page in PageView
    final currentPage = _pageController.page ?? _currentPageIndex.toDouble();
    if ((currentPage - _currentPageIndex).abs() > 0.1) {
      return;
    }

    // Check if sound is enabled in user settings
    final boardSettings = ref.read(boardSettingsProviderNew).valueOrNull;
    if (boardSettings?.soundEnabled != true) {
      return;
    }

    final audioService = AudioPlayerService.instance;

    // Determine if we're going forward or backward
    final isMovingForward = currentIndex > prevIndex;

    // For backward navigation, play the sound of the move we just "undid"
    // For forward navigation, play the sound of the move we just made
    final moveIndexForSound = isMovingForward ? currentIndex : prevIndex;

    final movesSan = state.isAnalysisMode
        ? state.analysisState.moveSans
        : state.moveSans;

    if (moveIndexForSound >= 0 && moveIndexForSound < movesSan.length) {
      // With classified-move sounds on, a move landing forward announces its
      // classification (the board badges it and plays its landing animation
      // on the same ply); undoing a move keeps the ordinary sound of the move
      // it takes back. With them off, every move plays its ordinary sound.
      ClassificationSfx.playMove(
        san: movesSan[moveIndexForSound],
        moveClass: FeatureFlags.boardClassificationSounds && isMovingForward
            ? _landedMoveClass(state)
            : null,
      );
    } else if (currentIndex == -1 && prevIndex >= 0) {
      // Moving back to the starting position
      audioService.playSound(SfxType.move);
    } else if (currentIndex == movesSan.length && movesSan.isNotEmpty) {
      // End of game
      final lastMoveSan = movesSan.last;
      if (lastMoveSan.contains('#')) {
        audioService.playSound(SfxType.checkmate);
      } else if (state.game.gameStatus == GameStatus.draw) {
        audioService.playSound(SfxType.draw);
      } else {
        audioService.playSound(SfxType.move);
      }
    } else {
      audioService.playSound(SfxType.move);
    }
  }

  /// The classification the board badges on [state]'s displayed move, or null.
  ///
  /// Resolved exactly as the board badge is ([resolveBoardMoveBadge]), but with
  /// reads instead of watches: this runs inside the provider listener, before
  /// the board rebuilds. The two provider-held sources are only read when
  /// already alive (the board keeps them alive while it shows them), so a
  /// sound never spins up a report controller or a Lichess fetch.
  MoveClass? _landedMoveClass(ChessBoardStateNew state) {
    final params = _audioParams;
    if (params == null) return null;
    final analysis = state.analysisState;
    final visibility = boardAnnotationVisibility(
      viewSession: ref.read(analysisViewSessionProvider(state.game.gameId)),
      rawPgnMode:
          ref.read(boardSettingsProviderNew).valueOrNull?.rawPgnMode ?? true,
      analysisCleared: analysis.game?.analysisCleared ?? false,
    );
    return resolveBoardMoveBadge(
      analysisGame: analysis.game,
      movePointer: analysis.movePointer,
      isPvPreviewActive: state.isPvPreviewActive,
      userMoveNags: state.moveNags,
      showReportAnnotations: visibility.report,
      showSourceAnnotations: visibility.source,
      showLocalAnnotations: visibility.local,
      lichessAnnotationsFor: (game) {
        final provider = lichessMoveAnnotationsProvider(
          _lichessAnnotationsParamsFor(game),
        );
        if (!ref.exists(provider)) return const <int, LichessMoveAnnotation>{};
        return ref.read(provider).valueOrNull ??
            const <int, LichessMoveAnnotation>{};
      },
      reviewStateFor: () {
        final provider = mobileGameReviewProvider(params);
        return ref.exists(provider) ? ref.read(provider) : null;
      },
    ).moveClass;
  }

  // Guards so the PiP provider listener does NOT hit the native channel on every
  // board/eval provider emission (it re-emits on each engine depth tick). When
  // PiP is off we clear once; otherwise we sync only when the payload changes.
  bool _pipCleared = false;
  String? _lastPipSig;

  void _ensurePipListener(ChessBoardProviderParams params) {
    if (_pipParams == params) return;
    _pipParams = params;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _pipParams != params) return;
      _pipSub?.close();
      _pipSub = ref.listenManual<AsyncValue<ChessBoardStateNew>>(
        chessBoardScreenProviderNew(params),
        _handlePipProviderChange,
        fireImmediately: true,
        onError: (e, st) {
          debugPrint("Error in PiP chess board listener: $e");
        },
      );
    });
  }

  void _handlePipProviderChange(
    AsyncValue<ChessBoardStateNew>? prev,
    AsyncValue<ChessBoardStateNew> next,
  ) {
    if (_isRouteCovered) return;
    final state = next.valueOrNull;
    if (state == null) return;
    unawaited(_syncPipState(state));
  }

  void _handlePipModeChanged(bool isInPip) {
    if (isInPip) {
      _pipSessionMayNeedRecovery = true;
      return;
    }

    if (!mounted) return;
    if (_isRouteCovered) return;
    _scheduleAndroidPipBoardRecovery();
    // Force: leaving PiP tears down the native polling and re-arms the audio
    // session, and the payload signature is usually IDENTICAL to the one we sent
    // on the way in (the foreground signature ignores clock/eval churn, and a
    // short PiP session often ends with no new move). Without force this
    // short-circuits, no `setActiveGame` reaches native, and the next PiP attempt
    // finds a stale native side — which is why PiP would not start a second time.
    unawaited(_syncCurrentPipState(force: true));
  }

  void _scheduleAndroidPipBoardRecovery() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    _pipSessionMayNeedRecovery = false;
    final generation = ++_pipRecoveryGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_runAndroidPipBoardRecovery(generation));
    });
  }

  Future<void> _runAndroidPipBoardRecovery(int generation) async {
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || generation != _pipRecoveryGeneration) return;
    if (PipService.instance.isInPip) return;
    final route = _route;
    if (route?.isCurrent != true) return;
    if (widget.games.isEmpty) return;
    final safeIndex = _currentPageIndex.clamp(0, widget.games.length - 1);
    final game = _resolveGameForIndex(safeIndex);
    final key = _androidPipBoardRecoveryKey(game, safeIndex);
    final notifier = ref.read(
      _androidPipBoardRecoveryEpochProvider(key).notifier,
    );
    notifier.state = notifier.state + 1;
  }

  Future<void> _syncCurrentPipState({bool force = false}) async {
    if (!mounted || widget.games.isEmpty) return;
    if (_isRouteCovered) return;
    final safeIndex = _currentPageIndex.clamp(0, widget.games.length - 1);
    final game = _resolveGameForIndex(safeIndex);
    final params = _createParams(game, safeIndex);
    final state = ref.read(chessBoardScreenProviderNew(params)).valueOrNull;
    if (state == null) {
      await _syncPipGameSnapshot(game);
      return;
    }
    await _syncPipState(state, force: force);
  }

  Future<void> _syncPipState(
    ChessBoardStateNew state, {
    bool force = false,
  }) async {
    if (_isRouteCovered) return;
    if (!_isPipEligible(state.game)) {
      // PiP off / ineligible: clear the native side ONCE, then no-op on every
      // subsequent provider tick. Previously this fired a native clearActiveGame
      // MethodChannel on each emission (incl. eval-depth ticks), contending with
      // the engine on the main isolate and delaying eval bars.
      if (!_pipCleared) {
        _pipCleared = true;
        _lastPipSig = null;
        await PipService.instance.clearActiveGame();
      }
      return;
    }
    _pipCleared = false;
    final payload = _buildPipPayload(state.game, state: state);
    // Skip the native round-trip when nothing important changed. In foreground
    // we intentionally ignore eval/clock churn because the provider re-emits
    // constantly while the engine deepens; the full payload is still sent on
    // position/game/settings changes and immediately before entering PiP.
    final isInPip = PipService.instance.isInPip;
    final sig = _pipPayloadSignature(payload, isInPip: isInPip);
    // `force` is used on the way into PiP: the foreground signature deliberately
    // ignores clock/eval churn, so without it the native side would hand PiP a
    // clock+eval snapshot from whenever a *whitelisted* field last changed and
    // then visibly snap to the truth on the first background poll.
    if (!force && sig == _lastPipSig) return;
    _lastPipSig = sig;
    if (isInPip) {
      await PipService.instance.updatePosition(payload);
    } else {
      await PipService.instance.setActiveGame(payload);
    }
  }

  String _pipPayloadSignature(
    Map<String, dynamic> payload, {
    required bool isInPip,
  }) {
    if (isInPip) return payload.toString();

    return <Object?>[
      payload['eligible'],
      payload['followLive'],
      payload['gameId'],
      payload['isBoardFlipped'],
      // The shared clock model can advance a move before the board's own state
      // does, so this flips independently of `fen` — it has to be its own trigger
      // or the native side keeps ticking the previous player's clock.
      payload['clockTurnIsWhite'],
      payload['fen'],
      payload['lastMoveUci'],
      payload['lastMove'],
      payload['lastMoveSan'],
      payload['soundEnabled'],
      payload['status'],
      payload['whiteName'],
      payload['blackName'],
      payload['whiteTitle'],
      payload['blackTitle'],
      payload['whiteFed'],
      payload['blackFed'],
      payload['eventName'],
      payload['roundName'],
      payload['boardThemeIndex'],
      payload['pieceStyleIndex'],
    ].toString();
  }

  Future<void> _syncPipGameSnapshot(GamesTourModel game) async {
    if (_isRouteCovered) return;
    if (!_isPipEligible(game)) {
      await PipService.instance.clearActiveGame();
      return;
    }
    final payload = _buildPipPayload(game);
    await PipService.instance.setActiveGame(payload);
  }

  bool _isPipEligible(GamesTourModel game) {
    // PiP is free for everyone; eligibility depends only on the chosen mode.
    final mode =
        ref.read(boardSettingsProviderNew).valueOrNull?.pipMode ?? PipMode.off;
    switch (mode) {
      case PipMode.off:
        return false;
      case PipMode.live:
        return GameFilterHelper.isLiveNow(game);
    }
  }

  Map<String, dynamic> _buildPipPayload(
    GamesTourModel game, {
    ChessBoardStateNew? state,
  }) {
    final analysisState = state?.analysisState;
    final fen =
        analysisState?.position.fen ?? state?.position?.fen ?? game.fen ?? '';
    final lastMoveUci =
        analysisState?.lastMove?.uci ??
        state?.lastMove?.uci ??
        game.lastMove ??
        '';
    final moveSans =
        analysisState?.moveSans ?? state?.moveSans ?? const <String>[];
    final lastMoveSan = moveSans.isNotEmpty ? moveSans.last : '';
    final boardSettings = ref.read(boardSettingsProviderNew).valueOrNull;
    final evaluation = state?.evaluation;
    // Whether the viewed position is the live mainline tail. When the user has
    // navigated back to an earlier move (or into an analysis side-variation),
    // freeze PiP on that position instead of following new live moves. No state
    // (game snapshot) means we are showing the latest.
    //
    // NOTE: do NOT use analysisState.isAtEnd here — the navigator only loads the
    // move path up to the current position, so isAtEnd is always true regardless
    // of where the user scrolled. `isAtLiveTail` is the reliable signal (set in
    // _syncAnalysisFromNavigator from the navigator's mainline-tail check).
    final followLive = state?.isAtLiveTail ?? true;
    final clockGame = _pipClockGame(game);
    final eventName = game.tourSlug != null && game.tourSlug!.isNotEmpty
        ? StringUtils.slugToTitle(game.tourSlug!)
        : null;
    final roundName = game.roundSlug != null && game.roundSlug!.isNotEmpty
        ? StringUtils.formatRoundLabel(game.roundSlug!)
        : null;

    return <String, dynamic>{
      'eligible': true,
      'followLive': followLive,
      'gameId': game.gameId,
      // PiP renders the board itself, so it needs the same orientation the user
      // is looking at — otherwise flipping in-app makes the floating board
      // appear to jump to the mirrored position.
      'isBoardFlipped':
          state?.isBoardFlipped ?? ref.read(activeBoardFlippedProvider),
      'fen': fen,
      'lastMoveUci': lastMoveUci,
      'lastMove': game.lastMove ?? '',
      'lastMoveSan': lastMoveSan,
      'soundEnabled': boardSettings?.soundEnabled == true,
      'status': game.gameStatus.name,
      if (clockGame.lastMoveTime != null)
        'lastMoveTime': clockGame.lastMoveTime!.toUtc().toIso8601String(),
      // Which side's clock is ticking, taken from the same model the clocks come
      // from. Native would otherwise derive it from the payload FEN, which is the
      // *board's* position — and the board can legitimately sit a move behind the
      // clock model, which would tick the wrong player's clock in PiP.
      if (clockGame.activePlayer != null)
        'clockTurnIsWhite': clockGame.activePlayer == Side.white,
      if (evaluation != null) 'evalCp': (evaluation * 100).round(),
      if (state?.mate != null) 'mate': state!.mate,
      'whiteName': game.whitePlayer.name,
      'blackName': game.blackPlayer.name,
      'whiteTitle': game.whitePlayer.title,
      'blackTitle': game.blackPlayer.title,
      'whiteRating': game.whitePlayer.rating,
      'blackRating': game.blackPlayer.rating,
      'whiteFed': game.whitePlayer.countryCode.isNotEmpty
          ? game.whitePlayer.countryCode
          : game.whitePlayer.federation,
      'blackFed': game.blackPlayer.countryCode.isNotEmpty
          ? game.blackPlayer.countryCode
          : game.blackPlayer.federation,
      if (clockGame.whiteClockSeconds != null)
        'whiteClockSeconds': clockGame.whiteClockSeconds,
      if (clockGame.blackClockSeconds != null)
        'blackClockSeconds': clockGame.blackClockSeconds,
      'whiteClock': _formatPipClock(
        clockGame.whiteClockSeconds,
        clockGame.whiteClockCentiseconds,
        clockGame.whiteTimeDisplay,
      ),
      'blackClock': _formatPipClock(
        clockGame.blackClockSeconds,
        clockGame.blackClockCentiseconds,
        clockGame.blackTimeDisplay,
      ),
      if (eventName != null) 'eventName': eventName,
      if (roundName != null) 'roundName': roundName,
      'boardThemeIndex': boardSettings?.boardThemeIndex ?? 9,
      'pieceStyleIndex': boardSettings?.pieceStyleIndex ?? 0,
    };
  }

  /// The game model the PiP clocks must be built from.
  ///
  /// The on-screen clock does NOT render from `state.game` — it renders from
  /// `baseGameProvider(gameId)` (via `watchLiveGameClock`), which is fed by this
  /// screen's game stream AND by the still-mounted list cards' batched realtime
  /// stream. `state.game` only ever sees the first of those, so it can trail by a
  /// move. Handing PiP that trailing model gave it a stale clock base *and* a
  /// stale `lastMoveTime` anchor, so PiP over-counted elapsed time and opened
  /// showing less time than the board did — then snapped up when the native poll
  /// (which fires immediately on PiP start) replaced it with the truth. That snap
  /// is the "clocks changed the moment I entered PiP" bug.
  ///
  /// Only prefer the shared model when it is genuinely fresher, so a stale or
  /// half-populated entry can never drag the clocks backwards.
  GamesTourModel _pipClockGame(GamesTourModel game) {
    final shared = ref.read(baseGameProvider(game.gameId));
    if (shared == null) return game;
    final sharedTime = shared.lastMoveTime;
    final gameTime = game.lastMoveTime;
    if (sharedTime == null) return game;
    if (gameTime == null) return shared;
    return sharedTime.isBefore(gameTime) ? game : shared;
  }

  String _formatPipClock(int? seconds, int centiseconds, String fallback) {
    final totalSeconds =
        seconds ?? (centiseconds > 0 ? centiseconds ~/ 100 : null);
    if (totalSeconds == null) return fallback;
    final clamped = math.max(0, totalSeconds);
    final hours = clamped ~/ 3600;
    final minutes = (clamped % 3600) ~/ 60;
    final secs = clamped % 60;
    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }

  /// Closes the Game Analysis sheet (if open) and hands board evaluation back
  /// to the page that owned it.
  void _closeGameReviewSheet() {
    final params = _gameReviewTarget.value;
    if (params == null) return;
    _gameReviewTarget.value = null;
    try {
      unawaited(
        ref
            .read(chessBoardScreenProviderNew(params).notifier)
            .setGameReviewVisible(false),
      );
    } catch (e) {
      debugPrint('Game review visibility reset skipped: $e');
    }
  }

  /// [deliberate] marks a page change the user actually asked for — today only
  /// a game picked from the switcher. The guards below exist to ignore
  /// *incidental* `onPageChanged` notifications (an expand remap mid-build, the
  /// tutorial's demo swipe); dropping an explicit selection through them leaves
  /// the PageView parked on a page the build window never catches up to, which
  /// is what the user sees as the board going dark.
  Future<void> _handlePageChange(
    int newIndex, {
    bool deliberate = false,
  }) async {
    // Expand remap / other programmatic jumps: index + provider sync is owned
    // by didUpdateWidget + _syncExpandedGameProvidersAfterFrame. Must not write
    // providers (or clobber _currentPageIndex) while the tree is building.
    // A deliberate pick always arrives from a tap handler, never mid-build.
    if (_isProgrammaticPageJump && !deliberate) {
      return;
    }

    if (_isRevertingPage && !deliberate) {
      _isRevertingPage = false;
      return;
    }

    // Ignore page changes during tutorial swipe animation
    // The animation moves the page position but shouldn't change the current index
    if (_showTutorialOverlay && !deliberate) return;

    if (_currentPageIndex == newIndex) return;

    final previousIndex = _currentPageIndex;

    _lastViewedIndex = newIndex;
    // A report belongs to one game. Swiping to another closes it here, where
    // the outgoing page's notifier is still reachable, so its board eval is
    // released the same way an explicit close would.
    _closeGameReviewSheet();

    // Update current page index immediately
    setState(() {
      _currentPageIndex = newIndex;
    });
    widget.onVisibleGameChanged?.call(_resolveGameForIndex(newIndex).gameId);
    _keepBoardProviderAlive(newIndex);
    unawaited(_syncPipGameSnapshot(_resolveGameForIndex(newIndex)));

    // CRITICAL: Update the global provider to track which page is visible
    // This prevents off-screen games from playing audio
    // (User swipe only — programmatic jumps are gated above.)
    if (!_isRouteCovered) {
      ref.read(currentlyVisiblePageIndexProvider.notifier).state = newIndex;
      // Swiping onto a game another mounted board also holds must move that
      // shared notifier's index with the PageView, not leave it on the other
      // route's page.
      _adoptBoardIndexForPage(newIndex);
    }

    // Cancel active evaluations on the board that just went off-screen
    try {
      final prevGame = _resolveGameForIndex(previousIndex);
      final prevParams = _createParams(prevGame, previousIndex);
      final prevNotifier = ref.read(
        chessBoardScreenProviderNew(prevParams).notifier,
      );
      unawaited(prevNotifier.onBecameInvisible());
      ref.read(mobileGameReviewProvider(prevParams).notifier).setActive(false);
    } catch (e) {
      debugPrint('Error cancelling previous game evaluation: $e');
    }

    // OPTIMIZED: Don't read provider state during page changes - just manage the chess board providers
    // This prevents unnecessary provider lookups that could trigger rebuilds

    // Only pause if the previous provider should still be alive (within ±1 range)
    if ((newIndex - previousIndex).abs() <= 1) {
      try {
        final prevGame = _resolveGameForIndex(previousIndex);
        ref
            .read(
              chessBoardScreenProviderNew(
                _createParams(prevGame, previousIndex),
              ).notifier,
            )
            .pauseGame();
      } catch (e) {
        // Provider was disposed, which is fine
      }
    }

    _pageSettleTimer?.cancel();
    final settleGeneration = ++_pageSettleGeneration;
    // PERF: Increased from 220ms to 350ms to reduce jank during rapid swiping
    // This gives more time for the user to settle on a page before triggering
    // expensive evaluation and parsing operations
    _pageSettleTimer = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      if (_pageSettleGeneration != settleGeneration) return;
      if (_currentPageIndex != newIndex) return;
      try {
        final newGame = _resolveGameForIndex(newIndex);
        final params = _createParams(newGame, newIndex);
        final notifier = ref.read(chessBoardScreenProviderNew(params).notifier);
        unawaited(
          notifier.parseMoves().whenComplete(notifier.evaluateCurrentPosition),
        );
      } catch (e) {
        debugPrint('Error parsing moves for new index: $e');
      }
    });
  }

  void _handleLifecycleResume() {
    if (!mounted || widget.games.isEmpty) return;
    if (_pipSessionMayNeedRecovery && !PipService.instance.isInPip) {
      _scheduleAndroidPipBoardRecovery();
    }
    ref.invalidate(gameUpdatesStreamProvider);
    ref.invalidate(liveGameUpdateStreamProvider);
    ref.invalidate(gameUpdatesBatchStreamProvider);
    final safeIndex = _currentPageIndex.clamp(0, widget.games.length - 1);
    final currentGame = _resolveGameForIndex(safeIndex);
    final params = _createParams(currentGame, safeIndex);
    _ensureAudioListener(params);
    final review = ref.read(mobileGameReviewProvider(params).notifier);
    review.setActive(true);
    // Soft-continue or hard-restart an in-flight / interrupted whole-game report.
    unawaited(review.onAppResumed());
    final boardSettings = ref.read(boardSettingsProviderNew).valueOrNull;
    if (boardSettings?.soundEnabled == true) {
      unawaited(AudioPlayerService.instance.prepareForForegroundPlayback());
    }
    try {
      final notifier = ref.read(chessBoardScreenProviderNew(params).notifier);
      unawaited(notifier.onBecameVisible(force: true));
    } catch (e) {
      debugPrint('Error refreshing Stockfish on resume: $e');
    }

    // Force for the same reason as the PiP-exit path: coming back from background
    // (with or without PiP) must re-arm the native side, and the signature is
    // frequently unchanged so a non-forced sync would send nothing at all.
    unawaited(
      _syncPipState(
        ref.read(chessBoardScreenProviderNew(params)).valueOrNull ??
            ChessBoardStateNew(game: currentGame),
        force: true,
      ),
    );
  }

  void _handleLifecyclePaused({
    bool preserveVisibleGameReview = false,
    bool deactivateGameReview = true,
    bool noteGameReviewBackgrounded = false,
  }) {
    if (!mounted || widget.games.isEmpty) return;
    final safeIndex = _currentPageIndex.clamp(0, widget.games.length - 1);
    final currentGame = _resolveGameForIndex(safeIndex);
    final params = _createParams(currentGame, safeIndex);
    try {
      final notifier = ref.read(chessBoardScreenProviderNew(params).notifier);
      final review = ref.read(mobileGameReviewProvider(params).notifier);
      // App background must NOT cancel a running whole-game report — Stockfish
      // already returns cancelled/empty while suspended; recoverAfterForeground
      // soft-continues or restarts from scratch. setActive(false) is reserved
      // for swipe-away / game leave and for RouteAware covers that are not the
      // review sheet. A modal bottom sheet also triggers RouteAware.didPushNext();
      // the Game Review sheet has already suspended this page's live-position
      // analysis, so keep the whole-game report active while that specific
      // route covers the board.
      if (noteGameReviewBackgrounded) {
        review.onAppBackgrounded();
      }
      if (deactivateGameReview &&
          (!preserveVisibleGameReview || !notifier.isGameReviewVisible)) {
        review.setActive(false);
      }
      unawaited(notifier.onBecameInvisible());
    } catch (e) {
      debugPrint('Error pausing Stockfish on lifecycle change: $e');
    }
  }

  Future<void> _enterPipForCurrentGameIfEligible() async {
    if (!mounted || _isRouteCovered || widget.games.isEmpty) return;
    final safeIndex = _currentPageIndex.clamp(0, widget.games.length - 1);
    final currentGame = _resolveGameForIndex(safeIndex);
    final params = _createParams(currentGame, safeIndex);
    final state = ref.read(chessBoardScreenProviderNew(params)).valueOrNull;
    if (state != null) {
      // Force: PiP is about to take over rendering, so it needs the live clock,
      // eval and orientation as they are right now, not the last signature hit.
      await _syncPipState(state, force: true);
    } else {
      await _syncPipGameSnapshot(currentGame);
    }
    if (_isPipEligible(state?.game ?? currentGame)) {
      final entered = await PipService.instance.enterIfEligible();
      if (entered) {
        _pipSessionMayNeedRecovery = true;
      }
    }
  }

  /// Whether the route directly over the board only hangs over it for a
  /// moment (see [_isTransientCover]): the board is still on screen and
  /// live, so it was not paused, and has nothing to resume when it closes.
  bool _coverIsTransient = false;

  /// The route now on top of the board's navigator.
  Route<dynamic>? _topRoute() {
    Route<dynamic>? top;
    // A predicate that holds for the top route pops nothing: this only reads
    // which route that is.
    _route?.navigator?.popUntil((route) {
      top = route;
      return true;
    });
    return top;
  }

  @override
  void didPushNext() {
    _isRouteCovered = true;
    if (_showTutorialOverlay) _onWalkthroughFinished();
    // A menu, a popover or the move actions hang over the board for a
    // moment: the board stays on screen and live under it. Pausing the
    // engine and the PiP feed here, and resuming both when it closes,
    // re-ran the position's evaluation and rebuilt the whole page (its
    // notation, board and bottom bar: ~200 widgets) for every menu.
    _coverIsTransient = _isTransientCover(_topRoute());
    if (_coverIsTransient) {
      super.didPushNext();
      return;
    }
    // Another route pushed on top (e.g. Player Profile, Explorer).
    // Pause Stockfish so it doesn't compete with the foreground screen.
    _handleLifecyclePaused(preserveVisibleGameReview: true);
    // Stop the native iOS PiP priming loop behind every route pushed above this
    // board. Provider emissions are gated while covered, and didPopNext
    // re-primes from the latest state through the normal resume path.
    _lastPipSig = null;
    _pipCleared = true;
    unawaited(PipService.instance.clearActiveGame());
    super.didPushNext();
  }

  @override
  void didPopNext() {
    // Route on top was popped — board is visible again.
    _isRouteCovered = false;
    if (_coverIsTransient) {
      // It never paused the board: nothing to restore or resume.
      _coverIsTransient = false;
      super.didPopNext();
      return;
    }
    // Nested score cards and boards update the legacy global source. Restore
    // this route's immutable contract before its player rows become tappable
    // again, so returning cannot silently inherit the nested route's context.
    ref.read(chessboardViewFromProviderNew.notifier).state = widget.viewSource;
    ref.read(chessBoardAllGamesProvider.notifier).state = widget.games;
    ref.read(currentlyVisiblePageIndexProvider.notifier).state =
        _currentPageIndex;
    // The nested route may have shared this game's notifier and moved its page
    // index to its own list position. Take it back now that this PageView is
    // the visible one, otherwise this board's engine stays gated off.
    _adoptBoardIndexForPage(_currentPageIndex);
    _scheduleLifecycleResume();
    super.didPopNext();
  }

  void _scheduleLifecycleResume() {
    ForegroundTaskScheduler.schedule(
      key: 'chessboard_resume_$hashCode',
      task: () {
        if (!mounted) return;
        final route = _route;
        if (route?.isCurrent != true) return;
        _handleLifecycleResume();
      },
    );
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    if (!mounted) return;
    // The switcher's anchor is measured once, when the chip is tapped. A
    // rotation or window resize moves the app bar out from under it, so
    // dismiss rather than leave the panel hanging at a stale offset. Compare
    // the actual surface size: inset-only churn (system bars, a keyboard
    // somewhere behind) also lands here and must NOT dismiss the panel.
    // Metrics can arrive while the element is deactivated but still mounted.
    final size = _metricsView?.physicalSize;
    if (size == null) return;
    final previous = _lastMetricsSize;
    _lastMetricsSize = size;
    if (previous == null || previous == size) return;
    if (_gameSwitcher.isOpen) _gameSwitcher.close(force: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (!mounted) return;
    if (state == AppLifecycleState.resumed) {
      final wasBackgrounded = _isLifecycleBackgrounded;
      _isLifecycleBackgrounded = false;
      if (wasBackgrounded) {
        _scheduleLifecycleResume();
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      ForegroundTaskScheduler.cancel('chessboard_resume_$hashCode');
      if (_isLifecycleBackgrounded) return;
      _isLifecycleBackgrounded = true;
      if (!_isRouteCovered) {
        unawaited(_enterPipForCurrentGameIfEligible());
      }
      // Pause board Stockfish, but leave in-flight Game Analysis generation
      // intact (no cancelled/"stopped" UI). Mark for soft-continue / hard
      // restart on resume.
      _handleLifecyclePaused(
        deactivateGameReview: false,
        noteGameReviewBackgrounded: true,
      );
    } else {
      // inactive/hidden are transient focus or visibility states. Flutter also
      // synthesizes hidden before paused on mobile, so doing background work here
      // duplicates the real paused path.
      ForegroundTaskScheduler.cancel('chessboard_resume_$hashCode');
    }
  }

  @override
  void dispose() {
    routeObserver.unsubscribe(this);
    _resultRoute?.unbindResult(this);
    WidgetsBinding.instance.removeObserver(this);
    PipService.instance.removeListener(_handlePipModeChanged);
    ForegroundTaskScheduler.cancel('chessboard_resume_$hashCode');
    _pipRecoveryGeneration++;
    _boardKeepAliveSub?.close();
    _audioSub?.close();
    _classificationWarmUpTimer?.cancel();
    _pipSub?.close();
    unawaited(PipService.instance.clearActiveGame());
    _pageSettleTimer?.cancel();
    _removePinchTutorialOverlay();
    _swipeController.dispose();
    _pageController.dispose();
    _gameSwitcher.dispose();
    _gameReviewTarget.dispose();
    _gameReviewAnchor.dispose();
    _sharedBoardWidth.dispose();
    _likeFlightAnchor.dispose();
    super.dispose();
  }

  void _navigateToGame(int gameIndex) {
    _swipeLearningGesture.reset();
    debugPrint(
      '🎯 _navigateToGame called with gameIndex: $gameIndex, current: $_currentPageIndex',
    );
    if (gameIndex == _currentPageIndex) {
      debugPrint('🎯 Same page, returning early');
      return;
    }

    // Validate gameIndex is within bounds
    if (gameIndex < 0 || gameIndex >= widget.games.length) {
      debugPrint(
        '🎯 Invalid gameIndex: $gameIndex (games.length: ${widget.games.length})',
      );
      return;
    }

    // OPTIMIZED: Don't read provider during navigation - just pause the current game
    try {
      final currentGame = _resolveGameForIndex(_currentPageIndex);
      ref
          .read(
            chessBoardScreenProviderNew(
              _createParams(currentGame, _currentPageIndex),
            ).notifier,
          )
          .pauseGame();
    } catch (e) {
      debugPrint('Error pausing game during navigation: $e');
    }

    // Use jumpToPage for jumps > 1 page to avoid animation interference
    // animateToPage can trigger multiple onPageChanged events during animation
    final distance = (gameIndex - _currentPageIndex).abs();
    debugPrint(
      '🎯 Navigating from $_currentPageIndex to $gameIndex (distance: $distance)',
    );

    if (!_pageController.hasClients) {
      return;
    }

    if (distance > 1) {
      // For large jumps, use jumpToPage to avoid intermediate page triggers
      _pageController.jumpToPage(gameIndex);
    } else {
      // For adjacent pages, animate smoothly
      _pageController.animateToPage(
        gameIndex,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    }

    // Own the index instead of waiting on `onPageChanged`. `jumpToPage` only
    // notifies when the scroll offset actually moves, and `animateToPage`
    // notifies halfway through — until then the PageView's ±1 build window is
    // still centred on the old page, so the game the user picked renders as a
    // placeholder. `_handlePageChange` no-ops when the index already matches,
    // so this is idempotent with the notification when it does arrive.
    unawaited(_handlePageChange(gameIndex, deliberate: true));
  }

  /// Re-runs the parse for the game at [index] after a load failure. Keyed by
  /// the same params the page watches, so the retry lands on the notifier whose
  /// error the user is looking at.
  void _reloadGameAt(int index) {
    if (widget.games.isEmpty) return;
    try {
      final game = _resolveGameForIndex(index);
      final notifier = ref.read(
        chessBoardScreenProviderNew(_createParams(game, index)).notifier,
      );
      unawaited(notifier.parseMoves());
    } catch (e) {
      debugPrint('Error retrying game load at $index: $e');
    }
  }

  Future<void> _toggleGamebase() async {
    final allowed = await requireFullAuthGuard(context);
    if (!allowed) return;
    if (!mounted) return;
    final game = _resolveGameForIndex(_currentPageIndex);
    ref.read(boardExplorerToggleRequestProvider(game.gameId).notifier).state++;
  }

  /// The board's route, from [_BoardRouteProbe]: subscribes the board to
  /// its covers and binds the result-less pop.
  void _onRoute(ModalRoute<Object?>? route) {
    _route = route;
    if (route == null) return;
    routeObserver.subscribe(this, route);
    _bindResultRoute(route);
  }

  @override
  Widget build(BuildContext context) =>
      _BoardRouteProbe(onRoute: _onRoute, child: _buildScreen(context));

  Widget _buildScreen(BuildContext context) {
    // Keep the visit policy alive even if a refresh temporarily replaces the
    // board/notation with a loading surface. It still disposes on route exit.
    if (widget.games.isNotEmpty) {
      final game =
          widget.games[_currentPageIndex.clamp(0, widget.games.length - 1)];
      // listen, not watch: holds the autoDispose session for the visit without
      // rebuilding the whole screen on every Clear / Generate.
      ref.listen(analysisViewSessionProvider(game.gameId), (_, __) {});
    }
    Widget withLikeFlightScope(Widget child) {
      return ProviderScope(
        overrides: [
          likeFlightAnchorProvider.overrideWithValue(_likeFlightAnchor),
        ],
        // Every app-bar chip — real page or loading skeleton — reads the one
        // screen-level switcher from here instead of owning its own overlay.
        child: _BoardZoomScope(
          notifier: _sharedBoardWidth,
          child: _GameSwitcherScope(
            controller: _gameSwitcher,
            child: GameReviewSheetScope(
              target: _gameReviewTarget,
              anchorPixels: _gameReviewAnchor,
              child: BoardFeatureTeachingHost(
                key: _featureTeachingHostKey,
                isEligibleVisit: _canShowTeachingsForCurrentGame,
                eligibleFeatures: _eligibleFeatureTeachings,
                canShowContextual: () =>
                    !_walkthroughCheckPending &&
                    !_pinchTutorialCheckPending &&
                    ref.read(likeNudgeOfferProvider(_currentPageIndex)) ==
                        null &&
                    !_showTutorialOverlay &&
                    !_showPinchTutorial &&
                    !_gameSwitcher.isOpen &&
                    _gameReviewTarget.value == null &&
                    !_isRouteCovered &&
                    !_isLifecycleBackgrounded,
                child: child,
              ),
            ),
          ),
        ),
      );
    }

    // Step 2/2 of the new-user teaching chain: when Swipe (step 1) finishes or
    // is skipped it bumps this counter; show the pinch teaching on the next
    // frame so it appears right after the previous card, never atop it. The
    // monotonic counter re-arms cleanly on a fresh screen open.
    ref.listen<int>(boardPinchTutorialRequestProvider, (_, next) {
      if (next <= _lastPinchTutorialRequest) return;
      _lastPinchTutorialRequest = next;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _maybeStartPinchTutorial();
      });
    });

    final view = widget.viewSource;
    AsyncValue<GamesScreenModel> gamesAsync;

    switch (view) {
      case ChessboardView.favScorecard:
      case ChessboardView.playerProfile:
        final selectedPlayer = ref.watch(selectedPlayerProvider);
        if (selectedPlayer == null) {
          // Fallback to widget.games if no player is selected
          gamesAsync = AsyncValue.data(
            GamesScreenModel(gamesTourModels: widget.games, pinnedGamedIs: []),
          );
        } else {
          final gamesValue = ref
              .watch(playerGamesProvider(selectedPlayer))
              .valueOrNull;
          if (gamesValue == null) {
            // Still loading player games, use widget.games as fallback
            gamesAsync = AsyncValue.data(
              GamesScreenModel(
                gamesTourModels: widget.games,
                pinnedGamedIs: [],
              ),
            );
          } else {
            gamesAsync = AsyncValue.data(
              GamesScreenModel(gamesTourModels: gamesValue, pinnedGamedIs: []),
            );
          }
        }
        break;
      case ChessboardView.tour:
        gamesAsync = ref.watch(gamesTourScreenProvider);
        break;
      case ChessboardView.countryman:
        gamesAsync = ref.watch(countrymanGamesTourScreenProvider);
        break;
      case ChessboardView.favorites:
      case ChessboardView.smartEvent:
        // These surfaces already handed over the authoritative filtered and
        // ordered list. Reading a tournament-wide provider here would widen
        // the switcher back past the filter the user applied.
        gamesAsync = AsyncValue.data(
          GamesScreenModel(gamesTourModels: widget.games, pinnedGamedIs: []),
        );
        break;
      case ChessboardView.forYou:
        // For "For You" tab, use the converted games from forYouGamesProvider
        final games = ref.watch(convertedForYouGamesProvider);
        gamesAsync = AsyncValue.data(
          GamesScreenModel(gamesTourModels: games, pinnedGamedIs: []),
        );
        break;
    }

    // Fallback for contexts (e.g., For You tab) where gamesTourScreenProvider
    // isn't hydrated yet. We still want to open the board with the passed games.
    GamesScreenModel? gamesModel = gamesAsync.valueOrNull;
    if (gamesModel == null || gamesModel.gamesTourModels.isEmpty) {
      if (widget.games.isNotEmpty) {
        gamesModel = GamesScreenModel(
          gamesTourModels: widget.games,
          pinnedGamedIs: const [],
        );
      }
    }

    // The switcher panel hangs off the games Stack below. If the list ever
    // empties out mid-session we return a loading scaffold instead, which
    // would rip the panel out of the tree without its controller hearing
    // about it — leaving the global "a popup is open" flag stuck on. Close it
    // after the frame (a notify during build would be an illegal rebuild).
    void closeSwitcherAfterFrame() {
      if (!_gameSwitcher.isOpen) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _gameSwitcher.close(force: true);
      });
    }

    Widget buildEmptyGamesLoading() {
      closeSwitcherAfterFrame();
      return Scaffold(
        backgroundColor: context.colors.background,
        body: Center(
          child: CircularProgressIndicator(color: context.colors.textPrimary),
        ),
      );
    }

    if (gamesModel == null || gamesModel.gamesTourModels.isEmpty) {
      if (widget.games.isEmpty) {
        return withLikeFlightScope(buildEmptyGamesLoading());
      }

      closeSwitcherAfterFrame();
      return withLikeFlightScope(
        _LoadingScreen(
          games: widget.games,
          currentGameIndex: _currentPageIndex.clamp(0, widget.games.length - 1),
          lastViewedIndex: _lastViewedIndex,
          isActivePage: true,
        ),
      );
    }

    // Merge game data between gamesModel and widget.games
    // CRITICAL: For "For You" and Favorites, widget.games has live updates from
    // liveGameCardProvider, while gamesModel is a static snapshot without live
    // streaming. So for those we use widget.games directly to preserve live state.
    // For tour/countryman views, gamesModel has live streaming, so prefer it.
    // The merge only ever substitutes fresher rows by game id, so it can never
    // widen or reorder a collection list either way.
    final shouldStream = ref.watch(shouldStreamProvider);
    final preferWidgetGames =
        view == ChessboardView.forYou ||
        view == ChessboardView.favorites ||
        !shouldStream;
    final List<GamesTourModel> liveGames;
    if (preferWidgetGames) {
      // For "For You": widget.games already has live updates from liveGameCardProvider
      liveGames = widget.games;
    } else {
      // For other views: merge with gamesModel which has live streaming
      liveGames = _gameListCache.merge(
        widget.games,
        gamesModel.gamesTourModels,
      );
    }

    if (liveGames.isEmpty) {
      if (widget.games.isEmpty) {
        return withLikeFlightScope(buildEmptyGamesLoading());
      }

      closeSwitcherAfterFrame();
      return withLikeFlightScope(
        _LoadingScreen(
          games: widget.games,
          currentGameIndex: _currentPageIndex.clamp(0, widget.games.length - 1),
          lastViewedIndex: _lastViewedIndex,
          isActivePage: true,
        ),
      );
    }

    final visibleStart = (_currentPageIndex - 1).clamp(0, liveGames.length - 1);
    final visibleEnd = (_currentPageIndex + 1).clamp(0, liveGames.length - 1);
    final visibleUpdates = <int, GamesTourModel>{};

    // PERFORMANCE FIX: Use select() to only watch the 'game' property, not the entire state.
    // This prevents rebuilds from evaluation updates, PV changes, depth progress, etc.
    // Each PageView item will watch its own full provider state via Consumer.
    for (int i = visibleStart; i <= visibleEnd; i++) {
      final game = liveGames[i];
      final params = _createParams(game, i);

      // Only watch game changes - this rarely changes compared to eval/PV updates
      final gameFromProvider = ref.watch(
        chessBoardScreenProviderNew(
          params,
        ).select((state) => state.valueOrNull?.game),
      );
      if (gameFromProvider != null) {
        visibleUpdates[i] = gameFromProvider;
      }
    }
    final syncedGames = GameListSnapshot(liveGames, updates: visibleUpdates);

    // Use same params as watch to listen to the same provider
    final currentGame =
        syncedGames[_currentPageIndex.clamp(0, syncedGames.length - 1)];
    final currentParams = _createParams(currentGame, _currentPageIndex);
    _ensureAudioListener(currentParams);
    _ensurePipListener(currentParams);
    // OPTIMIZED: Only watch for updates to games that are currently visible in the PageView
    // This prevents rebuilds when other games in the tournament get updated
    final isTablet = ResponsiveHelper.isTablet;

    final videoLookup = (
      gameId: currentGame.gameId,
      pgn:
          currentGame.gameStatus.isFinished ||
              currentGame.source != GameSource.supabase
          ? currentGame.pgn
          : null,
    );
    final analysisSources = ref.watch(gameVideoSourcesProvider(videoLookup));
    // The open event's categories share its stream. A list that spans several
    // of them (the Combined category) must page between their games the way a
    // single category does: without stopping the stream or swapping layouts.
    // Read as one string so a refresh that changes nothing rebuilds nothing.
    final openEventTourIds = ref.exists(tourDetailScreenProvider)
        ? ref.watch(
            tourDetailScreenProvider.select(
              (detail) => detail.valueOrNull?.tours
                  .map((tour) => tour.tour.id)
                  .join(_eventTourIdSeparator),
            ),
          )
        : null;
    final eventTourIds = eventTourIdsForVideo(
      game: currentGame,
      openEventTourIds: openEventTourIds,
      boardEvents: ref.watch(combinedBoardEventsProvider),
    );
    return EventVideoHost(
      completed: currentGame.gameStatus.isFinished,
      analysisStreams: gameAnalysisStreams(currentGame, analysisSources),
      metadata: ref.watch(eventVideoMetadataProvider.notifier),
      configuration: ref.watch(eventVideoConfigurationProvider),
      onVideoInteraction: () {
        final provider = chessBoardScreenProviderNew(currentParams);
        if (ref.read(provider).valueOrNull?.isPvPreviewActive == true) {
          ref.read(provider.notifier).clearPvPreview();
        }
      },
      preferredCountry: ref
          .watch(effectiveCountryProvider)
          .valueOrNull
          ?.countryCode,
      pageObserver: pageRouteObserver,
      key: _eventVideoHostKey,
      gameId: currentGame.gameId,
      tourId: currentGame.source == GameSource.supabase
          ? currentGame.tourId
          : '',
      roundId: currentGame.source == GameSource.supabase
          ? currentGame.roundId
          : '',
      eventTourIds: eventTourIds,
      child: withLikeFlightScope(
        _BoardBackScope(
          switcher: _gameSwitcher,
          reviewTarget: _gameReviewTarget,
          onBlockedBack: _closeInnermostOnBack,
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value:
                (context.isLightTheme
                        ? SystemUiOverlayStyle.dark
                        : SystemUiOverlayStyle.light)
                    .copyWith(
                      statusBarColor: context.colors.background,
                      systemNavigationBarColor: context.colors.background,
                    ),
            child:
                // ignore: deprecated_member_use
                ShowCaseWidget(
                  onFinish: _onWalkthroughFinished,
                  builder: (context) {
                    if (!_didShowWalkthrough && !_checkingWalkthrough) {
                      WidgetsBinding.instance.addPostFrameCallback((_) async {
                        await _checkAndShowWalkthrough(context);
                        // REMOVED (Trello nl3WwXwQ): PiP/Live Activity teaching dialog discontinued.
                        // if (mounted && context.mounted) {
                        //   await _maybeShowLiveWidgetsIntro(context);
                        // }
                      });
                    }
                    return Builder(
                      builder: (innerContext) {
                        return Scaffold(
                          key: e2eKey(E2eIds.chessBoardRoot),
                          backgroundColor: innerContext.colors.background,
                          resizeToAvoidBottomInset: false,
                          // REMOVED: RawGestureDetector was blocking PageView swipes
                          body: Stack(
                            // Coordinate space the game-switcher panel is positioned
                            // in; app-bar chips measure their anchor against it.
                            key: _gameSwitcher.panelSpaceKey,
                            children: [
                              NotificationListener<ScrollNotification>(
                                onNotification: (notification) {
                                  if (_showTutorialOverlay ||
                                      _isProgrammaticPageJump ||
                                      _isRouteCovered ||
                                      _isLifecycleBackgrounded ||
                                      _route?.isCurrent != true) {
                                    _swipeLearningGesture.reset();
                                    return false;
                                  }
                                  if (_swipeLearningGesture.observe(
                                    notification,
                                    _resolveGameForIndex(
                                      _currentPageIndex,
                                    ).gameId,
                                  )) {
                                    unawaited(
                                      contextualSwipeCoaching.disable(
                                        learned: true,
                                      ),
                                    );
                                  }
                                  return false;
                                },
                                child: PageView.builder(
                                  key: boardGamesPageViewTestKey,
                                  padEnds: true,
                                  // PERF: Disabled implicit scrolling entirely - it pre-renders adjacent
                                  // pages for accessibility which is too expensive for complex chess views.
                                  // This significantly reduces memory pressure during rapid swiping.
                                  allowImplicitScrolling: false,
                                  dragStartBehavior: DragStartBehavior.down,
                                  // Allow swiping on tablet as well; landscape block caused gestures to
                                  // feel broken on larger devices. Keep physics simple to avoid half-drags.
                                  physics: isTablet
                                      ? const PageScrollPhysics(
                                          parent: ClampingScrollPhysics(),
                                        )
                                      : const PageScrollPhysics(),
                                  controller: _pageController,
                                  onPageChanged: _onPageChanged,
                                  itemCount: syncedGames.length,
                                  itemBuilder: (context, index) {
                                    // Build current page and adjacent pages
                                    if (index == _currentPageIndex - 1 ||
                                        index == _currentPageIndex ||
                                        index == _currentPageIndex + 1) {
                                      final game = syncedGames[index];
                                      final params = _createParams(game, index);

                                      // PERFORMANCE FIX: Wrap each page in Consumer to isolate rebuilds.
                                      // This way, evaluation/PV updates only rebuild the affected page,
                                      // not the entire PageView and all siblings.
                                      return Consumer(
                                        builder: (context, ref, _) {
                                          try {
                                            final stateAsync = ref.watch(
                                              chessBoardScreenProviderNew(
                                                params,
                                              ),
                                            );
                                            return stateAsync.when(
                                              data: (chessBoardState) {
                                                _ensureLatestMoveSelected(
                                                  ref: ref,
                                                  pageIndex: index,
                                                  state: chessBoardState,
                                                );
                                                _maybeShowSaveAnalysisOnLoad(
                                                  pageIndex: index,
                                                  state: chessBoardState,
                                                );
                                                // PERFORMANCE FIX: Removed useless setState for analysisMode.
                                                // The variable was tracked but never used for rendering,
                                                // causing full parent rebuilds on every analysis mode change.
                                                return _GamePage(
                                                  game: chessBoardState.game,
                                                  state: chessBoardState,
                                                  games: syncedGames,
                                                  scoreCardViewSource:
                                                      widget.viewSource,
                                                  currentGameIndex: index,
                                                  currentPageIndex:
                                                      _currentPageIndex,
                                                  lastViewedIndex:
                                                      _lastViewedIndex,
                                                  hideEventInfo:
                                                      widget.hideEventInfo,
                                                  playerProfileDataSource: widget
                                                      .playerProfileDataSource,
                                                  onToggleGamebase:
                                                      _toggleGamebase,
                                                  showGamebaseButton:
                                                      widget.showGamebaseButton,
                                                  showClock: widget.showClock,
                                                  allowGameCopy:
                                                      widget.allowGameCopy,
                                                  allowGameSave:
                                                      widget.allowGameSave,
                                                  allowGameLike:
                                                      widget.allowGameLike,
                                                  savedAnalysisData:
                                                      _getSavedAnalysisDataForIndex(
                                                        index,
                                                      ),
                                                );
                                              },
                                              loading: () => _LoadingScreen(
                                                games: liveGames,
                                                currentGameIndex: index,
                                                lastViewedIndex:
                                                    _lastViewedIndex,
                                                hideEventInfo:
                                                    widget.hideEventInfo,
                                                isActivePage:
                                                    index == _currentPageIndex,
                                              ),
                                              error: (e, _) => _GameLoadFailure(
                                                error: e,
                                                onRetry: () =>
                                                    _reloadGameAt(index),
                                              ),
                                            );
                                          } catch (e) {
                                            // Fallback for when provider isn't ready
                                            return _LoadingScreen(
                                              games: liveGames,
                                              currentGameIndex: index,
                                              lastViewedIndex: _lastViewedIndex,
                                              hideEventInfo:
                                                  widget.hideEventInfo,
                                              isActivePage:
                                                  index == _currentPageIndex,
                                            );
                                          }
                                        },
                                      );
                                    }
                                    // Outside the ±1 build window. This page is only
                                    // ever on screen for the frame or two between a
                                    // jump landing and [_currentPageIndex] catching
                                    // up, so it must still paint the game's chrome —
                                    // an empty box here reads as the whole screen
                                    // going black.
                                    return _LoadingScreen(
                                      games: syncedGames,
                                      currentGameIndex: index,
                                      lastViewedIndex: _lastViewedIndex,
                                      hideEventInfo: widget.hideEventInfo,
                                      isActivePage: false,
                                    );
                                  },
                                ),
                              ),
                              // Game Analysis report. A sibling of the PageView, not
                              // a modal route: there is no barrier, so the board
                              // above the sheet keeps every touch, and a horizontal
                              // swipe between games never drags the report with it.
                              GameReviewSheetHost(
                                target: _gameReviewTarget,
                                anchorPixels: _gameReviewAnchor,
                                currentGameId: syncedGames.isEmpty
                                    ? null
                                    : syncedGames[_currentPageIndex.clamp(
                                            0,
                                            syncedGames.length - 1,
                                          )]
                                          .gameId,
                              ),
                              // Game-switcher popdown. Lives here — a sibling of the
                              // PageView, not inside a page's app bar — so a game tap
                              // can jump the page and fade the panel out without the
                              // disposed page unmounting the overlay mid-gesture.
                              // The enclosing build re-runs on every page change, so
                              // `currentGameIndex` below stays live while the panel
                              // is still mounted through its close animation.
                              ListenableBuilder(
                                listenable: _gameSwitcher,
                                builder: (context, _) {
                                  // Closed: contribute an unpositioned zero-size
                                  // child, so a shut switcher costs no layout and
                                  // swallows no taps.
                                  if (!_gameSwitcher.isPanelMounted) {
                                    return const SizedBox.shrink();
                                  }
                                  final anchor = _gameSwitcher.anchor;
                                  return Positioned.fill(
                                    child: LayoutBuilder(
                                      builder: (context, constraints) {
                                        return _GameDropdownOverlay(
                                          triggerRect: anchor,
                                          screenWidth: constraints.maxWidth,
                                          availableHeight:
                                              constraints.maxHeight -
                                              anchor.bottom -
                                              32.sp,
                                          animation: _gameSwitcher.animation,
                                          games: syncedGames,
                                          viewSource: widget.viewSource,
                                          playerProfileDataSource:
                                              widget.playerProfileDataSource,
                                          currentGameIndex: _currentPageIndex
                                              .clamp(0, syncedGames.length - 1),
                                          isLoading: false,
                                          // Navigate then dismiss: product expects
                                          // the popdown to close after a game tap
                                          // (smooth page switch still runs underneath
                                          // the fade-out — panel is screen-level).
                                          onSelect: (index) {
                                            _navigateToGame(index);
                                            _gameSwitcher.close(force: true);
                                          },
                                          onDismiss: _gameSwitcher.close,
                                        );
                                      },
                                    ),
                                  );
                                },
                              ),
                              // Removed redundant IgnorePointer/AnimatedBuilder that was here
                              if (_showTutorialOverlay)
                                Positioned.fill(
                                  child: _SwipeTutorialOverlay(
                                    key: _tutorialOverlayKey,
                                    animationController: _swipeController,
                                    moveAnimation: _swipeMoveAnimation,
                                    fadeAnimation: _swipeFadeAnimation,
                                    scaleAnimation: _swipeScaleAnimation,
                                    currentPageIndex: _currentPageIndex,
                                    totalItems: syncedGames.length,
                                    currentStep: 1,
                                    totalSteps: 1,
                                    onDismiss: _onWalkthroughFinished,
                                    onDontShowAgain: () async {
                                      await _suppressWalkthrough();
                                      if (mounted) _onWalkthroughFinished();
                                    },
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    );
                  },
                ),
          ),
        ),
      ),
    );
  }
}

/// Reads the board's route for the screen, so that only this probe depends
/// on the route's status.
///
/// `ModalRoute.of(context)` subscribes its caller to every change of the
/// route's status, and pushing anything over the board (a menu, a sheet, a
/// dialog) changes it twice: covered on open, current again on close. Read
/// from the screen, the board page and its app bar, that rebuilt the whole
/// page under each popup, on the frame the popup was opening. Here the
/// probe alone rebuilds: it hands back the same child, and [_BoardRouteScope]
/// only notifies when the route itself changes.
class _BoardRouteProbe extends StatefulWidget {
  const _BoardRouteProbe({required this.onRoute, required this.child});

  final ValueChanged<ModalRoute<Object?>?> onRoute;
  final Widget child;

  @override
  State<_BoardRouteProbe> createState() => _BoardRouteProbeState();
}

class _BoardRouteProbeState extends State<_BoardRouteProbe> {
  ModalRoute<Object?>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (identical(route, _route)) return;
    _route = route;
    widget.onRoute(route);
  }

  @override
  Widget build(BuildContext context) =>
      _BoardRouteScope(route: _route, child: widget.child);
}

/// The board's route, for the widgets under the screen.
class _BoardRouteScope extends InheritedWidget {
  const _BoardRouteScope({required this.route, required super.child});

  final ModalRoute<Object?>? route;

  /// The route the board is on, without subscribing [context] to its status:
  /// read [ModalRoute.isCurrent] off it when it is needed. Outside a board
  /// screen it falls back to `ModalRoute.of`.
  static ModalRoute<Object?>? routeOf(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<_BoardRouteScope>();
    return scope != null ? scope.route : ModalRoute.of(context);
  }

  @override
  bool updateShouldNotify(_BoardRouteScope oldWidget) =>
      !identical(route, oldWidget.route);
}

/// Shown when a board page's provider lands in [AsyncValue.error]. Replaces a
/// bare [ErrorWidget], which paints an unlabelled flat box the user can only
/// read as the screen having died, and gives the failure a way out.
class _GameLoadFailure extends StatelessWidget {
  const _GameLoadFailure({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: context.colors.background,
      child: SafeArea(
        child: GenericErrorWidget(
          message: userFacingError(
            error,
            fallback: 'This game could not be opened.',
          ),
          onRetry: onRetry,
        ),
      ),
    );
  }
}

class _SwipeTutorialOverlay extends StatefulWidget {
  final VoidCallback onDismiss;
  final VoidCallback onDontShowAgain;
  final AnimationController animationController;
  final Animation<double> moveAnimation;
  final Animation<double> fadeAnimation;
  final Animation<double> scaleAnimation;
  final int currentPageIndex;
  final int totalItems;
  final int currentStep;
  final int totalSteps;

  const _SwipeTutorialOverlay({
    super.key,
    required this.onDismiss,
    required this.onDontShowAgain,
    required this.animationController,
    required this.moveAnimation,
    required this.fadeAnimation,
    required this.scaleAnimation,
    required this.currentPageIndex,
    required this.totalItems,
    this.currentStep = 0,
    this.totalSteps = 0,
  });

  @override
  State<_SwipeTutorialOverlay> createState() => _SwipeTutorialOverlayState();
}

class _SwipeTutorialOverlayState extends State<_SwipeTutorialOverlay>
    with SingleTickerProviderStateMixin {
  double _opacityTarget = 1.0;
  bool _isExiting = false;
  late AnimationController _timerController;

  @override
  void initState() {
    super.initState();
    _timerController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    );

    // Start entry animation and timer
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        setState(() {
          _opacityTarget = 1.0;
        });
        _timerController.forward();
      }
    });

    _timerController.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        animateOut();
      }
    });
  }

  @override
  void dispose() {
    _timerController.dispose();
    super.dispose();
  }

  Future<void> animateOut() async {
    if (_isExiting) return;
    _timerController.stop(); // Stop the visual timer if manual dismiss
    setState(() {
      _isExiting = true;
      _opacityTarget = 0.0;
    });
    // Wait for animation to finish (approximate for spring)
    await Future.delayed(const Duration(milliseconds: 500));
    if (mounted) {
      widget.onDismiss();
    }
  }

  void _handleDontShowAgain() async {
    if (_isExiting) return;
    _timerController.stop();
    setState(() {
      _isExiting = true;
      _opacityTarget = 0.0;
    });
    await Future.delayed(const Duration(milliseconds: 500));
    if (mounted) {
      widget.onDontShowAgain();
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleMotionBuilder(
      motion: const CupertinoMotion.snappy(),
      value: _opacityTarget,
      builder: (context, opacity, child) {
        return Opacity(
          opacity: opacity.clamp(0.0, 1.0),
          child: GestureDetector(
            onTap: animateOut,
            behavior: HitTestBehavior.opaque,
            child: Container(
              height: MediaQuery.sizeOf(context).height,
              width: MediaQuery.sizeOf(context).width,
              color: kBlackColor.withValues(
                alpha: 0.8,
              ), // Restored background for overlay
              child: Stack(
                children: [
                  // Main Content: Bubble + Hand (Centered together)
                  Positioned.fill(
                    child: BoardCoachmarkViewport(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          // Modern Message Bubble (Floating Card) with Timer Border
                          SizedBox(
                            width: 280.w,
                            child: Stack(
                              clipBehavior: Clip.none,
                              alignment: Alignment.topCenter,
                              children: [
                                // Card Background with Progress Border
                                AnimatedBuilder(
                                  animation: _timerController,
                                  builder: (context, child) {
                                    return CustomPaint(
                                      foregroundPainter: _BorderProgressPainter(
                                        progress: _timerController.value,
                                        color: kPrimaryColor,
                                        strokeWidth: 3.0,
                                        borderRadius: 28.br,
                                      ),
                                      child: Container(
                                        padding: EdgeInsets.fromLTRB(
                                          24.w,
                                          36.h,
                                          24.w,
                                          24.h,
                                        ),
                                        decoration: BoxDecoration(
                                          // Tutorial card sits on top of a dark
                                          // dim scrim in both themes, so it stays
                                          // white with black text for clarity.
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(
                                            28.br,
                                          ),
                                          boxShadow: [
                                            BoxShadow(
                                              color: Colors.black.withValues(
                                                alpha: 0.3,
                                              ),
                                              blurRadius: 30,
                                              offset: const Offset(0, 12),
                                              spreadRadius: 0,
                                            ),
                                          ],
                                        ),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (widget.totalSteps > 1 &&
                                                widget.currentStep > 0) ...[
                                              TutorialStepIndicator(
                                                currentStep: widget.currentStep,
                                                totalSteps: widget.totalSteps,
                                              ),
                                              SizedBox(height: 10.h),
                                            ],
                                            Text(
                                              'Swipe to Browse',
                                              style: AppTypography.textLgBold
                                                  .copyWith(
                                                    color: kBlackColor,
                                                    height: 1.2,
                                                    letterSpacing: -0.5,
                                                  ),
                                              textAlign: TextAlign.center,
                                            ),
                                            SizedBox(height: 8.h),
                                            Text(
                                              'Swipe left or right to browse other games in this list.',
                                              style: AppTypography.textSmMedium
                                                  .copyWith(
                                                    color: kBlackColor
                                                        .withValues(alpha: 0.6),
                                                    height: 1.4,
                                                  ),
                                              textAlign: TextAlign.center,
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                                // Floating Playful Icon
                                Positioned(
                                  top: -20.h,
                                  child: Container(
                                    padding: EdgeInsets.all(10.sp),
                                    decoration: BoxDecoration(
                                      color: kPrimaryColor,
                                      shape: BoxShape.circle,
                                      boxShadow: context.isLightTheme
                                          ? null
                                          : [
                                              BoxShadow(
                                                color: kPrimaryColor.withValues(
                                                  alpha: 0.4,
                                                ),
                                                blurRadius: 12,
                                                offset: const Offset(0, 6),
                                              ),
                                            ],
                                      border: Border.all(
                                        color: Colors.white,
                                        width: 3,
                                      ),
                                    ),
                                    child: Icon(
                                      Icons.view_carousel_rounded,
                                      // Paper: accent ink (white on cyan is 2.4:1).
                                      color: context.isLightTheme
                                          ? context.colors.inkOnAccent
                                          : Colors.white,
                                      size: 22.sp,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(height: 48.h), // Gap between bubble and hand
                          // Hand Animation
                          SizedBox(
                            height: 120
                                .h, // Reserve space for hand movement vertically
                            width: double.infinity,
                            child: AnimatedBuilder(
                              animation: widget.animationController,
                              builder: (context, child) {
                                if (!widget.animationController.isAnimating) {
                                  return const SizedBox.shrink();
                                }

                                final width = MediaQuery.sizeOf(context).width;
                                bool canGoNext =
                                    widget.currentPageIndex <
                                    widget.totalItems - 1;
                                double direction = canGoNext ? 1.0 : -1.0;

                                // Reduce drag distance slightly for better visual within column
                                double maxDrag = width * 0.5;
                                double handTranslation =
                                    -1 *
                                    widget.moveAnimation.value *
                                    maxDrag *
                                    direction;

                                return Opacity(
                                  opacity: widget.fadeAnimation.value,
                                  child: Transform.translate(
                                    offset: Offset(handTranslation, 0),
                                    child: Transform.scale(
                                      scale: widget.scaleAnimation.value,
                                      child: Center(
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: Colors.white.withValues(
                                              alpha: 0.15,
                                            ),
                                            shape: BoxShape.circle,
                                            boxShadow: [
                                              BoxShadow(
                                                color: Colors.black.withValues(
                                                  alpha: 0.3,
                                                ),
                                                blurRadius: 20,
                                                spreadRadius: 5,
                                              ),
                                            ],
                                          ),
                                          padding: EdgeInsets.all(24.sp),
                                          child: Icon(
                                            Icons.touch_app_rounded,
                                            size: 52.sp,
                                            color: Colors.white,
                                            shadows: [
                                              BoxShadow(
                                                color: Colors.black.withValues(
                                                  alpha: 0.5,
                                                ),
                                                blurRadius: 10,
                                                offset: const Offset(0, 4),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                          SizedBox(height: 48.h), // Gap before control buttons
                          // Control Buttons - Now inside the centered column
                          Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 24.w,
                            runSpacing: 8.h,
                            children: [
                              TextButton(
                                onPressed: _handleDontShowAgain,
                                style: TextButton.styleFrom(
                                  foregroundColor: Colors.white.withValues(
                                    alpha: 0.6,
                                  ),
                                ),
                                child: Text(
                                  "Don't show again",
                                  style: AppTypography.textSmMedium,
                                ),
                              ),
                              TextButton(
                                onPressed: animateOut,
                                style: TextButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  backgroundColor: Colors.white.withValues(
                                    alpha: 0.1,
                                  ),
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 24.w,
                                    vertical: 12.h,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(30.br),
                                  ),
                                ),
                                child: Text(
                                  'OK',
                                  style: AppTypography.textSmBold,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _BorderProgressPainter extends CustomPainter {
  final double progress;
  final Color color;
  final double strokeWidth;
  final double borderRadius;

  _BorderProgressPainter({
    required this.progress,
    required this.color,
    required this.strokeWidth,
    required this.borderRadius,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    final w = size.width;
    final h = size.height;
    final r = borderRadius;
    final topCenter = w / 2;
    final bottomCenter = w / 2;

    // Right Path (Clockwise: Top-Center -> Top-Right -> Right -> Bottom-Right -> Bottom-Center)
    final rightPath = Path()
      ..moveTo(topCenter, 0)
      ..lineTo(w - r, 0)
      ..arcToPoint(Offset(w, r), radius: Radius.circular(r))
      ..lineTo(w, h - r)
      ..arcToPoint(Offset(w - r, h), radius: Radius.circular(r))
      ..lineTo(bottomCenter, h);

    // Left Path (Counter-Clockwise: Top-Center -> Top-Left -> Left -> Bottom-Left -> Bottom-Center)
    final leftPath = Path()
      ..moveTo(topCenter, 0)
      ..lineTo(r, 0)
      ..arcToPoint(Offset(0, r), radius: Radius.circular(r), clockwise: false)
      ..lineTo(0, h - r)
      ..arcToPoint(Offset(r, h), radius: Radius.circular(r), clockwise: false)
      ..lineTo(bottomCenter, h);

    // Draw Right Segment
    final rightMetric = rightPath.computeMetrics().first;
    final rightExtract = rightMetric.extractPath(
      0,
      rightMetric.length * progress,
    );
    canvas.drawPath(rightExtract, paint);

    // Draw Left Segment
    final leftMetric = leftPath.computeMetrics().first;
    final leftExtract = leftMetric.extractPath(0, leftMetric.length * progress);
    canvas.drawPath(leftExtract, paint);
  }

  @override
  bool shouldRepaint(covariant _BorderProgressPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.color != color ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.borderRadius != borderRadius;
  }
}

/// Hands back the widget it showed last while [same] says nothing that widget
/// shows has changed, so Flutter skips its subtree.
///
/// The page rebuilds on every board state change, and most of those are the
/// engine's (evaluation, lines, depth: many a second while it searches).
/// Parts that read none of the engine's fields are wrapped in this, so an
/// engine line no longer rebuilds them. Their own provider watches and
/// inherited dependencies still rebuild them as before.
class _Keep<T extends Widget> extends StatefulWidget {
  const _Keep({required this.child, required this.same});

  /// The widget as the page built it this time.
  final T child;

  /// Whether [next] shows exactly what [shown] does.
  final bool Function(T shown, T next) same;

  @override
  State<_Keep<T>> createState() => _KeepState<T>();
}

class _KeepState<T extends Widget> extends State<_Keep<T>> {
  late T _shown = widget.child;

  @override
  Widget build(BuildContext context) {
    if (!widget.same(_shown, widget.child)) _shown = widget.child;
    return _shown;
  }
}

/// [_Keep] for the scaffold's app bar slot.
class _KeepAppBar extends _Keep<_AppBar> implements PreferredSizeWidget {
  const _KeepAppBar({required super.child}) : super(same: _sameAppBar);

  @override
  Size get preferredSize => child.preferredSize;
}

/// The app bar takes no board state: only an engine line changing nothing it
/// was given leaves it as it is.
bool _sameAppBar(_AppBar a, _AppBar b) =>
    identical(a.game, b.game) &&
    identical(a.games, b.games) &&
    a.currentGameIndex == b.currentGameIndex &&
    a.isLoading == b.isLoading &&
    a.lastViewedIndex == b.lastViewedIndex &&
    a.hideEventInfo == b.hideEventInfo &&
    identical(a.savedAnalysisData, b.savedAnalysisData) &&
    a.isActivePage == b.isActivePage &&
    a.allowGameCopy == b.allowGameCopy &&
    a.allowGameSave == b.allowGameSave &&
    a.allowGameLike == b.allowGameLike;

/// Exactly the board state fields [_MovesDisplay] reads. The notation reads
/// none of the engine's, and rebuilding it on an engine line re-ran its
/// whole-game work and re-laid out every move token (about 490 builds and 470
/// layouts a line on an 80-ply game).
bool _sameNotation(_MovesDisplay a, _MovesDisplay b) {
  final x = a.state;
  final y = b.state;
  return a.index == b.index &&
      a.currentPageIndex == b.currentPageIndex &&
      identical(a.game, b.game) &&
      a.tobyInEngineStrip == b.tobyInEngineStrip &&
      x.isLoadingMoves == y.isLoadingMoves &&
      identical(x.analysisState.game, y.analysisState.game) &&
      x.analysisState.currentMoveIndex == y.analysisState.currentMoveIndex &&
      listEquals(x.analysisState.movePointer, y.analysisState.movePointer) &&
      x.hasUnseenMoves == y.hasUnseenMoves &&
      x.isPvPreviewActive == y.isPvPreviewActive &&
      identical(x.lockedPvLine, y.lockedPvLine) &&
      identical(x.moveNags, y.moveNags) &&
      identical(x.moveTimes, y.moveTimes) &&
      x.pgnData == y.pgnData &&
      identical(x.variationComments, y.variationComments);
}

class _GamePage extends ConsumerWidget {
  final GamesTourModel game;
  final ChessBoardStateNew state;
  final List<GamesTourModel> games;
  final ChessboardView scoreCardViewSource;
  final int currentGameIndex;
  final int currentPageIndex;
  final int? lastViewedIndex;
  final bool hideEventInfo;
  final PlayerProfileDataSource playerProfileDataSource;
  final VoidCallback onToggleGamebase;
  final bool showGamebaseButton;
  final bool showClock;
  final SavedAnalysisData? savedAnalysisData;
  final bool allowGameCopy;
  final bool allowGameSave;
  final bool allowGameLike;

  const _GamePage({
    required this.game,
    required this.state,
    required this.games,
    required this.scoreCardViewSource,
    required this.currentGameIndex,
    required this.currentPageIndex,
    required this.onToggleGamebase,
    this.lastViewedIndex,
    this.hideEventInfo = false,
    this.playerProfileDataSource = PlayerProfileDataSource.supabase,
    this.showGamebaseButton = false,
    this.showClock = true,
    this.savedAnalysisData,
    this.allowGameCopy = true,
    this.allowGameSave = true,
    this.allowGameLike = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Let explorer content paint under the bottom nav so a light translucent
    // bar can reveal that more games sit below.
    final explorerVisible = ref.watch(boardExplorerPanelVisibleProvider);
    final video = EventVideoLayoutScope.maybeOf(context);
    if (video != null &&
        video.showVideo &&
        video.isActive(game.gameId) &&
        state.isPvPreviewActive) {
      // Stream metadata may arrive after the user entered a PV preview.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        final current = EventVideoLayoutScope.read(context);
        if (current == null ||
            !current.showVideo ||
            !current.isActive(game.gameId)) {
          return;
        }
        final provider = chessBoardScreenProviderNew(
          ChessBoardProviderParams(game: game, index: currentGameIndex),
        );
        if (ref.read(provider).valueOrNull?.isPvPreviewActive == true) {
          ref.read(provider.notifier).clearPvPreview();
        }
      });
    }
    final scaffold = Scaffold(
      backgroundColor: context.colors.background,
      resizeToAvoidBottomInset: false,
      extendBody: explorerVisible,
      appBar: _KeepAppBar(
        child: _AppBar(
          game: game,
          games: games,
          currentGameIndex: currentGameIndex,
          lastViewedIndex: lastViewedIndex,
          hideEventInfo: hideEventInfo,
          savedAnalysisData: savedAnalysisData,
          isActivePage: currentGameIndex == currentPageIndex,
          allowGameCopy: allowGameCopy,
          allowGameSave: allowGameSave,
          allowGameLike: allowGameLike,
        ),
      ),
      bottomNavigationBar: _BottomNavBar(
        index: currentGameIndex,
        state: state,
        game: game,
        onGamebaseToggle: onToggleGamebase,
        showGamebaseButton: showGamebaseButton,
        isActivePage: currentGameIndex == currentPageIndex,
      ),
      body: _GameBody(
        index: currentGameIndex,
        currentPageIndex: currentPageIndex,
        game: game,
        scoreCardGamesContext: games,
        scoreCardViewSource: scoreCardViewSource,
        state: state,
        playerProfileDataSource: playerProfileDataSource,
        showGamebaseButton: showGamebaseButton,
        showClock: showClock,
      ),
    );
    return BoardGameMenuHost(
      child: _BoardShareBoundaryScope(
        child: _BoardLikeScope(
          allowLike: allowGameLike,
          child: MediaQuery.removeViewInsets(
            context: context,
            removeBottom: true,
            child: scaffold,
          ),
        ),
      ),
    );
  }
}

class _LoadingScreen extends StatelessWidget {
  final List<GamesTourModel> games;
  final int currentGameIndex;
  final int? lastViewedIndex;
  final bool hideEventInfo;
  final bool isActivePage;

  const _LoadingScreen({
    required this.games,
    required this.currentGameIndex,
    this.lastViewedIndex,
    this.hideEventInfo = false,
    this.isActivePage = false,
  });

  @override
  Widget build(BuildContext context) {
    // This screen is also the backstop for a page the PageView reached before
    // the build window caught up, so it must survive any index it is handed —
    // an out-of-range read here would trade a blank page for a crash.
    if (games.isEmpty) {
      return Scaffold(
        backgroundColor: context.colors.background,
        resizeToAvoidBottomInset: false,
      );
    }
    final safeIndex = currentGameIndex.clamp(0, games.length - 1);
    final sideBarWidth = 20.w;
    final fullScreenWidth = MediaQuery.sizeOf(context).width;

    // Tablet layout detection
    final isTablet = ResponsiveHelper.isTablet;
    final isTabletLandscape = isTablet && ResponsiveHelper.isLandscape;
    final isTabletPortrait = isTablet && !ResponsiveHelper.isLandscape;

    // Calculate content width based on device/orientation
    double contentMaxWidth;
    if (isTabletPortrait) {
      contentMaxWidth = math.min(fullScreenWidth * 0.85, 720.0);
    } else if (isTabletLandscape) {
      // In landscape, board section takes ~58% of width
      contentMaxWidth = fullScreenWidth * 0.58;
    } else {
      contentMaxWidth = fullScreenWidth;
    }

    final preferredBoardSize = contentMaxWidth - sideBarWidth - 32.w;

    final scaffold = Scaffold(
      backgroundColor: context.colors.background,
      resizeToAvoidBottomInset: false,
      appBar: _AppBar(
        game: games[safeIndex],
        games: games,
        currentGameIndex: safeIndex,
        isLoading: true,
        lastViewedIndex: lastViewedIndex,
        hideEventInfo: hideEventInfo,
        isActivePage: isActivePage,
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final boardSize = math.max(
            1.0,
            math.min(preferredBoardSize, constraints.maxHeight - 220.sp),
          );
          return Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: contentMaxWidth),
              child: Skeletonizer(
                enabled: true,
                child: Column(
                  children: [
                    // Top player skeleton
                    Container(
                      margin: EdgeInsets.symmetric(
                        horizontal: 16.w,
                        vertical: 8.h,
                      ),
                      padding: EdgeInsets.all(8.sp),
                      decoration: BoxDecoration(
                        color: context.colors.surface,
                        borderRadius: BorderRadius.circular(8.br),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 40.w,
                            height: 40.h,
                            decoration: BoxDecoration(
                              color: context.colors.textPrimary.withValues(
                                alpha: 0.1,
                              ),
                              shape: BoxShape.circle,
                            ),
                          ),
                          SizedBox(width: 8.w),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 120.w,
                                  height: 14.h,
                                  decoration: BoxDecoration(
                                    color: context.colors.textPrimary
                                        .withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(4.br),
                                  ),
                                ),
                                SizedBox(height: 4.h),
                                Container(
                                  width: 60.w,
                                  height: 12.h,
                                  decoration: BoxDecoration(
                                    color: context.colors.textPrimary
                                        .withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(4.br),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: 2.h),
                    // Board skeleton
                    Container(
                      margin: EdgeInsets.symmetric(horizontal: 16.sp),
                      child: Row(
                        children: [
                          // Eval bar skeleton
                          Container(
                            width: sideBarWidth,
                            height: boardSize,
                            decoration: BoxDecoration(
                              color: context.colors.textPrimary.withValues(
                                alpha: 0.05,
                              ),
                              borderRadius: BorderRadius.circular(4.br),
                            ),
                          ),
                          // Board skeleton
                          Container(
                            width: boardSize,
                            height: boardSize,
                            decoration: BoxDecoration(
                              color: context.colors.textPrimary.withValues(
                                alpha: 0.05,
                              ),
                              borderRadius: BorderRadius.circular(4.br),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: 2.h),
                    // Bottom player skeleton
                    Container(
                      margin: EdgeInsets.symmetric(
                        horizontal: 16.w,
                        vertical: 8.h,
                      ),
                      padding: EdgeInsets.all(8.sp),
                      decoration: BoxDecoration(
                        color: context.colors.surface,
                        borderRadius: BorderRadius.circular(8.br),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 40.w,
                            height: 40.h,
                            decoration: BoxDecoration(
                              color: context.colors.textPrimary.withValues(
                                alpha: 0.1,
                              ),
                              shape: BoxShape.circle,
                            ),
                          ),
                          SizedBox(width: 8.w),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 120.w,
                                  height: 14.h,
                                  decoration: BoxDecoration(
                                    color: context.colors.textPrimary
                                        .withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(4.br),
                                  ),
                                ),
                                SizedBox(height: 4.h),
                                Container(
                                  width: 60.w,
                                  height: 12.h,
                                  decoration: BoxDecoration(
                                    color: context.colors.textPrimary
                                        .withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(4.br),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Moves area skeleton
                    Expanded(
                      child: Container(
                        width: double.infinity,
                        margin: EdgeInsets.only(top: 8.h),
                        decoration: BoxDecoration(
                          color: context.colors.surfaceRecessed.withValues(
                            alpha: 0.3,
                          ),
                          borderRadius: BorderRadius.only(
                            topLeft: Radius.circular(12.sp),
                            topRight: Radius.circular(12.sp),
                          ),
                        ),
                        padding: EdgeInsets.all(20.sp),
                        child: Wrap(
                          spacing: 6.sp,
                          runSpacing: 6.sp,
                          children: List.generate(8, (index) {
                            return Container(
                              width: (35 + (index % 5) * 20).w,
                              height: 14.h,
                              decoration: BoxDecoration(
                                color: context.colors.textPrimary.withValues(
                                  alpha: 0.05,
                                ),
                                borderRadius: BorderRadius.circular(3.sp),
                              ),
                            );
                          }),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    return MediaQuery.removeViewInsets(
      context: context,
      removeBottom: true,
      child: scaffold,
    );
  }
}

class _AppBar extends ConsumerStatefulWidget implements PreferredSizeWidget {
  final GamesTourModel game;
  final List<GamesTourModel> games;
  final int currentGameIndex;
  final bool isLoading;
  final int? lastViewedIndex;
  final bool hideEventInfo;
  final SavedAnalysisData? savedAnalysisData;

  /// Whether this app bar belongs to the currently-visible PageView page.
  /// Only the active page attaches the shared [LikeFlightAnchor] GlobalKeys
  /// (heart badge + save button); adjacent pre-built pages must not, or the
  /// same GlobalKey would appear in the tree multiple times (duplicate-key
  /// crash) and the flying-heart would dock onto the wrong page.
  final bool isActivePage;

  /// Mirrors [ChessBoardScreenNew.allowGameCopy]: no Copy PGN row when off.
  final bool allowGameCopy;

  /// Mirrors [ChessBoardScreenNew.allowGameSave]: no save button when off,
  /// and the post Watch opens offers no Save.
  final bool allowGameSave;

  /// Mirrors [ChessBoardScreenNew.allowGameLike]: the post Watch opens
  /// offers no Like when off.
  final bool allowGameLike;

  const _AppBar({
    required this.game,
    required this.games,
    required this.currentGameIndex,
    this.isLoading = false,
    this.lastViewedIndex,
    this.hideEventInfo = false,
    this.savedAnalysisData,
    this.isActivePage = false,
    this.allowGameCopy = true,
    this.allowGameSave = true,
    this.allowGameLike = true,
  });

  @override
  ConsumerState<_AppBar> createState() => _AppBarState();

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);
}

bool _isLikeableGameSource(GameSource source) =>
    source == GameSource.supabase ||
    source == GameSource.gamebase ||
    source == GameSource.twic ||
    // Games opened from a library database or the Liked Games folder are
    // saved analyses; their like identity is the original sourceGameId
    // (see GamesTourModel.likeId), so they like/unlike like everywhere else.
    // Own-database games are excluded separately in _isOwnDatabaseBoardGame.
    source == GameSource.savedAnalysis;

/// True when [game], on the board page at [index], was opened from one of
/// the user's own library databases. Those games are not double-tap-likeable:
/// the game is already curated into the library, and a like would only
/// mirror it into the Liked Games folder as a confusing duplicate.
///
/// Games opened from the Liked Games folder itself (My Likes) keep the
/// gesture so double-tap-unlike still works there, and shared/subscribed
/// databases (read-only, [SavedAnalysisData.analysisId] == null) are not
/// the user's own, so they stay likeable too.
bool _isOwnDatabaseBoardGame(WidgetRef ref, GamesTourModel game, int index) {
  if (game.source != GameSource.savedAnalysis) return false;
  final saved = ref
      .read(
        chessBoardScreenProviderNew(
          ChessBoardProviderParams(game: game, index: index),
        ).notifier,
      )
      .savedAnalysisData;
  if (saved?.analysisId == null) return false;
  final likedFolderId = ref.read(likedGamesFolderProvider).valueOrNull?.id;
  // Fail closed: if the Liked Games folder is unknown we cannot prove the
  // game came from it, and every own-library open carries a folderId.
  return likedFolderId == null || saved!.folderId != likedFolderId;
}

bool _shareGameNeedsTerminalPosition(GameSource source) {
  return source == GameSource.gamebase || source == GameSource.openingExplorer;
}

bool _isAnalysisAtFinishedSharePosition({
  required AnalysisBoardState analysisState,
  required GamesTourModel game,
}) {
  final analysisGame = analysisState.game;
  if (analysisGame == null || !game.gameStatus.isFinished) return false;

  // Result-based king effects are only valid on the original mainline.
  if (analysisState.movePointer.length != 1) return false;

  final currentMainlineIndex = analysisState.movePointer[0];
  final totalMainlineMoves = analysisGame.mainline.length;
  if (totalMainlineMoves == 0 ||
      currentMainlineIndex != totalMainlineMoves - 1) {
    return false;
  }

  // Live games must never show finished-result effects.
  if (analysisGame.isLiveGame) return false;

  // Some remote sources can report a finished result while the line/FEN is
  // truncated, so require a true terminal position for those sources.
  if (_shareGameNeedsTerminalPosition(game.source)) {
    return analysisState.position.isGameOver;
  }

  return true;
}

bool _isSnapshotAtFinishedSharePosition({
  required GameShareSnapshot snapshot,
  required GamesTourModel game,
}) {
  if (!game.gameStatus.isFinished) return false;

  if (snapshot.currentMoveIndex < 0 ||
      snapshot.currentMoveIndex != snapshot.moveSans.length - 1) {
    return false;
  }

  if (!_shareGameNeedsTerminalPosition(game.source)) {
    return true;
  }

  try {
    return Chess.fromSetup(Setup.parseFen(snapshot.positionFen)).isGameOver;
  } catch (_) {
    return false;
  }
}

class _AppBarState extends ConsumerState<_AppBar> {
  BoardGameMenuController? _menuHost;
  bool _boardMenuOpen = false;
  bool _overflowMenuOpen = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final host = BoardGameMenuHost.maybeOf(context);
    if (identical(host, _menuHost)) return;
    _menuHost?.detach(this);
    _menuHost = host;
    host?.attach(this, _openBoardMenu);
  }

  @override
  void dispose() {
    _menuHost?.detach(this);
    if (_boardMenuOpen || _overflowMenuOpen) _ChessBoardPopupState.markClosed();
    super.dispose();
  }

  List<PopupMenuEntry<String>> _menuItems(BuildContext menuContext) {
    final params = ChessBoardProviderParams(
      game: widget.game,
      index: widget.currentGameIndex,
    );
    return chessBoardContextMenuItems(
      menuContext,
      videoSession: EventVideoScope.sessionOf(context),
      analysisCleared:
          ref
              .read(chessBoardScreenProviderNew(params))
              .valueOrNull
              ?.analysisState
              .game
              ?.analysisCleared ??
          false,
      allowCopyPgn: widget.allowGameCopy,
      allowAttachVideo:
          ref.read(gameVideoAttachRightProvider(_videoRightKey)).valueOrNull ??
          false,
    );
  }

  /// A live broadcast is in nobody's collection yet; only staff attach there.
  ({String gameId, String? pgn}) get _videoRightKey => (
    gameId: widget.game.gameId,
    pgn:
        widget.game.gameStatus.isFinished ||
            widget.game.source != GameSource.supabase
        ? widget.game.pgn
        : null,
  );

  Future<void> _selectMenuAction(String value) async {
    if (!mounted || !widget.isActivePage || widget.isLoading) return;
    switch (value) {
      case 'flip_board':
        ref
            .read(
              chessBoardScreenProviderNew(
                ChessBoardProviderParams(
                  game: widget.game,
                  index: widget.currentGameIndex,
                ),
              ).notifier,
            )
            .flipBoard();
      case 'share':
        await shareGameBtnClicked();
      case 'copy_pgn':
        if (widget.allowGameCopy) copyPgnBtnClicked();
      case 'attach_video':
        if (!await requireFullAuthGuard(context) || !mounted) return;
        final videoGame = await _resolveAppBarShareData();
        if (!mounted) return;
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => GameVideoSubmissionScreen(
              gameId: widget.game.gameId,
              pgn: videoGame.pgn,
            ),
          ),
        );
      case 'watch':
        await _watchInFeed();
      case 'board_settings':
        final allowed = await requireFullAuthGuard(context);
        if (!allowed || !mounted) return;
        await Navigator.of(
          context,
        ).push(SettingsPage.route(initiallyExpanded: SettingsSection.board));
      case 'clear_analysis':
        await _toggleAnalysis();
      case 'enable_video':
      case 'disable_video':
        EventVideoScope.sessionOf(context)?.toggle();
    }
  }

  /// A hold on the board: the board's menu, at the finger.
  Future<void> _openBoardMenu(Offset globalPosition) async {
    if (!mounted ||
        widget.isLoading ||
        !widget.isActivePage ||
        _boardMenuOpen ||
        _overflowMenuOpen ||
        _ChessBoardPopupState.isAnyPopupOpen) {
      return;
    }
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final point = overlay.globalToLocal(globalPosition);
    _boardMenuOpen = true;
    await _showBoardMenu(
      RelativeRect.fromRect(point & Size.zero, Offset.zero & overlay.size),
      color: context.colors.surfaceRecessed,
    );
  }

  /// The app bar's three dots: the same menu, hung from the button as a
  /// [PopupMenuButton] hangs it.
  Future<void> _openOverflowMenu(BuildContext buttonContext) async {
    if (!mounted ||
        widget.isLoading ||
        _boardMenuOpen ||
        _overflowMenuOpen ||
        _ChessBoardPopupState.isAnyPopupOpen) {
      return;
    }
    final button = buttonContext.findRenderObject();
    final overlay = Navigator.of(
      buttonContext,
    ).overlay?.context.findRenderObject();
    if (button is! RenderBox || overlay is! RenderBox) return;
    _overflowMenuOpen = true;
    await _showBoardMenu(
      RelativeRect.fromRect(
        Rect.fromPoints(
          button.localToGlobal(Offset.zero, ancestor: overlay),
          button.localToGlobal(
            button.size.bottomRight(Offset.zero),
            ancestor: overlay,
          ),
        ),
        Offset.zero & overlay.size,
      ),
      // Phones keep the theme's menu tone, tablets the recessed one their
      // overlay menu had.
      color: ResponsiveHelper.isTablet ? context.colors.surfaceRecessed : null,
    );
  }

  /// The board menu on the popups' glass ([showTabletSafeMenu]): a route
  /// over a plain dim, which on tablets ignores the phantom tap that follows
  /// an open. Either opener has set its flag; both are cleared here.
  Future<void> _showBoardMenu(RelativeRect position, {Color? color}) async {
    _ChessBoardPopupState.markOpen();
    // Tablets get theirs from the menu itself.
    if (!ResponsiveHelper.isTablet) HapticFeedback.selectionClick();
    String? selected;
    try {
      selected = await showTabletSafeMenu<String>(
        context: context,
        position: position,
        color: color,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        items: _menuItems(context),
      );
    } finally {
      _boardMenuOpen = false;
      _overflowMenuOpen = false;
      _ChessBoardPopupState.markClosed();
    }
    if (mounted && selected != null) await _selectMenuAction(selected);
  }

  Future<void> _showSaveAnalysisDialog() async {
    final allowed = await requireFullAuthGuard(context);
    if (!allowed) return;
    if (!mounted) return;

    final params = ChessBoardProviderParams(
      game: widget.game,
      index: widget.currentGameIndex,
    );
    final boardState = ref.read(chessBoardScreenProviderNew(params));

    if (!boardState.hasValue || boardState.value == null) {
      showAppSnack(context, 'Please wait for the game to load');
      return;
    }

    await showSaveAnalysisSheet(
      context: context,
      state: boardState.value!,
      params: params,
    );
  }

  Future<String?> _fetchGamebaseSharePgn(String gameId) async {
    try {
      final gameWithPgn = await ref
          .read(gamebaseRepositoryProvider)
          .getGameWithPgn(gameId);
      if (gameWithPgn == null) return null;

      final built = buildPgnFromGamebaseData(gameWithPgn.data);
      final raw = gameWithPgn.pgn;
      for (final candidate in [built, raw]) {
        final trimmed = candidate?.trim();
        if (trimmed != null && trimmed.isNotEmpty) {
          return trimmed;
        }
      }
    } catch (_) {
      // Best-effort only. The caller falls back to a header-only PGN.
    }
    return null;
  }

  Future<ResolvedGameShareData> _resolveAppBarShareData({
    bool captureBoardImage = false,
  }) async {
    final params = ChessBoardProviderParams(
      game: widget.game,
      index: widget.currentGameIndex,
    );
    final boardState = ref.read(chessBoardScreenProviderNew(params));
    final state = boardState.valueOrNull;
    final analysisGame = state?.analysisState.game;
    // Read before the PGN awaits below: `ref` throws once this app bar is
    // disposed, and a share tapped just before a page swipe would otherwise
    // fail the whole resolve instead of degrading to the rebuilt board.
    final boardBoundaryKey = ref.read(boardShareBoundaryKeyProvider);
    final reviewState = ref.read(mobileGameReviewProvider(params));
    final liveReport =
        reviewState.reportState.status == GameReportStatus.completed
        ? reviewState.reportState.report
        : null;
    // Live report → session cache → durable store so Copy/Share PGN still
    // hydrates after a cold start once Game Analysis has finished once.
    final viewSession = ref.read(
      analysisViewSessionProvider(widget.game.gameId),
    );
    final analysisCleared = !viewSession.showReport(
      rawPgn: false,
      analysisCleared: analysisGame?.analysisCleared ?? false,
    );
    final completedReport = analysisCleared
        ? null
        : await resolveCompletedGameAnalysisReport(
            analysisGame: analysisGame,
            liveReport: liveReport,
          );
    // Report first, then the reader's own Annotate glyphs over the top — the
    // PGN that leaves the app carries both, so a hand-applied `!!` survives
    // Copy PGN, Share PGN and the GIF render instead of dying with the session.
    final exportAnalysisGame = analysisGame == null
        ? null
        : hydrateGameAnnotationsForExport(
            analysisGame,
            report: completedReport,
            userMoveNags: state?.moveNags ?? const <String, List<int>>{},
          );

    final pgn = await resolveGameSharePgn(
      game: widget.game,
      analysisGame: exportAnalysisGame,
      savedAnalysisData: widget.savedAnalysisData,
      fetchSupabasePgn: (gameId) async {
        try {
          return await ref.read(gameRepositoryProvider).getGamePgn(gameId);
        } catch (_) {
          return null;
        }
      },
      fetchGamebasePgn: _fetchGamebaseSharePgn,
    );

    final snapshot = buildGameShareSnapshot(
      game: widget.game,
      pgn: pgn,
      state: state,
    );

    final boardReady = state != null && !state.isLoadingMoves;
    // pixelRatio 3 matches the share card's own capture ratio, so the board
    // lands roughly 1:1 in the exported PNG with no resample softening.
    final boardImageBytes = boardReady && captureBoardImage && mounted
        ? await captureBoundaryPng(boardBoundaryKey, pixelRatio: 3)
        : null;
    final isAtGameEnd = boardReady
        ? _isAnalysisAtFinishedSharePosition(
            analysisState: state.analysisState,
            game: widget.game,
          )
        : _isSnapshotAtFinishedSharePosition(
            snapshot: snapshot,
            game: widget.game,
          );
    return ResolvedGameShareData(
      pgn: pgn,
      shareUrl: buildGameShareUrl(
        game: widget.game,
        savedAnalysisData: widget.savedAnalysisData,
      ),
      snapshot: snapshot,
      evaluation: boardReady ? state.evaluation : null,
      mate: boardReady ? state.mate ?? 0 : 0,
      isFlipped: boardReady ? state.isBoardFlipped : false,
      isAtGameEnd: isAtGameEnd,
      boardImageBytes: boardImageBytes,
    );
  }

  /// From the tap until the Feed it opened closes: a second tap (the tablet
  /// menu's rows stay live while it fades out) opens nothing more.
  bool _openingWatch = false;

  /// Watch: Feed opened on this game as its first post, the feed carrying on
  /// after it ([FeedScreen.watch]). The moves are the ones Share and Copy PGN hand out (the
  /// game's mainline with its report and the reader's glyphs); a game with
  /// no move yet has nothing to play. The post's Analyze comes back here.
  Future<void> _watchInFeed() async {
    if (_openingWatch) return;
    _openingWatch = true;
    try {
      // Read before the PGN awaits below, for the game the menu was opened
      // on. The post offers what this board does: no Like where the board
      // takes none, no Save where it keeps the moves in.
      final game = widget.game;
      final likeable =
          widget.allowGameLike &&
          _isLikeableGameSource(game.source) &&
          !_isOwnDatabaseBoardGame(ref, game, widget.currentGameIndex);
      final exportable = widget.allowGameSave;
      // No Spoilers, as this board applies it: no evaluation for a broadcast
      // game, and no result for a finished one until it is revealed here.
      final spoilers = ref.read(eventNoSpoilersProvider(game.tourId));
      final hideEvaluation =
          game.source == GameSource.supabase &&
          shouldHideEventEvaluation(
            isBroadcastGame: true,
            spoilerState: spoilers,
          );
      final hideResult =
          game.gameStatus != GameStatus.ongoing &&
          game.gameStatus != GameStatus.unknown &&
          (spoilers.isLoading || spoilers.enabled) &&
          !ref.read(eventNoSpoilersRevealedGamesProvider).contains(game.gameId);
      final route = _BoardRouteScope.routeOf(context);
      final resolved = await _resolveAppBarShareData();
      // The board is still what the viewer sees: Feed's Analyze comes back
      // to the route under it, which must be this board.
      if (!mounted || !(route?.isCurrent ?? false)) return;
      // A board-editor game takes the reader's moves past its end into its
      // mainline; those are not the game.
      final extendable =
          game.source == GameSource.boardEditor ||
          game.roundId == 'board_editor';
      final lead = feedWatchItem(
        game,
        extendable ? feedRecordedPgn(game.pgn, resolved.pgn) : resolved.pgn,
        likeable: likeable,
        exportable: exportable,
        hideEvaluation: hideEvaluation,
        hideResult: hideResult,
      );
      if (lead == null) {
        showAppSnack(context, 'No moves to watch yet');
        return;
      }
      await FeedScreen.watch(context, lead);
    } catch (error) {
      debugPrint('[Board] Watch failed: $error');
      if (!mounted) return;
      showAppSnack(
        context,
        userFacingError(error, fallback: "Couldn't open this game in Feed"),
        tone: AppSnackTone.danger,
      );
    } finally {
      _openingWatch = false;
    }
  }

  void copyPgnBtnClicked() async {
    if (!await ensurePgnCopyAccess(context, returnTo: 'chessboard') ||
        !mounted) {
      return;
    }
    try {
      final resolved = await _resolveAppBarShareData();
      if (resolved.pgn.trim().isEmpty) {
        if (!mounted) return;
        showAppSnack(context, 'No PGN available for this game');
        return;
      }
      await Clipboard.setData(
        ClipboardData(text: canonicalizePgnForExport(resolved.pgn)),
      );
      HapticFeedback.lightImpact();
      if (!mounted) return;
      showAppSnack(context, 'PGN copied to clipboard');
    } catch (e) {
      if (!mounted) return;
      showAppSnack(context, 'Failed to copy PGN', tone: AppSnackTone.danger);
    }
  }

  Future<void> shareGameBtnClicked() async {
    try {
      final resolved = await _resolveAppBarShareData(captureBoardImage: true);
      if (!mounted) return;
      await pushGameShareScreen(
        context: context,
        game: widget.game,
        shareData: resolved,
      );
    } catch (_) {
      if (!mounted) return;
      showAppSnack(
        context,
        'Failed to prepare game share',
        tone: AppSnackTone.danger,
      );
    }
  }

  void _showEventInfoSheet(BuildContext context, WidgetRef ref, String? pgn) {
    // On tablets, use custom barrier with timing guard to prevent phantom tap dismissals
    // while still allowing intentional taps to dismiss after a delay.
    if (ResponsiveHelper.isTablet) {
      _ChessBoardPopupState.markOpen();
      final openedAt = DateTime.now();
      const minOpenDuration = Duration(milliseconds: 600);

      // The one sheet route: the glass scrim, the sheet spring.
      showGlassModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        constraints: ResponsiveHelper.bottomSheetConstraints,
        isDismissible: false, // We handle dismissal ourselves with timing guard
        enableDrag: true,
        builder: (sheetContext) => _TabletSafeBottomSheet(
          openedAt: openedAt,
          minOpenDuration: minOpenDuration,
          child: _EventInfoSheet(game: widget.game, pgn: pgn),
        ),
      ).then((_) {
        _ChessBoardPopupState.markClosed();
      });
    } else {
      showGlassModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        constraints: ResponsiveHelper.bottomSheetConstraints,
        builder: (context) => _EventInfoSheet(game: widget.game, pgn: pgn),
      );
    }
  }

  Widget _buildSaveButton() {
    final params = ChessBoardProviderParams(
      game: widget.game,
      index: widget.currentGameIndex,
    );

    // Watch autoSaveStatus — this also triggers rebuilds after
    // attachSavedAnalysisId emits AutoSaveStatus.saved.
    final autoSaveStatus = ref.watch(
      chessBoardScreenProviderNew(params).select(
        (state) => state.valueOrNull?.autoSaveStatus ?? AutoSaveStatus.idle,
      ),
    );

    final anchor = ref.read(likeFlightAnchorProvider);
    final isLiked = ref.watch(isGameLikedProvider(widget.game.likeId));

    return ValueListenableBuilder<LikeFlightPhase>(
      valueListenable: anchor.phase,
      builder: (context, phase, __) {
        // Inner save-state icon: idle disk / saving spinner / saved check.
        // Each variant carries a stable ValueKey so AnimatedSwitcher knows
        // they're distinct children and crossfades+scales between them
        // instead of hard-swapping. Removes the flicker that used to make
        // save → saved → idle feel like three separate icons.
        final Widget innerIcon;
        switch (autoSaveStatus) {
          case AutoSaveStatus.saving:
            innerIcon = SizedBox(
              key: const ValueKey('save-spinner'),
              width: 20.sp,
              height: 20.sp,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation(
                  context.colors.textPrimary.withValues(alpha: 0.7),
                ),
              ),
            );
            break;
          case AutoSaveStatus.saved:
            innerIcon = Icon(
              Icons.check_circle_outline_rounded,
              key: const ValueKey('save-check'),
              color: context.colors.accentText,
              size: 20.sp,
            );
            break;
          case AutoSaveStatus.idle:
            innerIcon = Icon(
              Icons.save_outlined,
              key: const ValueKey('save-disk'),
              color: context.colors.textPrimary,
              size: 20.sp,
            );
            break;
        }

        final animatedInner = AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          switchInCurve: Curves.easeOutBack,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) {
            return FadeTransition(
              opacity: animation,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.7, end: 1.0).animate(animation),
                child: child,
              ),
            );
          },
          child: innerIcon,
        );

        // Heart badge fades + scales in/out smoothly when isLiked toggles.
        // The outer scale uses Curves.easeOutBack so the badge sticks the
        // landing with a tiny overshoot — same physics feel the flying
        // heart had, no hard pop at the end of the flight.
        //
        // While a like flight is in progress (bursting/flying) the badge is
        // kept hidden so the big flying heart is the ONLY heart on screen —
        // no "two hearts" overlap. The flying heart docks onto this badge's
        // exact rect, then on `landed` the badge appears INSTANTLY
        // (Duration.zero) so the docked-heart → badge handoff is seamless
        // (same glyph, same size, same spot). The optimistic `isLiked` flips
        // true early, so gating on phase is what keeps the badge hidden until
        // the flying heart actually arrives.
        final inFlight =
            phase == LikeFlightPhase.bursting ||
            phase == LikeFlightPhase.flying;
        final justLanded = phase == LikeFlightPhase.landed;
        final showBadge = isLiked && !inFlight;
        final heartBadge = AnimatedScale(
          scale: showBadge ? 1.0 : 0.0,
          duration: justLanded
              ? Duration.zero
              : const Duration(milliseconds: 320),
          curve: Curves.easeOutBack,
          child: AnimatedOpacity(
            opacity: showBadge ? 1.0 : 0.0,
            duration: justLanded
                ? Duration.zero
                : const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            child: Icon(
              Icons.favorite_rounded,
              size: 11.sp,
              color: context.colors.danger,
            ),
          ),
        );

        final stack = Stack(
          clipBehavior: Clip.none,
          children: [
            animatedInner,
            Positioned(
              right: -4.sp,
              bottom: -4.sp,
              // Key sits ABOVE the AnimatedScale on purpose: the badge is
              // scaled to 0 while hidden during flight, and a key INSIDE the
              // scale would have `localToGlobal` collapse to the transform
              // origin (scale-0 maps every child point to center), giving the
              // flight a wrong dock target. Measuring the un-transformed box
              // here yields the badge's true rect even while it's invisible.
              child: KeyedSubtree(
                key: widget.isActivePage ? anchor.heartBadgeKey : null,
                child: heartBadge,
              ),
            ),
          ],
        );

        // When the heart just landed, give the whole slot a one-shot pulse
        // so the badge's arrival reads as a continuation of the flight
        // instead of a sudden appearance. The const ValueKey keeps the
        // Animate state alive across rebuilds inside the same `landed`
        // window so the pulse runs once, not on every rebuild.
        final landed = phase == LikeFlightPhase.landed;
        final pulsing = landed
            ? stack
                  .animate(key: const ValueKey('save-button-landed-pulse'))
                  .scaleXY(
                    begin: 1.28,
                    end: 1.0,
                    duration: 360.ms,
                    curve: Curves.easeOutBack,
                  )
            : stack;

        // Header action stays the save icon at all times — a double-tap
        // like is represented only by the small red badge above. The
        // flight phase still uses the keyed slot as its target.
        return IconButton(
          icon: KeyedSubtree(
            key: widget.isActivePage ? anchor.saveButtonKey : null,
            child: pulsing,
          ),
          tooltip: 'Save analysis',
          onPressed: widget.isLoading ? null : _showSaveAnalysisDialog,
        );
      },
    );
  }

  Future<void> _toggleAnalysis() async {
    final params = ChessBoardProviderParams(
      game: widget.game,
      index: widget.currentGameIndex,
    );
    final notifier = ref.read(chessBoardScreenProviderNew(params).notifier);
    final cleared =
        ref
            .read(chessBoardScreenProviderNew(params))
            .valueOrNull
            ?.analysisState
            .game
            ?.analysisCleared ??
        false;
    HapticFeedback.selectionClick();
    if (cleared) {
      await notifier.restoreAnalysis();
      return;
    }
    final confirmed =
        await _showAnalysisConfirmationDialog(
          context: context,
          title: 'Clear analysis?',
          message:
              'Remove all variations, comments, and annotations from this game? You can bring them back with Restore Analysis. Live engine analysis will stay on.',
          confirmLabel: 'Clear',
          confirmColor: context.colors.danger,
        ) ??
        false;
    if (!confirmed || !mounted) return;
    GameReviewSheetScope.maybeOf(context)?.target.value = null;
    await notifier.clearUserAnalysis();
  }

  @override
  Widget build(BuildContext context) {
    // Resolved before the menu opens, so the entry never pops in late.
    ref.watch(gameVideoAttachRightProvider(_videoRightKey));
    // Watch the board state for PGN data
    final params = ChessBoardProviderParams(
      game: widget.game,
      index: widget.currentGameIndex,
    );
    final infoSheetPgn =
        ref.watch(
          chessBoardScreenProviderNew(
            params,
          ).select((state) => state.valueOrNull?.pgnData),
        ) ??
        widget.game.pgn;

    // Debug: Log when AppBar rebuilds on tablets while popup is open
    if (ResponsiveHelper.isTablet && _ChessBoardPopupState.isAnyPopupOpen) {
      debugPrint(
        '⚠️ TABLET APPBAR REBUILD while popup open: gameIndex=${widget.currentGameIndex}',
      );
    }

    // Screenshot -> open the branded game-share preview (same flow as the
    // 3-dots "Share Game" action). Only the active PageView page listens;
    // adjacent pre-built pages and the loading skeleton stay inert.
    // Its own layer: page repaints (the clock, engine lines) skip it.
    return RepaintBoundary(
      child: ScreenshotShareNudge(
        enabled: widget.isActivePage && !widget.isLoading,
        onShare: shareGameBtnClicked,
        child: AppBar(
          elevation: 0,
          backgroundColor: context.colors.background,
          surfaceTintColor: context.colors.background,
          // Every pushed page's back ([PageBackButton]): the one glyph, size
          // and x, at the leading inset.
          leadingWidth:
              SearchHeaderMetrics.leadingInset + SearchHeaderMetrics.backTarget,
          titleSpacing: 4.sp,
          leading: Padding(
            padding: EdgeInsetsDirectional.only(
              start: SearchHeaderMetrics.leadingInset,
            ),
            child: Center(
              child: PageBackButton(
                key: const ValueKey('board_back'),
                onPressed: () => Navigator.pop(context, widget.lastViewedIndex),
              ),
            ),
          ),
          title: widget.hideEventInfo
              ? Text(
                  'Analysis Board',
                  style: TextStyle(
                    color: context.colors.textPrimary,
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w600,
                  ),
                )
              : _GameSelectionDropdown(
                  key: e2eKey(E2eIds.boardGameSelector),
                  games: widget.games,
                  currentGameIndex: widget.currentGameIndex,
                  isLoading: widget.isLoading,
                ),
          actions: [
            // Right after a fresh like, these action icons hand over to the tag
            // chip (see [LikeTagChip] / tagChipOfferProvider) via a spring-driven
            // width hand-off — icons peel away right→left while the chip grows in
            // from the right — then run in reverse when the chip resolves/elapses.
            _TagAwareAppBarActions(
              isActivePage: widget.isActivePage,
              actions: <Widget>[
                // Event info button (hidden when navigating from library for position analysis)
                // Uses delayed show on tablets to prevent phantom tap dismissals
                if (!widget.hideEventInfo)
                  IconButton(
                    icon: Icon(
                      Icons.info_outline_rounded,
                      color: context.colors.textPrimary,
                      size: 20.sp,
                    ),
                    tooltip: 'Event info',
                    onPressed: widget.isLoading
                        ? null
                        : () => _showEventInfoSheet(context, ref, infoSheetPgn),
                  ),
                // Save Analysis button — with auto-save status animation for library games
                if (widget.allowGameSave) _buildSaveButton(),
                // 3-dot menu: the board menu on glass. Tablets hold off the
                // phantom tap that follows an open (showTabletSafeMenu).
                Builder(
                  builder: (buttonContext) => IconButton(
                    icon: Icon(
                      Icons.more_vert,
                      color: context.colors.textPrimary,
                      size: 22.sp,
                    ),
                    tooltip: MaterialLocalizations.of(context).showMenuTooltip,
                    onPressed: widget.isLoading
                        ? null
                        : () => _openOverflowMenu(buttonContext),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Choreographs the AppBar's hand-over between its action [actions] and the
/// post-like [LikeTagChip].
///
/// Rather than cross-fading the whole cluster as one blob, a single spring
/// ([motor]'s [SingleMotionBuilder], zero-bounce so the width can't overshoot)
/// runs from 0 (icons) to 1 (chip). Off that one progress value:
///   * the action icons collapse their footprint and peel away right→left in a
///     quick stagger — the rightmost clears first, opening the lane the chip
///     slides in from;
///   * the chip's footprint grows in lock-step from the right edge, so the
///     row's total width moves *monotonically* from icons-width to chip-width.
/// Because the cluster's width changes smoothly every frame, the AppBar
/// re-lays-out its title and the game-selector chip on the left glides to its
/// new position with no snap. Reverse runs the same spring backwards when the
/// offer closes (tag picked or countdown elapsed).
///
/// Listens to the shared [tagChipOfferProvider] (the bridge the board's
/// double-tap handler writes to on heart-land). Gated on [isActivePage] so only
/// the foreground board's toolbar reacts inside the games PageView.
class _TagAwareAppBarActions extends ConsumerStatefulWidget {
  const _TagAwareAppBarActions({
    required this.isActivePage,
    required this.actions,
  });

  final bool isActivePage;
  final List<Widget> actions;

  @override
  ConsumerState<_TagAwareAppBarActions> createState() =>
      _TagAwareAppBarActionsState();
}

class _TagAwareAppBarActionsState
    extends ConsumerState<_TagAwareAppBarActions> {
  /// Retained through the exit spring so the chip can animate *out* after its
  /// offer has already closed; released once the spring settles back at rest.
  TagOffer? _lastOffer;

  @override
  Widget build(BuildContext context) {
    final controller = ref.read(tagChipOfferProvider);
    return ValueListenableBuilder<TagOffer?>(
      valueListenable: controller.current,
      builder: (context, offer, _) {
        if (offer != null) _lastOffer = offer;
        final showChip = widget.isActivePage && offer != null;
        final effective = showChip ? offer : _lastOffer;

        return SingleMotionBuilder(
          // Zero-bounce smooth spring: the cluster width must not overshoot, or
          // the title chip on the left would jitter as it re-lays-out. A touch
          // longer than the iOS default for a calmer, more deliberate hand-off.
          motion: const CupertinoMotion.smooth(
            duration: Duration(milliseconds: 460),
          ),
          value: showChip ? 1.0 : 0.0,
          onAnimationStatusChanged: (status) {
            // Settled back at rest after an exit → fully release the chip so it
            // unmounts (disposes its countdown + overlay).
            if (!showChip &&
                status == AnimationStatus.dismissed &&
                _lastOffer != null) {
              setState(() => _lastOffer = null);
            }
          },
          builder: (context, t, _) =>
              _build(context, t.clamp(0.0, 1.0), effective),
        );
      },
    );
  }

  Widget _build(BuildContext context, double t, TagOffer? offer) {
    // True rest with no live offer: render the plain action row untouched so
    // nothing about hit-testing (esp. the tablet-safe popup) changes.
    if (offer == null && t <= 0.0001) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(width: 4.sp),
          ...widget.actions,
          SizedBox(width: 4.sp),
        ],
      );
    }

    // One eased progress shared by both sides so their footprints are
    // complementary → the total width interpolates straight from icons to chip.
    final r = Curves.easeInOutCubic.transform(t);
    final iconsFactor = 1.0 - r;
    final chipFactor = r;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // A small, growing gap so the arriving chip never crowds the title chip.
        SizedBox(width: 4.sp + 6.w * r),
        if (iconsFactor > 0.001)
          ClipRect(
            child: Align(
              // Clip from the right so the rightmost icon is hidden first —
              // matching the right→left peel of the staggered fades below.
              alignment: Alignment.centerLeft,
              widthFactor: iconsFactor,
              heightFactor: 1.0,
              child: _StaggeredActions(progress: r, items: widget.actions),
            ),
          ),
        if (offer != null && chipFactor > 0.001)
          ClipRect(
            child: Align(
              // Reveal from the right edge so the chip reads as emerging from
              // where the toolbar lived, growing leftward into place.
              alignment: Alignment.centerRight,
              widthFactor: chipFactor,
              heightFactor: 1.0,
              child: Opacity(
                // Fade slightly ahead of the width reveal so the chip reads as
                // a solid object arriving, not a thin sliver being unmasked.
                opacity: Curves.easeOut.transform(
                  ((r - 0.25) / 0.75).clamp(0.0, 1.0),
                ),
                child: Padding(
                  padding: EdgeInsets.only(right: 8.w),
                  child: LikeTagChip(
                    key: ValueKey<int>(offer.token),
                    offer: offer,
                  ),
                ),
              ),
            ),
          ),
        SizedBox(width: 4.sp),
      ],
    );
  }
}

/// Lays the AppBar [items] in a row and, as [progress] (0→1) advances, peels
/// them away right→left: each fades, shrinks and drifts a hair, the rightmost
/// leading the wave. At rest (progress 0) every item is identity — untouched
/// and fully interactive. Transforms are paint-only, so the row keeps a stable
/// layout width and the footprint collapse is owned solely by the parent's
/// [Align.widthFactor].
class _StaggeredActions extends StatelessWidget {
  const _StaggeredActions({required this.progress, required this.items});

  final double progress;
  final List<Widget> items;

  @override
  Widget build(BuildContext context) {
    final n = items.length;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [for (var i = 0; i < n; i++) _peel(i, n, items[i])],
    );
  }

  Widget _peel(int i, int n, Widget child) {
    if (progress <= 0.0) return child; // rest: untouched + tappable
    // Position counted from the right; the rightmost (0) leaves first.
    final fromRight = n - 1 - i;
    const window = 0.34;
    final start = fromRight * 0.07;
    final local = ((progress - start) / window).clamp(0.0, 1.0);
    final gone = Curves.easeIn.transform(local); // 0 = visible, 1 = gone
    final vis = 1.0 - gone;
    return Opacity(
      opacity: vis,
      child: Transform.translate(
        offset: Offset(gone * 7.w, 0),
        child: Transform.scale(scale: 1.0 - 0.3 * gone, child: child),
      ),
    );
  }
}

/// Wrapper for bottom sheets on tablets that adds a timing-guarded barrier.
/// This prevents phantom tap dismissals while still allowing intentional taps
/// to dismiss the sheet after a delay.
class _TabletSafeBottomSheet extends StatelessWidget {
  final Widget child;
  final DateTime openedAt;
  final Duration minOpenDuration;

  const _TabletSafeBottomSheet({
    required this.child,
    required this.openedAt,
    required this.minOpenDuration,
  });

  bool _canDismiss() {
    final elapsed = DateTime.now().difference(openedAt);
    return elapsed >= minOpenDuration;
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // Custom barrier with timing guard - positioned behind the sheet
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (_canDismiss()) {
                Navigator.of(context).pop();
              } else {
                debugPrint(
                  '🛡️ TABLET SHEET: barrier tap blocked - opened too recently',
                );
              }
            },
            child: Container(color: Colors.transparent),
          ),
        ),
        // The actual bottom sheet content
        Align(alignment: Alignment.bottomCenter, child: child),
      ],
    );
  }
}

/// Wrapper widget that absorbs horizontal drag gestures on tablets to prevent
/// PageView interference from closing popup menus prematurely.
/// On mobile, this is a pass-through (returns child directly).
/// Also tracks popup open/close state globally to defer rebuilds.
class _TabletPopupMenuWrapper extends StatefulWidget {
  final Widget child;

  const _TabletPopupMenuWrapper({required this.child});

  @override
  State<_TabletPopupMenuWrapper> createState() =>
      _TabletPopupMenuWrapperState();
}

class _TabletPopupMenuWrapperState extends State<_TabletPopupMenuWrapper>
    with WidgetsBindingObserver {
  bool _wasPopupOpen = false;
  bool _observing = false;

  @override
  void initState() {
    super.initState();
    if (ResponsiveHelper.isTablet) {
      WidgetsBinding.instance.addObserver(this);
      _observing = true;
    }
  }

  @override
  void dispose() {
    if (_observing) {
      WidgetsBinding.instance.removeObserver(this);
    }
    if (_wasPopupOpen) {
      _ChessBoardPopupState.markClosed();
    }
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    // Popup routes can change metrics; this helps track popup state
  }

  @override
  Widget build(BuildContext context) {
    if (!ResponsiveHelper.isTablet) {
      return widget.child;
    }

    // On tablets, wrap in:
    // 1. Listener to track taps without consuming them
    // 2. GestureDetector to absorb horizontal drags
    return Listener(
      onPointerDown: (_) {
        // When pointer goes down, mark that a popup might be opening
        // This helps protect against immediate rebuilds
        _ChessBoardPopupState.markOpen();
        _wasPopupOpen = true;

        // Schedule cleanup after a delay - gives time for popup to actually open
        Future.delayed(const Duration(milliseconds: 1500), () {
          if (!context.mounted || !_wasPopupOpen) return;
          // Check if there's still an open popup route
          final navigator = Navigator.of(context, rootNavigator: true);
          final hasPopupRoute = navigator.canPop();
          debugPrint(
            '🕐 TABLET WRAPPER CLEANUP: hasPopupRoute=$hasPopupRoute, isAnyPopupOpen=${_ChessBoardPopupState.isAnyPopupOpen}',
          );
          if (!hasPopupRoute && !_ChessBoardPopupState.isAnyPopupOpen) {
            debugPrint('🕐 TABLET WRAPPER: Resetting popup state');
            _wasPopupOpen = false;
            // Don't reset global state here - let the dropdown/popup handle it
            // _ChessBoardPopupState.markClosed();
          }
        });
      },
      behavior: HitTestBehavior.translucent,
      child: GestureDetector(
        onHorizontalDragStart: (_) {},
        onHorizontalDragUpdate: (_) {},
        onHorizontalDragEnd: (_) {},
        behavior: HitTestBehavior.translucent,
        child: widget.child,
      ),
    );
  }
}

/// Stadium-chip trigger for the game-switcher popdown in the app bar.
///
/// Purely a trigger + label: the panel itself is owned by
/// [_GameSwitcherController] at screen level (see [_GameSwitcherScope]), which
/// is what lets a selection switch pages without the panel — or its scroll
/// position — being torn down along with this app bar.
class _GameSelectionDropdown extends StatelessWidget {
  final List<GamesTourModel> games;
  final int currentGameIndex;
  final bool isLoading;

  const _GameSelectionDropdown({
    super.key,
    required this.games,
    required this.currentGameIndex,
    this.isLoading = false,
  });

  String _extractLastName(String fullName) {
    final name = fullName.trim();
    if (name.isEmpty) return fullName;

    // Handle "LastName, FirstName" format (common in chess)
    if (name.contains(',')) {
      final lastName = name.split(',').first.trim();
      if (lastName.isNotEmpty) return lastName;
    }

    // Suffixes to ignore when finding last name
    const suffixes = {
      'jr',
      'jr.',
      'sr',
      'sr.',
      'ii',
      'iii',
      'iv',
      'v',
      '2nd',
      '3rd',
      '4th',
      '5th',
    };

    final parts = name.split(' ').where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return fullName;
    if (parts.length == 1) return parts.first;

    // Find the last part that isn't a suffix
    for (int i = parts.length - 1; i >= 0; i--) {
      if (!suffixes.contains(parts[i].toLowerCase())) {
        return parts[i];
      }
    }

    return parts.last;
  }

  /// Rect of this chip in the panel host's coordinate space, used to hang the
  /// panel under it. Every page's app bar puts the chip in the same place, so
  /// the rect captured on open stays correct for the panel's whole lifetime.
  Rect? _anchorRect(BuildContext context, _GameSwitcherController switcher) {
    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.hasSize) return null;
    final space =
        switcher.panelSpaceKey.currentContext?.findRenderObject() as RenderBox?;
    return renderBox.localToGlobal(Offset.zero, ancestor: space) &
        renderBox.size;
  }

  @override
  Widget build(BuildContext context) {
    if (games.isEmpty) return const SizedBox.shrink();

    final switcher = _GameSwitcherScope.maybeOf(context);
    final currentGame = games[currentGameIndex.clamp(0, games.length - 1)];
    final displayText =
        '${_extractLastName(currentGame.whitePlayer.displayName)} vs '
        '${_extractLastName(currentGame.blackPlayer.displayName)}';
    final canOpen = switcher != null && games.length > 1 && !isLoading;

    Widget chip(bool isOpen) {
      return _GameChipButton(
        label: displayText,
        isOpen: isOpen,
        isLoading: isLoading,
        showChevron: games.length > 1,
        onTap: !canOpen
            ? null
            : () {
                final rect = _anchorRect(context, switcher);
                if (rect == null) return;
                switcher.toggle(rect);
              },
      );
    }

    if (switcher == null) return chip(false);

    return ListenableBuilder(
      listenable: switcher,
      builder: (context, _) => chip(switcher.isOpen),
    );
  }
}

/// Stadium-shaped chip button for game selection trigger
class _GameChipButton extends StatelessWidget {
  final String label;
  final bool isOpen;
  final bool isLoading;
  final bool showChevron;
  final VoidCallback? onTap;

  const _GameChipButton({
    required this.label,
    required this.isOpen,
    this.onTap,
    this.isLoading = false,
    this.showChevron = true,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        padding: EdgeInsets.symmetric(horizontal: 10.sp, vertical: 6.sp),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(100.br),
          color: isOpen
              ? kPrimaryColor.withValues(alpha: 0.15)
              : context.colors.textPrimary.withValues(alpha: 0.06),
          border: Border.all(
            color: isOpen
                ? kPrimaryColor.withValues(alpha: 0.4)
                : context.colors.textPrimary.withValues(alpha: 0.12),
            width: 1.0,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.max,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (isLoading) ...[
              SizedBox(
                width: 10.sp,
                height: 10.sp,
                child: CircularProgressIndicator(
                  strokeWidth: 1.5,
                  color: context.colors.accentText,
                ),
              ),
              SizedBox(width: 6.sp),
            ],
            // Game label ("Surname vs Surname"): one fixed size; a label too
            // wide for the chip fades at its end, never an ellipsis.
            Flexible(
              child: Text(
                label,
                style: AppTypography.textXsMedium.copyWith(
                  color: isOpen
                      ? context.colors.accentText
                      : context.colors.textPrimary,
                ),
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.fade,
                textAlign: TextAlign.center,
              ),
            ),
            // Chevron
            if (showChevron) ...[
              SizedBox(width: 4.sp),
              AnimatedRotation(
                turns: isOpen ? 0.5 : 0,
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOutCubic,
                child: Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: isOpen
                      ? context.colors.accentText
                      : context.colors.textPrimary.withValues(alpha: 0.7),
                  size: 16.ic,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The game switcher's popdown: a panel of the popups' frosted glass
/// ([PopupGlass]) hung from the app-bar chip, over the anchored menus' plain
/// dim ([AnchoredGlassDim]), which leaves the chip lit.
///
/// It opens at full strength, growing from just under its size; it closes
/// by folding up into the chip while its content fades. The glass is never
/// under an opacity: the frost would drop out.
class _GameDropdownOverlay extends StatelessWidget {
  /// Rect of the app-bar chip the panel hangs from, in this widget's own
  /// coordinate space (see [_GameSwitcherController.panelSpaceKey]).
  final Rect triggerRect;
  final double screenWidth;
  final double availableHeight;
  final Animation<double> animation;
  final List<GamesTourModel> games;
  final ChessboardView viewSource;
  final PlayerProfileDataSource playerProfileDataSource;
  final int currentGameIndex;
  final bool isLoading;
  final ValueChanged<int> onSelect;
  final VoidCallback onDismiss;

  const _GameDropdownOverlay({
    required this.triggerRect,
    required this.screenWidth,
    required this.availableHeight,
    required this.animation,
    required this.games,
    required this.viewSource,
    required this.playerProfileDataSource,
    required this.currentGameIndex,
    required this.isLoading,
    required this.onSelect,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    // Match the main board column exactly: same 16.sp side gutters used by
    // `_BoardWithSidebar` (`margin: EdgeInsets.symmetric(horizontal: 16.sp)`).
    // On tablet portrait the board is also constrained to min(85% width, 720)
    // and centered — mirror that so the popdown sits flush over the board.
    final isTablet = ResponsiveHelper.isTablet;
    final isTabletLandscape = isTablet && ResponsiveHelper.isLandscape;
    final isTabletPortrait = isTablet && !ResponsiveHelper.isLandscape;
    final double boardColumnWidth;
    if (isTabletPortrait) {
      boardColumnWidth = math.min(screenWidth * 0.85, 720.0);
    } else if (isTabletLandscape) {
      // Landscape board section is ~58% of width (see loading/tablet layout).
      boardColumnWidth = screenWidth * 0.58;
    } else {
      boardColumnWidth = screenWidth;
    }
    // Board content sits inset by 16.sp inside the column (eval bar + board).
    final horizontalMargin = 16.sp;
    final dropdownWidth = math.max(
      1.0,
      math.min(
        screenWidth - horizontalMargin * 2,
        math.max(280.0, boardColumnWidth - horizontalMargin * 2),
      ),
    );
    final leftOffset = ((screenWidth - boardColumnWidth) / 2 + horizontalMargin)
        .clamp(0.0, math.max(0.0, screenWidth - dropdownWidth))
        .toDouble();
    // Gap under the app-bar chip — tight so the panel visually continues
    // into the board area rather than floating mid-air.
    final topOffset = triggerRect.bottom + 6.sp;
    // Cap height so the panel does not swallow the whole board; keep enough
    // room for one full selector card + timeline.
    final maxPanelHeight = availableHeight.clamp(0.0, 420.0);

    // On tablets, we need to be more careful about gesture handling.
    // The PageView underneath can compete for gestures, causing the dropdown
    // to dismiss unexpectedly. We use a more robust barrier approach.
    Widget buildBarrier() {
      if (isTablet) {
        // On tablets, use opaque behavior to ensure we catch ALL taps on the barrier.
        // The deferToChild behavior was allowing taps to pass through the transparent
        // container, potentially causing unexpected dismissals.
        // Also absorb horizontal drags to prevent PageView from competing for gestures.
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            debugPrint('🔲 TABLET BARRIER TAP: calling onDismiss');
            onDismiss();
          },
          // Absorb horizontal drags on tablets to prevent PageView from
          // competing for gestures, which can cause premature dismissal.
          onHorizontalDragStart: (_) {
            debugPrint('🔲 TABLET BARRIER: horizontal drag absorbed');
          },
          onHorizontalDragUpdate: (_) {},
          onHorizontalDragEnd: (_) {},
          child: Container(
            color: Colors.black.withValues(alpha: 0.01),
          ), // Slightly visible for hit testing
        );
      }
      // On mobile, simple transparent barrier works fine
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onDismiss,
        child: Container(color: Colors.transparent),
      );
    }

    final content = _GameDropdownContent(
      key: boardGameDropdownContentTestKey,
      dropdownWidth: dropdownWidth,
      availableHeight: maxPanelHeight,
      animation: animation,
      games: games,
      viewSource: viewSource,
      playerProfileDataSource: playerProfileDataSource,
      currentGameIndex: currentGameIndex,
      isLoading: isLoading,
      onSelect: onSelect,
    );

    return Stack(
      children: [
        // The anchored menus' dim the glass is solved over: a plain tint
        // that follows the panel (repainted, never rebuilt), never a blur,
        // with the chip left lit so it reads as what the panel hangs from.
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: GlassScrimPainter(
                color: AnchoredGlassDim.colorOf(context),
                hole: RRect.fromRectAndRadius(
                  triggerRect,
                  Radius.circular(triggerRect.shortestSide / 2),
                ),
                progress: animation,
              ),
            ),
          ),
        ),
        Positioned.fill(child: buildBarrier()),
        Positioned(
          left: leftOffset,
          top: topOffset,
          child: Material(
            type: MaterialType.transparency,
            child: AnimatedBuilder(
              animation: animation,
              builder: (context, child) {
                final progress = animation.value.clamp(0.0, 1.0);
                final closing = animation.status == AnimationStatus.reverse;
                final scale = 0.95 + (progress * 0.05);
                return Transform(
                  alignment: Alignment.topCenter,
                  // Opening: the whole panel grows into place. Closing: it
                  // folds up into the chip, so nothing is left to vanish.
                  transform: Matrix4.diagonal3Values(
                    scale,
                    closing ? progress : scale,
                    1,
                  ),
                  child: child,
                );
              },
              child: GestureDetector(
                // Block taps from reaching the dismiss handler
                onTap: () {},
                // Also absorb horizontal drags on tablets to prevent any
                // gesture leakage to the PageView
                onHorizontalDragStart: isTablet ? (_) {} : null,
                onHorizontalDragUpdate: isTablet ? (_) {} : null,
                onHorizontalDragEnd: isTablet ? (_) {} : null,
                behavior: HitTestBehavior.opaque,
                // One backdrop filter, the panel's own: a move played on the
                // board underneath still shows through, as frost.
                child: PopupGlass(
                  width: dropdownWidth,
                  constraints: BoxConstraints(maxHeight: maxPanelHeight),
                  borderRadius: BorderRadius.circular(12.br),
                  tone: context.colors.surface,
                  page: AnchoredGlassDim.pageOf(context),
                  cover: AnchoredGlassDim.cover,
                  // The content fades only while the panel folds away (an
                  // opacity of 1 costs no layer).
                  child: AnimatedBuilder(
                    animation: animation,
                    builder: (context, child) => Opacity(
                      opacity: animation.status == AnimationStatus.reverse
                          ? animation.value.clamp(0.0, 1.0)
                          : 1,
                      child: child,
                    ),
                    child: content,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Fixed logical width shared by every [_GameSelectorCard], so the
/// scroll-to-current math in [_GameDropdownContentState] stays in sync with
/// what's actually laid out. Sized so two mini boards + spacing read
/// comfortably inside the board-aligned dropdown on a phone.
const double _gameSelectorCardWidth = 168;

/// Selection ring stroke on the dropdown mini-board frame. [BoxDecoration]
/// border contributes to layout padding (same on every side), so width math
/// must subtract `2 * this` or the eval+board [Row] overflows by that amount.
const double _gameSelectorBoardBorderWidth = 2.0;

/// Sizes the dropdown card's board frame so eval bar + square board fit the
/// content area after frame inset and selection border.
///
/// [Container] merges [BoxDecoration] border dimensions into padding, so the
/// child width is `boardOuter - 2*frameInset - 2*borderWidth`. Forgetting the
/// border produced a consistent ~4px horizontal RenderFlex overflow.
///
/// [boardSize] is always the 1:1 chessboard side: remaining width after the
/// eval gauge (or the full content width when the gauge is off). The live
/// widget also re-resolves this from [LayoutBuilder] constraints so the board
/// flexes into whatever space the frame actually offers.
@visibleForTesting
({double innerWidth, double evalWidth, double boardSize, double frameHeight})
gameSelectorBoardFrameLayout({
  required double boardOuter,
  required double frameInset,
  required double borderWidth,
  required double evalBarWidth,
  required bool showEvalBar,
}) {
  final innerWidth = math.max(
    1.0,
    boardOuter - frameInset * 2 - borderWidth * 2,
  );
  // Never let the gauge eat the whole row — leave at least 1px for the board.
  final evalWidth = showEvalBar
      ? math.min(evalBarWidth, math.max(0.0, innerWidth - 1.0))
      : 0.0;
  // Chessboard is square: side length = width left after the eval bar.
  final boardSize = math.max(1.0, innerWidth - evalWidth);
  // Outer frame height tracks the square board + pad + border.
  final frameHeight = boardSize + frameInset * 2 + borderWidth * 2;
  return (
    innerWidth: innerWidth,
    evalWidth: evalWidth,
    boardSize: boardSize,
    frameHeight: frameHeight,
  );
}

/// Horizontal padding of the game-strip ListView — must stay in lockstep with
/// scroll-to-current / focused-index math.
const double _gameStripLeadingPad = 10.0;

/// One contiguous run of games sharing the same round, in the order they
/// appear in [GamesTourModel] list handed to the dropdown.
class _RoundGroup {
  const _RoundGroup({
    required this.label,
    required this.date,
    required this.startIndex,
  });

  final String label;
  final DateTime? date;

  /// Index of this round's first game within the dropdown's game list.
  final int startIndex;
}

/// Groups an already round-sorted game list into contiguous round runs,
/// keyed by `roundSlug ?? roundId` — the same grouping the previous vertical
/// dropdown used for its round separators.
///
/// [categoryLabels] names the categories of a list that spans several of them
/// (the Combined category). Every category has its own "Round 3", so there a
/// run also ends where the category changes and reads "B · Round 3".
List<_RoundGroup> _buildRoundGroups(
  List<GamesTourModel> games, {
  Map<String, String>? categoryLabels,
}) {
  final groups = <_RoundGroup>[];
  String? lastRoundKey;
  for (var i = 0; i < games.length; i++) {
    final game = games[i];
    final roundKey = _dropdownRoundKey(game, categoryLabels);
    if (roundKey != lastRoundKey) {
      final round = _formatRoundLabel(game.roundSlug ?? game.roundId);
      final category = categoryLabels?[game.tourId];
      groups.add(
        _RoundGroup(
          label: category == null ? round : '$category · $round',
          date: game.bucketDate,
          startIndex: i,
        ),
      );
      lastRoundKey = roundKey;
    }
  }
  return groups;
}

/// What makes two neighbouring games the same round in the switcher.
String _dropdownRoundKey(
  GamesTourModel game,
  Map<String, String>? categoryLabels,
) {
  final round = game.roundSlug ?? game.roundId;
  return categoryLabels == null ? round : '${game.tourId}/$round';
}

/// The picker's name for each category in [games], when the list holds games
/// of two or more categories of the open event. Null otherwise: one category,
/// or a list that is not that event's (For You, favorites).
Map<String, String>? _dropdownCategoryLabels(
  List<GamesTourModel> games,
  CombinedCategories categories,
) {
  if (!categories.canCombine) return null;
  final labels = <String, String>{
    for (final category in categories.items) category.tourId: category.label,
  };
  final tourIds = <String>{};
  for (final game in games) {
    if (!labels.containsKey(game.tourId)) return null;
    tourIds.add(game.tourId);
  }
  return tourIds.length < 2 ? null : labels;
}

/// Index into [groups] of the round that contains [gameIndex].
int _activeRoundIndex(List<_RoundGroup> groups, int gameIndex) {
  var active = 0;
  for (var i = 0; i < groups.length; i++) {
    if (groups[i].startIndex <= gameIndex) {
      active = i;
    } else {
      break;
    }
  }
  return active;
}

/// Formats a round slug/id like "round-3" into "Round 3".
String _formatRoundLabel(String slug) {
  return slug
      .replaceAll('-', ' ')
      .replaceAll('_', ' ')
      .split(' ')
      .map(
        (word) =>
            word.isEmpty ? '' : '${word[0].toUpperCase()}${word.substring(1)}',
      )
      .join(' ');
}

const List<String> _shortMonthNames = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// Formats a round's start date compactly, e.g. "21 Jul".
String _formatRoundDate(DateTime? date) {
  if (date == null) return '';
  return '${date.day} ${_shortMonthNames[date.month - 1]}';
}

/// Parses a game's last-move UCI into a [Move] for the mini board's from/to
/// highlight, matching the games grid (`_uciToMove`). Null when absent/invalid.
Move? _dropdownLastMove(String? uci) {
  final u = uci?.trim().toLowerCase();
  if (u == null || u.length < 4 || u.length > 5) return null;
  return Move.parse(u);
}

/// Game-switcher content: a horizontal, borderless strip of big game-selector
/// rows (mini board with player identity stacked directly above and below
/// it, mirroring how the main board's `PlayerFirstRowDetailWidget` rows flank
/// the real board) with a sticky round timeline pinned to the bottom. The
/// timeline behaves like a horizontal calendar's sticky section header: it
/// shows "Round N · date" for whichever round is currently scrolled under the
/// strip, and swaps to the next round's label once that round's boards start
/// passing underneath — no per-game card boxes, games are separated by
/// whitespace only.
class _GameDropdownContent extends ConsumerStatefulWidget {
  final double dropdownWidth;
  final double availableHeight;
  final Animation<double> animation;
  final List<GamesTourModel> games;
  final ChessboardView viewSource;
  final PlayerProfileDataSource playerProfileDataSource;
  final int currentGameIndex;
  final bool isLoading;
  final ValueChanged<int> onSelect;

  const _GameDropdownContent({
    super.key,
    required this.dropdownWidth,
    required this.availableHeight,
    required this.animation,
    required this.games,
    required this.viewSource,
    required this.playerProfileDataSource,
    required this.currentGameIndex,
    required this.isLoading,
    required this.onSelect,
  });

  @override
  ConsumerState<_GameDropdownContent> createState() =>
      _GameDropdownContentState();
}

/// Reads the user-visible navigation contract supplied to the dropdown
/// without exposing its private implementation widget to tests.
@visibleForTesting
({List<String> gameIds, int currentIndex, String? selectedGameId})
boardGameDropdownSnapshotForTesting(Widget widget) {
  final dropdown = widget as _GameDropdownContent;
  final games = dropdown.games;
  final index = games.isEmpty
      ? 0
      : dropdown.currentGameIndex.clamp(0, games.length - 1);
  return (
    gameIds: games.map((game) => game.gameId).toList(growable: false),
    currentIndex: dropdown.currentGameIndex,
    selectedGameId: games.isEmpty ? null : games[index].gameId,
  );
}

/// Fires the switcher's production select callback for [index]. The card strip
/// is a lazy horizontal list, so a far card is not built until scrolled into
/// view — this exercises the same handler a tap would without that dependency.
@visibleForTesting
void boardGameDropdownSelectForTesting(Widget widget, int index) {
  (widget as _GameDropdownContent).onSelect(index);
}

class _GameDropdownContentState extends ConsumerState<_GameDropdownContent> {
  final ScrollController _scrollController = ScrollController();
  // Tighter inter-board gap + a narrower card so two boards read at once in the
  // strip; row height is derived from board size + player rows so the strip
  // never clips or leaves a tall empty gutter.
  static const double _cardSpacing = 12.0;
  // gridView player row is fixed at 20.h; board sits between two rows with
  // 4.h gaps. Board frame fills card width (pad 2.w each side); the square
  // board is the remaining width (eval bar shortens height further — use the
  // taller no-eval case so the strip never clips).
  static double get _cardRowHeight {
    final frameInset = 2.w;
    // No-eval case is taller (board fills full inner width); use it so the
    // strip never clips when the gauge is off.
    final layout = gameSelectorBoardFrameLayout(
      boardOuter: _gameSelectorCardWidth.w,
      frameInset: frameInset,
      borderWidth: _gameSelectorBoardBorderWidth,
      evalBarWidth: 10.w,
      showEvalBar: false,
    );
    return 20.h + 4.h + layout.frameHeight + 4.h + 20.h;
  }

  // Only the two player rows (2 x 20.h) hold text; the board does not.
  double get _scaledCardRowHeight =>
      _cardRowHeight + 40.h * (context.textGrowth - 1);

  static const double _timelineHeight = 46.0;
  static const double _sectionGap = 6.0;

  /// Height of the round timeline: the design's 46.h, or the round label,
  /// date and active bar measured in the type the strip really draws when
  /// that is taller. Rows scale by `.h` and type by `.f`, and on tablets and
  /// the iPhone Duo `.h` shrinks faster, so 46.h alone clipped the date.
  static double timelineExtent(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    double line(TextStyle style) =>
        scaler.scale(style.fontSize ?? 14) * (style.height ?? 1);
    final content =
        line(AppTypography.textXsMedium) +
        2.h +
        line(AppTypography.textXxsRegular) +
        3.h +
        2;
    return math.max(_timelineHeight.h * context.textGrowth, content);
  }

  static const double _verticalPadding = 10.0;

  // Live streaming for the mini-boards is gated by `shouldStreamProvider`, which
  // `navigateToChessBoard` flips OFF while the board screen is open (to pause the
  // tournament grid underneath). The switcher's boards ARE live cards the user is
  // actively looking at, so re-enable streaming for exactly as long as this
  // dropdown is mounted, restoring the prior value on close.
  //
  // The provider is a top-level (non-autoDispose) StateProvider, so its notifier
  // outlives this widget — capture it in initState and use it directly in
  // dispose (Riverpod forbids `ref` in dispose).
  bool? _prevShouldStream;
  StateController<bool>? _streamNotifier;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final notifier = ref.read(shouldStreamProvider.notifier);
      _streamNotifier = notifier;
      _prevShouldStream = notifier.state;
      if (notifier.state != true) {
        notifier.state = true;
      }
      _scrollToCurrent(animate: false);
    });
  }

  @override
  void didUpdateWidget(covariant _GameDropdownContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.games.isEmpty) return;
    if (oldWidget.currentGameIndex != widget.currentGameIndex ||
        oldWidget.games.length != widget.games.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToCurrent());
    }
  }

  @override
  void dispose() {
    // Restore the streaming flag to whatever it was before the dropdown opened
    // (false inside the board), pausing the mini-boards again on close. Use the
    // captured notifier (NOT `ref`, which is illegal in dispose) and defer the
    // write to a microtask so it never mutates a provider mid-teardown.
    final notifier = _streamNotifier;
    final prev = _prevShouldStream;
    if (notifier != null && prev != null && prev != true) {
      Future.microtask(() => notifier.state = prev);
    }
    _scrollController.dispose();
    super.dispose();
  }

  /// Centers the current game's row in the visible strip.
  void _scrollToCurrent({bool animate = true}) {
    if (!_scrollController.hasClients || widget.games.isEmpty) return;

    final index = widget.currentGameIndex.clamp(0, widget.games.length - 1);
    final stride = _gameSelectorCardWidth.w + _cardSpacing.w;
    final viewport = _scrollController.position.viewportDimension;
    final maxScroll = _scrollController.position.maxScrollExtent;

    // Leading pad must match the ListView's horizontal padding so the
    // card's true center lands under the viewport center.
    final itemCenter =
        _gameStripLeadingPad.w +
        index * stride +
        (_gameSelectorCardWidth.w / 2);
    final target = (itemCenter - viewport / 2).clamp(0.0, maxScroll);

    if (animate) {
      _scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    } else {
      _scrollController.jumpTo(target);
    }
  }

  /// Jumps the strip so a round's first game sits near the left edge — lets
  /// the sticky timeline's tick marks browse rounds without changing which
  /// game is actually open.
  void _scrollToRoundStart(int startIndex) {
    if (!_scrollController.hasClients) return;
    final stride = _gameSelectorCardWidth.w + _cardSpacing.w;
    final maxScroll = _scrollController.position.maxScrollExtent;
    final target = (startIndex * stride).clamp(0.0, maxScroll);
    _scrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  /// Category names for a list spanning several categories; see
  /// [_dropdownCategoryLabels]. Refreshed by every build.
  Map<String, String>? _categoryLabels;

  bool _startsNewRound(int index) {
    if (index <= 0) return true;
    return _dropdownRoundKey(widget.games[index - 1], _categoryLabels) !=
        _dropdownRoundKey(widget.games[index], _categoryLabels);
  }

  /// Separator between item [index] and [index+1]. At a round boundary it is a
  /// dashed vertical rule marking where one round's boards end and the next
  /// begin; otherwise plain spacing. Both are exactly [_cardSpacing] wide so the
  /// scroll stride stays constant and the sticky timeline's index↔offset math
  /// remains exact.
  Widget _buildSeparator(int index) {
    if (!_startsNewRound(index + 1)) {
      return SizedBox(width: _cardSpacing.w);
    }
    return SizedBox(
      width: _cardSpacing.w,
      child: Center(
        child: _DashedVerticalLine(
          height: _scaledCardRowHeight,
          color: context.isLightTheme
              ? context.colors.accentText.withValues(alpha: 0.6)
              : kPrimaryColor.withValues(alpha: 0.5),
          dashLength: 5,
          gapLength: 4,
          thickness: 1.4,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.games.isEmpty) {
      return SizedBox(height: (_verticalPadding * 2).h + _scaledCardRowHeight);
    }

    // Only an open event has categories; never create its provider from a
    // board reached some other way.
    _categoryLabels =
        (ref.exists(tourDetailScreenProvider)
            ? _dropdownCategoryLabels(
                widget.games,
                ref.watch(combinedCategoriesProvider),
              )
            : null) ??
        // A Combined list opened from outside its event's screen.
        _dropdownCategoryLabels(
          widget.games,
          combinedEventForTour(
                ref.watch(combinedBoardEventsProvider),
                widget.games.first.tourId,
              ) ??
              CombinedCategories.none,
        );
    final roundGroups = _buildRoundGroups(
      widget.games,
      categoryLabels: _categoryLabels,
    );
    final showTimeline = roundGroups.length > 1;

    // Live-game batching — byte-for-byte the Games tab's scheme
    // (`_buildLiveBatchKeys` in games_list_view.dart): group by round, then one
    // chunked `.inFilter` realtime channel per round via
    // `scopePrefix: 'tour_round:$roundId'`. Using the SAME scope prefix means
    // an ongoing round already streaming for the Games tab is shared, not
    // duplicated. Finished/non-supabase games get no key and never subscribe.
    // The card, its board and both player-row clocks all reuse one key.
    final gamesByRound = <String, List<GamesTourModel>>{};
    for (final g in widget.games) {
      (gamesByRound[g.roundSlug ?? g.roundId] ??= <GamesTourModel>[]).add(g);
    }
    final liveBatchKeys = <String, LiveGamesBatchKey>{};
    gamesByRound.forEach((roundId, roundGames) {
      liveBatchKeys.addAll(
        liveBatchKeysForGames(
          games: roundGames,
          scopePrefix: 'tour_round:$roundId',
        ),
      );
    });

    final preferredCardRowHeight = _scaledCardRowHeight;
    final verticalPad = (_verticalPadding * 2).h;
    final timelineSpace = showTimeline
        ? _sectionGap.h + timelineExtent(context)
        : 0.0;
    final preferredContentHeight =
        verticalPad + preferredCardRowHeight + timelineSpace;
    // Fit the panel to content when it fits; otherwise clamp to available
    // height and shrink the board strip so nothing overflows the board-aligned
    // box.
    final boxHeight = math.min(preferredContentHeight, widget.availableHeight);
    final stripHeight = preferredCardRowHeight;

    return SizedBox(
      width: widget.dropdownWidth,
      height: boxHeight,
      // Short landscape windows scroll the complete cards instead of clipping
      // either player's name or reducing a chessboard to a partial rectangle.
      child: SingleChildScrollView(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: _verticalPadding.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: stripHeight,
                child: ScrollConfiguration(
                  behavior: ScrollConfiguration.of(
                    context,
                  ).copyWith(scrollbars: false),
                  child: ListView.separated(
                    controller: _scrollController,
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.symmetric(
                      horizontal: _gameStripLeadingPad.w,
                    ),
                    itemCount: widget.games.length,
                    separatorBuilder: (_, index) => _buildSeparator(index),
                    itemBuilder: (context, index) {
                      final game = widget.games[index];
                      final isSelected = index == widget.currentGameIndex;
                      final itemDelay = index * 0.04;
                      // CurveTween owns no status listener. CurvedAnimation
                      // created here leaked one status listener per rebuilt
                      // card for the lifetime of the board route.
                      final itemAnimation = widget.animation.drive(
                        CurveTween(
                          curve: Interval(
                            itemDelay.clamp(0.0, 0.4),
                            (itemDelay + 0.5).clamp(0.0, 1.0),
                            curve: Curves.easeOutCubic,
                          ),
                        ),
                      );

                      return AnimatedBuilder(
                        animation: itemAnimation,
                        builder: (context, child) {
                          final v = itemAnimation.value.clamp(0.0, 1.0);
                          return Transform.translate(
                            offset: Offset(0, 8 * (1 - v)),
                            child: child,
                          );
                        },
                        child: _GameSelectorCard(
                          game: game,
                          isSelected: isSelected,
                          liveBatchKey: liveBatchKeys[game.gameId],
                          viewSource: widget.viewSource,
                          gamesContext: widget.games,
                          playerProfileDataSource:
                              widget.playerProfileDataSource,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            // Any game tap dismisses the popdown. Re-tapping the
                            // current game is still a selection — parent no-ops
                            // navigation and closes the panel.
                            widget.onSelect(index);
                          },
                        ),
                      );
                    },
                  ),
                ),
              ),
              if (showTimeline) ...[
                SizedBox(height: _sectionGap.h),
                SizedBox(
                  height: timelineExtent(context),
                  width: widget.dropdownWidth,
                  child: ListenableBuilder(
                    listenable: _scrollController,
                    builder: (context, _) {
                      // `hasClients` only means a ScrollPosition is attached — it
                      // can still be pre-layout (no pixels/viewport measured yet),
                      // where those getters null-check-crash. Guard first.
                      final position = _scrollController.hasClients
                          ? _scrollController.position
                          : null;
                      final ready =
                          position != null &&
                          position.hasPixels &&
                          position.hasContentDimensions;
                      final stride = _gameSelectorCardWidth.w + _cardSpacing.w;
                      final leadingPad = _gameStripLeadingPad.w;
                      final lastIndex = widget.games.length - 1;

                      // Focused game = the card whose stride-wide region contains
                      // the viewport center. A floor (region) mapping — not a
                      // round-to-nearest — so the index changes monotonically and
                      // flips only once, when the center crosses into the next
                      // card's region (no boundary oscillation).
                      final int focusedIndex;
                      if (ready) {
                        final centerX =
                            position.pixels + position.viewportDimension / 2;
                        focusedIndex = stride <= 0
                            ? 0
                            : ((centerX - leadingPad) / stride).floor().clamp(
                                0,
                                lastIndex,
                              );
                      } else {
                        focusedIndex = widget.currentGameIndex.clamp(
                          0,
                          lastIndex,
                        );
                      }
                      final activeIndex = _activeRoundIndex(
                        roundGroups,
                        focusedIndex,
                      );

                      return _StickyRoundTimeline(
                        groups: roundGroups,
                        activeIndex: activeIndex,
                        onTapRound: _scrollToRoundStart,
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Sticky, calendar-timeline-style round rail pinned below the game strip.
/// EVERY round is shown as its own label ("Round N" + date) in one horizontal,
/// scrollable row — the active round (whichever is currently under the strip)
/// is accent-highlighted and auto-centered as you scroll the boards. Tapping a
/// round jumps the strip to that round. No boxes/pills, no swapping single
/// label: the whole schedule is always visible (scroll to reach far rounds).
class _StickyRoundTimeline extends StatefulWidget {
  const _StickyRoundTimeline({
    required this.groups,
    required this.activeIndex,
    required this.onTapRound,
  });

  final List<_RoundGroup> groups;
  final int activeIndex;
  final ValueChanged<int> onTapRound;

  @override
  State<_StickyRoundTimeline> createState() => _StickyRoundTimelineState();
}

class _StickyRoundTimelineState extends State<_StickyRoundTimeline> {
  final ScrollController _controller = ScrollController();
  final List<GlobalKey> _keys = [];

  void _ensureKeys() {
    while (_keys.length < widget.groups.length) {
      _keys.add(GlobalKey());
    }
  }

  /// Keeps the active round's label in view (centered) as the boards scroll.
  void _scheduleCenterActive() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final i = widget.activeIndex;
      if (i < 0 || i >= _keys.length) return;
      final ctx = _keys[i].currentContext;
      if (ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.5,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  void initState() {
    super.initState();
    _ensureKeys();
    _scheduleCenterActive();
  }

  @override
  void didUpdateWidget(covariant _StickyRoundTimeline oldWidget) {
    super.didUpdateWidget(oldWidget);
    _ensureKeys();
    if (oldWidget.activeIndex != widget.activeIndex ||
        oldWidget.groups.length != widget.groups.length) {
      _scheduleCenterActive();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.groups.isEmpty) return const SizedBox.shrink();
    _ensureKeys();

    return SizedBox(
      height: _GameDropdownContentState.timelineExtent(context),
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: ListView.separated(
          controller: _controller,
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: 14.w),
          itemCount: widget.groups.length,
          separatorBuilder: (_, __) => SizedBox(width: 18.w),
          itemBuilder: (context, i) {
            final group = widget.groups[i];
            final isActive = i == widget.activeIndex;
            final dateText = _formatRoundDate(group.date);

            return GestureDetector(
              key: _keys[i],
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.selectionClick();
                widget.onTapRound(group.startIndex);
              },
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      group.label,
                      maxLines: 1,
                      style: AppTypography.textXsMedium.copyWith(
                        color: isActive
                            ? context.colors.accentText
                            : context.textInk(0.5),
                        fontWeight: isActive
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                    if (dateText.isNotEmpty) ...[
                      SizedBox(height: 2.h),
                      Text(
                        dateText,
                        maxLines: 1,
                        style: AppTypography.textXxsRegular.copyWith(
                          color: context.colors.textPrimary.withValues(
                            alpha: isActive ? 0.5 : 0.3,
                          ),
                        ),
                      ),
                    ],
                    SizedBox(height: 3.h),
                    // Under-label indicator: a short accent bar on the active
                    // round, a transparent one otherwise (reserves the space so
                    // items never resize as the active round changes).
                    Container(
                      height: 2,
                      width: 16.w,
                      decoration: BoxDecoration(
                        color: isActive
                            ? context.colors.accentText
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(1.br),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// A vertical dashed rule used in the game strip to mark a round boundary —
/// the gap between the last board of one round and the first board of the
/// next. Cheap: one CustomPaint drawing a handful of short line segments.
class _DashedVerticalLine extends StatelessWidget {
  const _DashedVerticalLine({
    required this.height,
    required this.color,
    this.dashLength = 4,
    this.gapLength = 4,
    this.thickness = 1.4,
  });

  final double height;
  final Color color;
  final double dashLength;
  final double gapLength;
  final double thickness;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(thickness, height),
      painter: _DashedVerticalLinePainter(
        color: color,
        dashLength: dashLength,
        gapLength: gapLength,
        thickness: thickness,
      ),
    );
  }
}

class _DashedVerticalLinePainter extends CustomPainter {
  _DashedVerticalLinePainter({
    required this.color,
    required this.dashLength,
    required this.gapLength,
    required this.thickness,
  });

  final Color color;
  final double dashLength;
  final double gapLength;
  final double thickness;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = thickness
      ..strokeCap = StrokeCap.round;
    final x = size.width / 2;
    final step = dashLength + gapLength;
    for (var y = 0.0; y < size.height; y += step) {
      final end = math.min(y + dashLength, size.height);
      canvas.drawLine(Offset(x, y), Offset(x, end), paint);
    }
  }

  @override
  bool shouldRepaint(_DashedVerticalLinePainter old) =>
      old.color != color ||
      old.dashLength != dashLength ||
      old.gapLength != gapLength ||
      old.thickness != thickness;
}

/// One game-selector row: an optional round-label header, then the exact game
/// grid-card player rows (`PlayerFirstRowDetailWidget` in gridView) stacked
/// above and below a mini board. Deliberately unboxed: no background fill or
/// border around the whole row, so games read as one continuous strip instead
/// of discrete cards. The selected game is cued only by an accent ring around
/// its board.
///
/// Live updates are streamed the same way the games grid does it: [liveBatchKey]
/// (one shared batched channel per chunk of live games, null for finished/
/// non-supabase games) feeds the board's position AND both player rows' clocks
/// off the single [watchLiveGamePosition] merge + the rows' own batched clock
/// watch, so nothing opens a per-card subscription.
class _GameSelectorCard extends ConsumerWidget {
  const _GameSelectorCard({
    required this.game,
    required this.isSelected,
    required this.onTap,
    required this.viewSource,
    required this.gamesContext,
    required this.playerProfileDataSource,
    this.liveBatchKey,
    this.isPreview = false,
  });

  /// The copy the long-press menu lifts: same card, no gestures, no test key.
  final bool isPreview;

  /// Long-press: the same game menu every other game card raises, with this
  /// thumbnail lifted in place.
  void _showMenu(BuildContext cardContext, WidgetRef ref, GamesTourModel live) {
    final spaceDraft = gameSpaceShortcutDraft(live);
    // The strip builds the one live card per game; this is only its copy.
    final selected = isSelected;
    showLibraryContextMenu(
      context: cardContext,
      previewBuilder: (_) => _GameSelectorCard(
        game: game,
        isSelected: selected,
        onTap: onTap,
        viewSource: viewSource,
        gamesContext: gamesContext,
        playerProfileDataSource: playerProfileDataSource,
        liveBatchKey: liveBatchKey,
        isPreview: true,
      ),
      onPreviewTap: onTap,
      actions: [
        LibraryMenuAction(
          icon: Icons.open_in_new_rounded,
          label: 'Open game',
          onSelected: onTap,
        ),
        LibraryMenuAction(
          icon: Icons.ios_share_rounded,
          label: 'Share',
          onSelected: () => showGameShareOverlay(cardContext, ref, live),
        ),
        if (spaceDraft != null)
          spaceMenuAction(context: cardContext, ref: ref, draft: spaceDraft),
      ],
    );
  }

  final GamesTourModel game;
  final bool isSelected;
  final VoidCallback onTap;
  final ChessboardView viewSource;
  final List<GamesTourModel> gamesContext;
  final PlayerProfileDataSource playerProfileDataSource;

  /// Shared batched realtime channel for this game's round chunk. Null for
  /// finished/non-live games (no subscription).
  final LiveGamesBatchKey? liveBatchKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Same gate the Games tab uses (`streamEnabled = shouldStream`): pauses all
    // realtime work when the app backgrounds it, without unmounting the cards.
    // The dropdown re-enables `shouldStream` while it is open (see
    // [_GameDropdownContentState]), so these boards stream live.
    final streamEnabled = ref.watch(shouldStreamProvider);

    // Live position (fen/status) merged off the shared batched stream — the
    // board updates as moves come in without opening its own channel.
    final liveGame = watchLiveGamePosition(
      ref,
      game,
      batchKey: liveBatchKey,
      streamEnabled: streamEnabled,
    );
    final boardFen = (liveGame.fen != null && liveGame.fen!.trim().isNotEmpty)
        ? liveGame.fen!
        : Chess.initial.fen;

    // Eval bar — wired exactly like the games grid card
    // (`_ChessBoardWithEvaluation`): a thin gauge on the board's left, shown
    // only when the engine gauge setting is on, the game has started, and the
    // event isn't hiding evaluations through No Spoilers.
    final showEngineGauge =
        ref
            .watch(engineSettingsProviderNew)
            .valueOrNull
            ?.shouldShowEngineGaugeInGrid ??
        true;
    var hideEventEvaluation = false;
    if (liveGame.source == GameSource.supabase) {
      final spoiler = ref.watch(eventNoSpoilersProvider(liveGame.tourId));
      hideEventEvaluation = shouldHideEventEvaluation(
        isBroadcastGame: true,
        spoilerState: spoiler,
      );
    }
    final showEvalBar =
        showEngineGauge && liveGame.hasStarted && !hideEventEvaluation;

    // Player rows are the exact game grid-card rows
    // (PlayerFirstRowDetailWidget in gridView): federation flag, title, full
    // name, elo inline, and the clock on the right — identical metadata to a
    // board in the games grid. They stream their own clocks via the SAME
    // [liveBatchKey], so no extra channel is opened. Black on top / White on
    // bottom, matching the board's white-at-bottom orientation.
    Widget playerRow(bool isWhite) => PlayerFirstRowDetailWidget(
      gamesTourModel: liveGame,
      isWhitePlayer: isWhite,
      isCurrentPlayer:
          liveGame.activePlayer == (isWhite ? Side.white : Side.black),
      playerView: PlayerView.gridView,
      showClock: liveGame.hasStarted,
      liveBatchKey: liveBatchKey,
      scoreCardViewSource: viewSource,
      scoreCardGamesContext: gamesContext,
      playerProfileDataSource: playerProfileDataSource,
      compactName: true,
      // Whole seconds only — the tenth-digit clock is for the focused board
      // rows, not these switcher thumbnails (same chip as a game card).
    );

    // Keep the board frame the same width as the card so the mini board
    // lines up with the player rows above/below — same left/right edges.
    // Subtract selection border as well as inset: BoxDecoration border is
    // layout-affecting padding, and omitting it overflowed the Row by ~4px.
    final frameInset = 2.w;
    final boardOuter = _gameSelectorCardWidth.w;
    final evalBarWidth = 10.w;

    return GestureDetector(
      key: isPreview ? null : boardGameDropdownCardTestKey(game.gameId),
      behavior: HitTestBehavior.opaque,
      onTap: isPreview ? null : onTap,
      onLongPress: isPreview ? null : () => _showMenu(context, ref, liveGame),
      child: SizedBox(
        width: boardOuter,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The round is shown once by the sticky timeline below the strip, so
            // no redundant per-board "Round N" header here.
            playerRow(false),
            SizedBox(height: 4.h),
            // Border always occupies space (transparent when unselected) so
            // the board never resizes when selection changes. Picking a game
            // leaves the panel open, so the ring has to *move* between boards
            // rather than blink — animated, since both states are on screen
            // together. The eval gauge sits to the LEFT of the board, exactly
            // like the grid card. LayoutBuilder sizes from the *actual*
            // content box (padding + border already applied) so the 1:1 board
            // flexes into whatever width remains after the eval bar.
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              width: boardOuter,
              padding: EdgeInsets.all(frameInset),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8.br),
                border: Border.all(
                  color: isSelected
                      ? context.colors.accentText
                      : Colors.transparent,
                  width: _gameSelectorBoardBorderWidth,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(5.br),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final available = constraints.maxWidth;
                    final evalW = showEvalBar
                        ? math.min(evalBarWidth, math.max(0.0, available - 1.0))
                        : 0.0;
                    // Chessboard is always square; side = leftover width.
                    final boardSide = math.max(1.0, available - evalW);
                    return SizedBox(
                      height: boardSide,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          if (showEvalBar)
                            EvaluationBarWidgetForGames(
                              width: evalW,
                              height: boardSide,
                              fen: boardFen,
                              playerView: PlayerView.gridView,
                              isFlipped: false, // board is white-at-bottom
                              allowStockfishFallback: streamEnabled,
                            ),
                          // Expanded absorbs leftover / float rounding so the
                          // Row never overflows; board paints 1:1 inside it.
                          Expanded(
                            child: LayoutBuilder(
                              builder: (context, boardConstraints) {
                                final maxH = boardConstraints.maxHeight.isFinite
                                    ? boardConstraints.maxHeight
                                    : boardConstraints.maxWidth;
                                final side = math.max(
                                  1.0,
                                  math.min(boardConstraints.maxWidth, maxH),
                                );
                                return Align(
                                  alignment: Alignment.center,
                                  child: GameCardChessboard(
                                    fen: boardFen,
                                    lastMove: _dropdownLastMove(
                                      liveGame.lastMove,
                                    ),
                                    boardSize: side,
                                    orientation: Side.white,
                                    showCoordinates: false,
                                    gameStatus: liveGame.gameStatus,
                                    // The lifted copy matches the pressed
                                    // thumbnail: game-end marks at rest.
                                    animateEnding: !isPreview,
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
            SizedBox(height: 4.h),
            playerRow(true),
          ],
        ),
      ),
    );
  }
}

/// Subtle round separator - appears between game groups
// ignore: unused_element
class _RoundSeparator extends StatelessWidget {
  final String roundSlug;
  final bool isFirst;
  final int animationIndex;
  final Animation<double> animation;

  const _RoundSeparator({
    required this.roundSlug,
    required this.isFirst,
    required this.animationIndex,
    required this.animation,
  });

  String _formatRoundName(String slug) {
    // Convert slug like "round-1" to "Round 1" or "finals" to "Finals"
    return slug
        .replaceAll('-', ' ')
        .replaceAll('_', ' ')
        .split(' ')
        .map(
          (word) => word.isEmpty
              ? ''
              : '${word[0].toUpperCase()}${word.substring(1)}',
        )
        .join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final itemDelay = animationIndex * 0.05;
    final itemAnimation = CurvedAnimation(
      parent: animation,
      curve: Interval(
        itemDelay.clamp(0.0, 0.4),
        (itemDelay + 0.5).clamp(0.0, 1.0),
        curve: Curves.easeOutCubic,
      ),
    );

    return AnimatedBuilder(
      animation: itemAnimation,
      builder: (context, child) {
        final clampedValue = itemAnimation.value.clamp(0.0, 1.0);
        return Opacity(opacity: clampedValue, child: child);
      },
      child: Container(
        padding: EdgeInsets.only(
          left: 14.w,
          right: 14.w,
          top: isFirst ? 4.h : 12.h,
          bottom: 6.h,
        ),
        child: Row(
          children: [
            Text(
              _formatRoundName(roundSlug),
              style: AppTypography.textXxsMedium.copyWith(
                color: context.textInk(0.4),
                letterSpacing: 0.8,
                fontSize: 9.sp,
              ),
            ),
            SizedBox(width: 8.w),
            Expanded(
              child: Container(
                height: 0.5,
                color: context.colors.textPrimary.withValues(alpha: 0.06),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BottomNavBar extends ConsumerWidget {
  final int index;
  final ChessBoardStateNew state;
  final GamesTourModel game;
  final VoidCallback onGamebaseToggle;
  final bool showGamebaseButton;
  final bool isActivePage;

  const _BottomNavBar({
    required this.index,
    required this.state,
    required this.game,
    required this.onGamebaseToggle,
    this.showGamebaseButton = false,
    required this.isActivePage,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final explorerPanelVisible = ref.watch(boardExplorerPanelVisibleProvider);
    final isGamebaseActive = showGamebaseButton && explorerPanelVisible;

    final params = ChessBoardProviderParams(game: game, index: index);
    final notifier = ref.read(chessBoardScreenProviderNew(params).notifier);
    // Read the pointer the board itself synced, never
    // `chessGameNavigatorProvider(state.analysisState.game)`. That provider is
    // keyed by ChessGame identity and the navigator replaces its game on every
    // live append or played move, so the lookup lands on a fresh navigator
    // parked at the start: canGoBackward false, which silently disabled the
    // left-arrow hold while taps still worked.
    final analysisGame = state.analysisState.game;
    final navigatorState = analysisGame == null
        ? null
        : ChessGameNavigatorState(
            game: analysisGame,
            movePointer: state.analysisState.movePointer,
          );
    final baseCanMoveForward = state.analysisState.canMoveForward;
    final baseCanMoveBackward = state.analysisState.canMoveBackward;
    final canMoveForward = navigatorState != null
        ? (navigatorState.canGoForward || baseCanMoveForward)
        : baseCanMoveForward;
    final canMoveBackward = navigatorState != null
        ? (navigatorState.canGoBackward || baseCanMoveBackward)
        : baseCanMoveBackward;
    final previewMoveCount = state.lockedPvLine?.moves.length ?? 0;
    final previewIndex = state.lockedPvNavigationIndex ?? -1;
    final isPreviewActive = state.isPvPreviewActive && previewMoveCount > 0;
    final previewCanMoveForward = isPreviewActive
        ? previewIndex < previewMoveCount - 1
        : false;
    final previewCanMoveBackward = isPreviewActive ? previewIndex > 0 : false;
    final effectiveCanMoveForward = isPreviewActive
        ? previewCanMoveForward
        : canMoveForward;
    final effectiveCanMoveBackward = isPreviewActive
        ? previewCanMoveBackward
        : canMoveBackward;

    // Taps follow the existing active line/explicit PV preview. Holds exit
    // those contexts to absolute game endpoints, including at a branch tail.
    final mainline = navigatorState?.game.mainline;
    final canJumpToStart =
        isPreviewActive ||
        (navigatorState?.canGoBackward ?? baseCanMoveBackward);
    final canJumpToEnd =
        isPreviewActive ||
        (mainline != null
            ? mainline.isNotEmpty &&
                  !listEquals(navigatorState!.movePointer, [
                    mainline.length - 1,
                  ])
            : baseCanMoveForward);

    final selectionClearKey = _boardSelectionClearKey(game, index);

    void clearBoardSelection() {
      final clearNotifier = ref.read(
        boardSelectionClearRequestProvider(selectionClearKey).notifier,
      );
      clearNotifier.state++;
    }

    // Trello #984: while an explorer game card is focused, the arrows walk
    // that card's continuation instead of the main board. Swiping the
    // explorer panel away must hand the arrows back instantly.
    final explorerFocus = ref.watch(explorerFocusedGameProvider);
    final explorerFocusNotifier = ref.read(
      explorerFocusedGameProvider.notifier,
    );
    ref.listen<AsyncValue<bool>>(gamebaseOverlayEnabledProvider, (
      previous,
      next,
    ) {
      final wasEnabled = previous?.valueOrNull ?? true;
      final enabled = next.valueOrNull ?? true;
      if (wasEnabled && !enabled) {
        ref.read(explorerFocusedGameProvider.notifier).clear();
      }
    });

    // Shipped arrow ownership (Trello #984). Pin expands games over PV only;
    // it must never steal arrows from a focused card.
    final arrows = resolveBoardNavArrowRouting(
      focus: explorerPanelVisible ? explorerFocus : null,
      focusNotifier: explorerFocusNotifier,
      boardCanMoveForward: effectiveCanMoveForward,
      boardCanMoveBackward: effectiveCanMoveBackward,
      boardCanJumpToStart: canJumpToStart,
      boardCanJumpToEnd: canJumpToEnd,
      // Normal board arrows only navigate saved notation/PV-preview moves.
      // Do not fall through to engine/PV insertion at the end of notation.
      onBoardForward: () {
        clearBoardSelection();
        notifier.moveForward().then((_) {
          final updatedState = ref
              .read(chessBoardScreenProviderNew(params))
              .valueOrNull;
          if (updatedState == null ||
              updatedState.isPvPreviewActive ||
              !updatedState.hasUnseenMoves) {
            return;
          }
          final atLastMove =
              updatedState.analysisState.currentMoveIndex >=
              updatedState.allMoves.length - 1;
          if (atLastMove) {
            notifier.markMovesAsSeen();
          }
        });
      },
      onBoardBackward: () {
        clearBoardSelection();
        notifier.moveBackward();
      },
      // Holding an arrow jumps straight to the first / last position instead
      // of pacing through the moves one by one.
      onBoardLongPressBackwardStart: () {
        clearBoardSelection();
        HapticFeedback.mediumImpact();
        notifier.jumpToStart();
      },
      onBoardLongPressBackwardEnd: () => notifier.stopLongPress(),
      onBoardLongPressForwardStart: () {
        clearBoardSelection();
        HapticFeedback.mediumImpact();
        notifier.jumpToEnd();
      },
      onBoardLongPressForwardEnd: () => notifier.stopLongPress(),
    );

    final video = EventVideoLayoutScope.maybeOf(context);
    final hasVideo = video != null && video.isActive(game.gameId);
    final supportsBoth = game.source == GameSource.supabase;
    final engineDisplayEnabled = ref.watch(
      _boardEngineDisplayOnProvider(supportsBoth),
    );

    // Its own layer: page repaints (the clock, engine lines) skip it.
    return RepaintBoundary(
      child: ChessBoardBottomNavBar(
        // Panel visibility updates this bar in place. Replacing it while a swipe
        // settles disposes the arrow recognizers and cancels an in-flight hold.
        key: ValueKey('bottom_nav_${game.gameId}_$index'),
        onVideoToggle: hasVideo
            ? () => EventVideoScope.sessionOf(context)?.toggle()
            : null,
        videoVisible: hasVideo && video.visible,
        isActivePage: isActivePage,
        gameIndex: index,
        coachingGameId:
            '${identityHashCode(_BoardRouteScope.routeOf(context))}:${game.gameId}',
        showGamebaseButton: showGamebaseButton,
        explorerPanelVisible: explorerPanelVisible,
        onFlip: () => notifier.flipBoard(),
        toggleEngineVisibility: () {
          final display = ref.read(_boardEngineDisplayEnabledProvider.notifier);
          if (!ref.read(boardTobyLockedProvider(supportsBoth))) {
            display.update((enabled) => !enabled);
            return;
          }
          // A free reader's Toby choice: the icon asks for an ad or Premium,
          // then turns the engines on.
          unawaited(
            showPremiumPaywallSheet(
              context: context,
              featureId: 'toby_engine',
              returnTo: 'broadcast/board',
              onEntitled: () => display.state = true,
            ),
          );
        },
        onEngineSettingsLongPress: () => _openPhoneEngineSettings(
          context,
          bothAvailable: game.source == GameSource.supabase,
        ),
        onRightMove: arrows.onRightMove,
        onLeftMove: arrows.onLeftMove,
        onLongPressBackwardStart: arrows.onLongPressBackwardStart,
        onLongPressBackwardEnd: arrows.onLongPressBackwardEnd,
        onLongPressForwardStart: arrows.onLongPressForwardStart,
        onLongPressForwardEnd: arrows.onLongPressForwardEnd,
        canMoveForward: arrows.canMoveForward,
        canMoveBackward: arrows.canMoveBackward,
        showEngineAnalysis: state.showEngineAnalysis && engineDisplayEnabled,
        showEngineDepth: ref.watch(
          boardEngineLinesVisibleProvider.select(
            (value) => value.valueOrNull ?? true,
          ),
        ),
        usesToby: notifier.usesTobyOnBoard,
        showUnseenMoveBadge: state.hasUnseenMoves,
        onGamebaseToggle: onGamebaseToggle,
        isGamebaseActive: isGamebaseActive,
      ),
    );
  }
}

class _GameBody extends StatelessWidget {
  final int index;
  final int currentPageIndex;
  final GamesTourModel game;
  final List<GamesTourModel> scoreCardGamesContext;
  final ChessboardView scoreCardViewSource;
  final ChessBoardStateNew state;
  final PlayerProfileDataSource playerProfileDataSource;
  final bool showGamebaseButton;
  final bool showClock;

  const _GameBody({
    required this.index,
    required this.currentPageIndex,
    required this.game,
    required this.scoreCardGamesContext,
    required this.scoreCardViewSource,
    required this.state,
    this.playerProfileDataSource = PlayerProfileDataSource.supabase,
    this.showGamebaseButton = false,
    this.showClock = true,
  });

  @override
  Widget build(BuildContext context) {
    // Watch mode swaps the whole body between the stream layout and the
    // normal analysis layout. The wrapper springs the incoming layout in
    // without remounting it, which matters because the body carries GlobalKeys
    // (the board share boundary) and a remount would retake them mid-frame.
    final watchMode =
        EventVideoLayoutScope.maybeOf(context)?.watches(game.tourId) ?? false;
    return _WatchModeTransition(
      watchMode: watchMode,
      // Analysis mode is always active, use analysis game body
      child: _AnalysisGameBody(
        index: index,
        currentPageIndex: currentPageIndex,
        game: game,
        scoreCardGamesContext: scoreCardGamesContext,
        scoreCardViewSource: scoreCardViewSource,
        state: state,
        playerProfileDataSource: playerProfileDataSource,
        showGamebaseButton: showGamebaseButton,
        showClock: showClock,
      ),
    );
  }
}

/// Springs the board body in when watch mode turns on or off, so the swap
/// between the stream layout and the analysis layout never snaps.
///
/// The child is never keyed or remounted: the games PageView keeps neighbour
/// pages alive and the body holds GlobalKeys, so remounting it to replay an
/// entrance would retake a live key mid-frame and trip Flutter's
/// `child == _child` element assertion. Only this wrapper animates; the child
/// element is preserved and its own build swaps the branch.
class _WatchModeTransition extends StatefulWidget {
  const _WatchModeTransition({required this.watchMode, required this.child});

  final bool watchMode;
  final Widget child;

  static const CupertinoMotion _motion = CupertinoMotion.smooth(
    duration: Duration(milliseconds: 320),
    snapToEnd: true,
  );

  @override
  State<_WatchModeTransition> createState() => _WatchModeTransitionState();
}

class _WatchModeTransitionState extends State<_WatchModeTransition>
    with SingleTickerProviderStateMixin {
  // Rests at 1: entering the screen must not animate the whole board in.
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _WatchModeTransition._motion.duration,
  )..value = 1;
  late final Curve _curve = _WatchModeTransition._motion.toCurve;
  bool _reduceMotion = false;

  @override
  void didUpdateWidget(covariant _WatchModeTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.watchMode == widget.watchMode) return;
    if (_reduceMotion) {
      _controller.value = 1;
    } else {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final progress = _curve.transform(_controller.value).clamp(0.0, 1.0);
        // Not [Opacity]: at rest this wraps every game page's body, and
        // a resting Opacity still composites its own layer.
        return RestAwareOpacity(
          opacity: progress,
          child: Transform.translate(
            offset: Offset(0, 10 * (1 - progress)),
            child: child,
          ),
        );
      },
    );
  }
}

/// Motion for explorer-games expand: PV collapse + analysis grow.
/// Matched so board chrome and the panel move together (no layout jump).
///
/// Bounce-free on purpose — these two animate against each other, and an
/// overshoot on either side would open a gap between them mid-transition.
const CupertinoMotion _kExplorerGamesExpandMotion = CupertinoMotion.smooth(
  duration: Duration(milliseconds: 320),
);
final Duration _kExplorerGamesExpandDuration =
    _kExplorerGamesExpandMotion.duration;
final Curve _kExplorerGamesExpandCurve = _kExplorerGamesExpandMotion.toCurve;

/// Collapses [child] (engine PV) when explorer games pin, so the analysis
/// panel can grow into that space with a smooth height + fade — not a snap.
class _CollapsingExplorerPvSlot extends StatelessWidget {
  const _CollapsingExplorerPvSlot({
    required this.collapsed,
    required this.child,
    this.bottomGap = 0,
  });

  final bool collapsed;
  final Widget child;
  final double bottomGap;

  @override
  Widget build(BuildContext context) {
    // TweenAnimationBuilder keeps the last factor and eases to the new end
    // when [collapsed] flips — no AnimationController / StatefulWidget needed.
    return TweenAnimationBuilder<double>(
      duration: _kExplorerGamesExpandDuration,
      curve: _kExplorerGamesExpandCurve,
      // begin null → first frame sits at [end]; later flips ease from the
      // live value so pin/unpin never snaps the PV height.
      tween: Tween<double>(end: collapsed ? 0.0 : 1.0),
      builder: (context, t, child) {
        final factor = t.clamp(0.0, 1.0);
        return ClipRect(
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: factor,
            child: Opacity(
              // Fade slightly faster than the height ease so text softens
              // before the slot fully closes (less "pop" at the cut).
              opacity: Curves.easeOut.transform(factor),
              child: child,
            ),
          ),
        );
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          child,
          if (bottomGap > 0) SizedBox(height: bottomGap),
        ],
      ),
    );
  }
}

/// Pins the complete phone board while the lower analysis surface scrolls and
/// expands. Pulling inline games up can cover engine chrome, never the board.
class CompactBoardPinnedAnalysisLayout extends StatelessWidget {
  const CompactBoardPinnedAnalysisLayout({
    super.key,
    required this.boardChildren,
    required this.analysis,
    required this.expandedOverChrome,
    this.collapsingChrome,
  });

  final List<Widget> boardChildren;
  final Widget? collapsingChrome;
  final Widget analysis;
  final bool expandedOverChrome;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KeyedSubtree(
          key: const ValueKey('compact_board_fixed'),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: boardChildren,
          ),
        ),
        if (collapsingChrome != null) collapsingChrome!,
        AnimatedContainer(
          duration: _kExplorerGamesExpandDuration,
          curve: _kExplorerGamesExpandCurve,
          height: expandedOverChrome ? 0 : 12.h,
        ),
        Expanded(
          child: KeyedSubtree(
            key: const ValueKey('compact_analysis_panel'),
            child: analysis,
          ),
        ),
      ],
    );
  }
}

/// Allocate from the space that is actually left after board and player rows.
/// Keep notation usable and allow extra engine rows to scroll without capping
/// their saved line count or switching engines when the window resizes.
class _BoardEngineAnalysisArea extends StatelessWidget {
  const _BoardEngineAnalysisArea({required this.engine, required this.analysis});

  final Widget engine;
  final Widget analysis;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final notationReserve = math.min(
        context.textExtent(96.sp), constraints.maxHeight * .44,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: constraints.maxHeight - notationReserve),
            child: SingleChildScrollView(
              key: const ValueKey('board-engine-scroll'),
              primary: false,
              child: engine,
            ),
          ),
          Expanded(child: analysis),
        ],
      );
    },
  );
}

bool _isPhoneBroadcast(GamesTourModel game) =>
    game.source == GameSource.supabase && !ResponsiveHelper.isTablet;

bool _showPhoneTobyStrip(ChessBoardStateNew state, bool tobySelected) =>
    tobySelected && !state.isPvPreviewActive && !state.isThreatsMode;

Future<void> _openPhoneEngineSettings(
  BuildContext context, {
  required bool bothAvailable,
}) async {
  final pending = <Future<void>>[];
  await showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: ResponsiveHelper.bottomSheetConstraints,
    builder: (context) => FractionallySizedBox(
      heightFactor: .85,
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text('Engine Experience', style: Theme.of(context).textTheme.titleMedium),
            ),
            Expanded(child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: EngineSettingsBody(
                boardOnly: true,
                bothAvailable: bothAvailable,
                trackPersist: pending.add,
              ),
            )),
          ],
        ),
      ),
    ),
  );
  await Future.wait(pending);
}

/// Only a current, actually delivered set of Toby lines owns the Toby strip.
/// A Stockfish fallback, stale position or PV preview keeps the normal strip.
bool _hasTobyStrip(ChessBoardStateNew state) {
  if (state.isPvPreviewActive || state.isThreatsMode) return false;
  final position = state.isAnalysisMode
      ? state.analysisState.position
      : state.position;
  return position != null &&
      state.principalVariationsBaseFen == position.fen &&
      state.principalVariations.isNotEmpty &&
      state.principalVariations.every(
        (line) =>
            line.evalLabel != null &&
            line.moves.isNotEmpty &&
            line.sanMoves.isNotEmpty,
      );
}

class _AnalysisGameBody extends ConsumerWidget {
  final int index;
  final int currentPageIndex;
  final GamesTourModel game;
  final List<GamesTourModel> scoreCardGamesContext;
  final ChessboardView scoreCardViewSource;
  final ChessBoardStateNew state;
  final PlayerProfileDataSource playerProfileDataSource;
  final bool showGamebaseButton;
  final bool showClock;

  const _AnalysisGameBody({
    required this.index,
    required this.currentPageIndex,
    required this.game,
    required this.scoreCardGamesContext,
    required this.scoreCardViewSource,
    required this.state,
    this.playerProfileDataSource = PlayerProfileDataSource.supabase,
    this.showGamebaseButton = false,
    this.showClock = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The notation/explorer swap moved into `_AnalysisSwipePanels` which
    // owns its own page state and (where applicable) syncs with the
    // gamebase toggle provider — no need to rebuild this body on toggle.

    // When the user scrolls into explorer games, drop engine PV so the
    // analysis/games panel grows into that space. Bottom nav stays so
    // card-focus arrows remain usable (no slide-hide).
    final explorerVisible = ref.watch(boardExplorerPanelVisibleProvider);
    final gamesPinned = ref.watch(explorerInlineGamesPinnedProvider);
    final expandGamesOverPv = shouldExpandExplorerGamesOverPv(
      pageVisible: index == currentPageIndex,
      explorerPanelVisible: explorerVisible,
      gamesPinned: gamesPinned,
    );
    // Pause the display, not the engine or its saved per-surface preferences.
    final engineDisplayEnabled = ref.watch(
      _boardEngineDisplayOnProvider(game.source == GameSource.supabase),
    );
    final canShowPv = engineDisplayEnabled && state.isAnalysisMode &&
        state.showEngineAnalysis && state.showPrincipalVariations;
    final stockfishLinesVisible = ref.watch(boardEngineLinesVisibleProvider).valueOrNull ?? true;
    final tobySelected = ref.watch(boardUsesTobyProvider);

    final wantsBoth = ref.watch(boardEngineSettingsProvider.select(
      (value) => value.valueOrNull?.wantsBothEngines ?? false,
    ));
    final entitled = ref.watch(tobyReaderHasPremiumProvider);
    final (stockfishRows, tobyRows, tobyLinesVisible) = ref.watch(
      boardEngineSettingsProvider.select((value) {
        final settings = value.valueOrNull ?? const EngineSettings();
        return (settings.multiPvForLichess(), settings.tobyLineCount, settings.showTobyLines);
      }),
    );
    final hideEvaluation = game.source == GameSource.supabase && ref.watch(
      eventNoSpoilersProvider(game.tourId).select((value) => shouldHideEventEvaluation(
        isBroadcastGame: true, spoilerState: value,
      )),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isVisiblePage = index == currentPageIndex;
        final availableHeight = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : MediaQuery.sizeOf(context).height;
        final isTabletLandscape = BoardWorkspaceLayout.usesSideBySide(
          Size(constraints.maxWidth, availableHeight),
          boardChrome: 44.sp,
          verticalChrome: 144.sp,
        );
        final supportsBoth = game.source == GameSource.supabase;
        final both = supportsBoth && wantsBoth && entitled;
        final rightTobyGauge =
            engineDisplayEnabled &&
            both &&
            !hideEvaluation &&
            state.showEngineAnalysis &&
            ref.watch(boardEngineSettingsProvider.select((value) {
              final settings = value.valueOrNull;
              return settings?.showTobyGaugeInBoth ?? false;
            }));
        final showBothLines = both && tobyLinesVisible && isVisiblePage &&
            !hideEvaluation && !expandGamesOverPv && !state.isPvPreviewActive &&
            !state.isThreatsMode;
        final showPrimaryLines = !both && tobySelected ? tobyLinesVisible : stockfishLinesVisible;
        final showPv = canShowPv && (showPrimaryLines || showBothLines);
        final scrollEngine = showPv && supportsBoth &&
            (both || (tobySelected ? tobyRows : stockfishRows) > 3);
        final compactThreshold = 620.h;
        final useCompactLayout =
            availableHeight < compactThreshold && !isTabletLandscape;
        // A folded portrait window can be wider but shorter than a regular
        // phone. Keep the player rows, engine lines and notation reachable
        // instead of allowing the width-sized board to consume their height.
        // Both the player rows and the analysis chrome grow with text size.
        final stackedBoardLimit = math.max(
          1.0,
          availableHeight - context.textExtent(144.sp + 120.h),
        );

        // PV sits above the swipeable panels on both pages. The explorer
        // suppresses its own internal PV via `showHorizontalPvLines: false`.
        // When games pin we collapse PV with a height/opacity ease so the
        // analysis panel grows into that space without a layout jump.
        // Tablet right-column / portrait put a gap under PV; fold it into the
        // collapsing slot so that gap eases away with the lines (no residual jump).
        final double pvBottomGap;
        if (isTabletLandscape) {
          pvBottomGap = 8.sp;
        } else if (ResponsiveHelper.isTablet) {
          pvBottomGap = 4.sp;
        } else {
          pvBottomGap = 0;
        }
        final Widget? collapsingPv = showPv
            ? _CollapsingExplorerPvSlot(
                collapsed: expandGamesOverPv,
                bottomGap: pvBottomGap,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(height: 2.h),
                    _PrincipalVariationList(
                      key: e2eKey(E2eIds.boardPvList),
                      index: index,
                      state: state,
                      game: game,
                      both: both,
                      showPrimaryLines: showPrimaryLines,
                      showBothLines: showBothLines,
                    ),
                  ],
                ),
              )
            : null;
        // Legacy list form for tablet branches that spread `...pvSection`.
        final pvSection = <Widget>[if (collapsingPv != null) collapsingPv];

        ValueChanged<String> editNameCallback(bool isWhite) {
          return (newName) {
            final params = ChessBoardProviderParams(game: game, index: index);
            ref
                .read(chessBoardScreenProviderNew(params).notifier)
                .updatePlayerName(isWhite: isWhite, newName: newName);
          };
        }

        // Board + player rows stay fixed on compact phones; PV is separate so
        // pinned explorer games can reclaim engine chrome without scrolling
        // or clipping the board.
        final boardHeaderChildren = <Widget>[
          _PlayerWidget(
            game: game,
            scoreCardGamesContext: scoreCardGamesContext,
            scoreCardViewSource: scoreCardViewSource,
            isFlipped: state.isBoardFlipped,
            blackPlayer: false,
            state: state,
            playerProfileDataSource: playerProfileDataSource,
            showClock: showClock,
            onEditName: showGamebaseButton
                ? editNameCallback(state.isBoardFlipped)
                : null,
          ),
          SizedBox(height: 1.h),
          _BoardWithSidebar(
            index: index,
            currentPageIndex: currentPageIndex,
            state: state,
            game: game,
            maxSize: isTabletLandscape ? null : stackedBoardLimit,
            stockfishPrimary: both,
            showRightTobyGauge: rightTobyGauge,
          ),
          SizedBox(height: 1.h),
          // The Game Analysis sheet's first snap step stops right under this
          // row — the one below the board, white's row in the default
          // orientation — so the board and both names stay readable with the
          // report open. Measured here rather than derived from board size so
          // it lands exactly on every device.
          GameReviewBoardAnchor(
            enabled: isVisiblePage,
            child: _PlayerWidget(
              game: game,
              scoreCardGamesContext: scoreCardGamesContext,
              scoreCardViewSource: scoreCardViewSource,
              isFlipped: state.isBoardFlipped,
              blackPlayer: true,
              state: state,
              playerProfileDataSource: playerProfileDataSource,
              showClock: showClock,
              onEditName: showGamebaseButton
                  ? editNameCallback(!state.isBoardFlipped)
                  : null,
            ),
          ),
        ];
        final headerChildren = <Widget>[...boardHeaderChildren, ...pvSection];

        Widget buildAnalysisView() {
          final movesDisplay = _Keep<_MovesDisplay>(
            same: _sameNotation,
            child: _MovesDisplay(
              index: index,
              currentPageIndex: currentPageIndex,
              state: state,
              game: game,
              // A broadcast engine choice owns predictions. Do not launch a
              // second Toby reader from notation in Stockfish or Lines Off.
              tobyInEngineStrip: game.source == GameSource.supabase,
            ),
          );
          // Avoid mounting the (global) Gamebase provider for offscreen pages.
          // This prevents multiple PageView children from racing to set the
          // Gamebase FEN, which breaks lookups for real game positions.
          if (!isVisiblePage) {
            return LikeNudgeOverlay(pageIndex: index, child: movesDisplay);
          }

          // ── Desktop board_pane (WORKING path) ──────────────────────────
          // lineUcis = pathFromPointer(chessGame, pointer).map((m) => m.uci)
          // setPositionWithMoves(currentFen, lineUcis, startingFen: game.startingFen)
          // resolveExplorerMoveLine == that formula (+ fallbacks if tree lag).
          final analysis = state.analysisState;
          final explorerLineUcis = resolveExplorerMoveLine(analysis);
          // Always prefer real game start; force initial fen when it is the
          // standard start so fromInitial stays true for deep line queries.
          final rawStart =
              resolveExplorerStartingFen(analysis) ?? Chess.initial.fen;
          final explorerStartingFen = isInitialExplorerFen(rawStart)
              ? Chess.initial.fen
              : rawStart;

          // Position-search boards use this exact same panel too. A custom
          // FEN does not need a notation tree: the provider accepts an empty
          // line, queries that FEN directly, and falls back to the shared
          // exact-position games view when move aggregates are unavailable.
          final gamebaseDisplay = BoardOpeningExplorerPanel(
            currentFen: analysis.position.fen,
            startingFen: explorerStartingFen,
            lineUcis: explorerLineUcis,
            onMoveSelected: (uci) {
              final params = ChessBoardProviderParams(game: game, index: index);
              final notifier = ref.read(
                chessBoardScreenProviderNew(params).notifier,
              );
              try {
                if (uci.length < 4) return;
                final from = Square.fromName(uci.substring(0, 2));
                final to = Square.fromName(uci.substring(2, 4));
                Role? promotion;
                if (uci.length > 4) {
                  promotion = Role.fromChar(uci[4]);
                }
                final move = NormalMove(
                  from: from,
                  to: to,
                  promotion: promotion,
                );
                notifier.onAnalysisMove(move);
              } catch (e) {
                debugPrint('Error making move from UCI: $e');
              }
            },
          );

          // Notation (page 0) and Opening Explorer / Position Search (page 1)
          // live in a PageView; a horizontal swipe from notation reveals the
          // second panel. Replaces the previous toggle-driven crossfade so the
          // second panel is available everywhere the chess board screen is
          // mounted, not just where `showGamebaseButton: true` was passed.
          // Tablet landscape keeps game switching on the board/chrome, while
          // drags that start inside the notation panel should still reveal
          // the explorer page.
          return BoardWorkspaceScope(
            sideBySide: isTabletLandscape,
            child: LikeNudgeOverlay(
              pageIndex: index,
              child: _AnalysisSwipePanels(
                key: ValueKey('analysis_panels_${game.gameId}'),
                gameId: game.gameId,
                isActivePage: index == currentPageIndex,
                movesDisplay: movesDisplay,
                gamebaseDisplay: gamebaseDisplay,
                syncWithGamebaseToggle: showGamebaseButton,
              ),
            ),
          );
        }

        Widget withEngineScroll(Widget analysis) => scrollEngine
            ? _BoardEngineAnalysisArea(engine: collapsingPv!, analysis: analysis)
            : analysis;

        final video = EventVideoLayoutScope.maybeOf(context);
        if (video != null &&
            video.watches(
              game.source == GameSource.supabase ? game.tourId : '',
            )) {
          return StreamScrollCoachingHost(
            key: ValueKey('stream_scroll_${game.gameId}'),
            gameId:
                '${identityHashCode(_BoardRouteScope.routeOf(context))}:${game.gameId}',
            active:
                video.isActive(game.gameId) && video.visible && isVisiblePage,
            canShow: () => BoardFeatureTeachingHost.allowsContextual(context),
            child: EventVideoGameLayout(
              active: video.isActive(game.gameId),
              sideBySide: isTabletLandscape,
              maxWidth: ResponsiveHelper.isTablet && !isTabletLandscape
                  ? math.min(MediaQuery.sizeOf(context).width * .85, 720.0)
                  : null,
              board: Column(
                mainAxisSize: MainAxisSize.min,
                children: boardHeaderChildren,
              ),
              engine: showPv
                  ? _PrincipalVariationList(
                      key: e2eKey(E2eIds.boardPvList),
                      index: index,
                      state: state,
                      game: game,
                      both: both,
                      showPrimaryLines: showPrimaryLines,
                      showBothLines: showBothLines,
                    )
                  : const SizedBox.shrink(),
              analysis: buildAnalysisView(),
            ),
          );
        }

        if (useCompactLayout) {
          // Keep the full board fixed. Explorer/notation owns vertical scroll;
          // pinned games expand into PV and stop below the lower player row.
          return CompactBoardPinnedAnalysisLayout(
            boardChildren: boardHeaderChildren,
            collapsingChrome: scrollEngine ? null : collapsingPv,
            expandedOverChrome: expandGamesOverPv,
            analysis: withEngineScroll(buildAnalysisView()),
          );
        }

        // ═══════════════════════════════════════════════════════════════════
        // TABLET LANDSCAPE LAYOUT - Modern Chess Studio Design
        // Side-by-side layout: Board section (left) + Analysis section (right)
        // ═══════════════════════════════════════════════════════════════════
        if (isTabletLandscape) {
          final screenHeight = availableHeight;

          // Calculate optimal board size to fit within available height
          // Account for: top padding (8) + player card (~56) + spacing (8) +
          // board + spacing (8) + player card (~56) + bottom padding (8) = ~144 extra
          final playerCardHeight = context.textExtent(56.sp);
          final verticalSpacing = 8.sp;
          final verticalPadding = 8.sp * 2; // top + bottom
          final totalVerticalExtra =
              (playerCardHeight * 2) + (verticalSpacing * 2) + verticalPadding;

          // Board size based on height constraint
          final maxBoardFromHeight = screenHeight - totalVerticalExtra;

          // Eval bar width
          final evalBarWidth = 20.sp;

          final leadingPadding = 12.sp;
          final boardChrome = evalBarWidth + 24.sp + (rightTobyGauge ? evalBarWidth : 0);
          var sectionGap = 12.sp;
          final fold = AdaptiveWindow.verticalFoldOf(context);
          final leadingExtent = fold?.leadingExtentFrom(leadingPadding);
          final optimalBoardSize = BoardWorkspaceLayout.boardSize(
            viewport: Size(constraints.maxWidth, screenHeight),
            boardChrome: boardChrome,
            horizontalPadding: leadingPadding,
            verticalChrome: screenHeight - maxBoardFromHeight,
            gap: sectionGap,
            leadingExtent: leadingExtent,
          );
          if (fold?.trailingStart != null) {
            final sectionEnd = leadingPadding + optimalBoardSize + boardChrome;
            sectionGap = math.max(
              sectionGap,
              fold!.trailingStart! - sectionEnd,
            );
          }

          return Padding(
            padding: EdgeInsets.symmetric(
              horizontal: leadingPadding,
              vertical: 8.sp,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ─────────────────────────────────────────────────────────────
                // LEFT SECTION: Board with players and evaluation
                // ─────────────────────────────────────────────────────────────
                SizedBox(
                  width: optimalBoardSize + boardChrome,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Top player card
                      _TabletPlayerCard(
                        game: game,
                        scoreCardGamesContext: scoreCardGamesContext,
                        scoreCardViewSource: scoreCardViewSource,
                        isFlipped: state.isBoardFlipped,
                        blackPlayer: false,
                        state: state,
                        playerProfileDataSource: playerProfileDataSource,
                        showClock: showClock,
                        onEditName: showGamebaseButton
                            ? editNameCallback(state.isBoardFlipped)
                            : null,
                      ),
                      SizedBox(height: verticalSpacing),
                      // Board with evaluation bar
                      _TabletBoardWithSidebar(
                        index: index,
                        currentPageIndex: currentPageIndex,
                        state: state,
                        game: game,
                        boardSize: optimalBoardSize,
                        evalBarWidth: evalBarWidth,
                        showRightTobyGauge: rightTobyGauge,
                      ),
                      SizedBox(height: verticalSpacing),
                      // Bottom player card
                      _TabletPlayerCard(
                        game: game,
                        scoreCardGamesContext: scoreCardGamesContext,
                        scoreCardViewSource: scoreCardViewSource,
                        isFlipped: state.isBoardFlipped,
                        blackPlayer: true,
                        state: state,
                        playerProfileDataSource: playerProfileDataSource,
                        showClock: showClock,
                        onEditName: showGamebaseButton
                            ? editNameCallback(!state.isBoardFlipped)
                            : null,
                      ),
                    ],
                  ),
                ),

                SizedBox(width: sectionGap),

                // ─────────────────────────────────────────────────────────────
                // RIGHT SECTION: PV cards + Moves display and analysis
                // ─────────────────────────────────────────────────────────────
                Expanded(
                  child: SizedBox(
                    height: screenHeight - 16.sp,
                    child: Column(
                      children: [
                        // PV collapses with bottom gap inside the slot.
                        if (!scrollEngine) ...pvSection,
                        // Moves panel with elegant container
                        Expanded(
                          child: withEngineScroll(Container(
                            decoration: BoxDecoration(
                              color: context.colors.surface,
                              borderRadius: BorderRadius.circular(12.sp),
                              border: Border.all(
                                color: context.isLightTheme
                                    ? context.colors.divider.withValues(
                                        alpha: 0.55,
                                      )
                                    : Colors.white.withValues(alpha: 0.06),
                                width: 1,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: buildAnalysisView(),
                          )),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        // ═══════════════════════════════════════════════════════════════════
        // TABLET PORTRAIT LAYOUT - Elegant Centered Design
        // Centered content with generous max-width and refined proportions
        // ═══════════════════════════════════════════════════════════════════
        if (ResponsiveHelper.isTablet) {
          final screenWidth = MediaQuery.sizeOf(context).width;
          // Use 85% of screen width, capped at 720px for optimal readability
          final contentMaxWidth = math.min(screenWidth * 0.85, 720.0);

          return SizedBox.expand(
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: contentMaxWidth),
                child: Column(
                  children: [
                    SizedBox(height: 4.sp),
                    // Top player with padding
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16.sp),
                      child: _TabletPlayerCard(
                        game: game,
                        scoreCardGamesContext: scoreCardGamesContext,
                        scoreCardViewSource: scoreCardViewSource,
                        isFlipped: state.isBoardFlipped,
                        blackPlayer: false,
                        state: state,
                        playerProfileDataSource: playerProfileDataSource,
                        showClock: showClock,
                        onEditName: showGamebaseButton
                            ? editNameCallback(state.isBoardFlipped)
                            : null,
                      ),
                    ),
                    SizedBox(height: 4.sp),
                    // Board with evaluation
                    _BoardWithSidebar(
                      index: index,
                      currentPageIndex: currentPageIndex,
                      state: state,
                      game: game,
                      maxSize: stackedBoardLimit,
                      stockfishPrimary: both,
            showRightTobyGauge: rightTobyGauge,
                    ),
                    SizedBox(height: 4.sp),
                    // Bottom player with padding
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16.sp),
                      child: _TabletPlayerCard(
                        game: game,
                        scoreCardGamesContext: scoreCardGamesContext,
                        scoreCardViewSource: scoreCardViewSource,
                        isFlipped: state.isBoardFlipped,
                        blackPlayer: true,
                        state: state,
                        playerProfileDataSource: playerProfileDataSource,
                        showClock: showClock,
                        onEditName: showGamebaseButton
                            ? editNameCallback(!state.isBoardFlipped)
                            : null,
                      ),
                    ),
                    // PV collapses with its under-gap; keep a static gap only
                    // when engine PV is off so the moves panel still breathes.
                    if (!scrollEngine) ...pvSection,
                    if (pvSection.isEmpty) SizedBox(height: 4.sp),
                    // Moves panel with elegant container
                    Expanded(
                      child: withEngineScroll(Container(
                        margin: EdgeInsets.symmetric(horizontal: 16.sp),
                        decoration: BoxDecoration(
                          color: context.colors.surface,
                          borderRadius: BorderRadius.only(
                            topLeft: Radius.circular(12.sp),
                            topRight: Radius.circular(12.sp),
                          ),
                          border: Border(
                            top: BorderSide(
                              color: context.isLightTheme
                                  ? context.colors.divider.withValues(
                                      alpha: 0.55,
                                    )
                                  : Colors.white.withValues(alpha: 0.06),
                              width: 1,
                            ),
                            left: BorderSide(
                              color: context.isLightTheme
                                  ? context.colors.divider.withValues(
                                      alpha: 0.55,
                                    )
                                  : Colors.white.withValues(alpha: 0.06),
                              width: 1,
                            ),
                            right: BorderSide(
                              color: context.isLightTheme
                                  ? context.colors.divider.withValues(
                                      alpha: 0.55,
                                    )
                                  : Colors.white.withValues(alpha: 0.06),
                              width: 1,
                            ),
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: buildAnalysisView(),
                      )),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        return Column(
          children: [
            ...(scrollEngine ? boardHeaderChildren : headerChildren),
            Expanded(child: withEngineScroll(buildAnalysisView())),
          ],
        );
      },
    );
  }
}

// DISABLED: Analysis navigation arrows widget completely hidden
// class _AnalysisControlsRow extends ConsumerWidget {
//   final int index;
//   final GamesTourModel game;
//
//   const _AnalysisControlsRow({required this.index, required this.game});
//
//   @override
//   Widget build(BuildContext context, WidgetRef ref) {
//     final params = ChessBoardProviderParams(game: game, index: index);
//     final state = ref.watch(chessBoardScreenProviderNew(params)).valueOrNull;
//     final notifier = ref.read(chessBoardScreenProviderNew(params).notifier);
//
//     // Use variants when available; default to first PV if none explicitly selected
//     // final hasVariant = state?.principalVariations.isNotEmpty ?? false;
//
//     // Respect PV count from settings in UI
//     // ... (omitted)
//   }
// }

class _PlayerWidget extends StatelessWidget {
  final GamesTourModel game;
  final List<GamesTourModel> scoreCardGamesContext;
  final ChessboardView scoreCardViewSource;
  final bool isFlipped;
  final bool blackPlayer;
  final ChessBoardStateNew state;
  final PlayerProfileDataSource playerProfileDataSource;
  final bool showClock;
  final ValueChanged<String>? onEditName;

  const _PlayerWidget({
    required this.game,
    required this.scoreCardGamesContext,
    required this.scoreCardViewSource,
    required this.isFlipped,
    required this.blackPlayer,
    required this.state,
    this.playerProfileDataSource = PlayerProfileDataSource.supabase,
    this.showClock = true,
    this.onEditName,
  });

  @override
  Widget build(BuildContext context) {
    // Determine if this is the white player
    final isWhitePlayer =
        (blackPlayer && !isFlipped) || (!blackPlayer && isFlipped);

    final currentPosition = state.isAnalysisMode
        ? state.analysisState.position
        : state.position;

    // Check whose turn it is currently
    final currentTurn = currentPosition?.turn ?? Side.white;
    final isCurrentPlayer =
        (isWhitePlayer && currentTurn == Side.white) ||
        (!isWhitePlayer && currentTurn == Side.black);

    // Its own layer: the running clock repaints this row, not the page.
    return RepaintBoundary(
      child: PlayerFirstRowDetailWidget(
        isCurrentPlayer: isCurrentPlayer,
        isWhitePlayer: isWhitePlayer,
        playerView: PlayerView.boardView,
        gamesTourModel: game,
        // Pass the state for move time calculation.
        chessBoardState: state,
        scoreCardViewSource: scoreCardViewSource,
        scoreCardGamesContext: scoreCardGamesContext,
        playerProfileDataSource: playerProfileDataSource,
        showClock: showClock,
        onEditName: onEditName,
        // One tenth of a second under 30s — only this focused board row.
        showSubSecondClock: true,
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// TABLET-SPECIFIC WIDGETS
// Refined components optimized for tablet displays with elegant styling
// ═══════════════════════════════════════════════════════════════════════════

/// Tablet-optimized player card with refined visual design
/// Features subtle background, better spacing, and enhanced typography
class _TabletPlayerCard extends StatelessWidget {
  final GamesTourModel game;
  final List<GamesTourModel> scoreCardGamesContext;
  final ChessboardView scoreCardViewSource;
  final bool isFlipped;
  final bool blackPlayer;
  final ChessBoardStateNew state;
  final PlayerProfileDataSource playerProfileDataSource;
  final bool showClock;
  final ValueChanged<String>? onEditName;

  const _TabletPlayerCard({
    required this.game,
    required this.scoreCardGamesContext,
    required this.scoreCardViewSource,
    required this.isFlipped,
    required this.blackPlayer,
    required this.state,
    this.playerProfileDataSource = PlayerProfileDataSource.supabase,
    this.showClock = true,
    this.onEditName,
  });

  @override
  Widget build(BuildContext context) {
    // Determine if this is the white player
    final isWhitePlayer =
        (blackPlayer && !isFlipped) || (!blackPlayer && isFlipped);

    final currentPosition = state.isAnalysisMode
        ? state.analysisState.position
        : state.position;

    // Check whose turn it is currently
    final currentTurn = currentPosition?.turn ?? Side.white;
    final isCurrentPlayer =
        (isWhitePlayer && currentTurn == Side.white) ||
        (!isWhitePlayer && currentTurn == Side.black);

    // For tablet, wrap in a refined container (no horizontal margin - parent controls spacing)
    return Container(
      decoration: BoxDecoration(
        color: isCurrentPlayer
            ? context.colors.surface
            : context.colors.surfaceRecessed,
        borderRadius: BorderRadius.circular(10.sp),
        border: Border.all(
          color: isCurrentPlayer
              ? context.colors.divider
              : context.colors.divider.withValues(alpha: 0.4),
          width: 1,
        ),
      ),
      child: PlayerFirstRowDetailWidget(
        isCurrentPlayer: isCurrentPlayer,
        isWhitePlayer: isWhitePlayer,
        playerView: PlayerView.boardView,
        gamesTourModel: game,
        chessBoardState: state,
        scoreCardViewSource: scoreCardViewSource,
        scoreCardGamesContext: scoreCardGamesContext,
        playerProfileDataSource: playerProfileDataSource,
        showClock: showClock,
        onEditName: onEditName,
        // Same as the phone row: the focused board gets the tenth digit.
        showSubSecondClock: true,
      ),
    );
  }
}

/// Tablet landscape board with sidebar - uses pre-calculated sizes
/// Optimized for side-by-side layout with moves panel
/// The stack and right-side gauge share the exact per-position reader. A
/// second listener won't start another request, and neither view retains odds
/// across position changes, threats mode, or a line preview.
TobyQuery? _stackedTobyQuery(WidgetRef ref, ChessBoardStateNew state, ChessBoardProviderParams params) {
  if (state.isThreatsMode || state.isPvPreviewActive ||
      !ref.read(gamebaseRepositoryProvider).hasApiKey) {
    return null;
  }
  final position = state.isAnalysisMode ? state.analysisState.position : state.position;
  if (position == null || position.isGameOver) return null;
  final request = buildTobyRequestFromBoardState(state, targetFen: position.fen);
  if (request == null || !request.isSupported) return null;
  return TobyQuery(request: request,
    session: ref.read(chessBoardScreenProviderNew(params).notifier).tobySession);
}

class _SecondaryTobyGauge extends ConsumerWidget {
  const _SecondaryTobyGauge({required this.state, required this.game,
    required this.index, required this.active, required this.height, required this.width});

  final ChessBoardStateNew state;
  final GamesTourModel game;
  final int index;
  final bool active;
  final double height;
  final double width;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final position = state.isAnalysisMode ? state.analysisState.position : state.position;
    final eligible = active && !state.isThreatsMode && !state.isPvPreviewActive;
    final query = eligible ? _stackedTobyQuery(ref, state, ChessBoardProviderParams(game: game, index: index)) : null;
    final outcome = query != null
        ? ref.watch(tobyReadingProvider(query).select((result) => result.reading?.positionWdl))
        : eligible && position != null && position.isGameOver ? tobyOverWdl(position.fen) : null;
    return SizedBox(
      key: const ValueKey('board-toby-secondary-gauge'),
      height: height,
      width: width,
      child: TobyOutcomeBar(outcome: outcome, axis: Axis.vertical, whiteFirst: state.isBoardFlipped),
    );
  }
}

class _TabletBoardWithSidebar extends ConsumerWidget {
  final int index;
  final ChessBoardStateNew state;
  final int currentPageIndex;
  final GamesTourModel game;
  final double boardSize;
  final double evalBarWidth;
  final bool showRightTobyGauge;

  const _TabletBoardWithSidebar({
    required this.index,
    required this.state,
    required this.currentPageIndex,
    required this.game,
    required this.boardSize,
    required this.evalBarWidth,
    required this.showRightTobyGauge,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // PERF: Use .select() to only rebuild when showEngineGauge changes
    final engineGaugeEnabled = ref.watch(
      boardEngineSettingsProvider.select(
        (s) => s.valueOrNull?.shouldShowEngineGaugeOnBoard ?? true,
      ),
    );
    // .select() narrows to the derived "hide spoilers" flag (Riverpod best
    // practice — same pattern as the game card; avoids rebuilding the board
    // sidebar when unrelated EventNoSpoilersState fields change).
    final hideEventEvaluation =
        game.source == GameSource.supabase &&
        ref.watch(
          eventNoSpoilersProvider(game.tourId).select(
            (state) => shouldHideEventEvaluation(
              isBroadcastGame: true,
              spoilerState: state,
            ),
          ),
        );
    final showEngineGauge =
        ref.watch(
          _boardEngineDisplayOnProvider(game.source == GameSource.supabase),
        ) &&
        engineGaugeEnabled &&
        state.showEngineAnalysis &&
        !hideEventEvaluation;

    final effectiveEvalWidth = showEngineGauge ? evalBarWidth : 0.0;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Evaluation bar
        if (showEngineGauge)
          SizedBox(
            width: effectiveEvalWidth,
            height: boardSize,
            child: Builder(
              builder: (context) {
                final activePosition = state.isAnalysisMode
                    ? state.analysisState.position
                    : state.position;
                final bool isWhiteToMove = activePosition?.turn != Side.black;

                return EvaluationBarWidget(
                  key: e2eKey(E2eIds.boardEvalBar),
                  width: effectiveEvalWidth,
                  height: boardSize,
                  evaluation: state.evaluation,
                  mate: state.mate,
                  isEvaluating: state.isEvaluating,
                  isFlipped: state.isBoardFlipped,
                  isWhiteToMove: isWhiteToMove,
                  positionKey: activePosition?.fen,
                );
              },
            ),
          ),
        // Chess board
        _AnalysisBoard(
          size: boardSize,
          chessBoardState: state,
          isFlipped: state.isBoardFlipped,
          isActivePage: index == currentPageIndex,
          index: index,
          game: state.game,
        ),
        if (showRightTobyGauge)
          _SecondaryTobyGauge(state: state, game: game, index: index,
            active: index == currentPageIndex, height: boardSize, width: evalBarWidth),
      ],
    );
  }
}

class _BoardWithSidebar extends ConsumerStatefulWidget {
  final int index;
  final ChessBoardStateNew state;
  final int currentPageIndex;
  final GamesTourModel game;
  final bool stockfishPrimary;
  final bool showRightTobyGauge;
  final double? maxSize;

  const _BoardWithSidebar({
    required this.index,
    required this.state,
    required this.currentPageIndex,
    required this.game,
    this.maxSize,
    this.stockfishPrimary = false,
    this.showRightTobyGauge = false,
  });

  @override
  ConsumerState<_BoardWithSidebar> createState() => _BoardWithSidebarState();
}

class _BoardWithSidebarState extends ConsumerState<_BoardWithSidebar> {
  static const _boardWidthKey = 'board_pinch_width';

  /// Pinch width shared by every game page in this session, so swiping to
  /// another game keeps the board size without waiting on disk. Disk is the
  /// backup for leaving and coming back.
  static double? _sessionBoardWidth;

  final Map<int, Offset> _touches = {};
  double? _boardWidth;
  double? _pinchDistance;
  double? _pinchBoardWidth;

  @override
  void initState() {
    super.initState();
    _boardWidth = _sessionBoardWidth;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_boardWidth == null) unawaited(_loadBoardWidth());
    });
  }

  Future<void> _loadBoardWidth() async {
    final saved = await ref
        .read(sharedPreferencesRepository)
        .getDouble(_boardWidthKey);
    if (!mounted || saved == null || _boardWidth != null) return;
    final sharedBoardWidth = _BoardZoomScope.of(context);
    if (sharedBoardWidth.value != null) return;
    _sessionBoardWidth = saved;
    _boardWidth = saved;
    sharedBoardWidth.value = saved;
  }

  void _rememberBoardWidth(double width) {
    _sessionBoardWidth = width;
    unawaited(
      ref.read(sharedPreferencesRepository).setDouble(_boardWidthKey, width),
    );
  }

  void _startPinch(double boardWidth) {
    if (_touches.length != 2) return;
    final points = _touches.values.toList();
    _pinchDistance = (points[0] - points[1]).distance;
    _pinchBoardWidth = boardWidth;
  }

  void _endTouch(int pointer) {
    _touches.remove(pointer);
    _pinchDistance = null;
    _pinchBoardWidth = null;
    // A cancel can arrive after the page is disposed mid-touch (swiped away
    // or popped): `context` would throw there (CHESSEVER-246).
    if (!mounted) return;
    // The pinch is over once the last finger lifts: keep the size for the
    // next game and the next visit.
    final width = _BoardZoomScope.of(context).value ?? _boardWidth;
    if (_touches.isEmpty && width != null) {
      _rememberBoardWidth(width);
    }
  }

  // DISABLED: Only used for move annotation overlay
  // String? _getLastMoveSquare() {
  //   // Analysis mode is always active, always use analysis state
  //   final lastMove = state.analysisState.lastMove;
  //   if (lastMove == null) return null;
  //   if (lastMove is NormalMove) {
  //     return lastMove.to.name;
  //   }
  //   return null;
  // }

  @override
  Widget build(BuildContext context) {
    final sharedBoardWidth = _BoardZoomScope.of(context);
    // PERF: Use .select() to only rebuild when showEngineGauge changes
    final engineGaugeEnabled = ref.watch(
      boardEngineSettingsProvider.select(
        (s) => s.valueOrNull?.shouldShowEngineGaugeOnBoard ?? true,
      ),
    );
    // .select() narrows to the derived "hide spoilers" flag (Riverpod best
    // practice — same pattern as the game card; avoids rebuilding the board
    // sidebar when unrelated EventNoSpoilersState fields change).
    final hideEventEvaluation =
        widget.game.source == GameSource.supabase &&
        ref.watch(
          eventNoSpoilersProvider(widget.game.tourId).select(
            (state) => shouldHideEventEvaluation(
              isBroadcastGame: true,
              spoilerState: state,
            ),
          ),
        );
    final tobyGauge =
        _isPhoneBroadcast(widget.game) && !widget.stockfishPrimary && ref.watch(boardUsesTobyProvider);
    final showEngineGauge =
        ref.watch(
          _boardEngineDisplayOnProvider(
            widget.game.source == GameSource.supabase,
          ),
        ) &&
        engineGaugeEnabled &&
        widget.state.showEngineAnalysis &&
        !hideEventEvaluation;

    return LayoutBuilder(
      builder: (context, constraints) {
        // Use consistent .sp units for all sizing
        final sideBarWidth = showEngineGauge ? 20.sp : 0.0;
        final tobyBarWidth = widget.showRightTobyGauge ? 20.sp : 0.0;
        final horizontalMargin = 16.sp * 2;
        // Respect the available column on tablets while filling the phone
        // width at maximum zoom.
        final screenWidth = constraints.maxWidth;
        final maxBoardWidth = math.max(
          1.0,
          math.min(
            screenWidth - sideBarWidth - tobyBarWidth,
            widget.maxSize ?? double.infinity,
          ),
        );
        final minBoardWidth = math.min(
          maxBoardWidth,
          MediaQuery.sizeOf(context).width / 3,
        );
        final boardSize =
            (sharedBoardWidth.value ??
                    _boardWidth ??
                    math.max(minBoardWidth, maxBoardWidth - horizontalMargin))
                .clamp(minBoardWidth, maxBoardWidth);

        // Analysis mode is always active, always use analysis state
        // DISABLED: currentIndex only used for move impact analysis
        // final currentIndex = state.analysisState.currentMoveIndex;

        // DISABLED: Move impact analysis causes Lichess 429 rate limits
        // TODO: Re-enable when we have better rate limiting or use only Stockfish
        // // LAZY IMPACT: Only calculate impact for the CURRENT move, not all moves
        // // This prevents blocking the eval bar by not flooding Stockfish queue
        // MoveImpactAnalysis? currentMoveImpact;
        // if (index == currentPageIndex &&
        //     state.allMoves.isNotEmpty &&
        //     currentIndex >= 0) {
        //   final boardParams = ChessBoardProviderParams(
        //     game: game,
        //     index: index,
        //   );
        //   final lazyParams = LazyMoveImpactParams(
        //     boardParams: boardParams,
        //     moveIndex: currentIndex,
        //   );
        //   final impactAsync = ref.watch(lazyMoveImpactProvider(lazyParams));
        //   currentMoveImpact = impactAsync.whenOrNull(data: (data) => data);
        // }

        return Listener(
          onPointerDown: (event) {
            _touches[event.pointer] = event.localPosition;
            _startPinch(boardSize);
          },
          onPointerMove: (event) {
            if (!_touches.containsKey(event.pointer)) return;
            _touches[event.pointer] = event.localPosition;
            if (_touches.length != 2 ||
                _pinchDistance == null ||
                _pinchDistance! <= 0 ||
                _pinchBoardWidth == null) {
              return;
            }
            final points = _touches.values.toList();
            final distance = (points[0] - points[1]).distance;
            final next = (_pinchBoardWidth! * distance / _pinchDistance!).clamp(
              minBoardWidth,
              maxBoardWidth,
            );
            if (next != boardSize) {
              _boardWidth = next;
              _sessionBoardWidth = next;
              sharedBoardWidth.value = next;
            }
          },
          onPointerUp: (event) => _endTouch(event.pointer),
          onPointerCancel: (event) => _endTouch(event.pointer),
          child: Align(
            alignment: Alignment.topCenter,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Conditionally show evaluation bar based on settings
                if (showEngineGauge)
                  SizedBox(
                    width: sideBarWidth,
                    height: boardSize,
                    child: Builder(
                      builder: (context) {
                        final activePosition = widget.state.isAnalysisMode
                            ? widget.state.analysisState.position
                            : widget.state.position;
                        if (tobyGauge) {
                          final reading = widget.state.tobyPosition;
                          final outcome =
                              reading != null &&
                                  reading.fen == activePosition?.fen &&
                                  !widget.state.isThreatsMode &&
                                  !widget.state.isPvPreviewActive
                              ? reading.outcome
                              : null;
                          return TobyOutcomeBar(
                            key: const ValueKey('toby-position-outcomes'),
                            outcome: outcome,
                            axis: Axis.vertical,
                            whiteFirst: widget.state.isBoardFlipped,
                          );
                        }
                        final bool isWhiteToMove =
                            activePosition?.turn != Side.black;
                        return EvaluationBarWidget(
                          key: e2eKey(E2eIds.boardEvalBar),
                          width: sideBarWidth,
                          height: boardSize,
                          evaluation: widget.state.evaluation,
                          mate: widget.state.mate,
                          isEvaluating: widget.state.isEvaluating,
                          isFlipped: widget.state.isBoardFlipped,
                          isWhiteToMove: isWhiteToMove,
                          positionKey: activePosition?.fen,
                        );
                      },
                    ),
                  ),
                Stack(
                  children: [
                    // Analysis mode is always active, always use analysis board
                    _AnalysisBoard(
                      size: boardSize,
                      chessBoardState: widget.state,
                      isFlipped: widget.state.isBoardFlipped,
                      isActivePage: widget.index == widget.currentPageIndex,
                      index: widget.index,
                      game: widget.state.game,
                    ),
                    // DISABLED: Move annotation overlay (requires move impact analysis)
                    // // Add move annotation overlay - only show if impact is not normal and not exploring a variant
                    // if (currentMoveImpact != null &&
                    //     currentMoveImpact.impact != MoveImpactType.normal &&
                    //     state.selectedVariantIndex == null)
                    //   BoardMoveAnnotation(
                    //     moveImpact: currentMoveImpact,
                    //     boardSize: boardSize,
                    //     isFlipped: state.isBoardFlipped,
                    //     lastMoveSquare: _getLastMoveSquare(),
                    //   ),
                  ],
                ),
                if (widget.showRightTobyGauge)
                  _SecondaryTobyGauge(state: widget.state, game: widget.game,
                    index: widget.index, active: widget.index == widget.currentPageIndex,
                    height: boardSize, width: tobyBarWidth),
              ],
            ),
          ),
        );
      },
    );
  }
}

// REMOVED: _ChessBoardNew widget - analysis mode is always active, only _AnalysisBoard is used

class _AnalysisBoard extends ConsumerStatefulWidget {
  final double size;
  final ChessBoardStateNew chessBoardState;
  final bool isFlipped;

  /// True only for the board the user is actually looking at. Off-screen
  /// neighbours in the PageView are built too, and must never raise the
  /// like reminder or spend a slot in its cadence.
  final bool isActivePage;
  final int index;
  final GamesTourModel game;

  const _AnalysisBoard({
    required this.size,
    required this.chessBoardState,
    this.isFlipped = false,
    this.isActivePage = true,
    required this.index,
    required this.game,
  });

  @override
  ConsumerState<_AnalysisBoard> createState() => _AnalysisBoardState();
}

/// Typography rung in the move-list ladder. Higher rungs (mainline) get
/// larger size, heavier weight, tighter tracking; deeper variations step
/// down each axis so the hierarchy is legible at a glance.
class _MoveLadder {
  final double sanSize;
  final FontWeight sanWeight;
  final double sanLetterSpacing;
  final double numberSize;
  final double numberAlpha;

  const _MoveLadder({
    required this.sanSize,
    required this.sanWeight,
    required this.sanLetterSpacing,
    required this.numberSize,
    required this.numberAlpha,
  });
}

class _AnalysisBoardState extends ConsumerState<_AnalysisBoard>
    with TickerProviderStateMixin {
  bool _showDelayedGameEndingEffect = false;
  bool _wasAtEnd = false;

  // Classified-move landing. [_landingSerial] bumps once per forward landing
  // on the page the user is looking at (a step or jump forward, autoplay, a
  // live move, a move played on the board), never on a rebuild or a backward
  // step, and is the [ClassificationLanding] trigger. [_landingPlyKey] names
  // the ply that landed, so the animation only draws while it is displayed.
  // [_landingClass] is the class that ply carried on the frame it landed,
  // latched once per serial: a class that resolves later (a finished report,
  // Lichess annotations, a hand-applied NAG) never turns a past landing into
  // a new one.
  int _landingSerial = 0;
  String? _landingPlyKey;
  MoveClass? _landingClass;
  bool _landingClassLatched = true;
  bool _selectionRestoreScheduled = false;
  int? _lastSelectionClearRequestId;

  // chessground v10: the interactive board is driven by a [ChessboardController]
  // instead of being rebuilt with a new `fen`. We own it here, seed it in
  // initState, and push new positions via [updatePosition] in didUpdateWidget.
  //
  // Android PiP recovery intentionally re-keys/remounts the Chessboard to shake
  // a stale Surface after returning to the app. That remount must use a fresh
  // controller too: chessground detaches the old controller during deactivate(),
  // clearing its animation handles, and reusing it can trip
  // `ChessboardController.fadeAnimation`'s null-check during the next build.
  late ChessboardController _boardController;
  int _attachedAndroidPipRecoveryEpoch = 0;

  // Swipe-to-flip: drag-driven progress + a fixed-duration commit animation.
  // Progress is the unit-π rotation factor (×π → radians for Transform.rotateX).
  // ±0.5 = ±π/2 = edge-on. The orientation swap happens at the edge-on
  // midpoint so the visible rotation stays continuous: animate to ±0.5, call
  // flipBoard(), jump to the opposite ±0.5, animate to 0.
  //
  // Pacing is symmetric by construction: each phase uses an AnimationController
  // whose duration scales linearly with the rotation distance, so angular
  // velocity is identical in both swipe directions regardless of how far the
  // user dragged before releasing.
  static const double _flipMaxProgress = 0.5;
  static const double _flipCommitProgressThreshold = 0.18;
  static const double _flipCommitVelocityThreshold = 600.0;
  static const Duration _flipPhaseFullDuration = Duration(milliseconds: 220);
  static const Duration _flipPhaseMinDuration = Duration(milliseconds: 90);

  late final AnimationController _flipCommitCtrl;
  // Live rotation progress (in units of π). Bound to a ValueNotifier so the
  // wrapper rebuilds only when rotation changes, leaving the chessboard
  // subtree untouched on every other frame.
  late final ValueNotifier<double> _flipProgress;
  // Current commit phase tween — re-targeted before each forward().
  double _flipPhaseFrom = 0.0;
  double _flipPhaseTo = 0.0;
  bool _flipDragActive = false;
  bool _flipCommitting = false;
  // Bumped on every drag start and on every commit. An in-flight commit bails
  // if its captured token is stale, so a new gesture can preempt the previous
  // animation cleanly without leaving _flipCommitting stuck true.
  int _flipCommitToken = 0;

  // Double-tap-to-like: transient heart bursts spawned at the tap point.
  final HeartBurstController _burstController = HeartBurstController();
  late final LikeFlightAnchor _likeFlightAnchor;
  Offset _lastTapPosition = Offset.zero;
  Offset _lastTapGlobalPosition = Offset.zero;
  OverlayEntry? _flyingHeartEntry;
  bool _likeInteractionInProgress = false;
  int _likeInteractionToken = 0;

  // Contextual "Did you like this game?" reminder (see LikeNudge). Raised at
  // the end of a finished game once the persisted cadence says the user has
  // gone a long stretch without liking anything. The capsule itself is hosted
  // over the notation ([LikeNudgeOverlay]), not on this board.
  bool _likeNudgeVisible = false;
  bool _likeNudgeCheckInProgress = false;
  Timer? _likeNudgeSafetyTimer;
  StateController<LikeNudgeOffer?>? _likeNudgeOfferController;
  // Same-square double-tap-to-like tracking. We detect the "like" double-tap
  // with a passive Listener (raw pointer events) instead of a
  // DoubleTapGestureRecognizer. A DoubleTapGestureRecognizer lives in the
  // gesture arena and holds the pointer stream across two taps to disambiguate;
  // that robs chessground's own pointer-based board (also a raw Listener) of the
  // first tap's clean pointer-up, so the second tap of a tap-two-squares move
  // gets rejected and the move silently fails. A passive Listener never enters
  // the arena, so tap-to-move stays pristine. We only treat two quick taps on
  // the SAME board square as a like — a move's two taps always land on DIFFERENT
  // squares, so a move can never be mistaken for a like.
  int? _lastLikeTapSquareIndex;
  Duration? _lastLikeTapTimestamp;
  static const Duration _likeInteractionLikeDuration = Duration(
    milliseconds: 1650,
  );
  static const Duration _likeInteractionUnlikeDuration = Duration(
    milliseconds: 900,
  );

  /// Tracks the latest mounted board state for the debug VM service
  /// extension `likeBoard` so agents (marionette MCP) can trigger the like
  /// chain without fighting the chessground gesture arena.
  static _AnalysisBoardState? _debugLatest;
  static bool _debugExtRegistered = false;

  void _scheduleSelectionRestore() {
    if (_selectionRestoreScheduled) return;
    _selectionRestoreScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _selectionRestoreScheduled = false;
      // Restore interactivity after the one-frame non-interactive update that
      // dropped the board's tap-selection. The fen is unchanged here, so the
      // controller only flips playerSide back — no piece re-animation.
      _boardController.updatePosition(
        _gameDataFor(widget.chessBoardState.analysisState),
      );
    });
  }

  /// True only at the end of the original game mainline (not analysis variations).
  /// movePointer: [] = initial pos, [n] = mainline move n, [n,v,m,...] = variation
  bool _isAtGameEnd(AnalysisBoardState s) {
    return _isAnalysisAtFinishedSharePosition(
      analysisState: s,
      game: widget.game,
    );
  }

  /// Identity of the displayed ply: where it sits in the tree and the move
  /// that produced it (a replaced move at the same pointer is a new ply).
  static String _classifiedLandingPlyKey(AnalysisBoardState analysis) =>
      '${NotationPointer.encode(analysis.movePointer)}|${analysis.lastMove?.uci}';

  /// Records a forward landing for [ClassificationLanding]. Mirrors the move
  /// sound's own rule (the screen's audio listener announces a move only when
  /// the ply index advances), so a classified move's sound and its landing
  /// arrive together; opening a board is the one exception (see below).
  void _trackClassifiedLanding(_AnalysisBoard oldWidget) {
    if (widget.game.gameId != oldWidget.game.gameId) {
      // The board was handed another game: nothing of the old one landed here.
      _landingPlyKey = null;
      return;
    }
    final before = oldWidget.chessBoardState.analysisState;
    final after = widget.chessBoardState.analysisState;
    // A landing lasts only while its ply is displayed. Coming back to it
    // without advancing (a same-index jump, closing a PV preview) is not a
    // new landing, so the ply is forgotten the moment the board leaves it.
    if (_landingPlyKey != null &&
        _landingPlyKey != _classifiedLandingPlyKey(after)) {
      _landingPlyKey = null;
    }
    if (!widget.isActivePage) return;
    // Opening a board is not a landing: the first parse jumps from the
    // loading placeholder (no moves, index -1) straight to the shown move.
    if (oldWidget.chessBoardState.isLoadingMoves ||
        (before.lastMove == null && before.allMoves.isEmpty)) {
      return;
    }
    if (after.currentMoveIndex <= before.currentMoveIndex) return;
    if (after.lastMove == null) return;
    _landingSerial++;
    _landingPlyKey = _classifiedLandingPlyKey(after);
    _landingClass = null;
    _landingClassLatched = false;
  }

  Square? _lastMoveDestinationSquare(Move? lastMove) {
    if (lastMove == null) return null;
    if (lastMove is NormalMove) {
      // Castling is encoded as king-captures-rook in dartchess.
      // Map to the king's actual destination square for annotation placement.
      final from = lastMove.from;
      final to = lastMove.to;
      if (from == Square.e1 && to == Square.h1) return Square.g1;
      if (from == Square.e1 && to == Square.a1) return Square.c1;
      if (from == Square.e8 && to == Square.h8) return Square.g8;
      if (from == Square.e8 && to == Square.a8) return Square.c8;
      return to;
    }
    final squares = lastMove.squares.toList();
    if (squares.isEmpty) return null;
    return squares.last;
  }

  /// The move's `[%cal]` arrows and `[%csl]` squares, in the palette every
  /// board shares ([pgnCommentShapes]; the collection stories draw them too).
  Iterable<Shape> _extractAnnotationShapes(ChessMove? move) {
    if (move == null) return const [];
    // A variation's lead-in (`( { [%cal Gh4h5] Instead } 93. h5 )`) draws
    // with its move, as the collection stories draw it.
    return pgnCommentShapes([
      ...?move.startingComments,
      ...?move.comments,
    ]);
  }

  /// [selfContainedChild] is true when [child] already paints its own filled
  /// disc edge-to-edge (the classification badge SVGs do). Those must not get a
  /// second coloured circle behind them, nor inset padding — the glyph is
  /// already positioned against its own disc by the designer. Text NAG badges
  /// pass false and rely on this container for the fill.
  Positioned _buildBoardBadge({
    required Square square,
    required Color color,
    required Widget child,
    double sizeFactor = 0.42,
    bool selfContainedChild = false,
  }) {
    final squareSize = widget.size / 8;
    final effectiveFile = widget.isFlipped ? 7 - square.file : square.file;
    final effectiveRank = widget.isFlipped ? square.rank : 7 - square.rank;
    final left = effectiveFile * squareSize;
    final top = effectiveRank * squareSize;
    final badgeSize = squareSize * sizeFactor;
    final badgeLeftRaw = left + squareSize - (badgeSize / 2);
    final badgeTopRaw = top - (badgeSize / 2) + (squareSize * 0.04);
    final badgeLeft = badgeLeftRaw.clamp(0.0, widget.size - badgeSize);
    final badgeTop = badgeTopRaw.clamp(0.0, widget.size - badgeSize);

    return Positioned(
      left: badgeLeft,
      top: badgeTop,
      child: IgnorePointer(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.6, end: 1.0),
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutBack,
          builder: (context, scale, c) =>
              Transform.scale(scale: scale, child: c),
          child: Container(
            width: badgeSize,
            height: badgeSize,
            decoration: BoxDecoration(
              // Shadow and rim still key off the circle shape when the fill is
              // transparent, so a self-contained badge keeps its separation
              // from the board underneath.
              color: selfContainedChild ? Colors.transparent : color,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.45),
                  blurRadius: 4,
                  offset: const Offset(0, 1),
                ),
              ],
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.18),
                width: 0.5,
              ),
            ),
            padding: selfContainedChild
                ? EdgeInsets.zero
                : EdgeInsets.all(badgeSize * 0.16),
            child: RepaintBoundary(child: child),
          ),
        ),
      ),
    );
  }

  Positioned _buildBoardAnnotationBadge({
    required Square square,
    required LichessMoveAnnotation annotation,
  }) {
    return _buildBoardBadge(
      square: square,
      color: annotation.type.color,
      sizeFactor: 0.40,
      selfContainedChild: true,
      child: SvgPicture.asset(
        annotation.type.iconAssetPath,
        fit: BoxFit.contain,
      ),
    );
  }

  /// Render any NAG that doesn't have a dedicated SVG as a Container+Text
  /// badge — same anchor + shadow language as the SVG badges, but the symbol
  /// is the literal Unicode glyph from [NagDisplay].
  Positioned _buildBoardNagTextBadge({
    required Square square,
    required NagDisplay display,
  }) {
    final squareSize = widget.size / 8;
    final badgeSize = squareSize * 0.42;
    return _buildBoardBadge(
      square: square,
      color: display.color,
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            display.symbol,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              height: 1.0,
              fontSize: badgeSize * 0.62,
              letterSpacing: -0.5,
            ),
          ),
        ),
      ),
    );
  }

  @override
  void didUpdateWidget(covariant _AnalysisBoard oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.index != oldWidget.index) {
      _likeNudgeOfferController?.state = null;
      _likeNudgeOfferController = ref.read(
        likeNudgeOfferProvider(widget.index).notifier,
      );
      _likeFlightAnchor.unregisterPageLike(oldWidget.index, _likeFromOffBoard);
      _likeFlightAnchor.registerPageLike(widget.index, _likeFromOffBoard);
    }

    if (widget.game.gameId != oldWidget.game.gameId) {
      _cancelLikeInteraction(resetAnchor: true);
    }

    _trackClassifiedLanding(oldWidget);

    // We used to bump a _selectionEpoch and re-key the Chessboard on every
    // external FEN change to clear chessground's tap-selection — but the
    // resulting widget remount made chessground's didUpdateWidget never run,
    // which skipped its built-in 200ms piece-translation animation. The
    // key is now stable so chessground sees the FEN change and animates
    // pieces from the old to the new squares.

    final analysisState = widget.chessBoardState.analysisState;
    final isAtGameEnd = _isAtGameEnd(analysisState);
    final gameStatus = widget.game.gameStatus;
    final isGameOver =
        gameStatus != GameStatus.ongoing && gameStatus != GameStatus.unknown;
    final shouldShowEffect = isGameOver && isAtGameEnd;

    if (shouldShowEffect && !_wasAtEnd) {
      // didUpdateWidget can run inside a LayoutBuilder's performLayout, so
      // mutating the provider here throws "Tried to modify a provider while
      // the widget tree was building." Defer the write past the current frame.
      final gameId = widget.game.gameId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(eventNoSpoilersRevealedGamesProvider.notifier).reveal(gameId);
      });
    }

    // When navigating TO the final position, delay showing the effect for animation
    if (shouldShowEffect && !_wasAtEnd) {
      _showDelayedGameEndingEffect = false;
      Future.delayed(const Duration(milliseconds: 220), () {
        if (mounted && _isAtGameEnd(widget.chessBoardState.analysisState)) {
          setState(() => _showDelayedGameEndingEffect = true);
        }
      });
    }
    // When navigating AWAY from the final position, delay hiding the effect for animation
    else if (!shouldShowEffect && _wasAtEnd && _showDelayedGameEndingEffect) {
      Future.delayed(const Duration(milliseconds: 220), () {
        if (mounted && !_isAtGameEnd(widget.chessBoardState.analysisState)) {
          setState(() => _showDelayedGameEndingEffect = false);
        }
      });
    }
    // For other cases (e.g., game not over, entered analysis variation), hide immediately
    else if (!shouldShowEffect && !_wasAtEnd) {
      _showDelayedGameEndingEffect = false;
    }

    // Contextual like reminder. Ask when this board is the one on screen and
    // the user has just arrived at a finished game's final position — either by
    // playing to the end here, or by swiping onto a board that was already
    // resting there.
    //
    // The third clause matters because this board is recycled: when the games
    // list hydrates, a different game can be handed to a slot that is already
    // active and already resting at an end position, so neither of the first
    // two clauses would fire and that game would never be counted.
    if (shouldShowEffect &&
        widget.isActivePage &&
        (!_wasAtEnd ||
            !oldWidget.isActivePage ||
            widget.game.gameId != oldWidget.game.gameId)) {
      _scheduleLikeNudgeCheck();
    }
    // ...and retire it the moment its moment passes: swiping away, stepping
    // back off the final position, or the board being handed a different game.
    if (_likeNudgeVisible &&
        (!widget.isActivePage ||
            !isAtGameEnd ||
            widget.game.gameId != oldWidget.game.gameId)) {
      _retireLikeNudge();
    }

    _wasAtEnd = isAtGameEnd;

    // External flip (e.g., bottom-nav button): if orientation changed
    // without us driving the commit, play a quick swing-in so it doesn't
    // snap. We start at edge-on with the new orientation already rendered
    // and animate back to flat.
    if (widget.isFlipped != oldWidget.isFlipped &&
        !_flipDragActive &&
        !_flipCommitting &&
        _flipProgress.value == 0) {
      _flipPhaseFrom = _flipMaxProgress;
      _flipPhaseTo = 0.0;
      _flipProgress.value = _flipPhaseFrom;
      _flipCommitCtrl.duration = _flipPhaseFullDuration;
      _flipCommitCtrl.forward(from: 0.0);
    }

    // chessground v10: drive the board through its controller. Mutating the
    // controller from didUpdateWidget is the standard controller-sync pattern
    // (like setting TextEditingController.text) and is safe even though the
    // board rebuilds in response. Nav arrows bump the selection-clear request
    // right before moving, so detect it here and flip the board non-interactive
    // for the update to drop a stale tap-selection, then restore next frame.
    final reqId = ref.read(
      boardSelectionClearRequestProvider(
        _boardSelectionClearKey(widget.game, widget.index),
      ),
    );
    final clearSelection =
        _lastSelectionClearRequestId != null &&
        _lastSelectionClearRequestId != reqId;
    _lastSelectionClearRequestId = reqId;
    _boardController.updatePosition(
      _gameDataFor(
        widget.chessBoardState.analysisState,
        nonInteractive: clearSelection,
      ),
    );
    if (clearSelection) _scheduleSelectionRestore();

    // Mirror a *programmatic* promotion (PV/variant playback sets
    // analysisState.promotionMove) onto the controller so the board shows its
    // selector. React only to changes: a user-initiated promotion is driven by
    // the board internally and never touches analysisState.promotionMove, so
    // this guard never cancels it.
    final oldPromotion = oldWidget.chessBoardState.analysisState.promotionMove;
    final newPromotion = widget.chessBoardState.analysisState.promotionMove;
    if (oldPromotion?.uci != newPromotion?.uci) {
      _boardController.pendingPromotion = newPromotion;
    }
  }

  @override
  void initState() {
    super.initState();
    _likeFlightAnchor = ref.read(likeFlightAnchorProvider);
    _likeFlightAnchor.registerPageLike(widget.index, _likeFromOffBoard);
    _likeNudgeOfferController = ref.read(
      likeNudgeOfferProvider(widget.index).notifier,
    );
    final analysisState = widget.chessBoardState.analysisState;
    _wasAtEnd = _isAtGameEnd(analysisState);
    _boardController = ChessboardController(game: _gameDataFor(analysisState));
    _seedBoardControllerPromotion(analysisState);
    _attachBoardControllerPromotionListener();
    // Baseline the selection-clear request so the first nav move is detected.
    _lastSelectionClearRequestId = ref.read(
      boardSelectionClearRequestProvider(
        _boardSelectionClearKey(widget.game, widget.index),
      ),
    );

    // If starting at the end position, show effect immediately
    final gameStatus = widget.game.gameStatus;
    final isGameOver =
        gameStatus != GameStatus.ongoing && gameStatus != GameStatus.unknown;
    if (isGameOver && _wasAtEnd) {
      _showDelayedGameEndingEffect = true;
      // Opening straight onto a finished game's final position (deep link, a
      // game reopened from a list) is the same moment as playing to the end.
      if (widget.isActivePage && _isFinishedGame) {
        _scheduleLikeNudgeCheck();
      }
    }

    _flipProgress = ValueNotifier<double>(0.0);
    _flipCommitCtrl = AnimationController(
      vsync: this,
      duration: _flipPhaseFullDuration,
    )..addListener(_drivePhaseFromController);

    if (kDebugMode) {
      _debugLatest = this;
      if (!_debugExtRegistered) {
        _debugExtRegistered = true;
        developer.registerExtension('ext.flutter.likeBoard', (
          method,
          params,
        ) async {
          _debugLatest?._handleDoubleTapLike();
          return developer.ServiceExtensionResponse.result('{"ok":true}');
        });
      }
    }
  }

  void _attachBoardControllerPromotionListener() {
    // When the board's promotion selector closes (pick or dismiss) it clears
    // pendingPromotion. Mirror that back so a *cancelled* programmatic promotion
    // doesn't leave analysisState.promotionMove stale (guarded clear → safe).
    // pendingPromotionNotifier is @internal but is the only signal for "selector
    // closed" — the controller doesn't notifyListeners on promotion changes.
    // ignore: invalid_use_of_internal_member
    _boardController.pendingPromotionNotifier.addListener(
      _onBoardPendingPromotionChanged,
    );
  }

  void _detachBoardControllerPromotionListener(
    ChessboardController controller,
  ) {
    // ignore: invalid_use_of_internal_member
    controller.pendingPromotionNotifier.removeListener(
      _onBoardPendingPromotionChanged,
    );
  }

  void _seedBoardControllerPromotion(AnalysisBoardState analysisState) {
    // Seed a pending programmatic promotion if one already exists at mount,
    // hot-reload, or Android PiP recovery remount so the selector still appears.
    if (analysisState.promotionMove != null) {
      _boardController.pendingPromotion = analysisState.promotionMove;
    }
  }

  void _replaceBoardControllerForAndroidPipRecovery(int recoveryEpoch) {
    if (recoveryEpoch == _attachedAndroidPipRecoveryEpoch) return;
    _attachedAndroidPipRecoveryEpoch = recoveryEpoch;

    final previousController = _boardController;
    _detachBoardControllerPromotionListener(previousController);

    final analysisState = widget.chessBoardState.analysisState;
    _boardController = ChessboardController(game: _gameDataFor(analysisState));
    _seedBoardControllerPromotion(analysisState);
    _attachBoardControllerPromotionListener();

    // Let the old Chessboard finish its deactivate/dispose with the controller
    // it was built with before disposing the controller object itself.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      previousController.dispose();
    });
  }

  @override
  void dispose() {
    _cancelLikeInteraction(resetAnchor: true);
    _retireLikeNudge(syncNow: true);
    _likeNudgeOfferController = null;
    _likeFlightAnchor.unregisterPageLike(widget.index, _likeFromOffBoard);
    _detachBoardControllerPromotionListener(_boardController);
    _boardController.dispose();
    _flipCommitCtrl.dispose();
    _flipProgress.dispose();
    _burstController.dispose();
    super.dispose();
  }

  /// The board cleared its promotion selector (the user picked a piece or
  /// dismissed it). If a *programmatic* promotion is still recorded in app state
  /// we clear it: a user-picked move already clears it via [onAnalysisMove], but
  /// a dismissed one would otherwise linger and block re-opening the selector.
  /// The notifier setter is null on a closed selector; the provider clear is
  /// guarded so the null we set ourselves during didUpdateWidget is a no-op.
  void _onBoardPendingPromotionChanged() {
    if (_boardController.pendingPromotion != null) return;
    ref
        .read(
          chessBoardScreenProviderNew(
            ChessBoardProviderParams(game: widget.game, index: widget.index),
          ).notifier,
        )
        .onAnalysisPromotionDismissed();
  }

  /// Builds the chessground [GameData] snapshot for an analysis state.
  ///
  /// chessground v10 folds the position (`fen`), `lastMove` and check square
  /// into [GameData]; the controller animates between successive snapshots.
  ///
  /// Pass [nonInteractive] to force `playerSide: none` — the board drops its
  /// tap-selection when it becomes non-interactive (see [_onControllerChange]
  /// in chessground), which is how we clear a stale selection on navigation.
  GameData _gameDataFor(
    AnalysisBoardState analysis, {
    bool nonInteractive = false,
  }) {
    final position = analysis.position;
    final sideToMove = position.turn;
    final playerSide = nonInteractive
        ? PlayerSide.none
        : (sideToMove == Side.white ? PlayerSide.white : PlayerSide.black);
    return GameData(
      fen: position.fen,
      playerSide: playerSide,
      sideToMove: sideToMove,
      validMoves: analysis.validMoves,
      lastMove: analysis.lastMove,
      kingSquareInCheck: position.isCheck
          ? position.board.kingOf(sideToMove)
          : null,
    );
  }

  // Drive the live rotation from the phase tween. easeInOutCubic keeps
  // angular velocity continuous across the edge-on midpoint (the curve's
  // derivative is 0 at both endpoints), so the two phases visually weld
  // into one continuous flip with no bump or wobble.
  void _drivePhaseFromController() {
    final t = Curves.easeInOutCubic.transform(_flipCommitCtrl.value);
    _flipProgress.value = _flipPhaseFrom + (_flipPhaseTo - _flipPhaseFrom) * t;
  }

  // Duration scales linearly with how much of the half-rotation this phase
  // covers, so angular speed stays constant — a short phase (user already
  // dragged most of the way) finishes quickly, a full phase takes the base
  // duration. Floored at _flipPhaseMinDuration so a near-edge release still
  // reads as motion instead of a snap.
  Duration _scaledPhaseDuration(double phaseDistance) {
    final normalized = (phaseDistance / _flipMaxProgress).clamp(0.0, 1.0);
    final scaledMs = (_flipPhaseFullDuration.inMilliseconds * normalized)
        .round();
    final minMs = _flipPhaseMinDuration.inMilliseconds;
    return Duration(milliseconds: scaledMs < minMs ? minMs : scaledMs);
  }

  void _onFlipDragStart(DragStartDetails details) {
    // Always allow a fresh gesture to take over — even mid-commit. Bump the
    // token so any in-flight _commitFlip bails on its next await, then stop
    // the commit controller so the user picks up rotation from where it is.
    _flipCommitToken++;
    _flipCommitting = false;
    _flipDragActive = true;
    _flipCommitCtrl.stop();
    _flipProgress.value = _flipProgress.value.clamp(
      -_flipMaxProgress,
      _flipMaxProgress,
    );
  }

  void _onFlipDragUpdate(DragUpdateDetails details) {
    if (!_flipDragActive) return;
    final delta = details.primaryDelta ?? 0.0;
    if (delta == 0.0 || widget.size <= 0) return;
    // Map raw pixels to progress: a full board height of swipe corresponds
    // to the full ±_flipMaxProgress range (i.e., edge-on).
    final progressDelta = (delta / widget.size) * _flipMaxProgress;
    _flipProgress.value = (_flipProgress.value + progressDelta).clamp(
      -_flipMaxProgress,
      _flipMaxProgress,
    );
  }

  void _onFlipDragEnd(DragEndDetails details) {
    if (!_flipDragActive) return;
    _flipDragActive = false;
    final v = _flipProgress.value;
    final velocity = details.primaryVelocity ?? 0.0;
    final pastThreshold = v.abs() >= _flipCommitProgressThreshold;
    final hasFlingVelocity = velocity.abs() >= _flipCommitVelocityThreshold;
    // If the fling agrees with the current direction (or is dominant),
    // commit. Otherwise either cancel (small drag, low velocity) or commit
    // if the user already dragged past the visual threshold.
    if (hasFlingVelocity || pastThreshold) {
      final commitSign = hasFlingVelocity
          ? (velocity > 0 ? 1.0 : -1.0)
          : (v >= 0 ? 1.0 : -1.0);
      _commitFlip(commitSign);
    } else {
      _animateToFlat();
    }
  }

  void _onFlipDragCancel() {
    if (!_flipDragActive) return;
    _flipDragActive = false;
    if (_flipCommitting) return;
    _animateToFlat();
  }

  void _animateToFlat() {
    _flipPhaseFrom = _flipProgress.value;
    _flipPhaseTo = 0.0;
    _flipCommitCtrl.duration = _scaledPhaseDuration(
      (_flipPhaseTo - _flipPhaseFrom).abs(),
    );
    _flipCommitCtrl.forward(from: 0.0);
  }

  /// Two-phase flip: animate to edge-on, swap orientation under cover of
  /// the invisible 90° midpoint, jump to the opposite edge-on, then animate
  /// back to flat. Both phases share the same per-π-radian duration and the
  /// same easeInOutCubic curve, so the angular speed is identical regardless
  /// of swipe direction or how far the user dragged before releasing.
  /// Driven by awaited TickerFutures so the state machine can't desync —
  /// and any new drag bumps the token to bail us out.
  Future<void> _commitFlip(double sign) async {
    final token = ++_flipCommitToken;
    _flipCommitting = true;
    try {
      // Phase 1: drive rotation from current position to edge-on.
      _flipPhaseFrom = _flipProgress.value;
      _flipPhaseTo = sign * _flipMaxProgress;
      _flipCommitCtrl.duration = _scaledPhaseDuration(
        (_flipPhaseTo - _flipPhaseFrom).abs(),
      );
      await _flipCommitCtrl.forward(from: 0.0);
      if (!mounted || token != _flipCommitToken) return;

      // At the invisible midpoint, swap the real orientation. The board
      // rebuild is queued by Riverpod and lands on the next frame, by which
      // time we're already on the back half of the rotation.
      ref
          .read(
            chessBoardScreenProviderNew(
              ChessBoardProviderParams(game: widget.game, index: widget.index),
            ).notifier,
          )
          .flipBoard();
      HapticFeedback.lightImpact();

      // Phase 2: jump to the opposite edge-on (visually identical — both
      // render as a horizontal line) and animate back to flat over the full
      // half-rotation. Always the base duration, so the second half feels
      // identical between swipe directions.
      _flipPhaseFrom = -sign * _flipMaxProgress;
      _flipPhaseTo = 0.0;
      _flipProgress.value = _flipPhaseFrom;
      _flipCommitCtrl.duration = _flipPhaseFullDuration;
      await _flipCommitCtrl.forward(from: 0.0);
      if (!mounted || token != _flipCommitToken) return;
      // Belt-and-braces: snap to a clean zero so a future drag starts from
      // exactly flat, even if the curve left a sub-pixel ε.
      _flipProgress.value = 0.0;
    } finally {
      if (mounted && token == _flipCommitToken) {
        _flipCommitting = false;
      }
    }
  }

  // 3D card-flip wrapper. Listens to the rotation progress and applies an
  // X-axis rotation with perspective plus a subtle scale dip toward edge-on
  // so the flip reads as a tactile, physical card turn.
  //
  // Gesture layering (outer → inner):
  //   * Listener (passive, raw pointer events) — detects the same-square
  //     double-tap-to-like WITHOUT entering the gesture arena, so it can never
  //     swallow a tap-to-move. See _handleBoardPointerDownForLike.
  //   * GestureDetector — picks up vertical drags only (the card flip). A pure
  //     tap has no drag, so the drag recognizer loses the arena on taps and the
  //     Chessboard's own pointer-based tap-to-move stays intact.
  /// Wraps the board in its gesture layers.
  ///
  /// The contextual like reminder used to occupy a [Positioned] slot in this
  /// stack (over the bottom ranks). It now lives on the notation panel via
  /// [LikeNudgeOverlay] so it cannot cover pieces. The wrapping [Stack] stays
  /// so this subtree's root type never changes — adding and removing it would
  /// remount the Chessboard, and chessground detaches its controller on
  /// deactivate, which can trip `ChessboardController.fadeAnimation`.
  Widget _wrapWithFlipGesture(Widget child) {
    return Stack(
      clipBehavior: Clip.none,
      // The board can sit on the screen's edge (eval bar hidden): a piece
      // dragged from there must never start the page's back swipe.
      children: [BoardEdgeGuard(child: _wrapWithBoardGestures(child))],
    );
  }

  bool _boardHoldConsumed = false;
  PointerDownEvent? _pendingLikeTap;
  int _likePointerCount = 0;

  Widget _wrapWithBoardGestures(Widget child) {
    return Listener(
      behavior: HitTestBehavior.deferToChild,
      onPointerDown: (event) {
        _likePointerCount++;
        if (_likePointerCount == 1) {
          _boardHoldConsumed = false;
          _pendingLikeTap = event;
        } else {
          _pendingLikeTap = null;
          _resetLikeTapTracking();
        }
      },
      onPointerMove: (event) {
        final down = _pendingLikeTap;
        if (down != null &&
            down.pointer == event.pointer &&
            (event.position - down.position).distance > kTouchSlop) {
          _pendingLikeTap = null;
          _resetLikeTapTracking();
        }
      },
      onPointerUp: (event) {
        _likePointerCount = math.max(0, _likePointerCount - 1);
        final down = _pendingLikeTap;
        _pendingLikeTap = null;
        if (!_boardHoldConsumed &&
            down != null &&
            down.pointer == event.pointer &&
            event.timeStamp - down.timeStamp < kLongPressTimeout) {
          _handleBoardPointerDownForLike(down);
        }
      },
      onPointerCancel: (_) {
        _likePointerCount = math.max(0, _likePointerCount - 1);
        _pendingLikeTap = null;
        _resetLikeTapTracking();
      },
      child: GestureDetector(
        behavior: HitTestBehavior.deferToChild,
        onVerticalDragStart: (details) {
          if (!_boardHoldConsumed) _onFlipDragStart(details);
        },
        onVerticalDragUpdate: (details) {
          if (!_boardHoldConsumed) _onFlipDragUpdate(details);
        },
        onVerticalDragEnd: (details) {
          if (!_boardHoldConsumed) _onFlipDragEnd(details);
        },
        onVerticalDragCancel: _onFlipDragCancel,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            ValueListenableBuilder<double>(
              valueListenable: _flipProgress,
              child: child,
              builder: (context, progress, c) {
                if (progress == 0.0) return c!;
                final rotation = progress * math.pi;
                // Peaks at ~6% shrink when edge-on (|rotation| = π/2), eases back
                // to 1.0 at flat. Sells the depth without making pieces lose
                // tap-target presence mid-flip.
                final scale = 1.0 - 0.06 * math.sin(rotation.abs());
                return Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, 0.0014)
                    ..rotateX(rotation)
                    ..scaleByDouble(scale, scale, scale, 1.0),
                  child: c,
                );
              },
            ),
            // Heart-burst overlay — sits flat over the board (never rotates with
            // the flip), ignores pointers, and removes itself when each burst ends.
            Positioned.fill(
              child: Builder(
                builder: (context) => HeartBurstLayer(
                  controller: _burstController,
                  color: context.colors.danger,
                  reduceMotion: MediaQuery.disableAnimationsOf(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Counts a released tap toward same-square double-tap-to-like.
  ///
  /// The passive [Listener] passes the original down event only after release,
  /// excluding holds, swipes, and multi-touch. It never joins the
  /// gesture arena and never steals a tap from chessground's pointer-based
  /// tap-to-move. A tap-two-squares move always lands its two taps on two
  /// DIFFERENT squares, so by only firing when two quick taps hit the SAME
  /// board square we guarantee a move can never be mistaken for a like.
  void _handleBoardPointerDownForLike(PointerDownEvent event) {
    // Mouse right/middle clicks and multi-touch shouldn't arm a like.
    if (event.buttons != kPrimaryButton && event.buttons != 0) {
      _resetLikeTapTracking();
      return;
    }

    final boardSize = widget.size;
    final squareSize = boardSize / 8;
    if (squareSize <= 0) {
      _resetLikeTapTracking();
      return;
    }

    final local = event.localPosition;
    // Taps outside the board square (e.g. coordinate gutters) never count.
    if (local.dx < 0 ||
        local.dy < 0 ||
        local.dx >= boardSize ||
        local.dy >= boardSize) {
      _resetLikeTapTracking();
      return;
    }

    final file = (local.dx / squareSize).floor().clamp(0, 7);
    final rank = (local.dy / squareSize).floor().clamp(0, 7);
    final squareIndex = rank * 8 + file;

    final lastIndex = _lastLikeTapSquareIndex;
    final lastTime = _lastLikeTapTimestamp;
    final isSameSquare = lastIndex != null && lastIndex == squareIndex;
    final withinWindow =
        lastTime != null && (event.timeStamp - lastTime) <= kDoubleTapTimeout;

    if (isSameSquare && withinWindow) {
      // Second quick tap on the same square → like. Reset so a held third tap
      // can't immediately re-fire.
      _resetLikeTapTracking();
      _lastTapPosition = local;
      _lastTapGlobalPosition = event.position;
      _handleDoubleTapLike();
    } else {
      // First tap, a different square, or too slow → (re)arm for a possible
      // same-square second tap.
      _lastLikeTapSquareIndex = squareIndex;
      _lastLikeTapTimestamp = event.timeStamp;
    }
  }

  void _resetLikeTapTracking() {
    _lastLikeTapSquareIndex = null;
    _lastLikeTapTimestamp = null;
  }

  /// Likes/unlikes the currently-displayed game and spawns the matching burst.
  /// Source-agnostic: broadcast, gamebase and twic games are all likeable; the
  /// double-tap saves a real SavedAnalysis into the per-user "Liked Games"
  /// folder via the canonical "Add to library" flow.
  ///
  /// On LIKE, the chained sequence is:
  ///   1. Burst spawns on the board.
  ///   2. Save button slot stays as the normal save/edit icon.
  ///   3. When the burst finishes, a small "flying heart" overlay tweens
  ///      from the burst's screen position to the save-button slot.
  ///   4. On landing, the save/edit icon remains visible with a small red heart
  ///      badge under it (game is now liked).
  void _handleDoubleTapLike() {
    final game = widget.game;
    debugPrint('[HeartFlight] like-trigger fired source=${game.source.name}');
    if (!_isLikeableSource(game.source)) return;
    // A like saves the game: never where the board keeps it in.
    if (!_BoardLikeScope.read(context)) return;
    if (_isOwnDatabaseGame(game)) {
      debugPrint(
        '[HeartFlight] like-trigger blocked own-database gameId=${game.gameId}',
      );
      return;
    }
    if (_likeInteractionInProgress) {
      debugPrint(
        '[HeartFlight] like-trigger ignored in-flight gameId=${game.gameId}',
      );
      return;
    }

    _likeInteractionInProgress = true;
    final interactionToken = ++_likeInteractionToken;
    _removeFlyingHeartEntry();

    final wasLiked =
        ref
            .read(likedGamesProvider)
            .valueOrNull
            ?.any((a) => a.sourceGameId == game.likeId) ??
        false;
    final tapLocal = _lastTapPosition == Offset.zero
        ? Offset(widget.size / 2, widget.size / 2)
        : _lastTapPosition;
    final tapGlobal = _lastTapGlobalPosition == Offset.zero
        ? tapLocal
        : _lastTapGlobalPosition;

    final anchor = _likeFlightAnchor;

    if (!wasLiked) {
      // Stronger initial "thump" — feels tactile under a real double-tap.
      // No haptic for unlike (intentional asymmetry per user feedback).
      HapticFeedback.mediumImpact();
      anchor.start(); // save button slot receives the incoming heart flight
      // The tag chip is offered once the flying heart has DOCKED (see
      // _runFlight) — not on a fixed timer — so the toolbar hands over to the
      // chip only after the heart has finished landing on the save button.
    }

    _burstController.spawn(
      position: tapLocal,
      isUnlike: wasLiked,
      onFinished: () {
        if (!mounted) return;
        if (interactionToken != _likeInteractionToken) return;
        if (wasLiked) return; // unlike: no flight, no slot fill
        _runFlight(
          from: tapGlobal,
          anchor: anchor,
          interactionToken: interactionToken,
          game: game,
        );
      },
    );

    // Fire-and-forget — the notifier handles optimistic state + rollback. A
    // write that did not land is said: the heart has already flown, and it
    // must not be the only answer to a like that was never saved.
    final messenger = ScaffoldMessenger.maybeOf(context);
    void reportLikeFailure([Object? error]) {
      if (messenger == null || !messenger.mounted) return;
      showAppSnackOn(
        messenger,
        userFacingError(
          error,
          fallback: wasLiked
              ? "Couldn't remove this like. Please try again."
              : "Couldn't save your like. Please try again.",
        ),
        tone: AppSnackTone.danger,
      );
    }

    final toggleFuture = ref
        .read(likedGamesProvider.notifier)
        .toggle(game)
        .then<void>(
          (nowLiked) {
            // The notifier answers with the state it left; the same as
            // before the tap means the write was rolled back.
            if (nowLiked == wasLiked) reportLikeFailure();
          },
          onError: (Object error) {
            debugPrint('[HeartFlight] like-toggle failed: $error');
            reportLikeFailure(error);
          },
        );
    final visualFloor = Future<void>.delayed(
      wasLiked ? _likeInteractionUnlikeDuration : _likeInteractionLikeDuration,
    );
    unawaited(
      Future.wait<void>([toggleFuture, visualFloor])
          .catchError((Object error, StackTrace stackTrace) {
            debugPrint('[HeartFlight] like-toggle future failed: $error');
            return <void>[];
          })
          .whenComplete(() {
            if (!mounted) return;
            if (interactionToken != _likeInteractionToken) return;
            _likeInteractionInProgress = false;
          }),
    );
  }

  /// After a fresh like, hand the AppBar's action icons over to the tag chip
  /// (see [LikeTagChip]). A chosen tag is written onto the liked game's saved
  /// analysis; letting the chip's countdown elapse leaves it untagged (tagging
  /// is optional). Pre-fills with any tags the game already carries so re-likes
  /// read back continuously.
  ///
  /// The chip itself owns the write + dismissal; this only opens the offer.
  void _offerTagAfterLike(GamesTourModel game) {
    final liked = ref.read(likedGamesProvider).valueOrNull ?? const [];
    List<String> initialTags = const <String>[];
    for (final a in liked) {
      if (a.sourceGameId == game.likeId) {
        initialTags = a.tags;
        break;
      }
    }
    ref.read(tagChipOfferProvider).open(game.likeId, initialTags);
  }

  void _removeFlyingHeartEntry() {
    _flyingHeartEntry?.remove();
    _flyingHeartEntry = null;
  }

  void _cancelLikeInteraction({required bool resetAnchor}) {
    _likeInteractionToken++;
    _likeInteractionInProgress = false;
    _removeFlyingHeartEntry();
    if (resetAnchor) {
      _likeFlightAnchor.reset();
    }
  }

  void _runFlight({
    required Offset from,
    required LikeFlightAnchor anchor,
    required int interactionToken,
    required GamesTourModel game,
  }) {
    // Dock onto the small heart BADGE, not the whole save slot — so the big
    // heart lands exactly where, and at the same size as, the little heart it
    // turns into. Fall back to the slot rect only if the badge isn't laid out.
    final badgeRect = anchor.heartBadgeGlobalRect();
    final target = badgeRect ?? anchor.saveButtonGlobalRect();
    debugPrint('[HeartFlight] _runFlight from=$from target=${target?.center}');
    if (target == null) {
      // No slot to fly to — just complete the chain, then still offer the tag
      // chip (no save button to dock onto, but the like succeeded).
      anchor.land();
      Future.delayed(const Duration(milliseconds: 600), () {
        if (!mounted) return;
        if (interactionToken != _likeInteractionToken) return;
        anchor.reset();
      });
      Future.delayed(const Duration(milliseconds: 220), () {
        if (!mounted) return;
        if (interactionToken != _likeInteractionToken) return;
        _offerTagAfterLike(game);
      });
      return;
    }
    anchor.beginFlight();
    final overlay = Overlay.of(context, rootOverlay: true);
    final overlayBox = overlay.context.findRenderObject() as RenderBox;
    final flightFrom = overlayBox.globalToLocal(from);
    final flightTo = overlayBox.globalToLocal(target.center);
    final flightColor = context.colors.danger;
    // Visual continuity: start at the same size the in-board burst just ended
    // at (≈55% of board.shortestSide — matches HeartBurstLayer's default),
    // shrink down to the badge glyph size so the flying heart becomes the
    // badge — a continuous "big heart turns into the little one" morph.
    final startSize = widget.size * 0.55;
    final endSize = target.shortestSide;
    _removeFlyingHeartEntry();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => FlyingHeart(
        from: flightFrom,
        to: flightTo,
        color: flightColor,
        startSize: startSize,
        endSize: endSize,
        duration: const Duration(milliseconds: 470),
        onArrived: () {
          if (_flyingHeartEntry != entry) return;
          _removeFlyingHeartEntry();
          if (!mounted) return;
          if (interactionToken != _likeInteractionToken) return;
          anchor.land();
          // Tiny "click into place" haptic at the moment the heart docks.
          HapticFeedback.selectionClick();
          Future.delayed(const Duration(milliseconds: 540), () {
            if (!mounted) return;
            if (interactionToken != _likeInteractionToken) return;
            anchor.reset();
          });
          // Heart has docked — hand the toolbar over to the tag chip after
          // a short beat so the "click into place" reads first.
          Future.delayed(const Duration(milliseconds: 280), () {
            if (!mounted) return;
            if (interactionToken != _likeInteractionToken) return;
            _offerTagAfterLike(game);
          });
        },
      ),
    );
    _flyingHeartEntry = entry;
    overlay.insert(entry);
  }

  // ---------------------------------------------------------------------------
  // Contextual like reminder
  // ---------------------------------------------------------------------------
  //
  // Liking is a hidden gesture: nothing on the board advertises that a
  // double-tap saves the game. Users who never discover it never build a
  // library. So once someone has reached the end of a long run of finished
  // games without liking any of them, we ask once, in place, and let "yes" run
  // the real gesture — burst, flight and tag chip included — so the answer
  // teaches what the gesture does.
  //
  // The cadence itself lives in [LikeLearningPromptTracker] and is persisted
  // per user, so it survives restarts and cannot re-ask on every board.

  bool get _isFinishedGame {
    final status = widget.game.gameStatus;
    return status == GameStatus.whiteWins ||
        status == GameStatus.blackWins ||
        status == GameStatus.draw;
  }

  /// True at the final move of the real game.
  ///
  /// NOTE what this does and does not mean. Finished games open at the STARTING
  /// position (see `startAtLastMove` — only the gamebase explorer opts out), so
  /// this is never true just because a game was opened or swiped onto. The user
  /// has to actually reach the last mainline move. That is the intended bar:
  /// "did you like this game?" is only a fair question of someone who watched
  /// it to the end.
  ///
  /// [_isAnalysisAtFinishedSharePosition] already rejects a pointer inside a
  /// variation, so wandering off the mainline cannot satisfy this either.
  bool _isAtMainlineGameEnd() {
    return _isAtGameEnd(widget.chessBoardState.analysisState);
  }

  bool get _isLikeNudgeEligible =>
      widget.isActivePage &&
      _isFinishedGame &&
      _isAtMainlineGameEnd() &&
      _isLikeableSource(widget.game.source) &&
      _BoardLikeScope.read(context) &&
      !_isOwnDatabaseGame(widget.game);

  void _scheduleLikeNudgeCheck() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_maybeRaiseLikeNudge());
    });
  }

  Future<void> _maybeRaiseLikeNudge() async {
    if (!mounted ||
        _likeNudgeVisible ||
        _likeNudgeCheckInProgress ||
        !_isLikeNudgeEligible) {
      return;
    }

    final userId = ref.read(currentUserProvider)?.id;
    if (userId == null || userId.isEmpty) return;

    _likeNudgeCheckInProgress = true;
    try {
      final cachedLikes = ref.read(likedGamesProvider).valueOrNull;
      final List<SavedAnalysis> likedGames =
          cachedLikes ?? await ref.read(likedGamesProvider.future);
      final tracker = ref.read(likeLearningPromptTrackerProvider);
      await tracker.initialize(
        userId: userId,
        hasExistingLikes: likedGames.isNotEmpty,
      );

      if (!mounted || !_isLikeNudgeEligible) return;

      // An already-liked game is not a stretch without liking — the like that
      // saved it already restarted the cadence.
      if (likedGames.any((game) => game.sourceGameId == widget.game.likeId)) {
        return;
      }

      final shouldAsk = await tracker.recordCompletedGame(
        userId: userId,
        gameId: widget.game.likeId,
      );
      if (!shouldAsk || !mounted || !_isLikeNudgeEligible) return;

      final displayed = await ref
          .read(boardFeatureTeachingTrackerProvider)
          .tryShowLikeReminder(() {
            if (!mounted ||
                !_isLikeNudgeEligible ||
                _BoardRouteScope.routeOf(context)?.isCurrent != true ||
                WidgetsBinding.instance.lifecycleState !=
                    AppLifecycleState.resumed) {
              return false;
            }
            setState(() => _likeNudgeVisible = true);
            _syncLikeNudgeOffer();
            return true;
          });
      if (!displayed || !mounted || !_likeNudgeVisible) return;
      // Belt-and-braces: the reminder normally leaves when the user leaves the
      // final position or the game, but it must never camp on the notation.
      _likeNudgeSafetyTimer?.cancel();
      _likeNudgeSafetyTimer = Timer(
        const Duration(seconds: 20),
        _dismissLikeNudge,
      );
    } catch (error) {
      debugPrint('[LikeNudge] cadence check failed: $error');
    } finally {
      _likeNudgeCheckInProgress = false;
    }
  }

  /// Retire the reminder without scheduling a rebuild — for callers that are
  /// already inside one (didUpdateWidget, dispose).
  ///
  /// [syncNow] writes the notation host immediately (dispose). Otherwise the
  /// provider write is deferred — [didUpdateWidget] runs during build.
  void _retireLikeNudge({bool syncNow = false}) {
    _likeNudgeSafetyTimer?.cancel();
    _likeNudgeSafetyTimer = null;
    _likeNudgeVisible = false;
    if (syncNow) {
      _likeNudgeOfferController?.state = null;
    } else {
      _syncLikeNudgeOffer(defer: true);
    }
  }

  void _syncLikeNudgeOffer({bool defer = false}) {
    void write() {
      final controller = _likeNudgeOfferController;
      if (controller == null) return;
      controller.state = _likeNudgeVisible
          ? LikeNudgeOffer(
              onLike: _acceptLikeNudge,
              onDismiss: _dismissLikeNudge,
            )
          : null;
    }

    if (defer) {
      WidgetsBinding.instance.addPostFrameCallback((_) => write());
    } else {
      write();
    }
  }

  void _dismissLikeNudge() {
    if (!mounted) {
      _retireLikeNudge();
      return;
    }
    if (!_likeNudgeVisible) {
      _retireLikeNudge();
      return;
    }
    setState(_retireLikeNudge);
  }

  /// "Yes" runs the exact double-tap path. The heart now lives on the
  /// notation, so if that tap is off the board we source the burst at the
  /// board centre — the gesture the reminder is teaching.
  void _acceptLikeNudge(Offset heartGlobalCenter) {
    _dismissLikeNudge();
    _likeFromOffBoard(heartGlobalCenter);
  }

  /// A like asked for away from the board — the reminder's heart, or the
  /// notation's Like button (registered on [LikeFlightAnchor]). Either way the
  /// burst plays on the board, so the answer shows where the gesture lives.
  void _likeFromOffBoard(Offset heartGlobalCenter) {
    if (_likeNudgeVisible) _dismissLikeNudge();
    final renderBox = context.findRenderObject();
    final boardCentre = Offset(widget.size / 2, widget.size / 2);
    if (renderBox is RenderBox) {
      final local = renderBox.globalToLocal(heartGlobalCenter);
      final onBoard =
          local.dx >= 0 &&
          local.dy >= 0 &&
          local.dx <= widget.size &&
          local.dy <= widget.size;
      _lastTapPosition = onBoard ? local : boardCentre;
      _lastTapGlobalPosition = onBoard
          ? heartGlobalCenter
          : renderBox.localToGlobal(boardCentre);
    } else {
      _lastTapPosition = boardCentre;
      _lastTapGlobalPosition = heartGlobalCenter;
    }
    _handleDoubleTapLike();
  }

  bool _isLikeableSource(GameSource source) => _isLikeableGameSource(source);

  bool _isOwnDatabaseGame(GamesTourModel game) =>
      _isOwnDatabaseBoardGame(ref, game, widget.index);

  @override
  Widget build(BuildContext context) {
    // PERF: Use .select() to only rebuild when specific properties change
    final colorScheme = ref.watch(
      boardSettingsProviderNew.select(
        (s) =>
            s.valueOrNull?.colorScheme ?? const BoardSettingsNew().colorScheme,
      ),
    );
    final pieceAssets = ref.watch(
      boardSettingsProviderNew.select(
        (s) =>
            s.valueOrNull?.pieceAssets ?? const BoardSettingsNew().pieceAssets,
      ),
    );
    final showCoordinates = ref.watch(
      boardSettingsProviderNew.select(
        (s) => s.valueOrNull?.showCoordinates ?? true,
      ),
    );
    final params = ChessBoardProviderParams(
      game: widget.game,
      index: widget.index,
    );
    final viewSession = ref.watch(
      analysisViewSessionProvider(widget.game.gameId),
    );
    final rawPgnMode = ref.watch(
      boardSettingsProviderNew.select((s) => s.valueOrNull?.rawPgnMode ?? true),
    );
    final analysisCleared =
        widget.chessBoardState.analysisState.game?.analysisCleared ?? false;
    final annotationVisibility = boardAnnotationVisibility(
      viewSession: viewSession,
      rawPgnMode: rawPgnMode,
      analysisCleared: analysisCleared,
    );
    final showLocalAnnotations = annotationVisibility.local;
    final boardShareBoundaryKey = ref.watch(boardShareBoundaryKeyProvider);
    final notifier = ref.read(chessBoardScreenProviderNew(params).notifier);
    // chessground v10: the board's tap-selection is cleared via the controller
    // (playerSide:none) in didUpdateWidget when a selection-clear is requested,
    // not by recomputing playerSide here.
    final analysisGame = widget.chessBoardState.analysisState.game;
    final activeMovePointer = widget.chessBoardState.analysisState.movePointer;
    final activeMove = resolveBoardMoveForAnnotations(
      game: analysisGame,
      pointer: activeMovePointer,
      isPvPreviewActive: widget.chessBoardState.isPvPreviewActive,
    );

    final supportsBoth = widget.game.source == GameSource.supabase;
    final (showPvArrows, bothArrowSource, arrowCount) = ref.watch(
      boardEngineSettingsProvider.select((value) {
        final settings = value.valueOrNull ?? const EngineSettings();
        return (settings.showPvArrows,
            supportsBoth && settings.wantsBothEngines ? settings.bothEngineArrows : null,
            settings.maxArrowsOnBoard + 1);
      }),
    );

    // Game-ending effects only belong to the original mainline, not branches.
    final gameStatus = widget.game.gameStatus;
    final isAtGameEnd =
        _isAtGameEnd(widget.chessBoardState.analysisState) &&
        activeMovePointer.length == 1;
    final isGameOver =
        gameStatus != GameStatus.ongoing && gameStatus != GameStatus.unknown;
    final spoilerState = ref.watch(eventNoSpoilersProvider(widget.game.tourId));
    final spoilersRevealedForGame = ref.watch(
      eventNoSpoilersRevealedGamesProvider.select(
        (gameIds) => gameIds.contains(widget.game.gameId),
      ),
    );
    final canShowFinishedSpoilers =
        (!spoilerState.isLoading && !spoilerState.enabled) ||
        !isGameOver ||
        spoilersRevealedForGame;

    // Use delayed flag to allow move animation to complete first
    final showGameEndingEffect =
        isGameOver &&
        isAtGameEnd &&
        _showDelayedGameEndingEffect &&
        canShowFinishedSpoilers;

    // One resolution feeds the badge, the classified-move sound (see
    // _ChessBoardScreenState._landedMoveClass) and the landing animation.
    final boardBadge = resolveBoardMoveBadge(
      analysisGame: analysisGame,
      movePointer: activeMovePointer,
      isPvPreviewActive: widget.chessBoardState.isPvPreviewActive,
      userMoveNags: widget.chessBoardState.moveNags,
      showReportAnnotations: annotationVisibility.report,
      showSourceAnnotations: annotationVisibility.source,
      showLocalAnnotations: showLocalAnnotations,
      lichessAnnotationsFor: (game) =>
          ref
              .watch(
                lichessMoveAnnotationsProvider(
                  _lichessAnnotationsParamsFor(game),
                ),
              )
              .valueOrNull ??
          const <int, LichessMoveAnnotation>{},
      // Watch immutable [MobileGameReviewState] so report completion rebuilds
      // board badges (StateNotifierProvider — not ChangeNotifier).
      reviewStateFor: () => ref.watch(mobileGameReviewProvider(params)),
    );
    final boardAnnotation = boardBadge.annotation;
    final boardAnnotationSquare = _lastMoveDestinationSquare(
      widget.chessBoardState.analysisState.lastMove,
    );
    final Positioned? boardAnnotationBadge = (() {
      if (boardAnnotationSquare == null) return null;
      // Path A: Lichess analysis annotation OR mappable NAG → SVG badge.
      if (boardAnnotation != null) {
        return _buildBoardAnnotationBadge(
          square: boardAnnotationSquare,
          annotation: boardAnnotation,
        );
      }
      // Path B: any other NAG ($7, $10, $13–$22, $32, $36, $40, $44, $132,
      // $138, $140, $146) → render the literal Unicode glyph in a circular
      // badge. This is what fixes "exclamation symbols don't show on the
      // board" for NAGs that don't have a Lichess SVG mapping.
      final glyphNag = boardBadge.glyphNag;
      if (glyphNag == null) return null;
      final display = getNagDisplay(glyphNag);
      if (display == null) return null;
      return _buildBoardNagTextBadge(
        square: boardAnnotationSquare,
        display: display,
      );
    })();

    // Classified-move landing: drawn only on the ply that just landed (see
    // [_trackClassifiedLanding]) and only while it is still the displayed one,
    // so rebuilds and first opens draw nothing. The trigger drops to null the
    // moment that ply is left, which also cuts a gesture still in flight: the
    // landing latches its square when it starts and would otherwise finish on
    // a square the piece just stepped back off.
    final landingIsCurrent =
        _landingPlyKey != null &&
        _landingPlyKey ==
            _classifiedLandingPlyKey(widget.chessBoardState.analysisState);
    if (!_landingClassLatched) {
      // First build of this landing: latch the class the ply carries now.
      _landingClassLatched = true;
      _landingClass = landingIsCurrent && boardAnnotationSquare != null
          ? boardBadge.moveClass
          : null;
    }
    final landingClass = landingIsCurrent && boardAnnotationSquare != null
        ? _landingClass
        : null;
    final classificationLanding = Positioned.fill(
      child: IgnorePointer(
        child: ClassificationLanding(
          square: boardAnnotationSquare,
          moveClass: landingClass,
          orientation: widget.isFlipped ? Side.black : Side.white,
          trigger: landingIsCurrent ? _landingSerial : null,
        ),
      ),
    );

    // Calculate square highlights and annotations for game ending
    final gameEndingData = showGameEndingEffect
        ? _calculateGameEndingData(
            widget.chessBoardState.analysisState.position,
            gameStatus,
          )
        : null;

    // PERF: RepaintBoundary isolates chessboard repaints from propagating
    // to parent widgets during piece animations and drag operations

    final boardState = widget.chessBoardState;
    final canDrawArrows = shouldDrawEnginePvArrows(
      showEngineAnalysis: boardState.showEngineAnalysis &&
          boardState.showPrincipalVariations &&
          ref.watch(_boardEngineDisplayOnProvider(supportsBoth)) &&
          (!supportsBoth || !shouldHideEventEvaluation(isBroadcastGame: true, spoilerState: spoilerState)),
      showPvArrows: bothArrowSource == null ? showPvArrows : bothArrowSource != BothEngineArrows.off,
      isPvPreviewActive: boardState.isPvPreviewActive,
    );
    Iterable<Shape> pvShapes = const [];
    if (canDrawArrows) {
      if (bothArrowSource != BothEngineArrows.toby) {
        pvShapes = boardState.shapes ?? const ISet<Shape>.empty();
      } else if (ref.watch(currentlyVisiblePageIndexProvider) == widget.index) {
        // Use the same session + position reader as the Toby bar and lines.
        final query = _stackedTobyQuery(ref, boardState, params);
        final reading = query == null ? null : ref.watch(tobyReadingProvider(query)).reading;
        final position = boardState.isAnalysisMode ? boardState.analysisState.position : boardState.position;
        if (reading != null && position != null) {
          final fen = position.fen;
          pvShapes = [
            for (final token in tobyPredictionTokens(reading, fen, count: arrowCount))
              if (tobyArrowShape((fen: fen, uci: token.uci, color: token.hue), fen) case final arrow?)
                arrow,
          ];
        }
      }
    }

    final annotationShapes = !showLocalAnnotations
        ? const <Shape>[]
        : activeMovePointer.isEmpty &&
              !widget.chessBoardState.isPvPreviewActive
        // The start position draws the game comment's arrows: a position
        // shared from a book marks its idea before the first move.
        ? pgnCommentShapes(analysisGame?.rootComments ?? const <String>[])
        : _extractAnnotationShapes(activeMove);
    // The Toby move tapped in the live prediction, in its own hue. Drawn
    // whatever the engine arrow settings say: the reader asked for it.
    final tobyArrow = tobyArrowShape(
      ref.watch(tobyArrowProvider(widget.game.gameId)),
      widget.chessBoardState.analysisState.position.fen,
    );
    // chessground v10 takes a plain Set<Shape> (was ISet<Shape>).
    final allShapes = <Shape>{
      ...pvShapes,
      ...annotationShapes,
      if (tobyArrow != null) tobyArrow,
    };
    final androidPipRecoveryEpoch = ref.watch(
      _androidPipBoardRecoveryEpochProvider(
        _androidPipBoardRecoveryKey(widget.game, widget.index),
      ),
    );
    _replaceBoardControllerForAndroidPipRecovery(androidPipRecoveryEpoch);

    // chessground v10: the board is driven by [_boardController] — seeded in
    // initState and fed new positions in didUpdateWidget. The position (fen),
    // lastMove, check square and playerSide live on the controller's GameData;
    // last-move highlighting is native (colorScheme.lastMove) and game-ending
    // square tints are drawn as overlays in the Stack below. Here we only pass
    // per-build visuals (engine/annotation shapes) and the move callback.
    final chessboard = Chessboard(
      key: ValueKey(
        'analysis-board-${widget.game.gameId}-${widget.index}-$androidPipRecoveryEpoch',
      ),
      size: widget.size,
      controller: _boardController,
      settings: ChessboardSettings(
        enableCoordinates: showCoordinates,
        animationDuration: const Duration(milliseconds: 200),
        dragFeedbackScale: 1,
        dragTargetKind: DragTargetKind.none,
        pieceShiftMethod: PieceShiftMethod.tapTwoSquares,
        autoQueenPromotionOnPremove: false,
        // Analysis only lets you move the side to move (playerSide tracks it),
        // so premoves are never reachable — disable them explicitly.
        enablePremoves: false,
        pieceOrientationBehavior: PieceOrientationBehavior.facingUser,
        // Use theme colors from settings with our custom app colors
        colorScheme: colorScheme,
        // Use piece set from settings
        pieceAssets: pieceAssets,
      ),
      orientation: widget.isFlipped ? Side.black : Side.white,
      shapes: allShapes,
      // The landed piece of a classified move settles on its square (the
      // vendored chessground's landing patch), on the same ply and serial as
      // the [ClassificationLanding] overlay. The key is the landing alone: it
      // changes only on a real forward landing, so a class change, a
      // visibility toggle or any other rebuild never replays the settle. A
      // null square (ply left, or it landed unclassified) cancels it.
      landingSquare: landingClass != null ? boardAnnotationSquare : null,
      landingKey: _landingSerial,
      onLongPress: (details) {
        _boardHoldConsumed = true;
        _pendingLikeTap = null;
        _resetLikeTapTracking();
        BoardGameMenuHost.maybeOf(context)?.showAt(details.globalPosition);
      },
      // chessground v10 resolves promotion before reporting the move.
      onMove: (Move move, {bool? viaDragAndDrop}) {
        notifier.onAnalysisMove(move, viaDragAndDrop: viaDragAndDrop);
      },
    );

    // If game ended with a winner, add rotated king overlay with motor animation
    if (showGameEndingEffect && gameEndingData?.loserKingSquare != null) {
      final squareSize = widget.size / 8;
      final loserSquare = gameEndingData!.loserKingSquare!;
      final loserSide = gameStatus == GameStatus.whiteWins
          ? Side.black
          : Side.white;

      // Calculate square position on board
      final file = loserSquare.file;
      final rank = loserSquare.rank;

      // Adjust for board orientation
      final effectiveFile = widget.isFlipped ? 7 - file : file;
      final effectiveRank = widget.isFlipped ? rank : 7 - rank;

      final pieceKind = loserSide == Side.white
          ? PieceKind.whiteKing
          : PieceKind.blackKing;
      final pieceImage = pieceAssets[pieceKind];

      // Composite square color: board square color + red highlight
      final isLightSquare = (effectiveFile + effectiveRank) % 2 == 0;
      final baseSquareColor = isLightSquare
          ? colorScheme.lightSquare
          : colorScheme.darkSquare;
      final compositeColor = Color.alphaBlend(
        kGameEndingRedColor,
        baseSquareColor,
      );

      return _wrapWithFlipGesture(
        RepaintBoundary(
          key: boardShareBoundaryKey,
          child: MediaQuery.withNoTextScaling(
            child: Stack(
              children: [
                chessboard,
                classificationLanding,
                if (boardAnnotationBadge != null) boardAnnotationBadge,
                // Animated falling king overlay using motor springs
                _FallenKingOverlay(
                  left: effectiveFile * squareSize,
                  top: effectiveRank * squareSize,
                  squareSize: squareSize,
                  pieceImage: pieceImage!,
                  squareColor: compositeColor,
                ),
              ],
            ),
          ),
        ),
      );
    }

    // If game ended in a draw, add peace icons on both kings with motor animation
    if (showGameEndingEffect &&
        gameStatus == GameStatus.draw &&
        gameEndingData != null) {
      final squareSize = widget.size / 8;
      final position = widget.chessBoardState.analysisState.position;
      final board = position.board;
      final whiteKingSquare = board.kingOf(Side.white);
      final blackKingSquare = board.kingOf(Side.black);

      if (whiteKingSquare != null && blackKingSquare != null) {
        // chessground v10 dropped squareHighlights on the interactive board, so
        // the draw's mint tint on both king squares is painted as overlays
        // (mirroring the win red tint), redrawing each king above the tint so it
        // stays visible. 0xCCADE1CD is the same mint the old squareHighlight used.
        Widget drawKingTint(Square square, PieceKind kind) {
          final effectiveFile = widget.isFlipped
              ? 7 - square.file
              : square.file;
          final effectiveRank = widget.isFlipped
              ? square.rank
              : 7 - square.rank;
          final isLightSquare = (effectiveFile + effectiveRank) % 2 == 0;
          final baseSquareColor = isLightSquare
              ? colorScheme.lightSquare
              : colorScheme.darkSquare;
          return _FallenKingOverlay(
            left: effectiveFile * squareSize,
            top: effectiveRank * squareSize,
            squareSize: squareSize,
            pieceImage: pieceAssets[kind]!,
            squareColor: Color.alphaBlend(
              const Color(0xCCADE1CD),
              baseSquareColor,
            ),
            rotate: false,
          );
        }

        return _wrapWithFlipGesture(
          RepaintBoundary(
            key: boardShareBoundaryKey,
            child: MediaQuery.withNoTextScaling(
              child: Stack(
                children: [
                  chessboard,
                  classificationLanding,
                  if (boardAnnotationBadge != null) boardAnnotationBadge,
                  // Mint tint behind each king (re-draws the king on top)
                  if (pieceAssets[PieceKind.whiteKing] != null)
                    drawKingTint(whiteKingSquare, PieceKind.whiteKing),
                  if (pieceAssets[PieceKind.blackKing] != null)
                    drawKingTint(blackKingSquare, PieceKind.blackKing),
                  // Animated peace icon on white king
                  _AnimatedPeaceIcon(
                    square: whiteKingSquare,
                    squareSize: squareSize,
                    isFlipped: widget.isFlipped,
                    delayMs: 0,
                  ),
                  // Animated peace icon on black king (slight delay for stagger effect)
                  _AnimatedPeaceIcon(
                    square: blackKingSquare,
                    squareSize: squareSize,
                    isFlipped: widget.isFlipped,
                    delayMs: 100,
                  ),
                ],
              ),
            ),
          ),
        );
      }
    }

    return _wrapWithFlipGesture(
      RepaintBoundary(
        key: boardShareBoundaryKey,
        child: MediaQuery.withNoTextScaling(
          child: Stack(
            children: [
              chessboard,
              classificationLanding,
              if (boardAnnotationBadge != null) boardAnnotationBadge,
            ],
          ),
        ),
      ),
    );
  }

  /// Calculate game ending visual data (square highlights and annotations)
  _GameEndingData? _calculateGameEndingData(
    Position position,
    GameStatus gameStatus,
  ) {
    final board = position.board;
    final whiteKingSquare = board.kingOf(Side.white);
    final blackKingSquare = board.kingOf(Side.black);

    if (whiteKingSquare == null || blackKingSquare == null) {
      return null;
    }

    // chessground v10 dropped squareHighlights on the interactive board, so the
    // king-square tints are now painted as overlays in build(). This only needs
    // to report the loser's king square (draw tints both kings, recomputed there).
    if (gameStatus == GameStatus.draw) {
      return const _GameEndingData(loserKingSquare: null);
    } else if (gameStatus == GameStatus.whiteWins) {
      // White wins: black king is the loser
      return _GameEndingData(loserKingSquare: blackKingSquare);
    } else if (gameStatus == GameStatus.blackWins) {
      // Black wins: white king is the loser
      return _GameEndingData(loserKingSquare: whiteKingSquare);
    }

    return null;
  }
}

/// Data class for game ending visual effects
class _GameEndingData {
  final Square? loserKingSquare;

  const _GameEndingData({required this.loserKingSquare});
}

/// Animated fallen king overlay using motor springs
/// Shows the losing king tilting and falling with smooth physics-based animation
class _FallenKingOverlay extends StatefulWidget {
  final double left;
  final double top;
  final double squareSize;
  final ImageProvider pieceImage;
  final Color squareColor;

  /// When true (win), the king topples with a bouncy -45° spring. When false
  /// (draw mint tint) it sits upright — the overlay is only used to re-draw the
  /// king above a tinted square.
  final bool rotate;

  const _FallenKingOverlay({
    required this.left,
    required this.top,
    required this.squareSize,
    required this.pieceImage,
    required this.squareColor,
    this.rotate = true,
  });

  @override
  State<_FallenKingOverlay> createState() => _FallenKingOverlayState();
}

class _FallenKingOverlayState extends State<_FallenKingOverlay> {
  bool _animate = false;

  @override
  void initState() {
    super.initState();
    // Trigger animation after first frame
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        setState(() => _animate = true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: widget.left,
      top: widget.top,
      child: IgnorePointer(
        child: SizedBox(
          width: widget.squareSize,
          height: widget.squareSize,
          child: Stack(
            children: [
              // Opaque background to hide the king piece underneath
              ColoredBox(
                color: widget.squareColor,
                child: const SizedBox.expand(),
              ),
              Center(
                child: widget.rotate
                    // Animate rotation with motor's bouncy spring
                    ? SingleMotionBuilder(
                        motion: const CupertinoMotion.bouncy(),
                        value: _animate
                            ? -math.pi / 4
                            : 0.0, // -45 degrees when animated
                        builder: (context, rotation, child) {
                          return Transform.rotate(
                            angle: rotation,
                            // Rotate around exact center - no offset needed
                            alignment: Alignment.center,
                            child: child,
                          );
                        },
                        child: Image(
                          image: widget.pieceImage,
                          fit: BoxFit.contain,
                        ),
                      )
                    // Upright (draw): just re-draw the king above the tint.
                    : Image(image: widget.pieceImage, fit: BoxFit.contain),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Animated peace icon overlay for draw games using motor springs
/// Shows a dove (🕊️) icon in the top-right corner of each king's cell
class _AnimatedPeaceIcon extends StatefulWidget {
  final Square square;
  final double squareSize;
  final bool isFlipped;
  final int delayMs;

  const _AnimatedPeaceIcon({
    required this.square,
    required this.squareSize,
    required this.isFlipped,
    required this.delayMs,
  });

  @override
  State<_AnimatedPeaceIcon> createState() => _AnimatedPeaceIconState();
}

class _AnimatedPeaceIconState extends State<_AnimatedPeaceIcon> {
  bool _animate = false;

  @override
  void initState() {
    super.initState();
    // Trigger animation after delay for stagger effect
    Future.delayed(Duration(milliseconds: widget.delayMs), () {
      if (mounted) {
        setState(() => _animate = true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final file = widget.square.file;
    final rank = widget.square.rank;

    // Adjust for board orientation
    final effectiveFile = widget.isFlipped ? 7 - file : file;
    final effectiveRank = widget.isFlipped ? rank : 7 - rank;

    // Smaller icon size for subtle appearance
    final containerSize = widget.squareSize * 0.28;

    return Positioned(
      // Position at top-right corner of the king's square
      left:
          effectiveFile * widget.squareSize +
          widget.squareSize -
          containerSize -
          1,
      top: effectiveRank * widget.squareSize + 1,
      child: IgnorePointer(
        child: SingleMotionBuilder(
          motion: const CupertinoMotion.bouncy(),
          value: _animate ? 1.0 : 0.0,
          builder: (context, scale, child) {
            return Transform.scale(
              scale: scale,
              alignment: Alignment.topRight,
              child: child,
            );
          },
          child: Container(
            width: containerSize,
            height: containerSize,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.2),
                  blurRadius: 2,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
            child: Center(
              child: ColorFiltered(
                colorFilter: const ColorFilter.mode(
                  Colors.black,
                  BlendMode.srcIn,
                ),
                child: Text(
                  '🕊️',
                  style: TextStyle(fontSize: containerSize * 0.6),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SkeletonContainer extends StatelessWidget {
  final double height;
  final double width;
  final double borderRadius;

  const _SkeletonContainer({
    required this.height,
    required this.width,
    required this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      width: width,
      decoration: BoxDecoration(
        color: context.colors.textPrimary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(borderRadius),
      ),
    );
  }
}

/// Two-page swipeable bottom panel: notation (page 0) and opening explorer
/// (page 1). Mirrors the gamebase explorer screen's `_ExplorerBottomPanels`
/// pattern but kept screen-local: each chess board screen instance has its
/// own page controller so swiping in one game doesn't bleed into another.
///
/// The explicit book button and swipe remain available. Stored standalone
/// Explorer preferences never choose the opening panel of a game route.
class _AnalysisSwipePanels extends ConsumerStatefulWidget {
  const _AnalysisSwipePanels({
    super.key,
    required this.gameId,
    required this.isActivePage,
    required this.movesDisplay,
    required this.gamebaseDisplay,
    required this.syncWithGamebaseToggle,
  });

  final Widget movesDisplay;
  final Widget gamebaseDisplay;
  final bool syncWithGamebaseToggle;
  final String gameId;
  final bool isActivePage;

  @override
  ConsumerState<_AnalysisSwipePanels> createState() =>
      _AnalysisSwipePanelsState();
}

class _AnalysisSwipePanelsState extends ConsumerState<_AnalysisSwipePanels> {
  late final PageController _pageController;
  int _currentPage = 0;
  bool _userPanelDrag = false;

  String get _pageStorageId => 'analysis_panels_page_${widget.gameId}';

  @override
  void initState() {
    super.initState();
    final restored = PageStorage.maybeOf(
      context,
    )?.readState(context, identifier: _pageStorageId);
    if (restored is int && (restored == 0 || restored == 1)) {
      _currentPage = restored;
    }
    // The explicit game identifier owns restoration. Implicit PageView storage
    // can otherwise leak another game's selection into a newly mounted pane.
    _pageController = PageController(
      initialPage: _currentPage,
      keepPage: false,
    );
    // Seed visibility for bottom-nav translucency (post-frame: ref write safe).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.isActivePage) return;
      _publishPanelVisibility();
    });
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _publishPanelVisibility() {
    ref.read(boardExplorerPanelVisibleProvider.notifier).state =
        _currentPage == 1;
    if (_currentPage != 1) {
      ref.read(explorerInlineGamesPinnedProvider.notifier).state = false;
      ref.read(explorerFocusedGameProvider.notifier).clear();
    }
  }

  @override
  void didUpdateWidget(covariant _AnalysisSwipePanels oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActivePage && !oldWidget.isActivePage) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.isActivePage) _publishPanelVisibility();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // Learn's "Show me" slides the notation over to the explorer, the way a
    // left swipe does, on the game the reader is looking at.
    ref.listen<BoardLearnExplorerOrder?>(boardLearnExplorerOrderProvider, (
      previous,
      next,
    ) {
      if (next == null ||
          next.gameId != widget.gameId ||
          !widget.isActivePage ||
          !_pageController.hasClients ||
          _currentPage == 1) {
        return;
      }
      _pageController.animateToPage(
        1,
        duration: const Duration(milliseconds: 620),
        curve: Curves.easeInOutCubic,
      );
    });
    if (widget.syncWithGamebaseToggle) {
      ref.listen<int>(boardExplorerToggleRequestProvider(widget.gameId), (
        previous,
        next,
      ) {
        if (!widget.isActivePage || !_pageController.hasClients) return;
        final targetPage = _currentPage == 0 ? 1 : 0;
        _pageController.animateToPage(
          targetPage,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      });
    }

    return NotificationListener<ScrollStartNotification>(
      onNotification: (notification) {
        if (notification.depth == 0 &&
            notification.metrics.axis == Axis.horizontal) {
          _userPanelDrag = notification.dragDetails != null;
        }
        return false;
      },
      child: PageView(
        controller: _pageController,
        dragStartBehavior: DragStartBehavior.down,
        physics: const ClampingScrollPhysics(),
        onPageChanged: (page) {
          _currentPage = page;
          PageStorage.maybeOf(
            context,
          )?.writeState(context, page, identifier: _pageStorageId);
          // Only the active game publishes chrome/arrow ownership. Preloaded
          // adjacent games must not steal the visible game's focused card.
          if (widget.isActivePage) {
            _publishPanelVisibility();
            if (_userPanelDrag) {
              unawaited(
                ref
                    .read(boardFeatureTeachingTrackerProvider)
                    .markLearned(BoardTeachingFeature.notationSwipe),
              );
            }
          }
        },
        children: [widget.movesDisplay, widget.gamebaseDisplay],
      ),
    );
  }
}

@visibleForTesting
Widget boardAnalysisSwipePanelsForTesting({
  required String gameId,
  bool isActivePage = true,
  bool syncWithGamebaseToggle = true,
}) => _AnalysisSwipePanels(
  key: ValueKey('analysis_panels_$gameId'),
  gameId: gameId,
  isActivePage: isActivePage,
  syncWithGamebaseToggle: syncWithGamebaseToggle,
  movesDisplay: const Center(child: Text('Notation fixture')),
  gamebaseDisplay: const Center(child: Text('Explorer fixture')),
);

class _NextMoveOptionsPanel extends StatelessWidget {
  final List<NextMoveOption> options;
  final bool useFigurine;
  final PieceAssets? pieceAssets;
  final ValueChanged<NextMoveOption> onSelect;

  const _NextMoveOptionsPanel({
    required this.options,
    required this.useFigurine,
    required this.pieceAssets,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final maxPerRow = ResponsiveHelper.isTablet ? 6 : 4;
    final rows = balanceIntoRows(options, maxPerRow);

    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(10.sp, 8.sp, 10.sp, 10.sp),
      decoration: BoxDecoration(
        color: context.colors.surfaceRecessed.withValues(alpha: 0.55),
        border: Border(
          top: BorderSide(color: context.colors.divider, width: 0.5),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var r = 0; r < rows.length; r++) ...[
            if (r > 0) SizedBox(height: 6.h),
            Row(
              children: [
                for (var c = 0; c < rows[r].length; c++) ...[
                  if (c > 0) SizedBox(width: 6.w),
                  Expanded(child: _buildOptionChip(context, rows[r][c])),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildOptionChip(BuildContext context, NextMoveOption option) {
    final move = option.move;
    // Side to move in the resulting FEN is the opponent of whoever played.
    final fenParts = move.fen.split(' ');
    final whiteMoved = fenParts.length > 1 && fenParts[1] == 'b';
    final prefix = whiteMoved ? '${move.num}. ' : '${move.num}... ';
    final isMain = option.isLineContinuation;

    final textStyle = AppTypography.textXsMedium.copyWith(
      color: isMain ? context.colors.accentText : context.colors.textPrimary,
      fontSize: 12.f,
      fontWeight: isMain ? FontWeight.w700 : FontWeight.w600,
      height: 1.2,
    );
    final numberStyle = AppTypography.textXsMedium.copyWith(
      color: context.textInk(0.55),
      fontSize: 10.f,
      fontWeight: FontWeight.w500,
      fontFeatures: const [FontFeature.tabularFigures()],
      height: 1.2,
    );

    final List<InlineSpan> spans;
    if (useFigurine && pieceAssets != null) {
      spans = buildFigurineSpans(
        text: '$prefix${move.san}',
        pieceAssets: pieceAssets!,
        style: textStyle,
        pieceSize: 13.sp,
        numberStyle: numberStyle,
      );
    } else {
      spans = [
        TextSpan(text: prefix, style: numberStyle),
        TextSpan(text: move.san, style: textStyle),
      ];
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => onSelect(option),
        borderRadius: BorderRadius.circular(8.br),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 4.w, vertical: 7.h),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isMain
                ? kPrimaryColor.withValues(alpha: 0.12)
                : context.colors.surface.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(8.br),
            border: Border.all(
              color: isMain
                  ? kPrimaryColor.withValues(alpha: 0.5)
                  : context.colors.divider,
            ),
          ),
          child: Text.rich(
            TextSpan(children: spans),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}

/// The notation's "Preview mode" veil: while an engine line is previewed on
/// the board it lies over the moves, on the popups' frosted glass
/// ([PopupGlass]) cut to the notation panel.
///
/// The glass is solved over the panel it covers, so it averages to the
/// theme's surface and the copy on it keeps the contrast it was drawn with.
/// It rises into place on a spring (a short lift and a slight grow), at full
/// strength with its copy on screen from the first frame: the glass is never
/// under an opacity (the frost would drop out), and nothing it says waits on
/// the motion.
class _PvPreviewVeil extends StatelessWidget {
  const _PvPreviewVeil({required this.radius, required this.child});

  final double radius;
  final Widget child;

  /// No bounce: the veil never rises past its slot.
  static const _rise = CupertinoMotion.smooth(
    duration: Duration(milliseconds: 360),
    snapToEnd: true,
  );

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final borderRadius = BorderRadius.vertical(top: Radius.circular(radius));
    return ClipRRect(
      // Holds the veil to the notation panel: neither its lift nor its
      // contact shadow reaches the bar below.
      borderRadius: borderRadius,
      child: SingleMotionBuilder(
        motion: _rise,
        // Reduced motion: in place from the start.
        from: MediaQuery.disableAnimationsOf(context) ? null : 0,
        value: 1,
        builder: (context, t, glass) => Transform.translate(
          offset: Offset(0, (1 - t) * 16),
          child: Transform.scale(
            scale: 0.97 + 0.03 * t,
            alignment: Alignment.topCenter,
            child: glass,
          ),
        ),
        child: PopupGlass(
          borderRadius: borderRadius,
          // Its lower edge is the panel's: no rim drawn along it.
          openBottom: true,
          tone: colors.surface,
          page: Color.alphaBlend(
            colors.surfaceRecessed.withValues(alpha: 0.3),
            colors.background,
          ),
          child: Center(child: child),
        ),
      ),
    );
  }
}

class _MovesDisplay extends ConsumerStatefulWidget {
  final bool tobyInEngineStrip;
  final int index;
  final ChessBoardStateNew state;
  final GamesTourModel game;
  final int currentPageIndex;

  const _MovesDisplay({
    required this.tobyInEngineStrip,
    required this.state,
    required this.index,
    required this.game,
    required this.currentPageIndex,
  });

  @override
  ConsumerState<_MovesDisplay> createState() => _MovesDisplayState();
}

/// How close to the end of the notation counts as "parked at the bottom".
///
/// The Game Analysis button sits at the very end of the list, so a reader
/// within this much of the end is reaching for it — reflows hold the bottom
/// edge for them instead of the move they happen to be on.
const double _kNotationBottomAnchorSlack = 24;

/// Breathing room under the last thing in the notation (the Game Analysis
/// button, or the final move when the button is hidden), so the bottom of the
/// list is genuinely reachable and nothing sits flush against the cut.
const double _kNotationBottomSlack = 16;

class _MovesDisplayState extends ConsumerState<_MovesDisplay> {
  static const int _autoCollapseDepth = 3;
  final ScrollController _scrollController = ScrollController();
  final Map<String, GlobalKey> _moveKeys = {};
  final ListEquality<int> _pointerEquality = const ListEquality<int>();
  final Set<String> _collapsedVariationIds = <String>{};
  final Set<String> _expandedVariationIds = <String>{};
  final Set<String> _collapsedCommentIds = <String>{};
  bool _hasInitiallyScrolled = false;
  String? _lastSignature;
  ChessMovePointer? _lastPointer;
  String? _lastPointerId;

  /// How many report classification chips were attached on the previous build.
  ///
  /// When the report finishes, every analysed move grows a chip at once. That
  /// reflows the notation, so the reader's scroll offset suddenly points at
  /// different moves. Tracking the count lets us re-pin the move they are on
  /// the moment it happens.
  int _lastReportAnnotationCount = 0;

  /// Custom double-tap tracking for notation comments.
  ///
  /// Flutter's [GestureDetector.onDoubleTap] is unreliable inside the notation
  /// [SingleChildScrollView] (drag recognizers win the arena). We detect a
  /// second tap on the same comment id within [_commentDoubleTapTimeout]
  /// ourselves so an intentional double-tap always opens the editor.
  static const Duration _commentDoubleTapTimeout = Duration(milliseconds: 400);
  DateTime? _lastCommentTapTime;
  String? _lastCommentTapId;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.state.isLoadingMoves) {
      return _buildMovesLoadingSkeleton();
    }

    final analysisGame = widget.state.analysisState.game;
    if (analysisGame == null) {
      // Game is still being initialized by the analysis navigator.
      // Show loading skeleton instead of "No moves" to avoid flicker.
      return _buildMovesLoadingSkeleton();
    }

    final params = ChessBoardProviderParams(
      game: widget.game,
      index: widget.index,
    );
    final notifier = ref.read(chessBoardScreenProviderNew(params).notifier);
    final navigatorState = ref.watch(chessGameNavigatorProvider(analysisGame));
    // Watch state (not .notifier) so report completion rebuilds notation and
    // attaches classification icons without opening the sheet.
    final reviewState = ref.watch(mobileGameReviewProvider(params));
    final reviewController = ref.read(
      mobileGameReviewProvider(params).notifier,
    );
    final isActivePage = widget.index == widget.currentPageIndex;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      reviewController.configure(
        game: navigatorState.game,
        active: isActivePage,
        finished: widget.game.effectiveGameStatus.isFinished,
        whiteRating: widget.game.whitePlayer.rating,
        blackRating: widget.game.blackPlayer.rating,
      );
    });
    final signature = notationGameSignature(navigatorState.game);
    final mainlineSans = navigatorState.game.mainline
        .map((move) => move.san)
        .toList();
    final lichessGameId = _extractLichessGameId(navigatorState.game);
    final lichessSiteUrl = _extractLichessSiteUrl(navigatorState.game);
    // Debug: Log extracted Lichess identifiers (silenced — per-frame spam)
    // debugPrint(
    //   '🎯 [Notation] Extracted: gameId=$lichessGameId, siteUrl=$lichessSiteUrl, isLive=${navigatorState.game.isLiveGame}, moves=${mainlineSans.length}',
    // );
    final lichessAnnotationsAsync = ref.watch(
      lichessMoveAnnotationsProvider(
        LichessMoveAnnotationsParams(
          lichessGameId: lichessGameId,
          siteUrl: lichessSiteUrl,
          signature: _moveSansSignature(mainlineSans),
          moveSans: mainlineSans,
          isLiveGame: navigatorState.game.isLiveGame,
        ),
      ),
    );
    final lichessAnnotations =
        lichessAnnotationsAsync.valueOrNull ??
        const <int, LichessMoveAnnotation>{};
    // Completed report → classification icons on notation chips without sheet.
    final boardFingerprint = gameReportFingerprint(navigatorState.game);
    final reportClassifications = reportClassificationsForNotationAttach(
      reviewState: reviewState,
      boardGameFingerprint: boardFingerprint,
    );
    final reportAnnotations = <int, LichessMoveAnnotation>{
      // PGN-carried classifications first: a live report on the same plies is
      // fresher and overwrites them.
      ...pgnClassificationAnnotations(navigatorState.game),
      for (final entry in reportClassifications.entries)
        entry.key: LichessMoveAnnotation(
          type: _annotationTypeForGameReport(entry.value),
          comment: '',
          useClassificationIcon: true,
        ),
    };
    // The report lands all at once, so this count goes from none to many in a
    // single build. That is the frame the notation reflows in — hold the
    // reader's place across it.
    if (reportAnnotations.length != _lastReportAnnotationCount) {
      _lastReportAnnotationCount = reportAnnotations.length;
      _repinAfterNotationReflow();
    }
    // How many mainline moves our report judged (0 = none). Coverage, not chip
    // count: a move we analysed and left bare is our answer for it, so nothing
    // imported may speak for it either.
    final reportedMoveCount = reportClassificationCoverage(
      reviewState: reviewState,
      boardGameFingerprint: boardFingerprint,
    );
    // Raw PGN mode strips Lichess/fetched decorative glyphs and PGN NAGs, but
    // must NOT hide the whole-game report verdict chips — those are the result
    // of an explicit analysis the user waited for.
    //
    // Within the report's reach the fetched Lichess classifications are dropped
    // rather than layered under it: merging them would leave Lichess's verdict
    // standing on exactly the moves our report chose not to chip.
    final moveAnnotations = reportedMoveCount > 0
        ? <int, LichessMoveAnnotation>{
            for (final entry in lichessAnnotations.entries)
              if (entry.key >= reportedMoveCount) entry.key: entry.value,
            ...reportAnnotations,
          }
        : <int, LichessMoveAnnotation>{
            ...lichessAnnotations,
            ...reportAnnotations,
          };

    if (kDebugMode) {
      if (reportAnnotations.isEmpty &&
          reviewState.reportState.status == GameReportStatus.completed) {
        debugPrint(
          '⚠️ [ReportClassifications] report completed but attach map empty '
          '(boardFp=$boardFingerprint reviewFp=${reviewState.fingerprint} '
          'reportFp=${reviewState.reportState.report?.fingerprint})',
        );
      }
      if (lichessAnnotations.isNotEmpty) {
        debugPrint(
          '🎯 [Annotations] Got ${lichessAnnotations.length} annotations for game $lichessGameId',
        );
        debugPrint(
          '🎯 [Annotations] Keys: ${lichessAnnotations.keys.toList()}',
        );
      } else if (lichessAnnotationsAsync.isLoading) {
        debugPrint('🎯 [Annotations] Loading for game $lichessGameId...');
      } else if (lichessAnnotationsAsync.hasError) {
        debugPrint('🎯 [Annotations] Error: ${lichessAnnotationsAsync.error}');
      }
    }

    // Get figurine notation setting and piece assets for rendering
    final useFigurine = ref.watch(
      boardSettingsProviderNew.select(
        (s) =>
            s.valueOrNull?.useFigurine ?? const BoardSettingsNew().useFigurine,
      ),
    );
    final pieceAssets = ref.watch(
      boardSettingsProviderNew.select(
        (s) =>
            s.valueOrNull?.pieceAssets ?? const BoardSettingsNew().pieceAssets,
      ),
    );
    final rawPgnMode = ref.watch(
      boardSettingsProviderNew.select((s) => s.valueOrNull?.rawPgnMode ?? true),
    );
    final viewSession = ref.watch(
      analysisViewSessionProvider(widget.game.gameId),
    );
    final analysisCleared =
        widget.state.analysisState.game?.analysisCleared ?? false;
    final showSourceAnnotations = viewSession.showSourceAnnotations(
      rawPgn: rawPgnMode,
      analysisCleared: analysisCleared,
    );
    final effectiveRawPgnMode = analysisCleared
        ? rawPgnMode
        : !showSourceAnnotations;

    if (_lastSignature != signature) {
      _moveKeys.clear();
      _hasInitiallyScrolled = false;
      _lastSignature = signature;
      // Reset cached variation collapse state when the notation tree changes
      _collapsedVariationIds.clear();
      _expandedVariationIds.clear();
      _collapsedCommentIds.clear();
    }

    final notationParams = NotationTreeParams(
      game: navigatorState.game,
      signature: signature,
    );
    final tree = ref.watch(notationTreeProvider(notationParams));

    final hasMoves = tree.mainline.isNotEmpty;
    final tailNode = hasMoves ? tree.mainline.last : null;
    final tailPointerId = tailNode != null
        ? NotationPointer.encode(tailNode.pointer)
        : null;

    ChessMovePointer pointerCandidate = navigatorState.movePointer;
    if (pointerCandidate.isEmpty &&
        widget.state.analysisState.movePointer.isNotEmpty) {
      pointerCandidate = widget.state.analysisState.movePointer;
    }
    final hasPointer = pointerCandidate.isNotEmpty;
    final isAtTailByIndex =
        hasMoves &&
        widget.state.analysisState.currentMoveIndex == tree.mainline.length - 1;
    final shouldFallbackToTail =
        !hasPointer && isAtTailByIndex && tailNode != null;

    final pointerForHighlightId = hasPointer
        ? NotationPointer.encode(pointerCandidate)
        : shouldFallbackToTail
        ? tailPointerId
        : null;
    final pointerForScroll = hasPointer
        ? pointerCandidate
        : shouldFallbackToTail
        ? List<Number>.of(tailNode.pointer)
        : const <Number>[];

    final isAtStartPosition =
        !hasPointer && widget.state.analysisState.currentMoveIndex < 0;
    if (pointerForScroll.isNotEmpty || isAtStartPosition) {
      _schedulePointerScroll(pointerForScroll, pointerForHighlightId);
    }

    final forcedOpenIds = <String>{};
    _collectVariationAncestors(
      pointerForHighlightId,
      tree.mainline,
      forcedOpenIds,
    );

    // Fork picker: when the selected move has several playable next moves
    // (own continuation + variation heads), surface them as tappable options
    // pinned below the notation instead of silently following the main line.
    // Branches hidden by Clear stay out of the picker unless the cursor is
    // already inside them.
    final nextMoveOptions =
        nextMoveOptionsAt(navigatorState.game, pointerCandidate).where((
          option,
        ) {
          final variationId = _variationIdForPointer(option.pointer);
          return variationId == null ||
              !viewSession.hiddenVariationIds.contains(variationId) ||
              forcedOpenIds.contains(variationId);
        }).toList();
    final showNextMovePanel =
        !rawPgnMode &&
        nextMoveOptions.length > 1 &&
        !widget.state.isPvPreviewActive;

    // Raw PGN remains authoritative, including after Generate or Restore.
    final effectiveLichessAnnotations =
        !viewSession.showReport(
          rawPgn: rawPgnMode,
          analysisCleared: analysisCleared,
        )
        ? const <int, LichessMoveAnnotation>{}
        : showSourceAnnotations
        ? moveAnnotations
        : reportAnnotations;

    final pointerMap = <String, NotationMoveNode>{};
    final tokens = buildNotationTokens(
      tree.mainline,
      depth: 0,
      startingPly: tree.startingPly,
      pointerMap: pointerMap,
      forcedOpenIds: forcedOpenIds,
      variationComments: widget.state.variationComments,
      lichessAnnotations: effectiveLichessAnnotations,
      collapsedVariationIds: _collapsedVariationIds,
      expandedVariationIds: _expandedVariationIds,
      autoCollapseDepth: _autoCollapseDepth,
      rawPgnMode: effectiveRawPgnMode,
      hiddenVariationIds: viewSession.hiddenVariationIds,
      // A position or fragment (a collection game from move 92) explains
      // itself before its first move; the analysis game carries that text.
      rootComments: navigatorState.game.rootComments,
    );

    final currentNode = pointerForHighlightId != null
        ? pointerMap[pointerForHighlightId]
        : null;
    final currentPly = currentNode?.ply ?? -1;

    // The sheet reads the live ply straight off the board, so it never needs
    // this frame's value handed to it — it stays in step as the board moves.
    void openGameReview() {
      final sheet = GameReviewSheetScope.maybeOf(context);
      if (sheet == null) return;
      unawaited(() async {
        if (!await ensureGameReportAccess(context) ||
            !mounted ||
            !context.mounted) {
          return;
        }
        final viewController = ref.read(
          analysisViewSessionProvider(widget.game.gameId).notifier,
        );
        final request = viewController.requestReport();
        final alreadyRunning =
            reviewController.reviewState.reportState.isRunning;
        reviewController.reveal();

        // Mid-run: reconnect the progress surface only. Never stop/cancel —
        // that was the original bug (second tap killed generation).
        if (alreadyRunning) {
          await notifier.setGameReviewVisible(true);
          if (!mounted ||
              !context.mounted ||
              !viewController.isCurrentRequest(request)) {
            return;
          }
          sheet.target.value = params;
          return;
        }

        // Fresh generate: run analysis first (silent). requestAnalysis awaits
        // the full Stockfish pass (or returns immediately on cache hit). Open
        // the sheet only after that path returns so the board is not blocked
        // by an open review sheet for the entire run.
        await reviewController.requestAnalysis(context);
        if (!mounted ||
            !context.mounted ||
            !viewController.isCurrentRequest(request)) {
          return;
        }
        await notifier.setGameReviewVisible(true);
        if (!mounted || !viewController.isCurrentRequest(request)) return;
        sheet.target.value = params;
      }());
    }

    // Report and Like share one row under the notation. Like follows the
    // board's own double-tap rules: the same sources, and never a game opened
    // from the user's own library database.
    final likeable =
        _BoardLikeScope.watch(context) &&
        _isLikeableGameSource(widget.game.source) &&
        !_isOwnDatabaseBoardGame(ref, widget.game, widget.index);
    final footerActions = <Widget>[
      if (reviewState.shouldOfferAnalysis)
        GameAnalysisButton(
          key: const ValueKey('game-analysis-button'),
          state: reviewState,
          onPressed: openGameReview,
        ),
      if (likeable)
        LikeGameButton(likeId: widget.game.likeId, pageIndex: widget.index),
    ];

    final rows = _buildNotationRows(
      tokens,
      params: params,
      currentPly: currentPly,
      currentPointerId: pointerForHighlightId,
      tailPointerId: tailPointerId,
      lichessAnnotations: effectiveLichessAnnotations,
      useFigurine: useFigurine,
      pieceAssets: pieceAssets,
      pointerMap: pointerMap,
      rawPgnMode: effectiveRawPgnMode,
      reportedMoveCount: reportedMoveCount,
    );

    // Paste-FEN flow can land here with no moves yet (tokens empty). Don't
    // try to fake notation — show a clear empty-state. The forward arrow in
    // the bottom nav auto-plays the engine's top PV move from this position
    // (see `onRightMove` override at the call site), at which point the
    // notation renders normally starting from the FEN's fullmove counter.
    if (rows.isEmpty) {
      final emptyMessage = Center(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 20.h),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.south_east_rounded,
                color: context.textInk(0.45),
                size: 22.sp,
              ),
              SizedBox(height: 8.h),
              Text(
                'No moves played yet',
                textAlign: TextAlign.center,
                style: AppTypography.textSmMedium.copyWith(
                  color: context.colors.textPrimary.withValues(alpha: 0.7),
                  fontWeight: FontWeight.w600,
                ),
              ),
              SizedBox(height: 4.h),
              Text(
                'Tap → to play the engine’s top move, or swipe ← to see games at this position.',
                textAlign: TextAlign.center,
                style: AppTypography.textXsMedium.copyWith(
                  color: context.textInk(0.45),
                  fontWeight: FontWeight.normal,
                ),
              ),
            ],
          ),
        ),
      );
      final notationContent = NotationScrollView(
        controller: _scrollController,
        padding: EdgeInsets.only(bottom: _kNotationBottomSlack.h),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            emptyMessage,
            if (footerActions.isNotEmpty)
              NotationFooterActions(children: footerActions),
          ],
        ),
      );
      Widget content = Container(
        key: e2eKey(E2eIds.boardNotationRoot),
        decoration: BoxDecoration(
          color: context.colors.surfaceRecessed.withValues(alpha: 0.3),
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(12.sp),
            topRight: Radius.circular(12.sp),
          ),
        ),
        child: notationContent,
      );
      return content;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        // Keep predictions directly above notation when the engine/board
        // leave room. On short windows the same table scrolls with notation
        // instead of covering the board or consuming the remaining viewport.
        final pinToby =
            constraints.maxHeight >=
            TobyPredictsLine.panelHeight(context) + context.textExtent(64.sp);
        final toby = Padding(
          padding: EdgeInsets.symmetric(horizontal: pinToby ? 16.sp : 0),
          child: TobyLivePrediction(
            params: params,
            onLayoutChange: _repinAfterNotationReflow,
            onSettingsTap: () => _openPhoneEngineSettings(
              context,
              bothAvailable: params.game.source == GameSource.supabase,
            ),
          ),
        );
        final notationContent = NotationScrollView(
          controller: _scrollController,
          padding: EdgeInsets.only(bottom: _kNotationBottomSlack.h),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                alignment: Alignment.centerLeft,
                padding: EdgeInsets.fromLTRB(16.sp, 16.sp, 16.sp, 20.sp),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ExcludeSemantics(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: rows,
                      ),
                    ),
                    if (!pinToby && !widget.tobyInEngineStrip) toby,
                  ],
                ),
              ),
              if (footerActions.isNotEmpty)
                NotationFooterActions(children: footerActions),
            ],
          ),
        );

        return Container(
          key: e2eKey(E2eIds.boardNotationRoot),
          decoration: BoxDecoration(
            color: context.colors.surfaceRecessed.withValues(alpha: 0.3),
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(12.sp),
              topRight: Radius.circular(12.sp),
            ),
          ),
          child: Column(
            children: [
              if (pinToby && !widget.tobyInEngineStrip) toby,
              Expanded(
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(child: notationContent),
                    // Subtle overlay when preview is active - only covers main variant area
                    if (widget.state.isPvPreviewActive)
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        bottom: 0, // Will be covered by PV cards naturally
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            // Tap anywhere on overlay to exit preview
                            ref
                                .read(
                                  chessBoardScreenProviderNew(params).notifier,
                                )
                                .clearPvPreview();
                          },
                          child: _PvPreviewVeil(
                            radius: 12.sp,
                            // Scrolls only when larger text outgrows a short
                            // notation panel.
                            child: SingleChildScrollView(
                              primary: false,
                              padding: EdgeInsets.symmetric(
                                horizontal: 18.sp,
                                vertical: 16.sp,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.visibility_outlined,
                                    color: context.isLightTheme
                                        ? context.colors.iconPrimary
                                        : Colors.white.withValues(alpha: 0.95),
                                    size: 20.sp,
                                  ),
                                  SizedBox(height: 8.sp),
                                  Text(
                                    'Preview mode',
                                    textAlign: TextAlign.center,
                                    style: AppTypography.textSmMedium.copyWith(
                                      color: context.colors.textPrimary,
                                      letterSpacing: 0.4,
                                    ),
                                  ),
                                  SizedBox(height: 4.sp),
                                  Text(
                                    'Tap anywhere to exit or swipe the hero card up to apply.',
                                    textAlign: TextAlign.center,
                                    style: AppTypography.textXsRegular.copyWith(
                                      color: context.textInk(0.85),
                                    ),
                                  ),
                                  SizedBox(height: 12.sp),
                                  // Promote main variant button
                                  Material(
                                    color: Colors.transparent,
                                    child: InkWell(
                                      onTap: () async {
                                        // Prevent tap from propagating to parent GestureDetector
                                        HapticFeedback.mediumImpact();

                                        final lockedLine =
                                            widget.state.lockedPvLine;
                                        if (lockedLine == null) return;

                                        // Confirm before promoting
                                        final confirmed =
                                            await showSmoothConfirmDialog(
                                              context: context,
                                              title: 'Promote to main variant?',
                                              message:
                                                  'This will replace the main variant with this preview line.',
                                              confirmText: 'Promote',
                                            ) ??
                                            false;

                                        if (!confirmed) return;
                                        if (!context.mounted) return;

                                        notifier.promotePreviewToMainVariant();
                                      },
                                      borderRadius: BorderRadius.circular(8.sp),
                                      splashColor: kPrimaryColor.withValues(
                                        alpha: 0.3,
                                      ),
                                      highlightColor: kPrimaryColor.withValues(
                                        alpha: 0.2,
                                      ),
                                      child: Container(
                                        padding: EdgeInsets.symmetric(
                                          horizontal: 20.sp,
                                          vertical: 10.sp,
                                        ),
                                        decoration: BoxDecoration(
                                          color: kPrimaryColor.withValues(
                                            alpha: 0.15,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            8.sp,
                                          ),
                                          border: Border.all(
                                            color: context.isLightTheme
                                                ? context.colors.accentText
                                                : kPrimaryColor.withValues(
                                                    alpha: 0.4,
                                                  ),
                                            width: 1.5,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.upgrade_rounded,
                                              color: context.colors.textPrimary,
                                              size: 16.sp,
                                            ),
                                            SizedBox(width: 8.sp),
                                            Text(
                                              'Promote main variant',
                                              style: AppTypography.textSmMedium
                                                  .copyWith(
                                                    color: context
                                                        .colors
                                                        .textPrimary,
                                                    letterSpacing: 0.2,
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (showNextMovePanel)
                _NextMoveOptionsPanel(
                  options: nextMoveOptions,
                  useFigurine: useFigurine,
                  pieceAssets: pieceAssets,
                  onSelect: (option) {
                    HapticFeedback.selectionClick();
                    notifier.goToMovePointer(option.pointer);
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMoveChip(
    NotationDisplayToken token,
    ChessBoardProviderParams params,
    int currentPly,
    String? currentPointerId,
    String? tailPointerId,
    Map<int, LichessMoveAnnotation> lichessAnnotations, {
    bool useFigurine = true,
    PieceAssets? pieceAssets,
    bool rawPgnMode = false,
    int reportedMoveCount = 0,
  }) {
    final pointerId = token.pointerId;
    final key = pointerId == null
        ? null
        : _moveKeys.putIfAbsent(pointerId, () => GlobalKey());
    final isCurrent = pointerId != null && pointerId == currentPointerId;
    final isTail =
        pointerId != null &&
        tailPointerId != null &&
        pointerId == tailPointerId;

    // Source glyphs stay hidden in clean/raw views. The caller supplies report
    // icons only when the visit policy permits them (including explicit Generate).
    // Quality NAGs ($1–$7) win over Lichess classifications; evaluation /
    // observation NAGs do not suppress Lichess markers.
    final resolvedAnnotation = _resolveLichessAnnotation(
      token,
      lichessAnnotations,
    );
    final rawAnnotation = rawPgnMode
        ? (resolvedAnnotation?.useClassificationIcon == true
              ? resolvedAnnotation
              : null)
        : resolvedAnnotation;
    // Our finished report is the verdict on this move, so the glyph the Lichess
    // broadcast PGN baked into it steps aside — otherwise the SAN reads `?!` in
    // Lichess yellow while our own badge beside it reads Best. Evaluation and
    // observation glyphs say something else and stay; so do the reader's own NAGs.
    //
    // Keyed on whether the report *judged* the move, not on whether it chipped
    // it. A move we analysed and left bare is our verdict too, and letting the
    // PGN glyph survive there would leave Lichess speaking for the exact moves we
    // decided were unremarkable.
    final reportJudgedThisMove = reportJudgedMainlineMove(
      isMainline: token.node?.isMainline ?? false,
      moveIndex: token.moveIndex,
      pointerIndex: token.pointer?.length == 1
          ? token.pointer![0].toInt()
          : null,
      reportedMoveCount: reportedMoveCount,
    );
    final nags = rawPgnMode
        ? const <int>[]
        : _mergeUserNags(
            token.node?.move.nags,
            token.pointerId,
            widget.state.moveNags,
            reportJudgedMove: reportJudgedThisMove,
          );

    // A quality glyph that has a classification badge is drawn as that badge,
    // exactly as a report verdict is — a hand-applied `!!` and an analysed one
    // are the same claim about the move, so they must not read as two different
    // things in the same list. The board has always resolved these NAGs to the
    // SVG; the notation printed coloured text beside the SAN instead.
    //
    // `nags` is already ordered reader-first (mergeMoveNags drops the PGN's
    // verdict when the reader applied their own), so this picks their glyph.
    // `$5` (!?) and `$7` (□) have no badge and stay text — see
    // [kQualityNagClassifications].
    final badgedQualityNag = firstBadgedQualityNag(nags);
    final qualityBadgeAnnotation = badgedQualityNag == null
        ? null
        : LichessMoveAnnotation(
            type: annotationTypeForQualityNag(badgedQualityNag)!,
            comment: '',
            useClassificationIcon: true,
          );

    // Resolve the remaining NAGs into displays. Quality NAGs are highlighted on
    // the move text itself; evaluation/observation NAGs render in their muted
    // slate and never tint the SAN.
    final displayNags = <NagDisplay>[];
    NagDisplay? firstQualityNag;
    final seen = <int>{};
    for (final nag in nags) {
      if (!seen.add(nag)) continue;
      // Already spoken for by the badge — printing it again would put `!!`
      // beside its own icon. ChessEver verdict codes are badge-only too.
      if (nag == badgedQualityNag || !nagShownAsText(nag)) continue;
      final d = getNagDisplay(nag);
      if (d != null) {
        displayNags.add(d);
        if (d.isQuality) firstQualityNag ??= d;
      }
    }

    // Only quality NAGs suppress inline Lichess classification symbols.
    final annotation = qualityNagsSuppressLichess(nags) ? null : rawAnnotation;

    // Report classification icons still show when the *PGN* baked quality NAGs
    // into the move (broadcast games) — those author glyphs are stripped via
    // mergeMoveNags once the report judged the move, and must not hide our
    // badge. The reader's own Annotate quality NAG is different: it is
    // explicit intent and must override the report badge so board + notation
    // stay in step (board already prefers user quality NAGs).
    final userNags = userNagsForMovePointer(
      token.pointer,
      widget.state.moveNags,
    );
    // The reader's glyph already resolved to a badge above, so the report badge
    // steps aside for it rather than both being drawn.
    final classificationAnnotation =
        qualityBadgeAnnotation ??
        resolveClassificationBadgeAnnotation(
          rawAnnotation: rawAnnotation,
          userNags: userNags,
        );

    final depth = token.depth;
    final isMainline = token.node?.isMainline ?? (depth <= 0);
    final ladder = _moveLadderForDepth(depth, isMainline: isMainline);
    final baseColor = _resolveMoveColor(token, currentPly);
    // Palette hues are tuned on black; on paper they resolve to the same hue
    // darkened to AA (identity in dark).
    final qualityColor = firstQualityNag == null
        ? null
        : nagInk(context, firstQualityNag);
    final annotationColor = annotation == null
        ? null
        : moveAnnotationInk(context, annotation.type);
    // Report classification color must tint the SAN even when author NAGs
    // suppressed the inline-annotation path above.
    final classificationColor = classificationAnnotation == null
        ? null
        : moveAnnotationInk(context, classificationAnnotation.type);
    // Badge first: it is the verdict on the move, so it owns the SAN colour.
    // A leftover text glyph ($5/$7) only tints when nothing badged it.
    // The current move sits on its own plate. On paper that plate is a hair
    // darker than the page, so coloured SAN is re-inked against it.
    final isLight = context.isLightTheme;
    final currentPlate = isLight
        ? context.colors.textPrimary.withValues(alpha: 0.08)
        : context.colors.textPrimaryMuted.withValues(alpha: 0.25);
    final plateSolid = Color.alphaBlend(
      currentPlate,
      context.colors.background,
    );
    Color onPlate(Color ink) =>
        isCurrent && isLight ? legibleHueInkOn(ink, plateSolid) : ink;
    final color = onPlate(
      classificationColor ?? qualityColor ?? annotationColor ?? baseColor,
    );

    final textStyle = AppTypography.textXsMedium.copyWith(
      color: color,
      fontSize: ladder.sanSize,
      fontWeight: isCurrent ? FontWeight.w800 : ladder.sanWeight,
      letterSpacing: ladder.sanLetterSpacing,
      height: 1.2,
    );
    final numberStyle = AppTypography.textXsMedium.copyWith(
      color: context.textInk(ladder.numberAlpha),
      fontSize: ladder.numberSize,
      fontWeight: FontWeight.w500,
      fontFeatures: const [FontFeature.tabularFigures()],
      letterSpacing: 0.0,
      height: 1.2,
    );

    // Build move text spans - either with figurine pieces or plain text
    final List<InlineSpan> moveSpans;
    if (useFigurine && pieceAssets != null) {
      moveSpans = buildFigurineSpans(
        text: token.text,
        pieceAssets: pieceAssets,
        style: textStyle,
        pieceSize: 14.sp, // Slightly larger than text for clarity
        numberStyle: numberStyle,
      );
    } else {
      // Derive move-number prefix directly from the formatted move text
      final String fullText = token.text;
      String prefix = '';
      String body = fullText;

      final prefixRegex = RegExp(r'^(\d+\.{1,3}\s+)(.*)$');
      final match = prefixRegex.firstMatch(fullText);
      if (match != null) {
        prefix = match.group(1)!;
        body = match.group(2)!;
      }

      moveSpans = [
        if (prefix.isNotEmpty) TextSpan(text: prefix, style: numberStyle),
        TextSpan(text: body, style: textStyle),
      ];
    }

    // Determine annotation presentation: inline symbol or badge
    final annotationPres = annotation != null
        ? resolveAnnotationPresentation(annotation.type)
        : null;

    // Evaluative annotations: append colored symbol inline after the SAN text
    if (annotationPres == AnnotationPresentation.inlineSymbol &&
        annotation?.useClassificationIcon != true) {
      moveSpans.add(
        TextSpan(
          text: annotation!.type.symbol,
          style: textStyle.copyWith(
            color: onPlate(moveAnnotationInk(context, annotation.type)),
            fontWeight: FontWeight.bold,
          ),
        ),
      );
    } else if (annotation == null && displayNags.isNotEmpty) {
      // Quality glyphs (!, ??, !?, ?!, ...) — bold, color-coded, hugged to SAN.
      // Eval glyphs (±, ∞, ⩲, ⩱, +-, ...) — separated by a hair-space and
      // rendered in muted slate so they don't compete with quality glyphs.
      // Order: quality first, then evaluation, then observation.
      final ordered = [...displayNags]
        ..sort((a, b) {
          int rank(NagDisplay d) => switch (d.category) {
            NagCategory.quality => 0,
            NagCategory.evaluation => 1,
            NagCategory.observation => 2,
          };
          return rank(a).compareTo(rank(b));
        });
      for (final d in ordered) {
        if (d.isQuality) {
          moveSpans.add(
            TextSpan(
              text: d.symbol,
              style: textStyle.copyWith(
                color: onPlate(nagInk(context, d)),
                fontWeight: FontWeight.w800,
                letterSpacing: -0.2,
              ),
            ),
          );
        } else {
          moveSpans.add(
            TextSpan(
              text: ' ${d.symbol}',
              style: textStyle.copyWith(
                color: onPlate(nagInk(context, d)),
                fontWeight: FontWeight.w500,
                fontSize: ladder.sanSize - 0.5,
                letterSpacing: 0.0,
              ),
            ),
          );
        }
      }
    }

    // bookMove: keep the floating badge (no inline symbol available)
    // The annotation SVGs paint their own coloured disc, so these render the
    // asset at badge size with no container fill or padding — wrapping them in
    // a tinted circle again would nest a second disc inside the first.
    // The floating badge and the classification badge are two presentations of
    // the SAME annotation, so a report verdict that presents as a badge (Book)
    // must not be drawn twice — once floating and once inline. Mirrors the
    // guard the inline-symbol branch above already applies.
    final Widget? annotationBadge =
        annotationPres == AnnotationPresentation.badgeOnly &&
            annotation?.useClassificationIcon != true
        ? SizedBox(
            width: 14.sp,
            height: 14.sp,
            child: RepaintBoundary(
              child: SvgPicture.asset(
                annotation!.type.iconAssetPath,
                fit: BoxFit.contain,
              ),
            ),
          )
        : null;
    final Widget? classificationBadge = classificationAnnotation != null
        ? Container(
            width: 17.sp,
            height: 17.sp,
            margin: EdgeInsets.only(left: 4.sp),
            child: RepaintBoundary(
              child: SvgPicture.asset(
                classificationAnnotation.type.iconAssetPath,
                fit: BoxFit.contain,
              ),
            ),
          )
        : null;

    return GestureDetector(
      key: key,
      onTap: () {
        final pointer = token.pointer;
        if (pointer == null) return;
        ref
            .read(chessBoardScreenProviderNew(params).notifier)
            .goToMovePointer(pointer);
        if (isTail && widget.state.hasUnseenMoves) {
          ref
              .read(chessBoardScreenProviderNew(params).notifier)
              .markMovesAsSeen();
        }
      },
      onLongPress: () {
        final pointer = token.pointer;
        if (pointer == null) return;
        _showMoveActions(
          params,
          pointer,
          token.text,
          token.node?.move.san == '--',
          token.node?.isMainline ?? false,
        );
      },
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            padding: EdgeInsets.symmetric(horizontal: 6.sp, vertical: 2.sp),
            decoration: BoxDecoration(
              color: isCurrent ? currentPlate : Colors.transparent,
              borderRadius: BorderRadius.circular(4.sp),
              border: Border.all(
                color: isCurrent
                    ? context.colors.textPrimary
                    : Colors.transparent,
                width: 0.7,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text.rich(TextSpan(children: moveSpans)),
                if (classificationBadge != null) classificationBadge,
              ],
            ),
          ),
          if (isTail && widget.state.hasUnseenMoves)
            Positioned(
              top: -2.sp,
              right: -2.sp,
              child: _BlinkingRedDot(size: 6.sp),
            ),
          if (annotationBadge != null)
            Positioned(top: -4.sp, right: 10.sp, child: annotationBadge),
        ],
      ),
    );
  }

  // ===========================================================================
  // Tree-aware notation layout — partitions a flat token stream into a Column
  // of rows: consecutive moves stay in a Wrap, comments and variations break
  // to full-width blocks. Variations get a depth-colored left rail (the
  // "ladder") so the eye can follow nesting at a glance — no parens needed.
  // ===========================================================================

  List<Widget> _buildNotationRows(
    List<NotationDisplayToken> tokens, {
    required ChessBoardProviderParams params,
    required int currentPly,
    required String? currentPointerId,
    required String? tailPointerId,
    required Map<int, LichessMoveAnnotation> lichessAnnotations,
    required bool useFigurine,
    required PieceAssets? pieceAssets,
    required Map<String, NotationMoveNode> pointerMap,
    bool rawPgnMode = false,
    int reportedMoveCount = 0,
  }) {
    final widgets = <Widget>[];
    var currentRun = <NotationDisplayToken>[];

    void flushRun() {
      if (currentRun.isEmpty) return;
      widgets.add(
        Padding(
          padding: EdgeInsets.symmetric(vertical: 1.sp),
          child: Wrap(
            spacing: 4.sp,
            runSpacing: 3.sp,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: currentRun
                .map(
                  (t) => _buildMoveChip(
                    t,
                    params,
                    currentPly,
                    currentPointerId,
                    tailPointerId,
                    lichessAnnotations,
                    useFigurine: useFigurine,
                    pieceAssets: pieceAssets,
                    rawPgnMode: rawPgnMode,
                    reportedMoveCount: reportedMoveCount,
                  ),
                )
                .toList(),
          ),
        ),
      );
      currentRun = <NotationDisplayToken>[];
    }

    var i = 0;
    while (i < tokens.length) {
      final t = tokens[i];

      if (t.type == NotationTokenType.move ||
          t.type == NotationTokenType.ellipsis) {
        currentRun.add(t);
        i++;
        continue;
      }

      if (t.type == NotationTokenType.openParen) {
        flushRun();
        // Slice out the contents of this variation up to its matching close.
        final innerTokens = <NotationDisplayToken>[];
        var depth = 1;
        i++;
        while (i < tokens.length && depth > 0) {
          if (tokens[i].type == NotationTokenType.openParen) {
            depth++;
          } else if (tokens[i].type == NotationTokenType.closeParen) {
            depth--;
            if (depth == 0) {
              i++; // consume matching closeParen
              break;
            }
          }
          innerTokens.add(tokens[i]);
          i++;
        }
        widgets.add(
          _buildVariationBlock(
            openParenToken: t,
            innerTokens: innerTokens,
            params: params,
            currentPly: currentPly,
            currentPointerId: currentPointerId,
            tailPointerId: tailPointerId,
            lichessAnnotations: lichessAnnotations,
            useFigurine: useFigurine,
            pieceAssets: pieceAssets,
            pointerMap: pointerMap,
            rawPgnMode: rawPgnMode,
            reportedMoveCount: reportedMoveCount,
          ),
        );
        continue;
      }

      if (t.type == NotationTokenType.closeParen) {
        // Stray close paren — skip defensively.
        i++;
        continue;
      }

      if (t.type == NotationTokenType.variationPlaceholder) {
        flushRun();
        widgets.add(_buildCollapsedVariationBlock(t));
        i++;
        continue;
      }

      if (t.type == NotationTokenType.comment) {
        flushRun();
        widgets.add(_buildCommentBlock(t, params));
        i++;
        continue;
      }

      if (t.type == NotationTokenType.lichessComment) {
        flushRun();
        widgets.add(_buildLichessCommentBlock(t));
        i++;
        continue;
      }

      i++;
    }
    flushRun();
    return widgets;
  }

  /// Container that wraps an entire variation in a depth-colored left rail
  /// with a header chip showing the divergence point ("alt to 5...Bc5").
  /// Beyond depth 4 the indent is capped — rails carry the hierarchy.
  Widget _buildVariationBlock({
    required NotationDisplayToken openParenToken,
    required List<NotationDisplayToken> innerTokens,
    required ChessBoardProviderParams params,
    required int currentPly,
    required String? currentPointerId,
    required String? tailPointerId,
    required Map<int, LichessMoveAnnotation> lichessAnnotations,
    required bool useFigurine,
    required PieceAssets? pieceAssets,
    required Map<String, NotationMoveNode> pointerMap,
    bool rawPgnMode = false,
    int reportedMoveCount = 0,
  }) {
    final variation = openParenToken.variation;
    final depth = openParenToken.depth;
    final accent = _accentColorForToken(openParenToken);
    final railColor = accent.withValues(alpha: 0.45);
    final railWidth = depth == 1 ? 2.0 : 1.5;
    final indentPx = math.min(depth - 1, 3) * 6.sp;

    final headerText = variation == null
        ? null
        : variationAlternativeToText(variation, pointerMap);

    final innerRows = _buildNotationRows(
      innerTokens,
      params: params,
      currentPly: currentPly,
      currentPointerId: currentPointerId,
      tailPointerId: tailPointerId,
      lichessAnnotations: lichessAnnotations,
      useFigurine: useFigurine,
      pieceAssets: pieceAssets,
      pointerMap: pointerMap,
      rawPgnMode: rawPgnMode,
      reportedMoveCount: reportedMoveCount,
    );

    return Padding(
      padding: EdgeInsets.only(left: indentPx, top: 4.sp, bottom: 4.sp),
      child: Container(
        padding: EdgeInsets.only(left: 9.sp, top: 2.sp, bottom: 2.sp),
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(color: railColor, width: railWidth),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (headerText != null)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.selectionClick();
                  if (variation != null) _focusVariationHead(variation);
                },
                onLongPress: () => _showVariationActions(openParenToken),
                child: Padding(
                  padding: EdgeInsets.only(bottom: 3.sp),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.subdirectory_arrow_right_rounded,
                        size: 11.sp,
                        color: _variationInk(accent, 0.85),
                      ),
                      SizedBox(width: 3.sp),
                      Flexible(
                        child: Text(
                          headerText,
                          style: AppTypography.textXsRegular.copyWith(
                            color: _variationInk(accent, 0.85),
                            fontSize: 10.sp,
                            fontStyle: FontStyle.italic,
                            letterSpacing: 0.2,
                            height: 1.0,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      SizedBox(width: 6.sp),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          _toggleVariationCollapse(openParenToken);
                        },
                        child: Icon(
                          Icons.unfold_less_rounded,
                          size: 12.sp,
                          color: _variationInk(accent, 0.55),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ...innerRows,
          ],
        ),
      ),
    );
  }

  /// Tappable pill shown in place of an auto-collapsed variation. One row
  /// in the Column — never inline with adjacent moves.
  Widget _buildCollapsedVariationBlock(NotationDisplayToken token) {
    final accent = _accentColorForToken(token);
    return Padding(
      padding: EdgeInsets.only(top: 4.sp, bottom: 4.sp),
      child: Align(
        alignment: Alignment.centerLeft,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            HapticFeedback.selectionClick();
            _toggleVariationCollapse(token);
          },
          onLongPress: () => _showVariationActions(token),
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 9.sp, vertical: 4.sp),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: accent.withValues(alpha: 0.35),
                width: 0.8,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.unfold_more_rounded,
                  size: 11.sp,
                  color: _variationInk(accent, 0.85),
                ),
                SizedBox(width: 4.sp),
                Text(
                  token.text,
                  style: AppTypography.textXsMedium.copyWith(
                    color: _variationInk(accent, 0.95),
                    fontSize: 10.5.sp,
                    fontStyle: FontStyle.italic,
                    letterSpacing: 0.2,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Editorial block-quote for a comment — full-width, depth-colored left
  /// rail, soft white wash. Comments start expanded; "Show less" folds them.
  ///
  /// Edit is **double-tap or long-press** — never a lone single-tap. Single-tap
  /// used to open the editor for short comments and mistapped when users aimed
  /// for the bottom-nav → control under a full-width comment. Long comments
  /// still expand/collapse on a confirmed single tap; short ones ignore it.
  Widget _buildCommentBlock(
    NotationDisplayToken token,
    ChessBoardProviderParams params,
  ) {
    final fullText = token.commentText?.trim() ?? token.text.trim();
    if (fullText.isEmpty) return const SizedBox.shrink();
    final id = token.commentId ?? token.pointerId ?? token.variation?.id;
    if (id == null) return const SizedBox.shrink();

    final isExpanded = !_collapsedCommentIds.contains(id);
    final isLong = fullText.length > _variationCommentPreviewChars;
    final displayText = (isLong && !isExpanded)
        ? '${fullText.substring(0, _variationCommentPreviewChars).trimRight()}…'
        : fullText;

    final depth = math.max(1, token.depth);
    final accent = _colorForVariationAccent(
      depth,
      seed: token.variationColorKey ?? token.variation?.id,
    );

    void openEditor() {
      // Text written before a move has no override slot; it stays as the
      // source wrote it.
      if (!token.editable) return;
      HapticFeedback.mediumImpact();
      _editNotationComment(token, params, fullText);
    }

    return Padding(
      padding: EdgeInsets.only(top: 5.sp, bottom: 5.sp),
      child: GestureDetector(
        // Full block is tappable (double-tap / long-press). Single-tap never
        // opens the editor, so accidental hits while aiming for → stay harmless.
        behavior: HitTestBehavior.opaque,
        onTap: () => _handleCommentTap(
          id: id,
          isLong: isLong,
          isExpanded: isExpanded,
          openEditor: openEditor,
        ),
        onLongPress: openEditor,
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.fromLTRB(11.sp, 8.sp, 11.sp, 8.sp),
          decoration: BoxDecoration(
            color: context.colors.textPrimary.withValues(alpha: 0.045),
            borderRadius: BorderRadius.only(
              topRight: Radius.circular(6.sp),
              bottomRight: Radius.circular(6.sp),
            ),
            border: Border(
              left: BorderSide(color: accent.withValues(alpha: 0.65), width: 3),
            ),
          ),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: displayText,
                  style: AppTypography.textSmRegular.copyWith(
                    color: context.colors.textPrimary.withValues(alpha: 0.86),
                    fontSize: 13.sp,
                    height: 1.45,
                    letterSpacing: 0.05,
                  ),
                ),
                if (isLong)
                  TextSpan(
                    text: isExpanded ? '   Show less' : '   Read more',
                    style: AppTypography.textXsMedium.copyWith(
                      color: _variationInk(accent, 0.95),
                      fontSize: 11.sp,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.1,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Resolves single vs double tap on a notation comment without relying on
  /// [GestureDetector.onDoubleTap] (unreliable under vertical scroll views).
  void _handleCommentTap({
    required String id,
    required bool isLong,
    required bool isExpanded,
    required VoidCallback openEditor,
  }) {
    final now = DateTime.now();
    final isDoubleTap =
        _lastCommentTapId == id &&
        _lastCommentTapTime != null &&
        now.difference(_lastCommentTapTime!) <= _commentDoubleTapTimeout;

    if (isDoubleTap) {
      _lastCommentTapId = null;
      _lastCommentTapTime = null;
      openEditor();
      return;
    }

    _lastCommentTapId = id;
    _lastCommentTapTime = now;

    // Short comments: single tap is a no-op (avoids → mistaps).
    // Long comments: toggle only after the double-tap window expires so a
    // second tap can still open the editor instead of toggling expand twice.
    if (!isLong) return;

    final scheduledFor = now;
    Future<void>.delayed(_commentDoubleTapTimeout, () {
      if (!mounted) return;
      if (_lastCommentTapId != id || _lastCommentTapTime != scheduledFor) {
        return;
      }
      HapticFeedback.lightImpact();
      _toggleCommentExpansion(id, isExpanded);
    });
  }

  Widget _buildLichessCommentBlock(NotationDisplayToken token) {
    final text = token.text.trim();
    if (text.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(top: 4.sp, bottom: 4.sp),
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(11.sp, 7.sp, 11.sp, 7.sp),
        decoration: BoxDecoration(
          color: context.colors.textPrimary.withValues(alpha: 0.025),
          borderRadius: BorderRadius.only(
            topRight: Radius.circular(6.sp),
            bottomRight: Radius.circular(6.sp),
          ),
          border: Border(
            left: BorderSide(
              color: context.colors.textPrimary.withValues(alpha: 0.18),
              width: 2,
            ),
          ),
        ),
        child: Text(
          text,
          style: AppTypography.textXsRegular.copyWith(
            color: context.textInk(0.6),
            fontSize: 12.sp,
            height: 1.4,
            fontStyle: FontStyle.italic,
          ),
        ),
      ),
    );
  }

  void _toggleCommentExpansion(String id, bool isExpanded) {
    setState(() {
      if (isExpanded) {
        _collapsedCommentIds.add(id);
      } else {
        _collapsedCommentIds.remove(id);
      }
    });
    HapticFeedback.selectionClick();
  }

  Future<void> _editNotationComment(
    NotationDisplayToken token,
    ChessBoardProviderParams params,
    String fallbackText,
  ) async {
    final pointerId = token.pointerId ?? token.variation?.id;
    if (pointerId == null) {
      return;
    }

    HapticFeedback.selectionClick();

    final notifier = ref.read(chessBoardScreenProviderNew(params).notifier);
    final currentComment =
        widget.state.variationComments[pointerId] ?? fallbackText;
    final hostContext = context;

    final commentConfig = _VariationCommentSheetConfig(
      initialValue: currentComment,
      onSubmit: (ctx, value) async {
        final trimmed = value.trim();
        final normalizedInitial = currentComment.trim();
        if (trimmed == normalizedInitial) {
          return;
        }
        final limited = trimmed.length > _variationCommentMaxChars
            ? trimmed.substring(0, _variationCommentMaxChars)
            : trimmed;
        notifier.updateVariationComment(
          variationId: pointerId,
          comment: limited,
        );
      },
    );

    final route = ChessSheetRoutes.commentEditor(
      context: context,
      barrierColor: Colors.transparent,
      builder: (_) => _DirectCommentSheet(
        config: commentConfig,
        hostContext: hostContext,
        peekPixels: boardSheetAnchorPixels.value,
      ),
    );

    await Navigator.of(context).push(route);
  }

  void _focusVariationHead(NotationVariationNode variation) {
    if (variation.moves.isEmpty) {
      return;
    }
    final params = ChessBoardProviderParams(
      game: widget.game,
      index: widget.index,
    );
    final headPointer = List<Number>.of(variation.moves.first.pointer);
    ref
        .read(chessBoardScreenProviderNew(params).notifier)
        .goToMovePointer(headPointer);
  }

  void _toggleVariationCollapse(NotationDisplayToken token) {
    final variation = token.variation;
    if (variation == null) {
      HapticFeedback.lightImpact();
      return;
    }

    final variationId = variation.id;
    final defaultCollapsed = token.defaultsToCollapsed;
    final isCurrentlyCollapsed = token.isCollapsed;

    // If we're trying to collapse a forced-open variation (user is inside it),
    // first navigate to the parent move, then collapse
    if (token.isForcedOpen && !isCurrentlyCollapsed) {
      // Navigate to the parent move (the move that has this variation)
      final parentPointer = variation.parentPointer;
      if (parentPointer.isNotEmpty) {
        final params = ChessBoardProviderParams(
          game: widget.game,
          index: widget.index,
        );
        ref
            .read(chessBoardScreenProviderNew(params).notifier)
            .goToMovePointer(parentPointer);
      }
    }

    setState(() {
      if (defaultCollapsed) {
        if (_expandedVariationIds.remove(variationId)) {
          // revert to default collapsed
        } else {
          _expandedVariationIds.add(variationId);
          _collapsedVariationIds.remove(variationId);
        }
      } else {
        if (_collapsedVariationIds.remove(variationId)) {
          // revert to expanded state
        } else {
          _collapsedVariationIds.add(variationId);
          _expandedVariationIds.remove(variationId);
        }
      }
    });
    HapticFeedback.selectionClick();
  }

  static const List<Color> _variationDepthPalette = [
    Color(0xFFE9EDCC),
    Color(0xFFD6E3BC),
    Color(0xFFBFD3CB),
    Color(0xFFA6C2DA),
    Color(0xFF8EB2CB),
  ];

  /// A variation accent drawn as text or a glyph. Dark keeps the tuned
  /// alpha; on paper the accent is already the AA ink and any alpha on top
  /// would sink it back under 4.5:1, so it is drawn solid.
  Color _variationInk(Color accent, double alpha) =>
      context.isLightTheme ? accent : accent.withValues(alpha: alpha);

  Color _accentColorForToken(NotationDisplayToken token) {
    final depth = math.max(1, token.depth);
    final seed = token.variationColorKey ?? token.variation?.id;
    return _colorForVariationAccent(depth, seed: seed);
  }

  Color _colorForVariationAccent(int depth, {String? seed}) {
    final hue = (seed == null || seed.isEmpty)
        ? _colorForVariationDepth(depth)
        : _colorFromSeed(seed);
    // The depth palette is pale on purpose (it reads on black). On paper the
    // same hue is darkened until chip text, "Read more" and rails clear AA.
    return legibleHueInk(context, hue);
  }

  Color _colorFromSeed(String seed) {
    final normalizedSeed = seed.hashCode & 0x7fffffff;
    final random = math.Random(normalizedSeed);
    final hue = random.nextDouble() * 360.0;
    final saturation = 0.45 + random.nextDouble() * 0.35;
    final lightness = 0.45 + random.nextDouble() * 0.25;
    final hslColor = HSLColor.fromAHSL(1.0, hue, saturation, lightness);
    return hslColor.toColor();
  }

  Color _colorForVariationDepth(int depth) {
    if (depth <= 0) {
      return context.colors.textPrimary;
    }
    final paletteIndex = (depth - 1) % _variationDepthPalette.length;
    return _variationDepthPalette[paletteIndex];
  }

  Color _resolveMoveColor(NotationDisplayToken token, int currentPly) {
    final node = token.node;
    if (node == null) {
      return context.colors.textPrimary;
    }

    if (token.pointerId == null) {
      return context.colors.textPrimary;
    }

    final isPast = currentPly >= 0 && node.ply <= currentPly;
    if (node.isMainline || token.depth <= 0) {
      return context.textInk(0.95);
    }

    // Variation moves: white with alpha that decays by depth — readable
    // hierarchy without per-line tinting (the rail carries the depth color).
    final alpha = switch (token.depth) {
      1 => isPast ? 0.85 : 0.78,
      2 => isPast ? 0.70 : 0.62,
      _ => isPast ? 0.58 : 0.50,
    };
    return context.textInk(alpha);
  }

  /// Typography ladder per variation depth — the visual hierarchy that lets
  /// the eye separate mainline from subline at a glance, in concert with the
  /// guide-rail colors.
  _MoveLadder _moveLadderForDepth(int depth, {required bool isMainline}) {
    if (isMainline || depth <= 0) {
      return _MoveLadder(
        sanSize: 13.sp,
        sanWeight: FontWeight.w700,
        sanLetterSpacing: -0.1,
        numberSize: 12.sp,
        numberAlpha: 0.55,
      );
    }
    if (depth == 1) {
      return _MoveLadder(
        sanSize: 12.5.sp,
        sanWeight: FontWeight.w600,
        sanLetterSpacing: -0.05,
        numberSize: 11.5.sp,
        numberAlpha: 0.45,
      );
    }
    if (depth == 2) {
      return _MoveLadder(
        sanSize: 12.sp,
        sanWeight: FontWeight.w500,
        sanLetterSpacing: 0.0,
        numberSize: 11.sp,
        numberAlpha: 0.40,
      );
    }
    return _MoveLadder(
      sanSize: 11.5.sp,
      sanWeight: FontWeight.w500,
      sanLetterSpacing: 0.0,
      numberSize: 10.5.sp,
      numberAlpha: 0.35,
    );
  }

  LichessMoveAnnotation? _resolveLichessAnnotation(
    NotationDisplayToken token,
    Map<int, LichessMoveAnnotation> annotations,
  ) {
    final node = token.node;
    if (node == null || !node.isMainline) return null;
    final moveIndex = token.moveIndex;
    if (moveIndex != null) {
      final byMoveIndex = annotations[moveIndex];
      if (byMoveIndex != null) return byMoveIndex;
    }
    // Fallback: mainline pointer head is the zero-based mainline index used by
    // report attach maps (gameReportClassificationByMoveIndex).
    final pointer = token.pointer;
    if (pointer != null && pointer.length == 1) {
      return annotations[pointer[0].toInt()];
    }
    return null;
  }

  void _schedulePointerScroll(ChessMovePointer pointer, String? pointerId) {
    if (widget.index != widget.currentPageIndex) return;
    if (_lastPointer != null &&
        _pointerEquality.equals(_lastPointer!, pointer)) {
      return;
    }
    // The start position has no move chip to centre on, so returning to it
    // (a left-arrow hold, or stepping back past move one) rewinds the list to
    // its top edge instead.
    if (pointer.isEmpty) {
      _lastPointer = const [];
      _lastPointerId = null;
      if (!_hasInitiallyScrolled) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeInOut,
        );
      });
      return;
    }
    if (pointerId == null) return;
    _lastPointer = List.of(pointer);
    _lastPointerId = pointerId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _scrollToPointer(
        pointerId,
        isInitialScroll: !_hasInitiallyScrolled,
        alignment: _hasInitiallyScrolled ? 0.5 : 1.0,
      );
    });
  }

  /// Vertical offset of [pointerId]'s chip from the top of the notation
  /// viewport, or null when it is not laid out right now.
  double? _viewportOffsetOf(String? pointerId) {
    if (pointerId == null || !_scrollController.hasClients) return null;
    final moveContext = _moveKeys[pointerId]?.currentContext;
    if (moveContext == null) return null;
    final moveBox = moveContext.findRenderObject();
    if (moveBox is! RenderBox || !moveBox.hasSize) return null;
    final scrollable = Scrollable.maybeOf(moveContext);
    final viewportBox = scrollable?.context.findRenderObject();
    if (viewportBox is! RenderBox || !viewportBox.hasSize) return null;
    return moveBox.localToGlobal(Offset.zero, ancestor: viewportBox).dy;
  }

  /// Holds the reader's place when the notation reflows underneath them.
  ///
  /// Attaching the report's classification chips widens every analysed move in
  /// one frame, so line breaks and total height change and the scroll offset
  /// ends up somewhere else entirely.
  ///
  /// The hold is an *anchor restore*, never a re-centre: this runs from
  /// `build`, before layout, so the pre-reflow geometry is still measurable —
  /// note where the current move sits in the viewport, then post-frame put it
  /// back at that exact spot. Nothing visibly moves. Centring the move instead
  /// (what this used to do) was itself the jump: it scrolled the reader
  /// somewhere they never asked to be the instant the report landed.
  ///
  /// Reading the tail is its own anchor. The Game Analysis button lives at the
  /// very bottom, so a reader parked there is held on the bottom edge — the
  /// taller post-report content must not push the button they are reaching for
  /// off the screen.
  void _repinAfterNotationReflow() {
    if (!_hasInitiallyScrolled || !_scrollController.hasClients) return;
    final position = _scrollController.position;
    // Never correct out from under a live gesture (or the fling it threw):
    // jumpTo cancels the activity, which reads as the list snagging.
    if (position.userScrollDirection != ScrollDirection.idle) return;
    final wasAtBottom = position.extentAfter <= _kNotationBottomAnchorSlack;
    final pointerId = _lastPointerId;
    final anchorDy = wasAtBottom ? null : _viewportOffsetOf(pointerId);
    if (!wasAtBottom && anchorDy == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final after = _scrollController.position;
      if (after.userScrollDirection != ScrollDirection.idle) return;
      final double target;
      if (wasAtBottom) {
        target = after.maxScrollExtent;
      } else {
        final nowDy = _viewportOffsetOf(pointerId);
        if (nowDy == null) return;
        target = (after.pixels + (nowDy - anchorDy!)).clamp(
          0.0,
          after.maxScrollExtent,
        );
      }
      if ((target - after.pixels).abs() < 0.5) return;
      _scrollController.jumpTo(target);
    });
  }

  void _scrollToPointer(
    String pointerId, {
    bool isInitialScroll = false,
    double alignment = 0.5,
  }) {
    if (!_scrollController.hasClients) {
      if (isInitialScroll) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _scrollToPointer(
            pointerId,
            isInitialScroll: true,
            alignment: alignment,
          );
        });
      }
      return;
    }

    final key = _moveKeys[pointerId];
    final context = key?.currentContext;
    if (context == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _scrollToPointer(
          pointerId,
          isInitialScroll: isInitialScroll,
          alignment: alignment,
        );
      });
      return;
    }

    final targetContext = context;
    Future.microtask(() {
      if (!mounted || !targetContext.mounted) return;
      scrollNotationToMove(
        _scrollController,
        targetContext,
        alignment: alignment,
        animate: !isInitialScroll,
      );
      _hasInitiallyScrolled = true;
    });
  }

  /// Id of the variation that owns [pointer], or null for a mainline move.
  /// Pointers alternate move index / variation index, so dropping the last
  /// move index leaves the variation's own path.
  String? _variationIdForPointer(ChessMovePointer pointer) {
    if (pointer.length < 3) return null;
    return NotationPointer.encode(pointer.sublist(0, pointer.length - 1));
  }

  bool _collectVariationAncestors(
    String? pointerId,
    List<NotationMoveNode> moves,
    Set<String> output,
  ) {
    if (pointerId == null) {
      return false;
    }

    for (final node in moves) {
      final nodeId = NotationPointer.encode(node.pointer);
      if (nodeId == pointerId) {
        return true;
      }
      for (final variation in node.variations) {
        if (_collectVariationAncestors(pointerId, variation.moves, output)) {
          output.add(variation.id);
          return true;
        }
      }
    }
    return false;
  }

  ChessMovePointer? _variantHeadPointerForMove(ChessMovePointer pointer) {
    if (pointer.length < 3) {
      return null;
    }
    for (int i = pointer.length - 2; i >= 0; i--) {
      if (i.isOdd) {
        final head = List<Number>.of(pointer.sublist(0, i + 1));
        head.add(0);
        return head;
      }
    }
    return null;
  }

  ChessMovePointer? _variantHeadPointerForToken(NotationDisplayToken token) {
    final variation = token.variation;
    if (variation != null) {
      final head = <Number>[
        ...variation.parentPointer,
        variation.variationIndex,
        0,
      ];
      return head;
    }
    if (token.pointer != null) {
      return _variantHeadPointerForMove(token.pointer!);
    }
    final head = token.variationHeadPointer;
    return head == null ? null : List<Number>.of(head);
  }

  Duration? _parseClockLabel(String raw) {
    final cleaned = raw.trim();
    if (cleaned.isEmpty || cleaned.contains('-')) return null;

    final parts = cleaned.split(':');
    if (parts.length == 2) {
      final minutes = int.tryParse(parts[0]);
      final seconds = int.tryParse(parts[1]);
      if (minutes == null || seconds == null) return null;
      return Duration(minutes: minutes, seconds: seconds);
    }
    if (parts.length == 3) {
      final hours = int.tryParse(parts[0]);
      final minutes = int.tryParse(parts[1]);
      final seconds = int.tryParse(parts[2]);
      if (hours == null || minutes == null || seconds == null) return null;
      return Duration(hours: hours, minutes: minutes, seconds: seconds);
    }
    return null;
  }

  Duration? _parseDurationFromTcToken(String token) {
    final trimmed = token.trim();
    if (trimmed.isEmpty || trimmed == '-') return null;
    final parts = trimmed.split(':');
    if (parts.length == 1) {
      final seconds = int.tryParse(parts[0]);
      return seconds != null ? Duration(seconds: seconds) : null;
    }
    if (parts.length == 2) {
      final minutes = int.tryParse(parts[0]);
      final seconds = int.tryParse(parts[1]);
      if (minutes == null || seconds == null) return null;
      return Duration(minutes: minutes, seconds: seconds);
    }
    if (parts.length == 3) {
      final hours = int.tryParse(parts[0]);
      final minutes = int.tryParse(parts[1]);
      final seconds = int.tryParse(parts[2]);
      if (hours == null || minutes == null || seconds == null) return null;
      return Duration(hours: hours, minutes: minutes, seconds: seconds);
    }
    return null;
  }

  _TimeControlSnapshot _parseTimeControlSnapshot() {
    final pgn = widget.state.pgnData ?? widget.game.pgn;
    Duration? base;
    Duration increment = Duration.zero;

    if (pgn != null && pgn.isNotEmpty) {
      final tcMatch = RegExp(
        r'\[TimeControl "([^"]+)"\]',
        multiLine: true,
      ).firstMatch(pgn);
      final raw = tcMatch?.group(1);
      if (raw != null && raw.isNotEmpty && raw != '-') {
        // Only examine the primary phase (before any commas)
        final primaryPhase = raw.split(',').first.trim();

        // Extract increment (after '+') if present
        String baseToken = primaryPhase;
        final plusIndex = primaryPhase.lastIndexOf('+');
        if (plusIndex != -1 && plusIndex < primaryPhase.length - 1) {
          final incToken = primaryPhase.substring(plusIndex + 1);
          increment = _parseDurationFromTcToken(incToken) ?? Duration.zero;
          baseToken = primaryPhase.substring(0, plusIndex);
        }

        // Remove move-count prefix (e.g., "40/7200") to isolate time value
        if (baseToken.contains('/')) {
          final segments = baseToken.split('/');
          baseToken = segments.isNotEmpty ? segments.last : baseToken;
        }

        base = _parseDurationFromTcToken(baseToken);
      }
    }

    return _TimeControlSnapshot(base: base, increment: increment);
  }

  String _formatDurationLabel(Duration duration) {
    String twoDigits(int value) => value.toString().padLeft(2, '0');
    if (duration.inHours > 0) {
      return '${duration.inHours}:${twoDigits(duration.inMinutes.remainder(60))}:${twoDigits(duration.inSeconds.remainder(60))}';
    }
    return '${duration.inMinutes}:${twoDigits(duration.inSeconds.remainder(60))}';
  }

  String? _buildTimeSpentLabel(ChessMovePointer pointer, bool isMainlineMove) {
    if (!isMainlineMove || pointer.isEmpty) return null;

    final moveIndex = pointer.first.toInt();
    if (moveIndex < 0 || moveIndex >= widget.state.moveTimes.length) {
      return null;
    }

    final currentClock = _parseClockLabel(widget.state.moveTimes[moveIndex]);
    if (currentClock == null) return null;

    Duration? previousClock;
    for (int i = moveIndex - 2; i >= 0; i -= 2) {
      previousClock = _parseClockLabel(widget.state.moveTimes[i]);
      if (previousClock != null) break;
    }

    final timeControl = _parseTimeControlSnapshot();
    final startingClock = previousClock ?? timeControl.base;
    if (startingClock == null) return null;

    final spentSeconds =
        startingClock.inSeconds +
        timeControl.increment.inSeconds -
        currentClock.inSeconds;
    final safeSeconds = spentSeconds < 0 ? 0 : spentSeconds;

    return _formatDurationLabel(Duration(seconds: safeSeconds));
  }

  Future<void> _showMoveActions(
    ChessBoardProviderParams params,
    ChessMovePointer pointer,
    String moveText,
    bool isNullMove,
    bool isMainlineMove,
  ) async {
    final hostContext = context;
    final notifier = ref.read(chessBoardScreenProviderNew(params).notifier);
    final pointerId = NotationPointer.encode(pointer);
    final currentComment = widget.state.variationComments[pointerId] ?? '';
    final timeSpentLabel = _buildTimeSpentLabel(pointer, isMainlineMove);

    final commentConfig = _VariationCommentSheetConfig(
      initialValue: currentComment,
      onSubmit: (ctx, value) async {
        if (!mounted) return;
        final trimmed = value.trim();
        final normalizedInitial = currentComment.trim();
        if (trimmed == normalizedInitial) {
          _showInfoSnack(hostContext, 'No changes');
          return;
        }
        final limited = trimmed.length > _variationCommentMaxChars
            ? trimmed.substring(0, _variationCommentMaxChars)
            : trimmed;
        notifier.updateVariationComment(
          variationId: pointerId,
          comment: limited,
        );
        if (limited.isEmpty) {
          _showInfoSnack(hostContext, 'Comment removed');
        } else {
          _showInfoSnack(hostContext, 'Comment added');
        }
      },
    );

    // "Add position" pins the position after this move, with the line that
    // reaches it, as the same shortcut the explorer's own menu makes.
    final analysisGame = widget.state.analysisState.game;
    final positionDraft = isNullMove || analysisGame == null
        ? null
        : boardNotationPositionDraft(
            game: ref.read(chessGameNavigatorProvider(analysisGame)).game,
            pointer: pointer,
          );
    final positionInSpace =
        positionDraft != null &&
        ref.read(spaceShortcutExistsProvider(positionDraft.key));

    final actions = <_NotationActionItem>[
      if (!isMainlineMove)
        _NotationActionItem(
          icon: Icons.upgrade_rounded,
          label: 'Promote',
          color: context.colors.accentText,
          onSelected: (_) async {
            await notifier.promoteBranchToMainVariant(List<Number>.of(pointer));
          },
        ),
      _NotationActionItem(
        icon: Icons.add_comment_outlined,
        label: 'Comment',
        color: context.colors.textPrimary,
        triggersCommentEditor: true,
        onSelected: (_) async {},
      ),
      _NotationActionItem(
        icon: Icons.label_important_outline_rounded,
        label: 'Annotate (!? ± ∞ =)',
        color: context.isLightTheme
            ? context.colors.success
            : const Color(0xFF22AC38),
        onSelected: (_) async {
          if (!mounted) return;
          await _showNagPicker(
            params: params,
            pointer: List<Number>.of(pointer),
            pointerId: pointerId,
            moveText: isNullMove ? 'Null move' : moveText,
          );
        },
      ),
      if (positionDraft != null && positionInSpace)
        _NotationActionItem(
          icon: positionInSpace
              ? Icons.dashboard_customize
              : Icons.dashboard_customize_outlined,
          label: positionInSpace
              ? 'Remove position from My Space'
              : 'Add position to My Space',
          color: context.colors.textPrimary,
          onSelected: (sheetHost) async {
            if (!sheetHost.mounted) return;
            await toggleSpaceShortcut(
              context: sheetHost,
              ref: ref,
              draft: positionDraft,
            );
          },
        ),
      _NotationActionItem(
        icon: Icons.delete_outline,
        label: 'Delete',
        color: context.colors.danger,
        onSelected: (_) async {
          await notifier.deleteContinuationFromPointer(
            List<Number>.of(pointer),
          );
        },
      ),
      // if (canModifyVariant)
      //   _NotationActionItem(
      //     icon: Icons.trending_up_rounded,
      //     label: 'Promote variant',
      //     color: kPrimaryColor,
      //     onSelected: (_) async {
      //       await notifier.promoteVariationAtPointer(
      //         List<Number>.of(variantHeadPointer),
      //       );
      //     },
      //   ),
    ];

    final hasExpandedOptions = actions.length > 3;
    final initialSheetFraction = hasExpandedOptions
        ? _variantActionSheetInitialFraction
        : _mainlineActionSheetInitialFraction;

    await _showNotationActionSheet(
      context: hostContext,
      title: isNullMove ? 'Null move' : moveText,
      actions: actions,
      commentConfig: commentConfig,
      timeSpentLabel: timeSpentLabel,
      initialSheetFraction: initialSheetFraction,
      peekPixels: boardSheetAnchorPixels.value,
    );
  }

  /// Open the NAG picker for a single move. Lets the user toggle quality,
  /// evaluation, and observation glyphs on/off — at most one per category.
  Future<void> _showNagPicker({
    required ChessBoardProviderParams params,
    required ChessMovePointer pointer,
    required String pointerId,
    required String moveText,
  }) async {
    HapticFeedback.selectionClick();
    ref
        .read(chessBoardScreenProviderNew(params).notifier)
        .goToMovePointer(List<Number>.of(pointer));
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    await showGlassModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      // The board stays lit behind the marks: the panel is the only thing
      // that should draw attention, not a scrim over the position.
      barrierColor: Colors.transparent,
      enableDrag: false,
      builder: (sheetContext) => _NagPickerSheet(
        moveText: moveText,
        params: params,
        pointerId: pointerId,
      ),
    );
  }

  Future<void> _showVariationActions(NotationDisplayToken token) async {
    final variation = token.variation;
    final headPointer = _variantHeadPointerForToken(token);
    if (variation == null || headPointer == null) {
      return;
    }
    final hostContext = context;
    final params = ChessBoardProviderParams(
      game: widget.game,
      index: widget.index,
    );
    final notifier = ref.read(chessBoardScreenProviderNew(params).notifier);
    final commentConfig = _buildVariationCommentConfig(
      variation: variation,
      notifier: notifier,
      hostContext: hostContext,
    );
    final actions = <_NotationActionItem>[
      _NotationActionItem(
        icon: Icons.upgrade_rounded,
        label: 'Promote',
        color: context.colors.accentText,
        onSelected: (_) async {
          await notifier.promoteBranchToMainVariant(
            List<Number>.of(headPointer),
          );
        },
      ),
      _NotationActionItem(
        icon: Icons.add_comment_outlined,
        label: 'Comment',
        color: context.colors.textPrimary,
        onSelected: (_) async {},
        triggersCommentEditor: true,
      ),
      _NotationActionItem(
        icon: Icons.delete_forever,
        label: 'Delete',
        color: context.colors.danger,
        onSelected: (_) async {
          final snapshot = notifier.navigatorStateSnapshot();
          await notifier.deleteVariationAtPointer(List<Number>.of(headPointer));
          if (!context.mounted) return;
          final currentContext = context;
          if (snapshot != null) {
            _showUndoSnackBar(
              currentContext,
              params,
              snapshot,
              'Variation removed',
            );
          } else {
            _showInfoSnack(currentContext, 'Variation removed');
          }
        },
      ),
    ];

    final hasExpandedOptions = actions.length > 3;
    final initialSheetFraction = hasExpandedOptions
        ? _variantActionSheetInitialFraction
        : _mainlineActionSheetInitialFraction;

    await _showNotationActionSheet(
      context: hostContext,
      title: 'Variation',
      subtitle: 'Variation options',
      actions: actions,
      commentConfig: commentConfig,
      initialSheetFraction: initialSheetFraction,
      peekPixels: boardSheetAnchorPixels.value,
    );
  }

  _VariationCommentSheetConfig _buildVariationCommentConfig({
    required NotationVariationNode variation,
    required ChessBoardScreenNotifierNew notifier,
    required BuildContext hostContext,
  }) {
    final initialComment = widget.state.variationComments[variation.id] ?? '';
    return _VariationCommentSheetConfig(
      initialValue: initialComment,
      onSubmit: (ctx, value) async {
        if (!mounted) return;
        final trimmed = value.trim();
        final normalizedInitial = initialComment.trim();
        if (trimmed == normalizedInitial) {
          _showInfoSnack(hostContext, 'No changes');
          return;
        }
        final limited = trimmed.length > _variationCommentMaxChars
            ? trimmed.substring(0, _variationCommentMaxChars)
            : trimmed;
        notifier.updateVariationComment(
          variationId: variation.id,
          comment: limited,
        );
        if (limited.isEmpty) {
          _showInfoSnack(hostContext, 'Comment removed');
        } else {
          _showInfoSnack(hostContext, 'Comment added');
        }
      },
    );
  }

  Widget _buildMovesLoadingSkeleton() {
    return Container(
      alignment: Alignment.centerLeft,
      padding: EdgeInsets.all(20.sp),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SkeletonContainer(height: 16.h, width: 80.w, borderRadius: 4.sp),
            SizedBox(height: 12.h),
            ...List.generate(6, (rowIndex) {
              return Padding(
                padding: EdgeInsets.only(bottom: 8.h),
                child: Wrap(
                  spacing: 8.sp,
                  children: [
                    _SkeletonContainer(
                      height: 14.h,
                      width: (60 + (rowIndex % 3) * 20).w,
                      borderRadius: 3.sp,
                    ),
                    _SkeletonContainer(
                      height: 14.h,
                      width: (45 + (rowIndex % 4) * 15).w,
                      borderRadius: 3.sp,
                    ),
                  ],
                ),
              );
            }),
            SizedBox(height: 8.h),
            Wrap(
              spacing: 6.sp,
              runSpacing: 6.sp,
              children: List.generate(8, (index) {
                return _SkeletonContainer(
                  height: 14.h,
                  width: (35 + (index % 5) * 20).w,
                  borderRadius: 3.sp,
                );
              }),
            ),
          ],
        ),
      ),
    );
  }

  void _showUndoSnackBar(
    BuildContext context,
    ChessBoardProviderParams params,
    ChessGameNavigatorState snapshot,
    String message,
  ) {
    showAppSnack(
      context,
      message,
      tone: AppSnackTone.danger,
      actionLabel: 'Undo',
      onAction: () {
        ref
            .read(chessBoardScreenProviderNew(params).notifier)
            .restoreNavigatorState(snapshot);
      },
    );
  }

  void _showInfoSnack(BuildContext context, String message) {
    showAppSnack(context, message);
  }
}

class _DirectCommentSheet extends ConsumerWidget {
  final _VariationCommentSheetConfig config;
  final BuildContext hostContext;

  /// Distance from the bottom of the window to the board's lower player row.
  /// The editor sizes to it, so its top edge always lands under that row and
  /// the board and both names stay in view.
  final double? peekPixels;

  const _DirectCommentSheet({
    required this.config,
    required this.hostContext,
    this.peekPixels,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final peek = peekPixels;
    final anchored = peek != null && peek > 0;
    final offset = anchored
        ? CommentEditorSheetOffset(SheetOffset.absolute(peek))
        : const CommentEditorSheetOffset(
            SheetOffset.proportionalToViewport(0.56),
          );
    final navigator = Navigator(
      onGenerateInitialRoutes: (_, __) => [
        SpringPagedSheetRoute(
          scrollConfiguration: const SheetScrollConfiguration(),
          dragConfiguration: ChessSheetConfigs.commentEditor,
          initialOffset: offset,
          snapGrid: anchored
              ? SheetSnapGrid.single(snap: offset)
              : ChessSheetConfigs.commentEditorSnaps(minFlingSpeed: 650.0),
          builder: (context) =>
              _NotationCommentPage(config: config, hostContext: hostContext),
        ),
      ],
    );

    return SheetKeyboardDismissible(
      dismissBehavior: const DragDownSheetKeyboardDismissBehavior(
        isContentScrollAware: true,
      ),
      child: PagedSheet(
        decoration: ChessSheetDecoration.dark(
          context,
          alpha: 0.97,
          // A panel under the board, not a sheet to pull: no lit lip.
          lip: false,
          borderRadius: 28.sp,
        ),
        shrinkChildToAvoidDynamicOverlap: true,
        navigator: navigator,
      ),
    );
  }
}

const int _variationCommentPreviewChars = 80;
const int _variationCommentMaxChars = 1000;

class _PrincipalVariationList extends ConsumerStatefulWidget {
  final int index;
  final ChessBoardStateNew state;
  final GamesTourModel game;
  final bool both;
  final bool showPrimaryLines;
  final bool showBothLines;

  const _PrincipalVariationList({
    super.key,
    required this.index,
    required this.state,
    required this.game,
    required this.both,
    required this.showPrimaryLines,
    required this.showBothLines,
  });

  @override
  ConsumerState<_PrincipalVariationList> createState() =>
      _PrincipalVariationListState();
}

class _PrincipalVariationListState
    extends ConsumerState<_PrincipalVariationList> {
  // Read from tap handlers: must not subscribe the engine lines to video.
  bool get _videoDisablesPreview {
    final video = EventVideoLayoutScope.read(context);
    return video != null &&
        video.showVideo &&
        video.isActive(widget.game.gameId);
  }

  late PageController _pageController;
  int _currentPage = 0;
  int? _lastUserSelectedIndex;
  int? _pendingPageJump;
  bool _pendingPageJumpAnimated = false;
  int? _pendingVariantSelectionIndex;
  List<AnalysisLine> _lastNonEmptyLines = const [];
  String? _lastPositionKey;

  // Stable key attached to the highlighted (cursor) move of the previewed line
  // in list layout, so the row can horizontally auto-scroll to follow it.
  final GlobalKey _listCursorKey = GlobalKey();

  // Preview card notation scroll support
  final ScrollController _previewScrollController = ScrollController();
  final Map<int, GlobalKey> _previewMoveKeys = {};
  int? _lastScrolledPreviewIndex;
  int? _pressedVariantIndex;

  void _setCardPressed(int? index) {
    if (_pressedVariantIndex == index) return;
    setState(() {
      _pressedVariantIndex = index;
    });
  }

  @override
  void initState() {
    super.initState();
    final lines = widget.state.principalVariations.toList(growable: false);
    final initialIndex = widget.state.selectedVariantIndex ?? 0;
    // Ensure initial page is within bounds
    if (lines.isEmpty) {
      _currentPage = 0;
    } else if (initialIndex < 0) {
      _currentPage = 0;
    } else if (initialIndex >= lines.length) {
      _currentPage = lines.length - 1;
    } else {
      _currentPage = initialIndex;
    }
    _lastNonEmptyLines = lines;
    _lastUserSelectedIndex = lines.isEmpty ? null : _currentPage;
    _pageController = PageController(initialPage: _currentPage);
    _lastPositionKey = _derivePositionKey(widget.state);
  }

  @override
  void didUpdateWidget(_PrincipalVariationList oldWidget) {
    super.didUpdateWidget(oldWidget);

    // When entering preview mode with locked PV, jump to page 0
    final wasPreviewActive = oldWidget.state.isPvPreviewActive;
    final isPreviewActive = widget.state.isPvPreviewActive;
    final hasLockedPv = widget.state.lockedPvLine != null;

    if (!wasPreviewActive && isPreviewActive && hasLockedPv) {
      _currentPage = 0;
      _lastUserSelectedIndex = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pageController.hasClients) {
          _pageController.jumpToPage(0);
        }
      });
    }

    // Auto-scroll preview card notation when navigation index changes
    final oldNavIndex = oldWidget.state.lockedPvNavigationIndex;
    final newNavIndex = widget.state.lockedPvNavigationIndex;
    if (isPreviewActive &&
        hasLockedPv &&
        newNavIndex != null &&
        newNavIndex != oldNavIndex &&
        newNavIndex != _lastScrolledPreviewIndex) {
      _lastScrolledPreviewIndex = newNavIndex;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scrollToPreviewMove(newNavIndex);
      });
    }

    if (isPreviewActive && hasLockedPv) {
      if (_currentPage != 0) {
        _currentPage = 0;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _pageController.hasClients) {
            _pageController.jumpToPage(0);
          }
        });
      }
      _lastPositionKey = _derivePositionKey(widget.state);
      return;
    }

    final lines = widget.state.principalVariations.toList(growable: false);
    final pageCount = lines.length;
    final positionKey = _derivePositionKey(widget.state);
    final positionChanged = positionKey != _lastPositionKey;
    _lastPositionKey = positionKey;

    // Update cached lines: clear on position change, update when new lines available
    if (positionChanged) {
      // Clear cached lines when position changes to avoid showing PV lines from wrong position
      _lastNonEmptyLines = const [];
    }
    if (lines.isNotEmpty) {
      _lastNonEmptyLines = lines;
    }

    // Preserve user selection reference when PV list temporarily empties
    if (pageCount == 0) {
      _lastUserSelectedIndex ??=
          oldWidget.state.selectedVariantIndex ?? _currentPage;
      return;
    }

    final int maxIndex = pageCount - 1;

    if (_currentPage > maxIndex) {
      _currentPage = pageCount - 1;
    }

    final oldSelectedIndex = oldWidget.state.selectedVariantIndex;
    final newSelectedIndex = widget.state.selectedVariantIndex;
    final selectedIndexChanged = oldSelectedIndex != newSelectedIndex;
    final userSelected = _lastUserSelectedIndex;
    final ignoreSelectedChangeAfterPosition =
        positionChanged && userSelected != null;

    int targetIndex;

    // CRITICAL FIX: Only jump pages when position changes or user explicitly selects a variant
    // During silent updates (depth increases), preserve the user's current scroll position
    if (positionChanged) {
      // Position changed - keep the user's last viewed variant when possible
      final desiredIndex =
          _lastUserSelectedIndex ?? newSelectedIndex ?? _currentPage;
      targetIndex = desiredIndex.clamp(0, maxIndex);
      _lastUserSelectedIndex ??= desiredIndex;
    } else if (selectedIndexChanged &&
        newSelectedIndex != null &&
        newSelectedIndex <= maxIndex) {
      // If position just changed, prefer the user's last selection to avoid flicker
      if (ignoreSelectedChangeAfterPosition) {
        targetIndex = userSelected;
      } else {
        // User explicitly selected a variant (selectedVariantIndex changed) - honor that selection
        targetIndex = newSelectedIndex;
        _lastUserSelectedIndex = newSelectedIndex;
      }
    } else if (userSelected != null && userSelected <= maxIndex) {
      // Silent update (e.g., depth increase) - preserve user's current position
      targetIndex = userSelected;
    } else if (_currentPage > maxIndex) {
      // Current page out of bounds - clamp to max
      targetIndex = maxIndex;
    } else {
      // Preserve current page during silent updates
      targetIndex = _currentPage;
    }

    if (targetIndex != _currentPage) {
      // Only animate when user explicitly selects a variant
      final animate =
          !positionChanged &&
          selectedIndexChanged &&
          newSelectedIndex != null &&
          newSelectedIndex == targetIndex;
      _currentPage = targetIndex;
      _jumpToPage(targetIndex, animate: animate);
    }

    // Only schedule variant selection if:
    // 1. Not in preview mode (preview mode handles its own variant selection in onPageChanged)
    // 2. The provider's selectedVariantIndex doesn't match our target
    // 3. We have a valid user selection to apply
    final isInPreview = widget.state.isPvPreviewActive;
    if (!isInPreview &&
        (newSelectedIndex == null || newSelectedIndex != targetIndex) &&
        _lastUserSelectedIndex != null &&
        _lastUserSelectedIndex! <= maxIndex) {
      _scheduleVariantSelection(_lastUserSelectedIndex!);
    }
  }

  void _scrollToPreviewMove(int moveIndex) {
    if (!_previewScrollController.hasClients) return;
    if (!mounted) return;

    final key = _previewMoveKeys[moveIndex];
    final context = key?.currentContext;
    if (context == null) {
      // Context not ready yet, try again
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _scrollToPreviewMove(moveIndex);
      });
      return;
    }

    final targetContext = context;
    Future.microtask(() {
      if (!mounted || !targetContext.mounted) return;
      scrollNotationToMove(_previewScrollController, targetContext);
    });
  }

  @override
  void dispose() {
    _pageController.dispose();
    _previewScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final engineSettings = ref.watch(boardEngineSettingsProvider).valueOrNull;
    final tobySelected = !widget.both && ref.watch(boardUsesTobyProvider);
    final realTobyLines = tobySelected && _hasTobyStrip(widget.state);
    final stockfishFallback = !widget.state.isEvaluating &&
        widget.state.principalVariationsBaseFen == widget.state.analysisState.position.fen &&
        widget.state.principalVariations.any((line) => line.evalLabel == null);
    final useTobyTable = realTobyLines || (!stockfishFallback &&
        widget.game.source == GameSource.supabase && _showPhoneTobyStrip(widget.state, tobySelected));
    if (!widget.showPrimaryLines) {
      return widget.showBothLines
          ? _buildStackedToby(context, ref, engineSettings)
          : const SizedBox.shrink();
    }
    final body = _buildEngineLines(
      context,
      engineSettings: engineSettings,
      useTobyTable: useTobyTable,
      realTobyLines: realTobyLines,
      hideTobyLines: !tobySelected,
    );
    if (!widget.showBothLines) return body;
    Widget toby() => Consumer(
      builder: (context, ref, _) =>
          _buildStackedToby(context, ref, engineSettings),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        // Wide surfaces (tablets, an unfolded phone) read Both the way the
        // desktop app and chessever.com do: Toby Predicts on the left,
        // Stockfish on the right, halves split by a quiet rule.
        if (constraints.maxWidth >= _bothSideBySideMinWidth) {
          return _BothEnginesSplit(toby: toby(), stockfish: body);
        }
        return _stackedBoth(body, toby());
      },
    );
  }

  Widget _stackedBoth(Widget body, Widget toby) {
    return Column(
      key: const ValueKey('board-engine-stack'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          key: const ValueKey('board-stacked-stockfish-lines'),
          container: true, label: 'Stockfish lines', child: body,
        ),
        SizedBox(height: 4.h),
        Semantics(
          container: true, label: 'Toby lines',
          child: toby,
        ),
      ],
    );
  }

  Widget _buildStackedToby(BuildContext context, WidgetRef ref, EngineSettings? settings) {
    final state = widget.state;
    final position = state.analysisState.position;
    final count = settings?.tobyLineCount ?? 3;
    final params = ChessBoardProviderParams(game: widget.game, index: widget.index);
    final notifier = ref.read(chessBoardScreenProviderNew(params).notifier);
    final query = _stackedTobyQuery(ref, state, params);
    final request = query?.request;
    final result = query == null ? null : ref.watch(tobyReadingProvider(query));
    final reading = result?.reading;
    final candidates = reading == null ? const <TobyPredictionToken>[] :
        tobyPredictionTokens(reading, position.fen, count: count);
    final grades = reading == null || request == null || !reading.isFinal
        ? const <String, Never>{}
        : gradeTobyMoves(reading: reading, request: request, position: position,
            visibleUcis: candidates.map((token) => token.uci));
    Move? legalMove(TobyPredictionToken token) {
      final current = ref.read(chessBoardScreenProviderNew(params)).valueOrNull;
      if (current == null || current.isPvPreviewActive || current.isThreatsMode ||
          current.analysisState.position.fen != position.fen ||
          !ref.read(tobyReaderHasPremiumProvider) || widget.game.source != GameSource.supabase ||
          !(ref.read(boardEngineSettingsProvider).valueOrNull?.wantsBothEngines ?? false)) {
        return null;
      }
      final move = position.parseSan(token.san) ?? Move.parse(token.uci);
      return move != null && position.isLegal(move) ? move : null;
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(12.sp, 0, 12.sp, 4.h),
      child: TobyPredictsLine(
        key: const ValueKey('board-stacked-toby-lines'),
        compactEngineStrip: true,
        engineRowCount: count,
        tokens: [for (final token in candidates) token.withQuality(grades[token.uci])],
        waiting: result?.status == TobyStatus.thinking || result?.status == TobyStatus.network,
        note: candidates.isNotEmpty ? null : position.isGameOver ? 'Game over' : '—',
        playOnMoveTap: true,
        onMoveTap: (token) {
          final move = legalMove(token);
          if (move != null) notifier.onAnalysisMove(move);
        },
        onMoveLongPress: (token) {
          final move = legalMove(token);
          if (move == null) return;
          _showPvMoveActionSheet(context, token.san,
            AnalysisLine(moves: [move], sanMoves: [token.san], evaluation: 0), 0, notifier);
        },
      ),
    );
  }

  Widget _buildEngineLines(
    BuildContext context, {
    required EngineSettings? engineSettings,
    required bool useTobyTable,
    required bool realTobyLines,
    required bool hideTobyLines,
  }) {
    final params = ChessBoardProviderParams(
      game: widget.game,
      index: widget.index,
    );
    final notifier = ref.read(chessBoardScreenProviderNew(params).notifier);
    final position = widget.state.isAnalysisMode
        ? widget.state.analysisState.position
        : widget.state.position;
    final baseMoveNumber = position?.fullmoves ?? 1;
    final isWhiteToMove = (position?.turn ?? Side.white) == Side.white;

    // Get user's PV count setting (caps at 5)
    final multiPV = engineSettings?.multiPvForLichess() ?? 3;
    final linesView = engineSettings?.engineLinesView ?? EngineLinesView.list;
    final compactList = widget.game.source == GameSource.supabase;
    final pieceAssets = ref.watch(
      boardSettingsProviderNew.select(
        (s) =>
            s.valueOrNull?.pieceAssets ?? const BoardSettingsNew().pieceAssets,
      ),
    );

    if (useTobyTable) {
      final tobyCount = engineSettings?.tobyLineCount ?? 3;
      final lines = realTobyLines
          ? widget.state.principalVariations.take(tobyCount).toList()
          : const <AnalysisLine>[];
      return Padding(
        padding: EdgeInsets.fromLTRB(12.sp, 0, 12.sp, 4.h),
        child: TobyPredictsLine(
          compactEngineStrip: true,
          engineRowCount: tobyCount,
          waiting: widget.state.isEvaluating,
          note: lines.isNotEmpty
              ? null
              : (position?.isGameOver ?? false)
              ? 'Game over'
              : '—',
          tokens: [
            if (position != null)
              for (final (index, line) in lines.indexed)
                TobyPredictionToken(
                  rank: index,
                  uci: line.moves.first.uci,
                  chance: line.evalLabel!,
                  san: line.sanMoves.first,
                  move: tobyNumberedMove(position.fen, line.sanMoves.first),
                  hue: tobyCandidateHue(index),
                  sideToMove: position.turn,
                  wdl: line.tobyWdl,
                  quality: line.tobyQuality,
                ),
          ],
          playOnMoveTap: true,
          onMoveTap: (token) {
            HapticFeedback.lightImpact();
            notifier.clearPvPreview();
            notifier.playPrincipalVariationMove(lines[token.rank]);
          },
          onMoveLongPress: (token) {
            HapticFeedback.mediumImpact();
            _showPvMoveActionSheet(
              context,
              token.san,
              lines[token.rank],
              0,
              notifier,
            );
          },
        ),
      );
    }

    // Get figurine notation setting and piece assets for PV card rendering
    final useFigurine = ref.watch(
      boardSettingsProviderNew.select(
        (s) =>
            s.valueOrNull?.useFigurine ?? const BoardSettingsNew().useFigurine,
      ),
    );
    // Check if position is terminal (game over)
    final isGameOver = position?.isGameOver ?? false;

    const double basePvHeight = 78;
    final double pvCardHeight = math.max(64.0, basePvHeight.h);

    // Keep cached Toby percentages out of the Stockfish strip on a switch.
    List<AnalysisLine> activeEngineLines(List<AnalysisLine> lines) =>
        (hideTobyLines ? lines.where((line) => line.evalLabel == null) : lines)
            .take(multiPV)
            .toList(growable: false);
    final clampedLines = activeEngineLines(widget.state.principalVariations);
    final hasActivePvs = clampedLines.isNotEmpty;
    final cachedLines = activeEngineLines(_lastNonEmptyLines);
    final fallbackLines = !hasActivePvs ? cachedLines : const <AnalysisLine>[];
    final displayLines = hasActivePvs ? clampedLines : fallbackLines;
    // Determine loading state for PV cards
    final showEndOfGame = isGameOver && widget.state.isAnalysisMode;
    final showSkeleton =
        !showEndOfGame &&
        !hasActivePvs &&
        cachedLines.isEmpty &&
        widget.state.isEvaluating;
    final showEmptyState =
        !showEndOfGame &&
        displayLines.isEmpty &&
        !widget.state.isEvaluating &&
        cachedLines.isEmpty;
    // Add 1 to pageCount when in preview mode for the static PV card
    final hasLockedPv =
        widget.state.isPvPreviewActive && widget.state.lockedPvLine != null;
    final basePageCount = (showSkeleton || showEmptyState)
        ? 1
        : displayLines.length;
    // During preview mode, only show the static preview card (pageCount = 1)
    final pageCount = hasLockedPv ? 1 : basePageCount;

    List<InlineSpan> buildPreviewCardSpans(
      List<_PvToken> tokens,
      Color variantColor,
    ) {
      final spans = <InlineSpan>[];
      final baseStyle = AppTypography.textXsMedium.copyWith(
        color: context.colors.textPrimary.withValues(alpha: 0.95),
        fontWeight: FontWeight.w600,
      );

      final currentNavIndex = widget.state.lockedPvNavigationIndex ?? -1;

      // Clear old keys before rebuilding
      _previewMoveKeys.clear();

      for (final token in tokens) {
        final isMove = token.moveIndex != null;
        final isSelectedMove = isMove && token.moveIndex == currentNavIndex;

        if (!isMove) {
          spans.add(TextSpan(text: '${token.text} ', style: baseStyle));
          continue;
        }

        // Highlight the WHOLE move token when selected (piece + square).
        final moveStyle = isSelectedMove
            ? baseStyle.copyWith(color: context.colors.textPrimary)
            : baseStyle;

        // Create GlobalKey for this move to enable scrolling
        final key = GlobalKey();
        _previewMoveKeys[token.moveIndex!] = key;

        // Build move content - either with figurine pieces or plain text
        Widget inner;
        if (useFigurine) {
          final figurineSpans = buildFigurineSpans(
            text: token.text,
            pieceAssets: pieceAssets,
            style: moveStyle,
            pieceSize: 12.sp,
          );
          inner = Text.rich(TextSpan(children: figurineSpans));
        } else {
          inner = Text(token.text, style: moveStyle);
        }

        final Widget moveContent = isSelectedMove
            ? Container(
                padding: EdgeInsets.symmetric(horizontal: 3.sp, vertical: 1.sp),
                decoration: BoxDecoration(
                  color: variantColor.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(3.sp),
                ),
                child: inner,
              )
            : inner;

        // Wrap move text in a widget with key for scroll targeting
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: EdgeInsets.only(right: 4.sp),
              child: GestureDetector(
                key: key,
                onTap: () {
                  HapticFeedback.lightImpact();
                  // Navigate to this position in the preview card
                  notifier.navigateToPreviewCardIndex(token.moveIndex!);
                },
                child: moveContent,
              ),
            ),
          ),
        );
      }
      return spans;
    }

    Widget buildStaticPvCard() {
      final lockedLine = widget.state.lockedPvLine;
      final mergedPositions = widget.state.lockedPvMergedPositions;
      final baseMoveCount = widget.state.lockedPvBaseMoveCount ?? 0;
      final previewVariantIndex = widget.state.pvPreviewVariantIndex ?? 0;

      if (lockedLine == null ||
          mergedPositions == null ||
          mergedPositions.isEmpty) {
        return const SizedBox.shrink();
      }

      // Format only the PV moves for display using the position where the
      // preview started (moves before the PV are hidden from the notation).
      final pvStartIndex = baseMoveCount
          .clamp(0, mergedPositions.length - 1)
          .toInt();
      final startingPosition = mergedPositions[pvStartIndex];
      final startMoveNumber = startingPosition.fullmoves;
      final isWhiteToMove = startingPosition.turn == Side.white;
      final sanMoves = _formatPv(
        lockedLine.sanMoves,
        startMoveNumber,
        isWhiteToMove,
        isThreatsMode: widget.state.isThreatsMode,
      );
      final evalText = _formatEvalLabel(lockedLine);

      // Use the same color as the originating PV card
      final variantColor = notifier.getVariantColor(previewVariantIndex, true);
      final opacityScale = 0.7;
      final borderColor = variantColor.withValues(alpha: opacityScale);
      final backgroundColor = variantColor.withValues(alpha: 0.15);
      final badgeBackgroundColor = variantColor.withValues(alpha: 0.3);
      final badgeBorderColor = variantColor.withValues(alpha: 0.6);
      final pvTokens = _buildPvTokens(sanMoves);

      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPress: () {
          HapticFeedback.heavyImpact();
          notifier.applyPreviewHistoryAndInsertMove(lockedLine);
        },
        child: Container(
          width: double.infinity,
          margin: EdgeInsets.symmetric(horizontal: 2.sp),
          decoration: BoxDecoration(
            border: Border.all(color: borderColor, width: 1.5),
            borderRadius: BorderRadius.circular(6.sp),
            color: backgroundColor,
          ),
          clipBehavior: Clip.hardEdge,
          child: Stack(
            children: [
              // Subtle left accent border for preview indication
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                child: Container(
                  width: 3.sp,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        variantColor.withValues(alpha: 0.9),
                        variantColor.withValues(alpha: 0.6),
                      ],
                    ),
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(6.sp),
                      bottomLeft: Radius.circular(6.sp),
                    ),
                  ),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Evaluation badge - non-interactive for static card
                        Padding(
                          padding: EdgeInsets.fromLTRB(12.sp, 10.sp, 0, 10.sp),
                          child: Container(
                            margin: EdgeInsets.only(right: 10.sp),
                            padding: EdgeInsets.symmetric(
                              horizontal: 8.sp,
                              vertical: 4.sp,
                            ),
                            decoration: BoxDecoration(
                              color: badgeBackgroundColor,
                              borderRadius: BorderRadius.circular(4.sp),
                              border: Border.all(
                                color: badgeBorderColor,
                                width: 1.0,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              evalText,
                              style: AppTypography.textXsMedium.copyWith(
                                color: context.colors.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        // Notation text - shows merged PGN + PV moves
                        Expanded(
                          child: ClipRect(
                            child: SingleChildScrollView(
                              controller: _previewScrollController,
                              primary: false,
                              physics: const BouncingScrollPhysics(
                                parent: AlwaysScrollableScrollPhysics(),
                              ),
                              padding: EdgeInsets.fromLTRB(
                                0,
                                10.sp,
                                12.sp,
                                10.sp,
                              ),
                              child: RichText(
                                text: TextSpan(
                                  style: AppTypography.textXsMedium.copyWith(
                                    color: context.colors.textPrimary
                                        .withValues(alpha: 0.95),
                                    fontWeight: FontWeight.w600,
                                  ),
                                  children: buildPreviewCardSpans(
                                    pvTokens,
                                    variantColor,
                                  ),
                                ),
                                softWrap: true,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    Widget buildVariantCard({
      required AnalysisLine line,
      required int variantIndex,
      required bool isSelected,
      required bool hasLockedPreview,
    }) {
      final sanMoves = _formatPv(
        line.sanMoves,
        baseMoveNumber,
        isWhiteToMove,
        isThreatsMode: widget.state.isThreatsMode,
      );
      final evalText = _formatEvalLabel(line);
      final activeVariantColor = notifier.getVariantColor(variantIndex, true);
      final opacityScale = 0.7;
      final borderColor = activeVariantColor.withValues(alpha: opacityScale);
      final backgroundColor = activeVariantColor.withValues(alpha: 0.15);
      final pvTokens = _buildPvTokens(sanMoves);

      // Check if any move in this variant is selected for preview
      final isPreviewingThisVariant =
          widget.state.isPvPreviewActive &&
          widget.state.pvPreviewVariantIndex == variantIndex;

      final isPressed = _pressedVariantIndex == variantIndex;

      return GestureDetector(
        onTapDown: (_) => _setCardPressed(variantIndex),
        onTapUp: (_) => _setCardPressed(null),
        onTapCancel: () => _setCardPressed(null),
        onLongPressStart: (_) => _setCardPressed(variantIndex),
        onLongPressEnd: (_) => _setCardPressed(null),
        onTap: () {
          HapticFeedback.lightImpact();
          notifier.clearPvPreview();
          notifier.playPrincipalVariationMove(line);
        },
        onLongPress: () {
          HapticFeedback.mediumImpact();
          _PvToken? focusToken;
          for (final token in pvTokens.reversed) {
            if (token.moveIndex != null) {
              focusToken = token;
              break;
            }
          }
          if (focusToken == null || focusToken.moveIndex == null) {
            return;
          }
          _showPvMoveActionSheet(
            context,
            focusToken.text,
            line,
            focusToken.moveIndex!,
            notifier,
          );
        },
        child: AnimatedScale(
          scale: isPressed ? 0.97 : 1.0,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
          child: Container(
            width: double.infinity,
            margin: EdgeInsets.symmetric(horizontal: 2.sp),
            decoration: BoxDecoration(
              border: Border.all(
                color: borderColor,
                width: isSelected ? 2.0 : 1.5,
              ),
              borderRadius: BorderRadius.circular(6.sp),
              color: backgroundColor,
            ),
            clipBehavior: Clip.hardEdge,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Compact evaluation badge on the left
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        setState(() {
                          _lastUserSelectedIndex = hasLockedPreview
                              ? variantIndex + 1
                              : variantIndex;
                        });
                        if (widget.state.isPvPreviewActive &&
                            widget.state.lockedPvLine != null) {
                          if (_videoDisablesPreview) return;
                          notifier.previewPrincipalVariationMoveAt(
                            line,
                            variantIndex,
                            0,
                          );
                        } else {
                          notifier.clearPvPreview();
                          notifier.playPrincipalVariationMove(line);
                        }
                      },
                      child: Container(
                        width: 48.sp,
                        decoration: BoxDecoration(
                          color: activeVariantColor.withValues(alpha: 0.25),
                          border: Border(
                            right: BorderSide(
                              color: activeVariantColor.withValues(alpha: 0.4),
                              width: 1,
                            ),
                          ),
                        ),
                        child: Center(
                          child: CappedTextScale(
                            child: Text(
                              evalText,
                              style: AppTypography.textSmBold.copyWith(
                                color: context.colors.textPrimary,
                                fontSize: 12.sp,
                                letterSpacing: -0.3,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    // Notation text - vertically scrollable middle section
                    Expanded(
                      child: SingleChildScrollView(
                        primary: false,
                        scrollDirection: Axis.vertical,
                        physics: const BouncingScrollPhysics(
                          parent: AlwaysScrollableScrollPhysics(),
                        ),
                        padding: EdgeInsets.symmetric(
                          horizontal: 10.sp,
                          vertical: 10.sp,
                        ),
                        child: RichText(
                          text: TextSpan(
                            style: AppTypography.textXsMedium.copyWith(
                              color: context.colors.textPrimary.withValues(
                                alpha: 0.95,
                              ),
                              fontWeight: FontWeight.w600,
                            ),
                            children: _buildPvSpans(
                              tokens: pvTokens,
                              notifier: notifier,
                              line: line,
                              variantIndex: variantIndex,
                              variantColor: activeVariantColor,
                              previewMoveIndex: isPreviewingThisVariant
                                  ? widget.state.pvPreviewMoveIndex
                                  : null,
                              useFigurine: useFigurine,
                              pieceAssets: pieceAssets,
                            ),
                          ),
                          softWrap: true,
                        ),
                      ),
                    ),
                    // '+' button on the right - inserts next best move
                    Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () {
                          HapticFeedback.lightImpact();
                          setState(() {
                            _lastUserSelectedIndex = hasLockedPreview
                                ? variantIndex + 1
                                : variantIndex;
                          });
                          notifier.clearPvPreview();
                          notifier.playPrincipalVariationMove(line);
                        },
                        splashColor: activeVariantColor.withValues(alpha: 0.3),
                        highlightColor: activeVariantColor.withValues(
                          alpha: 0.2,
                        ),
                        child: Container(
                          width: 40.sp,
                          decoration: BoxDecoration(
                            color: activeVariantColor.withValues(alpha: 0.2),
                            border: Border(
                              left: BorderSide(
                                color: activeVariantColor.withValues(
                                  alpha: 0.4,
                                ),
                                width: 1,
                              ),
                            ),
                          ),
                          child: Center(
                            child: Icon(
                              Icons.add_rounded,
                              color: context.colors.textPrimary.withValues(
                                alpha: 0.9,
                              ),
                              size: 20.sp,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    // Traditional layout: stack the engine lines vertically instead of the
    // swipeable cards. Reuses the same tokens/spans/interactions.
    if (linesView == EngineLinesView.list) {
      return _buildPvListLayout(
        context: context,
        notifier: notifier,
        displayLines: displayLines,
        baseMoveNumber: baseMoveNumber,
        isWhiteToMove: isWhiteToMove,
        useFigurine: useFigurine,
        pieceAssets: pieceAssets,
        multiPV: multiPV,
        showEndOfGame: showEndOfGame,
        isEvaluating: widget.state.isEvaluating,
        compact: compactList,
      );
    }

    return Column(
      // CRITICAL: No key here! Adding a key that changes with eval causes Flutter
      // to rebuild the entire widget tree, resetting PageController position.
      // State is already managed via _currentPage and _lastUserSelectedIndex.
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16.sp, 8.sp, 16.sp, 4.h),
          child: SizedBox(
            height: pvCardHeight,
            child: showEndOfGame
                ? Center(
                    child: Container(
                      width: double.infinity,
                      margin: EdgeInsets.symmetric(horizontal: 2.sp),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: kPrimaryColor.withValues(alpha: 0.3),
                          width: 1.5,
                        ),
                        borderRadius: BorderRadius.circular(6.sp),
                        color: kPrimaryColor.withValues(alpha: 0.1),
                      ),
                      padding: EdgeInsets.symmetric(
                        horizontal: 12.sp,
                        vertical: 10.sp,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.flag_outlined,
                            color: context.colors.accentText,
                            size: 20.sp,
                          ),
                          SizedBox(width: 8.w),
                          Text(
                            'Game Over',
                            style: TextStyle(
                              color: context.colors.textPrimary,
                              fontSize: 14.sp,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : PageView.builder(
                    controller: _pageController,
                    physics: hasLockedPv
                        ? const NeverScrollableScrollPhysics()
                        : const BouncingScrollPhysics(
                            parent: AlwaysScrollableScrollPhysics(),
                          ),
                    padEnds: false,
                    onPageChanged: (pageIndex) {
                      setState(() {
                        _currentPage = pageIndex;
                        _lastUserSelectedIndex = pageIndex;
                      });

                      // Static preview card at index 0
                      if (hasLockedPv && pageIndex == 0) {
                        return;
                      }

                      if (clampedLines.isEmpty) {
                        return;
                      }

                      // Adjust index for dynamic PV cards when static card is present
                      final variantIndex =
                          (hasLockedPv ? pageIndex - 1 : pageIndex).clamp(
                            0,
                            clampedLines.length - 1,
                          );

                      if (!widget.state.isPvPreviewActive) {
                        notifier.selectVariant(
                          variantIndex,
                          preservePreview: hasLockedPv,
                        );
                      }
                    },
                    itemCount: pageCount,
                    itemBuilder: (context, index) {
                      // Show static PV card at index 0 when in preview mode
                      if (hasLockedPv && index == 0) {
                        return buildStaticPvCard();
                      }

                      // Adjust index for dynamic PV cards when static card is present
                      final dynamicIndex = hasLockedPv ? index - 1 : index;

                      if (showSkeleton) {
                        final placeholderLine = displayLines.isNotEmpty
                            ? displayLines.first
                            : cachedLines.isNotEmpty
                            ? cachedLines.first
                            : const AnalysisLine(
                                sanMoves: ['...'],
                                evaluation: 0,
                              );
                        return Skeletonizer(
                          enabled: true,
                          child: buildVariantCard(
                            line: placeholderLine,
                            variantIndex: 0,
                            isSelected: false,
                            hasLockedPreview: hasLockedPv,
                          ),
                        );
                      }
                      if (showEmptyState) {
                        final placeholderLine = const AnalysisLine(
                          sanMoves: ['e4', 'e5', 'Nf3', 'Nc6', 'Bb5'],
                          evaluation: 35,
                        );
                        return Skeletonizer(
                          enabled: true,
                          effect: ShimmerEffect(
                            baseColor: context.colors.textPrimary.withValues(
                              alpha: 0.05,
                            ),
                            highlightColor: context.colors.textPrimary
                                .withValues(alpha: 0.1),
                            duration: const Duration(milliseconds: 1500),
                          ),
                          child: buildVariantCard(
                            line: placeholderLine,
                            variantIndex: 0,
                            isSelected: false,
                            hasLockedPreview: false,
                          ),
                        );
                      }

                      final variantIndex = dynamicIndex;
                      final line = displayLines[dynamicIndex];
                      final isSelected =
                          hasActivePvs &&
                          widget.state.selectedVariantIndex == variantIndex;

                      return buildVariantCard(
                        line: line,
                        variantIndex: variantIndex,
                        isSelected: isSelected,
                        hasLockedPreview: hasLockedPv,
                      );
                    },
                  ),
          ),
        ),
        SizedBox(height: 4.h),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(pageCount > 0 ? pageCount : 1, (index) {
            if (pageCount == 0) {
              return Container(
                margin: EdgeInsets.symmetric(horizontal: 4.sp),
                width: 6.w,
                height: 6.w,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: context.colors.textPrimary.withValues(alpha: 0.1),
                ),
              );
            }
            final isLockedDot = hasLockedPv && index == 0;
            final isActive = index == _currentPage;
            final dynamicIndex = hasLockedPv ? index - 1 : index;

            Color dotColor;
            Border? border;

            if (isLockedDot) {
              // Paper: a 35% ink dot sits near 2:1; 50% clears 3:1.
              dotColor = isActive
                  ? context.colors.textPrimary.withValues(alpha: 0.95)
                  : context.colors.textPrimary.withValues(
                      alpha: context.isLightTheme ? 0.5 : 0.35,
                    );
              border = Border.all(
                color: context.colors.textPrimary.withValues(
                  alpha: isActive ? 1.0 : 0.65,
                ),
                width: isActive ? 1.5 : 1,
              );
            } else if (displayLines.isNotEmpty) {
              final variantColor = notifier.getVariantColor(
                dynamicIndex.clamp(0, displayLines.length - 1),
                true,
              );
              dotColor = isActive
                  ? variantColor
                  : variantColor.withValues(alpha: 0.35);
            } else {
              dotColor = isActive
                  ? context.colors.textPrimary.withValues(alpha: 0.85)
                  : context.colors.textPrimary.withValues(
                      alpha: context.isLightTheme ? 0.5 : 0.3,
                    );
            }

            final double size = isLockedDot ? 8.w : 6.w;
            return GestureDetector(
              onTap: () {
                if (!hasLockedPv ||
                    widget.state.isPvPreviewActive == false ||
                    index != 0) {
                  _lastUserSelectedIndex = index;
                }
                if (_pageController.hasClients && pageCount > 0) {
                  _pageController.animateToPage(
                    index,
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeInOut,
                  );
                }
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                margin: EdgeInsets.symmetric(horizontal: 4.sp),
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: dotColor,
                  border: border,
                ),
              ),
            );
          }),
        ),
        SizedBox(height: 4.h),
      ],
    );
  }

  List<_PvToken> _buildPvTokens(List<String> formattedMoves) {
    final tokens = <_PvToken>[];
    var moveCursor = -1;
    for (final entry in formattedMoves) {
      if (entry.trim().isEmpty) continue;
      final trimmed = entry.trim();
      // Check if this is a move number (white or black)
      // White: "1.", "2.", etc. (number followed by single period)
      // Black: "1...", "2...", etc. (number followed by three periods)
      final isNumber = RegExp(r'^\d+\.\.?\.?$').hasMatch(trimmed);
      if (isNumber) {
        tokens.add(_PvToken(text: entry));
      } else {
        moveCursor++;
        tokens.add(_PvToken(text: entry, moveIndex: moveCursor));
      }
    }
    return tokens;
  }

  List<InlineSpan> _buildPvSpans({
    required List<_PvToken> tokens,
    required ChessBoardScreenNotifierNew notifier,
    required AnalysisLine line,
    required int variantIndex,
    required Color variantColor,
    int? previewMoveIndex,
    bool useFigurine = true,
    PieceAssets? pieceAssets,
    GlobalKey? selectedMoveKey,
  }) {
    final spans = <InlineSpan>[];
    // Use consistent styling for all text in PV notation
    final baseStyle = AppTypography.textXsMedium.copyWith(
      color: context.colors.textPrimary.withValues(alpha: 0.95),
      fontWeight: FontWeight.w600,
    );

    for (final token in tokens) {
      final isMove = token.moveIndex != null;
      final isSelectedMove = isMove && token.moveIndex == previewMoveIndex;

      if (!isMove) {
        spans.add(
          TextSpan(
            text: '${token.text} ',
            style: baseStyle, // Same style as moves
          ),
        );
        continue;
      }

      // Highlight the WHOLE move token (piece figurine + square, e.g. "Rh7")
      // when selected — not just the destination square.
      final moveStyle = isSelectedMove
          ? baseStyle.copyWith(color: context.colors.textPrimary)
          : baseStyle;

      // Build move content - either with figurine pieces or plain text
      Widget inner;
      if (useFigurine && pieceAssets != null) {
        final figurineSpans = buildFigurineSpans(
          text: token.text,
          pieceAssets: pieceAssets,
          style: moveStyle,
          pieceSize: 12.sp,
        );
        inner = Text.rich(TextSpan(children: figurineSpans));
      } else {
        inner = Text(token.text, style: moveStyle);
      }

      final Widget moveContent = isSelectedMove
          ? Container(
              padding: EdgeInsets.symmetric(horizontal: 3.sp, vertical: 1.sp),
              decoration: BoxDecoration(
                color: kPrimaryColor.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(3.sp),
              ),
              child: inner,
            )
          : inner;

      // Use WidgetSpan with GestureDetector to handle tap and long press.
      // A trailing gap separates moves without becoming part of the highlight.
      final Widget spanChild = Padding(
        padding: EdgeInsets.only(right: 4.sp),
        child: GestureDetector(
          onTap: () {
            HapticFeedback.lightImpact();
            // Single tap: Enter preview mode and navigate to the tapped move
            if (_videoDisablesPreview) return;
            notifier.previewPrincipalVariationMoveAt(
              line,
              variantIndex,
              token.moveIndex ?? 0,
            );
          },
          onLongPress: () {
            HapticFeedback.mediumImpact();
            _showPvMoveActionSheet(
              context,
              token.text,
              line,
              token.moveIndex!,
              notifier,
            );
          },
          child: Material(color: Colors.transparent, child: moveContent),
        ),
      );

      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          // Tag the highlighted move so the list row can auto-scroll to it.
          child: (isSelectedMove && selectedMoveKey != null)
              ? KeyedSubtree(key: selectedMoveKey, child: spanChild)
              : spanChild,
        ),
      );
    }
    return spans;
  }

  List<String> _formatPv(
    List<String> sanMoves,
    int baseMoveNumber,
    bool whiteToMove, {
    bool isThreatsMode = false,
  }) {
    // Shared pure formatter: threats mode flips ownership; black-to-move
    // always opens with "N…". See formatEnginePvNotation.
    return formatEnginePvNotation(
      sanMoves,
      baseMoveNumber,
      whiteToMove,
      isThreatsMode: isThreatsMode,
    );
  }

  Future<void> _showPvMoveActionSheet(
    BuildContext context,
    String moveLabel,
    AnalysisLine line,
    int moveIndex,
    ChessBoardScreenNotifierNew notifier,
  ) async {
    final hostContext = context;
    final isThreatsMode = widget.state.isThreatsMode;
    final actions = <_NotationActionItem>[
      _NotationActionItem(
        icon: Icons.playlist_add_check_circle_rounded,
        label: 'Insert entire line',
        color: context.colors.accentText,
        onSelected: (_) async {
          notifier.clearPvPreview();
          notifier.insertPvMoves(line);
        },
      ),
      _NotationActionItem(
        icon: isThreatsMode ? Icons.gps_off : Icons.gps_fixed,
        label: isThreatsMode ? 'Hide Threats' : 'Show Threats',
        color: context.isLightTheme ? context.colors.danger : Colors.red,
        onSelected: (_) async {
          notifier.toggleThreatsMode();
        },
      ),
      _NotationActionItem(
        icon: Icons.block,
        label: 'Add null move after',
        color: context.colors.accentText,
        onSelected: (_) async {
          await notifier.insertNullMoveAfterPvMove(line, moveIndex);
        },
      ),
    ];

    await _showNotationActionSheet(
      context: hostContext,
      title: moveLabel,
      subtitle: 'Engine line options',
      actions: actions,
    );
  }

  /// Traditional (vertical list) layout for the engine PV lines. Mirrors the
  /// Library explorer look while preserving the board's tap-to-preview and
  /// long-press action menu on each move.
  Widget _buildPvListLayout({
    required BuildContext context,
    required ChessBoardScreenNotifierNew notifier,
    required List<AnalysisLine> displayLines,
    required int baseMoveNumber,
    required bool isWhiteToMove,
    required bool useFigurine,
    required PieceAssets pieceAssets,
    required int multiPV,
    required bool showEndOfGame,
    required bool isEvaluating,
    required bool compact,
  }) {
    if (showEndOfGame) {
      return Padding(
        padding: EdgeInsets.fromLTRB(16.sp, 8.sp, 16.sp, 8.h),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.flag_outlined,
              color: context.colors.accentText,
              size: 20.sp,
            ),
            SizedBox(width: 8.w),
            Text(
              'Game Over',
              style: TextStyle(
                color: context.colors.textPrimary,
                fontSize: 14.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );
    }

    final items = <EnginePvItem>[];
    for (
      var variantIndex = 0;
      variantIndex < displayLines.length;
      variantIndex++
    ) {
      final line = displayLines[variantIndex];
      final sanMoves = _formatPv(
        line.sanMoves,
        baseMoveNumber,
        isWhiteToMove,
        isThreatsMode: widget.state.isThreatsMode,
      );
      final pvTokens = _buildPvTokens(sanMoves);
      final variantColor = notifier.getVariantColor(variantIndex, true);
      final isPreviewingThisVariant =
          widget.state.isPvPreviewActive &&
          widget.state.pvPreviewVariantIndex == variantIndex;
      final spans = _buildPvSpans(
        tokens: pvTokens,
        notifier: notifier,
        line: line,
        variantIndex: variantIndex,
        variantColor: variantColor,
        previewMoveIndex: isPreviewingThisVariant
            ? widget.state.pvPreviewMoveIndex
            : null,
        useFigurine: useFigurine,
        pieceAssets: pieceAssets,
        // Only the actively-previewed line carries the cursor key so its row
        // auto-scrolls to follow the highlighted move during traversal.
        selectedMoveKey: isPreviewingThisVariant ? _listCursorKey : null,
      );

      _PvToken? focusToken;
      for (final token in pvTokens.reversed) {
        if (token.moveIndex != null) {
          focusToken = token;
          break;
        }
      }
      final focus = focusToken;

      final evalValue = line.isMate
          ? (line.mate ?? 0).toDouble()
          : (line.evaluation ?? 0);

      items.add(
        EnginePvItem(
          evalText: _formatEvalLabel(line),
          moveSpans: spans,
          accentColor: variantColor,
          isWhiteWinning: evalValue > 0,
          isBlackWinning: evalValue < 0,
          isPrimary: variantIndex == 0,
          scrollTargetKey: isPreviewingThisVariant ? _listCursorKey : null,
          onTap: () {
            HapticFeedback.lightImpact();
            notifier.clearPvPreview();
            notifier.playPrincipalVariationMove(line);
          },
          onLongPress: (focus == null || focus.moveIndex == null)
              ? null
              : () {
                  HapticFeedback.mediumImpact();
                  _showPvMoveActionSheet(
                    context,
                    focus.text,
                    line,
                    focus.moveIndex!,
                    notifier,
                  );
                },
        ),
      );
    }

    // Reserve the configured rows while searching, then collapse to the usable
    // results so cancelled/partial evaluations do not leave empty rows.
    // The lines sit directly on the page — no card, no fill, no border. Their
    // own row rhythm is the structure; boxing them added a container the
    // layout never needed.
    return Padding(
      padding: EdgeInsets.fromLTRB(16.sp, compact ? 0 : 8.sp, 16.sp, 4.h),
      child: EnginePvListView(
        items: items,
        slotCount: compact || isEvaluating
            ? multiPV
            : math.max(1, items.length),
        rowExtent: compact ? TobyPredictsLine.engineRowHeight(context) : null,
        maxRows: compact ? 5 : 3,
        isEvaluating: isEvaluating,
        trailingDivider: false,
      ),
    );
  }

  void _jumpToPage(int targetPage, {required bool animate}) {
    if (!mounted) return;
    if (_lastNonEmptyLines.isEmpty) return;
    final clampedTarget = targetPage.clamp(0, maxPageIndex);
    if (_pendingPageJump == clampedTarget &&
        _pendingPageJumpAnimated == animate) {
      return;
    }
    _pendingPageJump = clampedTarget;
    _pendingPageJumpAnimated = animate;

    void performJump() {
      if (!mounted) return;
      if (!_pageController.hasClients) {
        _pendingPageJump = null;
        return;
      }

      final current =
          _pageController.page?.round() ?? _pageController.initialPage;
      if (current == clampedTarget) {
        _pendingPageJump = null;
        return;
      }

      if (animate) {
        _pageController.animateToPage(
          clampedTarget,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
        );
      } else {
        _pageController.jumpToPage(clampedTarget);
      }
      _pendingPageJump = null;
    }

    if (_pageController.hasClients) {
      performJump();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => performJump());
    }
  }

  void _scheduleVariantSelection(int index) {
    if (!mounted) return;
    if (_pendingVariantSelectionIndex == index) return;
    _pendingVariantSelectionIndex = index;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final params = ChessBoardProviderParams(
        game: widget.game,
        index: widget.index,
      );
      // Preserve preview mode when switching variants during preview
      final shouldPreserve = widget.state.isPvPreviewActive;
      ref
          .read(chessBoardScreenProviderNew(params).notifier)
          .selectVariant(index, preservePreview: shouldPreserve);
      _pendingVariantSelectionIndex = null;
    });
  }

  int get maxPageIndex {
    final count = _lastNonEmptyLines.length;
    return count == 0 ? 0 : count - 1;
  }

  String _derivePositionKey(ChessBoardStateNew state) {
    // In preview mode, use the locked PV line's base position as the key
    // This ensures switching between PV cards doesn't trigger position change logic
    if (state.isPvPreviewActive && state.lockedPvLine != null) {
      // Use a stable key that represents "preview mode at base position"
      // This prevents the PV list from jumping pages when navigating within preview
      final basePos = state.isAnalysisMode
          ? state.analysisState.position
          : state.position;
      return 'preview:${state.lockedPvLine.hashCode}:${basePos?.fen ?? ''}';
    }

    final pos = state.isAnalysisMode
        ? state.analysisState.position
        : state.position;
    return pos?.fen ?? state.game.fen ?? '';
  }

  String _formatEvalLabel(AnalysisLine line) {
    final label = line.evalLabel;
    if (label != null) return label;
    if (line.isMate) {
      final mate = line.mate ?? 0;
      final absMate = mate.abs();
      final prefix = mate >= 0 ? '#+' : '#-';
      return '$prefix$absMate';
    }

    final eval = line.evaluation;
    if (eval == null) {
      return '--';
    }

    final formatted = eval.abs().toStringAsFixed(1);
    return eval >= 0 ? '+$formatted' : '-$formatted';
  }
}

class _PvToken {
  final String text;
  final int? moveIndex;

  const _PvToken({required this.text, this.moveIndex});
}

/// Blinking red dot indicator widget to show unseen moves
class _BlinkingRedDot extends StatefulWidget {
  final double size;

  const _BlinkingRedDot({this.size = 8.0});

  @override
  State<_BlinkingRedDot> createState() => _BlinkingRedDotState();
}

class _BlinkingRedDotState extends State<_BlinkingRedDot>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 800),
      vsync: this,
    );
    _animation = Tween<double>(
      begin: 0.3,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Reduced motion keeps the dot steady.
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The blink is a layer opacity: no frame of it rebuilds, lays out or
    // repaints anything. Rebuilt on every frame, the dot scheduled the page's
    // LayoutBuilder layout and repainted the page and the whole notation
    // (about 1,160 paints a frame) for as long as moves were unseen.
    return RepaintBoundary(
      child: FadeTransition(
        opacity: _animation,
        child: Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            color: context.isLightTheme ? context.colors.danger : Colors.red,
            shape: BoxShape.circle,
            boxShadow: context.isLightTheme
                ? null
                : [
                    BoxShadow(
                      color: Colors.red.withValues(alpha: 0.5),
                      blurRadius: 4,
                      spreadRadius: 1,
                    ),
                  ],
          ),
        ),
      ),
    );
  }
}

const double _mainlineActionSheetInitialFraction = 0.45;
const double _variantActionSheetInitialFraction = 0.55;

class _TimeControlSnapshot {
  final Duration? base;
  final Duration increment;

  const _TimeControlSnapshot({required this.base, required this.increment});
}

class _NotationActionItem {
  final IconData icon;
  final String label;
  final Color color;
  final FutureOr<void> Function(BuildContext hostContext) onSelected;
  final bool triggersCommentEditor;

  const _NotationActionItem({
    required this.icon,
    required this.label,
    required this.color,
    required this.onSelected,
    this.triggersCommentEditor = false,
  });
}

Future<void> _showNotationActionSheet({
  required BuildContext context,
  required String title,
  String? subtitle,
  required List<_NotationActionItem> actions,
  _VariationCommentSheetConfig? commentConfig,
  String? timeSpentLabel,
  double initialSheetFraction = _mainlineActionSheetInitialFraction,
  double? peekPixels,
}) async {
  final hostContext = context;
  final route = ChessSheetRoutes.actionMenu(
    context: context,
    barrierColor: Colors.transparent,
    builder: (_) => _NotationActionSheet(
      title: title,
      subtitle: subtitle,
      actions: actions,
      hostContext: hostContext,
      commentConfig: commentConfig,
      timeSpentLabel: timeSpentLabel,
      initialSheetFraction: initialSheetFraction,
      peekPixels: peekPixels,
    ),
  );
  // The move's actions hang over the board for a moment: the board stays
  // live under them.
  _markTransientCover(route);

  await Navigator.of(context).push(route);
}

/// Routes the board marked as hanging over it for a moment (its move
/// actions sheet), beside the ones that say so themselves
/// ([TransientOverlayRoute]).
final Expando<bool> _transientCovers = Expando<bool>('transient board cover');

void _markTransientCover(Route<dynamic> route) =>
    _transientCovers[route] = true;

/// Whether [route], directly over a board, leaves the board on screen and
/// live: an anchored glass menu, the focus menu, or a sheet the board
/// marked ([_markTransientCover]).
bool _isTransientCover(Route<dynamic>? route) =>
    route is TransientOverlayRoute ||
    (route != null && _transientCovers[route] == true);

class _VariationCommentSheetConfig {
  final String? initialValue;
  final FutureOr<void> Function(BuildContext context, String value) onSubmit;

  const _VariationCommentSheetConfig({
    this.initialValue,
    required this.onSubmit,
  });
}

class _NotationActionSheet extends ConsumerWidget {
  final String title;
  final String? subtitle;
  final List<_NotationActionItem> actions;
  final BuildContext hostContext;
  final _VariationCommentSheetConfig? commentConfig;
  final String? timeSpentLabel;
  final double initialSheetFraction;

  /// Measured height that lands the comment page's top edge under the board's
  /// lower player row.
  final double? peekPixels;

  const _NotationActionSheet({
    required this.title,
    this.subtitle,
    required this.actions,
    required this.hostContext,
    this.commentConfig,
    this.timeSpentLabel,
    required this.initialSheetFraction,
    this.peekPixels,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A share of the viewport (the old behaviour) put the menu's top edge above
    // the board's lower player row on tall phones, hiding the name and clock.
    // One snap, at the menu's own height: it rests at the bottom of the screen
    // and cannot be dragged taller. A long action list may still reach past
    // the row. [peekPixels] only places the comment page opened from here.
    final contentOffset = const RelativeSheetOffset(1.0);
    final snapGrid = SheetSnapGrid.single(snap: contentOffset);

    final navigator = Navigator(
      onGenerateInitialRoutes: (_, __) => [
        SpringPagedSheetRoute(
          scrollConfiguration: const SheetScrollConfiguration(),
          dragConfiguration: ChessSheetConfigs.actionMenu,
          initialOffset: contentOffset,
          snapGrid: snapGrid,
          builder: (context) => _NotationActionListPage(
            title: title,
            subtitle: subtitle,
            actions: actions,
            commentConfig: commentConfig,
            hostContext: hostContext,
            timeSpentLabel: timeSpentLabel,
            peekPixels: peekPixels,
          ),
        ),
      ],
    );

    return SheetKeyboardDismissible(
      dismissBehavior: const DragDownSheetKeyboardDismissBehavior(
        isContentScrollAware: true,
      ),
      child: PagedSheet(
        decoration: ChessSheetDecoration.dark(
          context,
          alpha: 0.97,
          borderRadius: 28.sp,
          lip: false,
        ),
        shrinkChildToAvoidDynamicOverlap: true,
        navigator: navigator,
      ),
    );
  }
}

class _NotationActionListPage extends ConsumerWidget {
  final String title;
  final String? subtitle;
  final List<_NotationActionItem> actions;
  final _VariationCommentSheetConfig? commentConfig;
  final BuildContext hostContext;
  final String? timeSpentLabel;
  final double? peekPixels;

  const _NotationActionListPage({
    required this.title,
    required this.actions,
    required this.hostContext,
    this.subtitle,
    this.commentConfig,
    this.timeSpentLabel,
    this.peekPixels,
  });

  Future<void> _handleActionTap(
    BuildContext context,
    _NotationActionItem action,
  ) async {
    HapticFeedback.selectionClick();

    if (action.triggersCommentEditor && commentConfig != null) {
      // Under the board's lower player row when it has been measured, so the
      // board and both names stay visible while the note is written.
      final peek = peekPixels;
      final anchored = peek != null && peek > 0;
      final offset = anchored
          ? CommentEditorSheetOffset(SheetOffset.absolute(peek))
          : const CommentEditorSheetOffset(
              SheetOffset.proportionalToViewport(0.56),
            );
      await Navigator.of(context).push(
        SpringPagedSheetRoute(
          scrollConfiguration: const SheetScrollConfiguration(),
          dragConfiguration: ChessSheetConfigs.commentEditor,
          initialOffset: offset,
          snapGrid: anchored
              ? SheetSnapGrid.single(snap: offset)
              : ChessSheetConfigs.commentEditorSnaps(minFlingSpeed: 650.0),
          builder: (context) => _NotationCommentPage(
            config: commentConfig!,
            hostContext: hostContext,
          ),
        ),
      );
      return;
    }

    Navigator.of(hostContext).pop();
    await Future.sync(() => action.onSelected(hostContext));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final safeBottom = MediaQuery.viewPaddingOf(context).bottom;

    // When keyboard is visible, add its height to bottom padding so sheet rides with keyboard
    final bottomPadding = viewInsets.bottom > 0
        ? viewInsets.bottom + 12.sp
        : math.max(20.sp, safeBottom + 8.sp);

    return Padding(
      padding: EdgeInsets.fromLTRB(20.sp, 12.sp, 20.sp, bottomPadding),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(height: 4.h),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: AppTypography.textLgBold.copyWith(
                        color: context.colors.textPrimary,
                        letterSpacing: 0.25,
                      ),
                    ),
                    if (subtitle != null) ...[
                      SizedBox(height: 4.h),
                      Text(
                        subtitle!,
                        style: AppTypography.textSmRegular.copyWith(
                          color: context.colors.textPrimaryMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (timeSpentLabel != null) ...[
                SizedBox(width: 12.w),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Time spent',
                      style: AppTypography.textXsMedium.copyWith(
                        color: context.colors.textPrimaryMuted,
                        letterSpacing: 0.2,
                      ),
                    ),
                    SizedBox(height: 4.h),
                    Text(
                      timeSpentLabel!,
                      style: AppTypography.textSmMedium.copyWith(
                        color: context.colors.textPrimary,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
          if (actions.isNotEmpty) ...[
            SizedBox(height: 12.h),
            for (var i = 0; i < actions.length; i++) ...[
              _NotationActionTile(
                action: actions[i],
                onTap: () => _handleActionTap(context, actions[i]),
              ),
              if (i != actions.length - 1) SizedBox(height: 8.h),
            ],
          ],
        ],
      ),
    );
  }
}

class _NotationActionTile extends StatefulWidget {
  final _NotationActionItem action;
  final VoidCallback onTap;

  const _NotationActionTile({required this.action, required this.onTap});

  @override
  State<_NotationActionTile> createState() => _NotationActionTileState();
}

class _NotationActionTileState extends State<_NotationActionTile>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnimation;
  late final Animation<double> _glowAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 150),
      vsync: this,
    );

    // Use spring curve for natural bouncy feel
    _scaleAnimation = Tween<double>(begin: 1.0, end: 0.96).animate(
      CurvedAnimation(parent: _controller, curve: ChessSheetCurves.bouncy),
    );

    _glowAnimation = Tween<double>(
      begin: 0.02,
      end: 0.08,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOut));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onTapDown(TapDownDetails details) {
    _controller.forward();
  }

  void _onTapUp(TapUpDetails details) {
    _controller.reverse();
  }

  void _onTapCancel() {
    _controller.reverse();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Transform.scale(
          scale: _scaleAnimation.value,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(14.sp),
              onTapDown: _onTapDown,
              onTapUp: _onTapUp,
              onTapCancel: _onTapCancel,
              onTap: widget.onTap,
              splashColor: widget.action.color.withValues(alpha: 0.1),
              highlightColor: widget.action.color.withValues(alpha: 0.05),
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: 12.sp,
                  vertical: 14.sp,
                ),
                decoration: BoxDecoration(
                  color: context.colors.textPrimary.withValues(
                    alpha: _glowAnimation.value,
                  ),
                  borderRadius: BorderRadius.circular(14.sp),
                  border: Border.all(
                    color: context.colors.textPrimary.withValues(
                      alpha: 0.05 + (_controller.value * 0.05),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        color: widget.action.color.withValues(
                          alpha: 0.15 + (_controller.value * 0.05),
                        ),
                        borderRadius: BorderRadius.circular(10.sp),
                      ),
                      padding: EdgeInsets.all(8.sp),
                      child: Icon(
                        widget.action.icon,
                        color: widget.action.color,
                        size: 18.ic,
                      ),
                    ),
                    SizedBox(width: 12.w),
                    Expanded(
                      child: Text(
                        widget.action.label,
                        style: AppTypography.textMdMedium.copyWith(
                          color: context.colors.textPrimary,
                        ),
                      ),
                    ),
                    Icon(
                      widget.action.triggersCommentEditor
                          ? Icons.drive_file_rename_outline
                          : Icons.arrow_forward_ios_rounded,
                      color: context.textInk(0.35),
                      size: 14.ic,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _NotationCommentPage extends ConsumerStatefulWidget {
  final _VariationCommentSheetConfig config;
  final BuildContext hostContext;

  const _NotationCommentPage({required this.config, required this.hostContext});

  @override
  ConsumerState<_NotationCommentPage> createState() =>
      _NotationCommentPageState();
}

class _NotationCommentPageState extends ConsumerState<_NotationCommentPage> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;
  bool _isSaving = false;
  bool _hasEdited = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.config.initialValue ?? '')
      ..addListener(_onChanged);

    // Not focused on open: the panel comes up pinned under the player row with
    // the board still readable, and the keyboard appears when the field is
    // tapped — not before, which would push the panel over the board.
    _focusNode = FocusNode();
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onChanged() {
    final baseValue = widget.config.initialValue ?? '';
    final edited = _controller.text != baseValue;
    if (edited != _hasEdited) {
      setState(() => _hasEdited = edited);
    }
  }

  Future<void> _handleSave() async {
    if (_isSaving || !_hasEdited) return;
    setState(() => _isSaving = true);
    try {
      await Future.sync(
        () => widget.config.onSubmit(widget.hostContext, _controller.text),
      );
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
    } catch (error, stackTrace) {
      setState(() => _isSaving = false);
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          context: ErrorDescription('Saving notation comment'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final safeBottom = MediaQuery.viewPaddingOf(context).bottom;

    // When keyboard appears, push content up so TextField stays visible above keyboard
    // Extra padding ensures buttons are well above keyboard on all devices
    final bottomPadding = viewInsets.bottom > 0
        ? viewInsets.bottom + 52.sp
        : math.max(20.sp, safeBottom + 8.sp);

    return Padding(
      padding: EdgeInsets.fromLTRB(20.sp, 16.sp, 20.sp, bottomPadding),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header with back button and title
          Row(
            children: [
              IconButton(
                icon: Icon(
                  Icons.arrow_back_ios_new_rounded,
                  color: context.colors.textPrimary,
                  size: 18.ic,
                ),
                onPressed: () {
                  // Try to pop from current navigator first (for paged sheets)
                  // If that fails, pop from root navigator (for direct sheets)
                  if (!Navigator.of(context).canPop()) {
                    Navigator.of(context, rootNavigator: true).pop();
                  } else {
                    Navigator.of(context).pop();
                  }
                },
                splashRadius: 20.sp,
              ),
              SizedBox(width: 4.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Variant comment',
                      style: AppTypography.textLgBold.copyWith(
                        color: context.colors.textPrimary,
                        letterSpacing: 0.3,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 12.h),
          Divider(color: context.colors.textPrimary.withValues(alpha: 0.08)),
          SizedBox(height: 12.h),

          // Text field - flexible height but not taking all space
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: 120.h, maxHeight: 280.h),
            child: TextField(
              controller: _controller,
              focusNode: _focusNode,
              maxLines: null,
              minLines: 4,
              maxLength: _variationCommentMaxChars,
              style: AppTypography.textSmRegular.copyWith(
                color: context.colors.textPrimary,
              ),
              textInputAction: TextInputAction.newline,
              decoration: InputDecoration(
                filled: true,
                fillColor: context.colors.surface.withValues(alpha: 0.6),
                hintText: 'Add a quick thought…',
                hintStyle: AppTypography.textSmRegular.copyWith(
                  color: context.colors.textPrimaryMuted,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12.sp),
                  borderSide: BorderSide(
                    color: context.colors.textPrimary.withValues(alpha: 0.1),
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12.sp),
                  borderSide: BorderSide(
                    color: context.isLightTheme
                        ? context.colors.accentText
                        : kPrimaryColor.withValues(alpha: 0.8),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(height: 12.h),

          // Action buttons
          Row(
            children: [
              // Clear button - clears the text field
              TextButton(
                onPressed: _controller.text.isEmpty
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        _controller.clear();
                      },
                child: const Text('Clear'),
              ),
              const Spacer(),
              // Delete button - directly removes the comment (only shown if there's an existing comment)
              if (widget.config.initialValue != null &&
                  widget.config.initialValue!.trim().isNotEmpty) ...[
                IconButton(
                  onPressed: _isSaving
                      ? null
                      : () async {
                          HapticFeedback.mediumImpact();
                          setState(() => _isSaving = true);
                          try {
                            // Submit empty string to remove the comment
                            await Future.sync(
                              () => widget.config.onSubmit(
                                widget.hostContext,
                                '',
                              ),
                            );
                            if (!context.mounted) return;
                            Navigator.of(context, rootNavigator: true).pop();
                          } catch (error, stackTrace) {
                            setState(() => _isSaving = false);
                            FlutterError.reportError(
                              FlutterErrorDetails(
                                exception: error,
                                stack: stackTrace,
                                context: ErrorDescription(
                                  'Removing notation comment',
                                ),
                              ),
                            );
                          }
                        },
                  icon: Icon(
                    Icons.delete_outline,
                    color: context.isLightTheme
                        ? context.colors.danger
                        : kRedColor.withValues(alpha: 0.8),
                  ),
                  tooltip: 'Remove comment',
                ),
                SizedBox(width: 8.w),
              ],
              FilledButton(
                onPressed: _isSaving || !_hasEdited ? null : _handleSave,
                style: FilledButton.styleFrom(
                  backgroundColor: kPrimaryColor,
                  foregroundColor: context.colors.textPrimary,
                  padding: EdgeInsets.symmetric(
                    horizontal: 18.w,
                    vertical: 10.h,
                  ),
                ),
                child: _isSaving
                    ? SizedBox(
                        height: 14.h,
                        width: 14.h,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: context.colors.textPrimary,
                        ),
                      )
                    : const Text('Save comment'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

bool _isEventInfoUuid(String value) {
  return RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    caseSensitive: false,
  ).hasMatch(value.trim());
}

@visibleForTesting
Map<String, String> parseEventInfoHeadersForTesting(String? pgnString) {
  if (pgnString == null || pgnString.isEmpty) {
    return {};
  }

  try {
    final pgnGame = PgnGame.parsePgn(pgnString);
    return pgnGame.headers;
  } catch (e) {
    // Fallback to regex parsing if dartchess fails.
    final headers = <String, String>{};
    final matches = RegExp(r'\[(\w+)\s+"([^"]+)"\]').allMatches(pgnString);
    for (final match in matches) {
      headers[match.group(1)!] = match.group(2)!;
    }
    return headers;
  }
}

@visibleForTesting
String resolveEventInfoFallbackEventNameForTesting(
  GamesTourModel game,
  String? pgn,
) {
  final headers = parseEventInfoHeadersForTesting(pgn ?? game.pgn);
  final tourSlug = game.tourSlug?.trim();
  final tourSlugTitle = tourSlug != null && tourSlug.isNotEmpty
      ? StringUtils.slugToTitle(tourSlug)
      : null;
  final tourId = game.tourId.trim();
  final displayTourId = tourId.isNotEmpty && !_isEventInfoUuid(tourId)
      ? tourId
      : null;

  return preferredTwicEventTitle(
    pgnEvent: headers['Event'],
    tourSlug: tourSlugTitle,
    tourId: displayTourId,
    site: headers['Site'],
    fallback: 'Game Info',
  );
}

/// ECO codes and time-control words: what archive rows keep in `roundSlug`.
final RegExp _archiveFormatCode = RegExp(
  r'^(?:[A-E]\d{2}|classical|rapid|blitz)$',
  caseSensitive: false,
);

/// The Round line of Event info, or null when the game names no round.
///
/// Archive rows (Gamebase, TWIC) reuse `roundSlug` for the ECO code their list
/// card prints, so for those the round comes from the PGN: the broadcast's
/// own round name, else the `Round` tag ("6.2" is round 6, board 2).
@visibleForTesting
String? resolveEventInfoRoundLabelForTesting(
  GamesTourModel game,
  Map<String, String> headers,
) {
  final slug = game.roundSlug?.trim();
  final isArchive =
      game.source == GameSource.gamebase || game.source == GameSource.twic;
  if (!isArchive || (slug != null && !_archiveFormatCode.hasMatch(slug))) {
    return slug != null
        ? StringUtils.formatRoundLabel(slug)
        : (headers['Round'] ?? game.roundDisplayName);
  }

  final named = headers['ChessEverRoundName']?.trim() ?? '';
  if (named.isNotEmpty) return named;
  final round = headers['Round']?.trim() ?? '';
  if (round.isEmpty || round == '?' || round == '-') return null;
  final numbered = RegExp(r'^(\d+)(?:\.\d+)*$').firstMatch(round);
  return numbered == null ? round : 'Round ${numbered.group(1)}';
}

DateTime? _parseEventInfoPgnDate(String? value) {
  final trimmed = value?.trim();
  if (trimmed == null ||
      trimmed.isEmpty ||
      trimmed == '?' ||
      trimmed.contains('?')) {
    return null;
  }

  final parts = trimmed.split(RegExp(r'[.\-/]'));
  if (parts.length < 3) return null;

  final year = int.tryParse(parts[0]);
  final month = int.tryParse(parts[1]);
  final day = int.tryParse(parts[2]);
  if (year == null || month == null || day == null) return null;

  return DateTime.tryParse(
    '${year.toString().padLeft(4, '0')}-'
    '${month.toString().padLeft(2, '0')}-'
    '${day.toString().padLeft(2, '0')}',
  );
}

DateTime? _eventInfoLookupDate(GamesTourModel game, String? pgn) {
  return game.bucketDate ??
      _parseEventInfoPgnDate(
        parseEventInfoHeadersForTesting(pgn ?? game.pgn)['Date'],
      );
}

String _normalizeEventInfoLookupText(String value) {
  return value
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ');
}

String _slugifyEventInfoLookupText(String value) {
  return _normalizeEventInfoLookupText(value).replaceAll(' ', '-');
}

int _scoreEventInfoTourMatch(Tour tour, String query, DateTime? gameDate) {
  final normalizedQuery = _normalizeEventInfoLookupText(query);
  final normalizedName = _normalizeEventInfoLookupText(tour.name);
  final normalizedSlugTitle = _normalizeEventInfoLookupText(
    StringUtils.slugToTitle(tour.slug),
  );
  final slugifiedQuery = _slugifyEventInfoLookupText(query);

  var score = 0;
  if (normalizedName == normalizedQuery) {
    score += 100;
  } else if (normalizedName.contains(normalizedQuery) ||
      normalizedQuery.contains(normalizedName)) {
    score += 45;
  }

  if (normalizedSlugTitle == normalizedQuery || tour.slug == slugifiedQuery) {
    score += 80;
  } else if (tour.slug.contains(slugifiedQuery) ||
      normalizedSlugTitle.contains(normalizedQuery)) {
    score += 35;
  }

  if (gameDate != null && tour.dates.isNotEmpty) {
    final gameDay = DateUtils.dateOnly(gameDate);
    final start = DateUtils.dateOnly(tour.dates.first);
    final end = DateUtils.dateOnly(tour.dates.last);
    if (!gameDay.isBefore(start) && !gameDay.isAfter(end)) {
      score += 70;
    } else if (gameDay.year == start.year || gameDay.year == end.year) {
      score += 20;
    }
  }

  return score;
}

Tour? _bestEventInfoTourMatch(
  List<Tour> tours,
  String query,
  DateTime? gameDate,
) {
  if (tours.isEmpty) return null;

  final ranked = tours.toList(growable: false)
    ..sort((a, b) {
      final scoreComparison = _scoreEventInfoTourMatch(
        b,
        query,
        gameDate,
      ).compareTo(_scoreEventInfoTourMatch(a, query, gameDate));
      if (scoreComparison != 0) return scoreComparison;

      final aDate = a.dates.isNotEmpty ? a.dates.first : DateTime(0);
      final bDate = b.dates.isNotEmpty ? b.dates.first : DateTime(0);
      return bDate.compareTo(aDate);
    });

  final best = ranked.first;
  return _scoreEventInfoTourMatch(best, query, gameDate) > 0 ? best : null;
}

class _EventInfoTourLookupKey {
  const _EventInfoTourLookupKey({required this.query, this.gameDate});

  final String query;
  final DateTime? gameDate;

  @override
  bool operator ==(Object other) {
    return other is _EventInfoTourLookupKey &&
        other.query == query &&
        other.gameDate == gameDate;
  }

  @override
  int get hashCode => Object.hash(query, gameDate);
}

/// Provider to fetch tour info by tour ID, slug, or event name.
final _tourInfoByIdProvider = FutureProvider.autoDispose
    .family<AboutTourModel?, _EventInfoTourLookupKey>((ref, lookup) async {
      final query = lookup.query.trim();
      if (query.isEmpty) return null;

      final repo = ref.read(tourRepositoryProvider);

      try {
        // Tour ids are not always UUIDs; Lichess broadcast ids are short strings.
        final toursById = await repo.getToursByIds([query]);
        if (toursById.isNotEmpty) {
          return AboutTourModel.fromTour(toursById.first);
        }

        final slugQuery = _slugifyEventInfoLookupText(query);
        final slugMatches = await repo.getToursBySlugs(
          {query, slugQuery}.where((slug) => slug.isNotEmpty).toList(),
        );
        final bestSlugMatch = _bestEventInfoTourMatch(
          slugMatches,
          query,
          lookup.gameDate,
        );
        if (bestSlugMatch != null) {
          return AboutTourModel.fromTour(bestSlugMatch);
        }

        final searchResults = await repo.searchTours(query: query, limit: 20);
        final bestMatch = _bestEventInfoTourMatch(
          searchResults,
          query,
          lookup.gameDate,
        );
        if (bestMatch != null) {
          return AboutTourModel.fromTour(bestMatch);
        }
      } catch (e) {
        debugPrint('Failed to fetch tour info for $query: $e');
      }
      return null;
    });

/// Event info sheet - displays tournament/event details
class _EventInfoSheet extends ConsumerWidget {
  final GamesTourModel game;
  final String? pgn;

  const _EventInfoSheet({required this.game, this.pgn});

  /// Parse headers from PGN
  Map<String, String> _parseHeadersFromPgn() {
    return parseEventInfoHeadersForTesting(pgn ?? game.pgn);
  }

  String _fallbackEventName() {
    return resolveEventInfoFallbackEventNameForTesting(game, pgn);
  }

  bool _shouldLookupFallbackEvent(String fallbackEventName) {
    return fallbackEventName != 'Game Info' &&
        _normalizeEventInfoLookupText(fallbackEventName) !=
            _normalizeEventInfoLookupText(game.tourId);
  }

  /// Navigate to the tournament detail screen
  Future<void> _navigateToTournament(
    BuildContext context,
    WidgetRef ref,
    AboutTourModel aboutModel,
  ) async {
    final navigator = Navigator.of(context);

    final targetId = aboutModel.groupBroadcastId?.isNotEmpty == true
        ? aboutModel.groupBroadcastId!
        : (aboutModel.id.isNotEmpty ? aboutModel.id : game.tourId);

    if (targetId.isEmpty) {
      return;
    }

    GroupBroadcast groupBroadcast;
    try {
      groupBroadcast = await ref
          .read(groupBroadcastRepositoryProvider)
          .getGroupBroadcastById(targetId);
    } catch (e) {
      debugPrint('Failed to fetch group broadcast for $targetId: $e');
      groupBroadcast = GroupBroadcast(
        id: targetId,
        createdAt: DateTime.now(),
        name: aboutModel.name,
        search: [aboutModel.name],
        timeControl: aboutModel.timeControl.isNotEmpty
            ? aboutModel.timeControl
            : null,
        maxAvgElo: null,
        dateStart: null,
        dateEnd: null,
      );
    }

    if (!context.mounted ||
        !await ensurePastEventAccess(context, broadcast: groupBroadcast) ||
        !context.mounted) {
      return;
    }

    ref.read(selectedBroadcastModelProvider.notifier).state = groupBroadcast;

    navigator.pop(); // Close the sheet
    if (ref.read(selectedBroadcastModelProvider) != null) {
      navigator.pushNamed('/tournament_detail_screen');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // First try tourDetailScreenProvider (works when navigating from tour detail)
    final tourDetail = ref.watch(tourDetailScreenProvider);
    final tourDetailAboutModel = tourDetail.valueOrNull?.aboutTourModel;

    final lookupDate = _eventInfoLookupDate(game, pgn);

    // If tourDetailScreenProvider doesn't have data, fetch independently by
    // tour id first, then by the readable PGN/slug title if the id is not
    // enough to resolve a tournament.
    final tourInfoAsync = ref.watch(
      _tourInfoByIdProvider(
        _EventInfoTourLookupKey(query: game.tourId, gameDate: lookupDate),
      ),
    );

    // Use tourDetailAboutModel only if it matches the current game's tourId
    final matchesCachedTour =
        tourDetailAboutModel?.id.isNotEmpty == true &&
        tourDetailAboutModel?.id == game.tourId;
    final fallbackEventName = _fallbackEventName();
    final shouldLookupFallbackEvent =
        !matchesCachedTour &&
        !tourInfoAsync.isLoading &&
        tourInfoAsync.valueOrNull == null &&
        _shouldLookupFallbackEvent(fallbackEventName);
    final fallbackTourInfoAsync = shouldLookupFallbackEvent
        ? ref.watch(
            _tourInfoByIdProvider(
              _EventInfoTourLookupKey(
                query: fallbackEventName,
                gameDate: lookupDate,
              ),
            ),
          )
        : const AsyncData<AboutTourModel?>(null);

    final aboutModel = matchesCachedTour
        ? tourDetailAboutModel
        : tourInfoAsync.valueOrNull ?? fallbackTourInfoAsync.valueOrNull;

    // Check if we're still loading
    final isLoading =
        !matchesCachedTour &&
        (tourInfoAsync.isLoading || fallbackTourInfoAsync.isLoading);

    final locationService = ref.read(locationServiceProvider);
    final urlLauncher = ref.read(urlLauncherProvider);

    return DraggableScrollableSheet(
      initialChildSize: 0.55,
      minChildSize: 0.35,
      maxChildSize: 0.85,
      // The sheet's surface is the popups' frosted glass, averaging to the
      // surface it used to be filled with.
      builder: (context, scrollController) => ChessSheetGlass(
        radius: 16.sp,
        child: Column(
          children: [
            // Drag handle
            Container(
              width: 40.sp,
              height: 4.sp,
              margin: EdgeInsets.symmetric(vertical: 12.sp),
              decoration: BoxDecoration(
                color: context.colors.textPrimary.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2.sp),
              ),
            ),
            // Content
            Expanded(
              child: isLoading
                  ? Center(
                      child: CircularProgressIndicator(
                        color: context.colors.accentText,
                        strokeWidth: 2,
                      ),
                    )
                  : aboutModel == null
                  ? _buildFallbackContent(
                      context,
                      scrollController,
                      locationService,
                    )
                  : _buildTourContent(
                      context,
                      ref,
                      scrollController,
                      aboutModel,
                      locationService,
                      urlLauncher,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  /// Fallback content when tour info is not available - shows game info from GamesTourModel
  Widget _buildFallbackContent(
    BuildContext context,
    ScrollController scrollController,
    LocationService locationService,
  ) {
    final headers = _parseHeadersFromPgn();

    final eventName = _fallbackEventName();

    // Only a live broadcast game has a real tour id to reopen here; the
    // lookup that would have named its group broadcast failed.
    final eventTourId = game.source == GameSource.supabase ? game.tourId : null;

    return ListView(
      controller: scrollController,
      padding: EdgeInsets.symmetric(horizontal: 20.sp),
      children: [
        // Game header
        _eventFocus(
          eventName: eventName,
          tourId: eventTourId,
          child: Text(
            eventName,
            style: AppTypography.textLgBold.copyWith(
              color: context.colors.textPrimary,
            ),
          ),
        ),
        SizedBox(height: 16.h),
        // Round info
        if (resolveEventInfoRoundLabelForTesting(game, headers)
            case final roundLabel?) ...[
          _roundFocus(
            eventName: eventName,
            child: _EventInfoRow(
              icon: Icons.format_list_numbered_rounded,
              label: 'Round',
              value: roundLabel,
            ),
          ),
          SizedBox(height: 12.h),
        ],
        // Board number
        if (game.boardNr != null || headers['Board'] != null) ...[
          _EventInfoRow(
            icon: Icons.grid_on_rounded,
            label: 'Board',
            value: game.boardNr != null
                ? 'Board ${game.boardNr}'
                : 'Board ${headers['Board']}',
          ),
          SizedBox(height: 12.h),
        ],
        // Opening info from PGN
        ..._buildOpeningInfoRows(headers),

        // Date info
        if (headers['Date'] != null &&
            headers['Date'] != '????.??.??' &&
            headers['Date'] != '?') ...[
          _EventInfoRow(
            icon: Icons.calendar_today_rounded,
            label: 'Date',
            value: headers['Date']!,
          ),
          SizedBox(height: 12.h),
        ],

        // Location info
        if (headers['Site'] != null && headers['Site'] != '?') ...[
          _buildLocationRow(headers['Site']!, locationService),
          SizedBox(height: 12.h),
        ],

        // Time control info
        if (game.timeControl != null ||
            (headers['TimeControl'] != null &&
                headers['TimeControl'] != '?')) ...[
          _EventInfoRow(
            icon: Icons.access_time_rounded,
            label: 'Time Control',
            // The header now holds the PGN machine field
            // (`40/5400+30:1800+30`) so exports are readable by other apps.
            // A reader wants the plain speed word, so prefer that.
            value: StringUtils.capitalizeWords(
              game.timeControl ?? headers['TimeControl']!,
            ),
          ),
          SizedBox(height: 12.h),
        ],

        // Players section
        SizedBox(height: 8.h),
        Text(
          'Players',
          style: AppTypography.textSmMedium.copyWith(
            color: context.textInk(0.6),
          ),
        ),
        SizedBox(height: 12.h),
        // White player
        _buildPlayerRow(context, game.whitePlayer, 'White'),
        SizedBox(height: 8.h),
        // Black player
        _buildPlayerRow(context, game.blackPlayer, 'Black'),
        SizedBox(height: MediaQuery.of(context).viewPadding.bottom + 16.h),
      ],
    );
  }

  /// Build opening info rows if available in PGN
  List<Widget> _buildOpeningInfoRows([Map<String, String>? headers]) {
    final effectiveHeaders = headers ?? _parseHeadersFromPgn();
    final eco = effectiveHeaders['ECO'];
    final opening = effectiveHeaders['Opening'];

    final List<Widget> rows = [];

    if (eco != null || opening != null) {
      // Combine ECO and Opening name
      String openingDisplay = '';
      if (eco != null && opening != null) {
        openingDisplay = '$eco: $opening';
      } else if (opening != null) {
        openingDisplay = opening;
      } else if (eco != null) {
        openingDisplay = eco;
      }

      if (openingDisplay.isNotEmpty) {
        final row = _EventInfoRow(
          icon: Icons.menu_book_rounded,
          label: 'Opening',
          value: openingDisplay,
        );
        final openingDraft = boardOpeningSpaceDraft(
          eco: eco,
          openingName: opening,
        );
        rows.add(
          openingDraft == null
              ? row
              : _GlassInfoFocusRow(
                  actions: (rowContext, ref) => [
                    labeledSpaceMenuAction(
                      context: rowContext,
                      ref: ref,
                      draft: openingDraft,
                      addLabel: 'Add opening to My Space',
                      removeLabel: 'Remove opening from My Space',
                    ),
                  ],
                  child: row,
                ),
        );
        rows.add(SizedBox(height: 12.h));
      }
    }

    return rows;
  }

  Widget _buildPlayerRow(BuildContext context, PlayerCard player, String side) {
    final federationForFlag = player.countryCode.trim().isNotEmpty
        ? player.countryCode.trim()
        : player.federation.trim();
    final showFlag = FederationFlag.hasVisibleFlag(federationForFlag);

    // Long-press: open the profile, pin the player or their Games tab, share.
    return _GlassInfoFocusRow(
      actions: (rowContext, ref) =>
          boardPlayerMenuActions(rowContext, ref, player),
      onOpen: () => openBoardPlayerProfile(context, player),
      child: _buildPlayerRowBody(
        context,
        player,
        side,
        federationForFlag,
        showFlag,
      ),
    );
  }

  Widget _buildPlayerRowBody(
    BuildContext context,
    PlayerCard player,
    String side,
    String federationForFlag,
    bool showFlag,
  ) {
    // No fill: a wash of the sheet's own colour, invisible on the opaque
    // sheet it was drawn for, reads as a card on the glass. The lifted copy
    // has its plate ([_GlassInfoFocusRow]).
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 12.sp, vertical: 10.sp),
      child: Row(
        children: [
          // Side indicator
          Container(
            width: 8.sp,
            height: 8.sp,
            decoration: BoxDecoration(
              color: side == 'White'
                  ? context.colors.textPrimary
                  : context.colors.surface,
              border: Border.all(
                color: context.colors.textPrimary.withValues(alpha: 0.3),
              ),
              borderRadius: BorderRadius.circular(2.sp),
            ),
          ),
          SizedBox(width: 10.w),
          if (showFlag) ...[
            FederationFlag(
              federation: federationForFlag,
              width: 20.w,
              height: 14.h,
              borderRadius: BorderRadius.circular(2.br),
            ),
            SizedBox(width: 8.w),
          ],
          // Title
          if (player.title.isNotEmpty) ...[
            Text(
              player.title,
              style: AppTypography.textSmMedium.copyWith(
                color: context.colors.accentText,
              ),
            ),
            SizedBox(width: 6.w),
          ],
          // Name: one fixed size; a name too long fades at its end.
          Expanded(
            child: Text(
              player.name,
              style: AppTypography.textSmMedium.copyWith(
                color: context.colors.textPrimary,
              ),
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.fade,
            ),
          ),
          // Rating
          Text(
            player.displayRating,
            style: AppTypography.textSmRegular.copyWith(
              color: context.colors.textPrimary.withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTourContent(
    BuildContext context,
    WidgetRef ref,
    ScrollController scrollController,
    AboutTourModel aboutModel,
    dynamic locationService,
    dynamic urlLauncher,
  ) {
    return ListView(
      controller: scrollController,
      padding: EdgeInsets.symmetric(horizontal: 20.sp),
      children: [
        // Event image
        if (aboutModel.imageUrl.isNotEmpty)
          ClipRRect(
            borderRadius: BorderRadius.circular(12.sp),
            child: SizedBox(
              height: 140.h,
              width: double.infinity,
              child: CachedNetworkImage(
                imageUrl: aboutModel.imageUrl,
                fit: BoxFit.cover,
                memCacheWidth:
                    (MediaQuery.sizeOf(context).width *
                            MediaQuery.devicePixelRatioOf(context))
                        .toInt(),
                alignment: Alignment.topCenter,
                placeholder: (_, __) => Container(
                  color: context.colors.surface,
                  child: Center(
                    child: Icon(
                      Icons.image,
                      color: context.colors.textPrimary.withValues(alpha: 0.3),
                      size: 40.sp,
                    ),
                  ),
                ),
                errorWidget: (_, __, ___) => const LogoPatternFallback(),
              ),
            ),
          ),
        SizedBox(height: 16.h),
        // Event name - clickable to navigate to tournament; long-press for
        // the event menu (open, share, My Space).
        _eventFocus(
          eventName: aboutModel.name,
          about: aboutModel,
          groupBroadcastId: aboutModel.groupBroadcastId,
          tourId: aboutModel.id.isNotEmpty ? aboutModel.id : game.tourId,
          tourSlug: aboutModel.slug,
          dates: aboutModel.date,
          onOpen: () => _navigateToTournament(context, ref, aboutModel),
          child: GestureDetector(
            onTap: () => _navigateToTournament(context, ref, aboutModel),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    aboutModel.name,
                    style: AppTypography.textLgBold.copyWith(
                      color: context.colors.textPrimary,
                    ),
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  color: context.textInk(0.5),
                  size: 20.sp,
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: 12.h),
        // Round info from game
        if (resolveEventInfoRoundLabelForTesting(game, _parseHeadersFromPgn())
            case final roundLabel?) ...[
          _roundFocus(
            eventName: aboutModel.name,
            groupBroadcastId: aboutModel.groupBroadcastId,
            child: _EventInfoRow(
              icon: Icons.format_list_numbered_rounded,
              label: 'Round',
              value: roundLabel,
            ),
          ),
          SizedBox(height: 12.h),
        ],
        // Board number
        if (game.boardNr != null) ...[
          _EventInfoRow(
            icon: Icons.grid_on_rounded,
            label: 'Board',
            value: 'Board ${game.boardNr}',
          ),
          SizedBox(height: 12.h),
        ],
        // Opening info from PGN
        ..._buildOpeningInfoRows(),
        // Description
        if (aboutModel.description.isNotEmpty) ...[
          Text(
            aboutModel.description,
            style: AppTypography.textSmRegular.copyWith(
              color: context.colors.textPrimary.withValues(alpha: 0.7),
            ),
          ),
          SizedBox(height: 16.h),
        ],
        // Info rows
        if (aboutModel.timeControl.isNotEmpty) ...[
          _EventInfoRow(
            icon: Icons.access_time_rounded,
            label: 'Time Control',
            value: StringUtils.capitalizeWords(aboutModel.timeControl),
          ),
          SizedBox(height: 12.h),
        ],
        if (aboutModel.date.isNotEmpty) ...[
          _EventInfoRow(
            icon: Icons.calendar_today_rounded,
            label: 'Date',
            value: aboutModel.date,
          ),
          SizedBox(height: 12.h),
        ],
        if (aboutModel.location.isNotEmpty)
          _buildLocationRow(aboutModel.location, locationService),
        // Players section with game players highlighted
        SizedBox(height: 16.h),
        Text(
          'Players',
          style: AppTypography.textSmMedium.copyWith(
            color: context.textInk(0.6),
          ),
        ),
        SizedBox(height: 8.h),
        // White player
        _buildPlayerRow(context, game.whitePlayer, 'White'),
        SizedBox(height: 8.h),
        // Black player
        _buildPlayerRow(context, game.blackPlayer, 'Black'),
        // Top players from tournament
        if (aboutModel.players.isNotEmpty) ...[
          SizedBox(height: 16.h),
          Text(
            'Top Players in Event',
            style: AppTypography.textSmMedium.copyWith(
              color: context.textInk(0.6),
            ),
          ),
          SizedBox(height: 8.h),
          Text(
            aboutModel.players
                .where((p) => p.rating != null)
                .take(4)
                .map((p) => p.displayName)
                .join(', '),
            style: AppTypography.textSmRegular.copyWith(
              color: context.colors.textPrimary,
            ),
          ),
        ],
        // Website button
        if (aboutModel.websiteUrl.isNotEmpty) ...[
          SizedBox(height: 20.h),
          GestureDetector(
            onTap: () => urlLauncher.launchCustomUrl(aboutModel.websiteUrl),
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 16.sp, vertical: 12.sp),
              decoration: BoxDecoration(
                color: kPrimaryColor.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8.sp),
                border: Border.all(color: kPrimaryColor.withValues(alpha: 0.3)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.language_rounded,
                    color: context.colors.accentText,
                    size: 18.sp,
                  ),
                  SizedBox(width: 8.w),
                  Text(
                    aboutModel.extractDomain(),
                    style: AppTypography.textSmMedium.copyWith(
                      color: context.colors.accentText,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        SizedBox(height: MediaQuery.of(context).viewPadding.bottom + 16.h),
      ],
    );
  }

  /// The event row, long-pressable into open / share / My Space when the
  /// event is a real broadcast the app can reopen. Otherwise [child] as is.
  Widget _eventFocus({
    required String eventName,
    required Widget child,
    AboutTourModel? about,
    String? groupBroadcastId,
    String? tourId,
    String? tourSlug,
    String? dates,
    FutureOr<void> Function()? onOpen,
  }) {
    // The event card's own shortcut when the group broadcast is known, so a
    // pin made here is the one the card and the event screen show.
    final draft =
        (about == null
            ? null
            : tournamentEventSpaceDraft(broadcast: null, about: about)) ??
        boardEventSpaceDraft(
          eventName: eventName,
          groupBroadcastId: groupBroadcastId,
          tourId: tourId,
          dates: dates,
        );
    if (draft == null) return child;
    return _GlassInfoFocusRow(
      onOpen: onOpen,
      actions: (rowContext, ref) => [
        if (onOpen != null)
          LibraryMenuAction(
            icon: Icons.open_in_new_rounded,
            label: 'Open event',
            onSelected: onOpen,
          ),
        if (boardShareEventAction(
              rowContext,
              eventName: eventName,
              groupBroadcastId: groupBroadcastId,
              tourId: tourId,
              tourSlug: tourSlug,
            )
            case final share?)
          share,
        labeledSpaceMenuAction(
          context: rowContext,
          ref: ref,
          draft: draft,
          addLabel: 'Add event to My Space',
          removeLabel: 'Remove event from My Space',
        ),
      ],
      child: child,
    );
  }

  /// The round row, long-pressable into "Add round to My Space" for a live
  /// broadcast game. Archive games keep the plain row.
  Widget _roundFocus({
    required Widget child,
    String? eventName,
    String? groupBroadcastId,
  }) {
    final draft = boardRoundSpaceDraft(
      game: game,
      groupBroadcastId: groupBroadcastId,
      eventName: eventName,
    );
    if (draft == null) return child;
    return _GlassInfoFocusRow(
      actions: (rowContext, ref) => [
        labeledSpaceMenuAction(
          context: rowContext,
          ref: ref,
          draft: draft,
          addLabel: 'Add ${spaceRoundLabelName(draft.title)} to My Space',
          removeLabel:
              'Remove ${spaceRoundLabelName(draft.title)} from My Space',
        ),
      ],
      child: child,
    );
  }

  Widget? _buildCountryFlag(String countryCode) {
    if (countryCode.isEmpty) return null;
    return CountryFlag.fromCountryCode(
      countryCode,
      theme: ImageTheme(width: 20.w, height: 14.h),
    );
  }

  // Online events have `location` set to a platform host (Chess.com,
  // lichess.org, tcec-chess.com, ...) rather than a city. Render those with
  // a globe icon and an "Online" label so the row stops looking like a
  // broken hyperlink with no flag.
  Widget _buildLocationRow(String location, LocationService locationService) {
    if (locationService.isOnlinePlatform(location)) {
      return _EventInfoRow(
        icon: Icons.language_rounded,
        label: 'Online',
        value: locationService.prettifyPlatformName(location),
      );
    }
    return _EventInfoRow(
      icon: Icons.location_on_rounded,
      label: 'Location',
      value: location,
      trailing: _buildCountryFlag(locationService.getCountryCode(location)),
    );
  }
}

class _EventInfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Widget? trailing;

  const _EventInfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: context.textInk(0.5), size: 18.sp),
        SizedBox(width: 10.w),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: AppTypography.textXsRegular.copyWith(
                  color: context.textInk(0.5),
                ),
              ),
              SizedBox(height: 2.h),
              Row(
                children: [
                  if (trailing != null) ...[trailing!, SizedBox(width: 6.w)],
                  Expanded(
                    child: Text(
                      value,
                      style: AppTypography.textSmMedium.copyWith(
                        color: context.colors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ===========================================================================
// NAG picker — manual annotation entry. The user long-presses a move chip,
// taps "Annotate", then sees this sheet. Three groups (quality / evaluation /
// observation), one slot per group; tap to toggle. State changes propagate
// live through the chess board provider so the move list and on-board badge
// update instantly without closing the sheet.
// ===========================================================================

class _NagPickerSheet extends ConsumerWidget {
  static const List<int> _qualityNags = manualQualityNags;
  static const List<int> _evaluationNags = [
    14,
    15,
    16,
    17,
    18,
    19,
    10,
    13,
    22,
    44,
  ];
  static const List<int> _observationNags = [146, 140, 36, 40, 132, 32, 138];

  final String moveText;
  final ChessBoardProviderParams params;
  final String pointerId;

  const _NagPickerSheet({
    required this.moveText,
    required this.params,
    required this.pointerId,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Only this move's glyphs: the board state also changes with every
    // engine line and clock tick, and the open sheet need not rebuild then.
    final activeNags = ref
        .watch(
          chessBoardScreenProviderNew(
            params,
          ).select((state) => _NagList(state.valueOrNull?.moveNags[pointerId])),
        )
        .nags;
    final notifier = ref.read(chessBoardScreenProviderNew(params).notifier);
    final activeSet = activeNags.toSet();

    // The popups' frosted glass, down to the screen's bottom edge; the safe
    // area keeps the content where it was.
    return ChessSheetGlass(
      radius: 20.sp,
      lip: false,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(20.sp, 8.sp, 20.sp, 18.sp),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Icon(
                    Icons.label_important_outline_rounded,
                    size: 16.sp,
                    color: context.isLightTheme
                        ? context.colors.success
                        : const Color(0xFF22AC38),
                  ),
                  SizedBox(width: 6.sp),
                  Text(
                    'Annotate',
                    style: AppTypography.textSmMedium.copyWith(
                      color: context.textInk(0.55),
                      letterSpacing: 1.2,
                      fontSize: 11.sp,
                    ),
                  ),
                  SizedBox(width: 8.sp),
                  Expanded(
                    child: Text(
                      moveText,
                      style: AppTypography.textMdBold.copyWith(
                        color: context.colors.textPrimary,
                        fontSize: 16.sp,
                        letterSpacing: -0.2,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (activeNags.isNotEmpty)
                    _NagPickerClearButton(
                      onTap: () {
                        HapticFeedback.lightImpact();
                        notifier.clearMoveNags(pointerId);
                      },
                    ),
                  SizedBox(width: 6.sp),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Done',
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      Navigator.of(context).pop();
                    },
                    icon: Icon(
                      Icons.check_rounded,
                      size: 18.sp,
                      color: context.colors.textPrimary.withValues(alpha: 0.82),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 14.sp),
              _NagGroup(
                nags: _qualityNags,
                activeSet: activeSet,
                onTap: (nag) {
                  HapticFeedback.selectionClick();
                  notifier.toggleMoveNag(pointerId: pointerId, nag: nag);
                },
              ),
              SizedBox(height: 14.sp),
              _NagGroup(
                nags: _evaluationNags,
                activeSet: activeSet,
                onTap: (nag) {
                  HapticFeedback.selectionClick();
                  notifier.toggleMoveNag(pointerId: pointerId, nag: nag);
                },
              ),
              SizedBox(height: 14.sp),
              _NagGroup(
                nags: _observationNags,
                activeSet: activeSet,
                onTap: (nag) {
                  HapticFeedback.selectionClick();
                  notifier.toggleMoveNag(pointerId: pointerId, nag: nag);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A row of the event info sheet that long-presses into the shared focus
/// menu, as [BoardInfoFocusRow] does, on the glass sheet: the plate of the
/// sheet's colour the row lifts on is drawn in the lifted copy only.
///
/// [BoardInfoFocusRow] paints that plate in place too, where an opaque sheet
/// of the same colour hid it. The glass only averages to that colour (it
/// carries the frost of the page behind, its grain and its sheen), so in
/// place the plate would read as a card around every row.
class _GlassInfoFocusRow extends ConsumerWidget {
  const _GlassInfoFocusRow({
    required this.actions,
    required this.child,
    this.onOpen,
  });

  final List<LibraryMenuAction> Function(BuildContext context, WidgetRef ref)
  actions;
  final Widget child;

  /// Tapping the lifted row. The menu closes first.
  final FutureOr<void> Function()? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = onOpen;
    final surface = context.colors.surface;
    return CardContextMenu(
      actions: (rowContext) => actions(rowContext, ref),
      onPreviewTap: open == null ? null : () => unawaited(Future.sync(open)),
      previewBuilder: (_) => MenuPreviewSurface(color: surface, child: child),
      child: child,
    );
  }
}

/// One move's annotation glyphs, equal by content: the board state rebuilds
/// the list on every emission, and the picker only cares when it changes.
@immutable
class _NagList {
  const _NagList(List<int>? nags) : nags = nags ?? const <int>[];

  final List<int> nags;

  @override
  bool operator ==(Object other) =>
      other is _NagList && listEquals(other.nags, nags);

  @override
  int get hashCode => Object.hashAll(nags);
}

class _NagPickerClearButton extends StatelessWidget {
  final VoidCallback onTap;
  const _NagPickerClearButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 9.sp, vertical: 5.sp),
        decoration: BoxDecoration(
          color: context.colors.textPrimary.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.close_rounded,
              size: 12.sp,
              color: context.colors.textPrimary.withValues(alpha: 0.7),
            ),
            SizedBox(width: 3.sp),
            Text(
              'Clear',
              style: AppTypography.textXsMedium.copyWith(
                color: context.colors.textPrimary.withValues(alpha: 0.7),
                fontSize: 11.sp,
                letterSpacing: 0.2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NagGroup extends StatelessWidget {
  final List<int> nags;
  final Set<int> activeSet;
  final void Function(int nag) onTap;

  const _NagGroup({
    required this.nags,
    required this.activeSet,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    // The row of marks is the whole group: the labels and the hints above it
    // ("Quality — How good was the move?") repeated what the glyphs already
    // say and cost the sheet the height that kept it off the board.
    return Wrap(
      spacing: 8.sp,
      runSpacing: 8.sp,
      children: [
        for (final nag in nags)
          _NagChip(
            nag: nag,
            isActive: activeSet.contains(nag),
            onTap: () => onTap(nag),
          ),
      ],
    );
  }
}

class _NagChip extends StatelessWidget {
  final int nag;
  final bool isActive;
  final VoidCallback onTap;

  const _NagChip({
    required this.nag,
    required this.isActive,
    required this.onTap,
  });

  Widget _qualityChip(
    BuildContext context,
    NagDisplay display,
    String? badgeAsset,
  ) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: 46.sp,
        height: 38.sp,
        child: Center(
          child: AnimatedScale(
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
            scale: isActive ? 1 : 0.94,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 140),
              curve: Curves.easeOutCubic,
              // Neighbours stay clearly readable: the selected mark reads by
              // its full weight and slight lift, not by dimming the rest away.
              opacity: isActive ? 1 : 0.78,
              child: badgeAsset != null
                  ? SvgPicture.asset(
                      badgeAsset,
                      width: 30.sp,
                      height: 30.sp,
                      fit: BoxFit.contain,
                    )
                  : Container(
                      width: 30.sp,
                      height: 30.sp,
                      // `!?` and `□` have no drawn badge, so the mark is
                      // built here in the same silhouette the assets use —
                      // three rounded corners, one nearly square at the
                      // bottom-left — with the glyph in white on the
                      // glyph's own colour, so it stays legible in both
                      // themes and sits in the row as an equal.
                      decoration: BoxDecoration(
                        color: display.color,
                        borderRadius: BorderRadius.only(
                          topLeft: Radius.circular(9.sp),
                          topRight: Radius.circular(9.sp),
                          bottomRight: Radius.circular(9.sp),
                          bottomLeft: Radius.circular(1.5.sp),
                        ),
                      ),
                      child: Center(
                        child: Text(
                          display.symbol,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 15.sp,
                            color: labelOnFill(context, display.color),
                            fontWeight: FontWeight.w800,
                            height: 1.0,
                            letterSpacing: -0.4,
                          ),
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final display = getNagDisplay(nag);
    if (display == null) return const SizedBox.shrink();

    // The quality row shows the reader the mark they are about to attach — the
    // same badge the board, the notation list and the exported PGN will carry.
    // The assets paint their own gradient square, so the marks are drawn bare:
    // a tile behind them would nest a second surface inside the first, and it
    // would make the two unbadged glyphs (`!?`, `□`) the odd ones out. So the
    // whole row is bare, badge or glyph, and selection reads as full weight
    // against its dimmed neighbours.
    if (display.isQuality) {
      final badgeAsset = annotationTypeForQualityNag(nag)?.iconAssetPath;
      final name = qualityNagName(nag);
      // Badges carry no text, and three of them (star, broken heart, book)
      // are new here: name each for long-press and screen readers.
      return Semantics(
        button: true,
        selected: isActive,
        label: name,
        excludeSemantics: true,
        child: Tooltip(
          message: name ?? display.symbol,
          child: _qualityChip(context, display, badgeAsset),
        ),
      );
    }

    final isLight = context.isLightTheme;
    final activeBg = display.color;
    final inactiveBg = display.color.withValues(alpha: isLight ? 0.10 : 0.16);
    // Paper: the pale slate/observation hues vanish at 45%, so the edge and
    // glyph take the same hue darkened to AA against the tinted well.
    final inactiveWell = Color.alphaBlend(
      inactiveBg,
      context.colors.background,
    );
    final inactiveBorder = isLight
        ? legibleHueInk(
            context,
            display.color,
            minContrast: 3,
            on: inactiveWell,
          )
        : display.color.withValues(alpha: 0.60);
    final inactiveInk = isLight
        ? nagInk(context, display, on: inactiveWell)
        // Dark: the slate and observation greys are already quiet hues, and
        // dimming them again left the row unreadable. Lift them toward white
        // so every glyph is legible before it is picked.
        : Color.lerp(display.color, Colors.white, 0.34)!;
    final width = display.symbol.length > 1 ? 50.sp : 42.sp;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOutCubic,
        width: width,
        height: 38.sp,
        decoration: BoxDecoration(
          color: isActive ? activeBg : inactiveBg,
          borderRadius: BorderRadius.circular(10.sp),
          border: Border.all(
            color: isActive
                ? Colors.white.withValues(alpha: 0.25)
                : inactiveBorder,
            width: 1,
          ),
          boxShadow: isActive && !isLight
              ? [
                  BoxShadow(
                    color: display.color.withValues(alpha: 0.45),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  ),
                ]
              : const [],
        ),
        child: Center(
          child: Text(
            display.symbol,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: display.symbol.length > 1 ? 14.sp : 17.sp,
              color: isActive
                  ? labelOnFill(context, display.color)
                  : inactiveInk,
              fontWeight: FontWeight.w800,
              height: 1.0,
              letterSpacing: -0.2,
            ),
          ),
        ),
      ),
    );
  }
}

/// The engine column's width from which Both splits side by side, as the
/// desktop app's engine panel does (`dualAnalysisMinWidth`).
const double _bothSideBySideMinWidth = 480;

/// Both on a wide board: Toby Predicts left, Stockfish right, each half
/// named once above its lines, one quiet rule between them.
class _BothEnginesSplit extends StatelessWidget {
  const _BothEnginesSplit({required this.toby, required this.stockfish});

  final Widget toby;
  final Widget stockfish;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    Widget label(String text) => Padding(
      padding: EdgeInsets.fromLTRB(12.sp, 2.h, 12.sp, 4.h),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTypography.textXsMedium.copyWith(
          color: colors.textSecondary,
        ),
      ),
    );
    return Row(
      key: const ValueKey('board-engine-split'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Semantics(
            container: true,
            label: 'Toby lines',
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [label('Toby Predicts'), toby],
            ),
          ),
        ),
        Expanded(
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: BorderDirectional(
                start: BorderSide(color: colors.divider),
              ),
            ),
            child: Semantics(
              key: const ValueKey('board-stacked-stockfish-lines'),
              container: true,
              label: 'Stockfish lines',
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [label('Stockfish'), stockfish],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
