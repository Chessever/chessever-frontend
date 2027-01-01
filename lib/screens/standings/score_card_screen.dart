import 'package:chessever2/screens/head_to_head/head_to_head_links.dart';
import 'package:chessever2/services/in_app_messaging/surface.dart';
import 'package:chessever2/widgets/star_notifications.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_category.dart';
import 'package:chessever2/widgets/paywall/premium_game_access.dart';
import 'dart:math' as math;
import 'package:chessever2/e2e/e2e_ids.dart';
import 'package:chessever2/providers/player_backfill_provider.dart';
import 'package:chessever2/screens/library/widgets/library_context_menu.dart';
import 'package:chessever2/screens/chessboard/utils/game_share_utils.dart'
    show buildGameShareUrl;
import 'package:chessever2/screens/my_prep/providers/prep_downloaded_photo.dart';
import 'package:chessever2/screens/my_space/models/space_shortcut.dart';
import 'package:chessever2/screens/player_profile/utils/player_menu_actions.dart';
import 'package:chessever2/screens/standings/performance/performance_card.dart';
import 'package:chessever2/screens/standings/performance/performance_event.dart';
import 'package:chessever2/screens/standings/performance/performance_list.dart';
import 'package:chessever2/screens/standings/performance/performance_look.dart';
import 'package:chessever2/screens/standings/performance/performance_picture.dart';
import 'package:chessever2/screens/standings/performance/performance_story.dart';
import 'package:chessever2/screens/standings/performance/performance_top.dart';
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/widgets/card_context_menu.dart';
import 'package:chessever2/widgets/space_shortcut_drafts.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/screens/standings/providers/player_ratings_provider.dart'
    show AllRatingsRequest, allRatingsProvider;
import 'package:chessever2/screens/standings/providers/twic_scorecard_event_games_provider.dart';
import 'package:chessever2/screens/standings/providers/player_utils_provider.dart';
import 'package:chessever2/screens/standings/providers/scorecard_combined_games_provider.dart';
import 'package:chessever2/screens/standings/utils/fide_rating_change.dart';
import 'package:chessever2/screens/standings/utils/player_event_share_utils.dart';
import 'package:chessever2/screens/standings/widget/scoreboard_card_widget.dart';
import 'package:chessever2/screens/standings/widgets/player_event_share_image_card.dart';
import 'package:chessever2/screens/standings/widgets/scorecard_player_avatar.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/event_online_ratings.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/what_to_watch_games.dart'
    show isChessComGame;
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart'
    show tourDetailScreenProvider;
import 'package:chessever2/screens/tour_detail/player_tour/player_tour_screen_provider.dart';
import 'package:chessever2/screens/player_profile/widgets/lifted_row_menu.dart';
import 'package:chessever2/screens/player_profile/widgets/performance_stats_row.dart';
import 'package:chessever2/services/fide_photo_service.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/broadcast_custom_scoring.dart';
import 'package:chessever2/utils/consultation_pair_registry.dart';
import 'package:chessever2/utils/consultation_pairs.dart';
import 'package:chessever2/utils/fide_time_control_pool.dart';
import 'package:chessever2/utils/location_service_provider.dart';
import 'package:chessever2/utils/png_asset.dart';
import 'package:chessever2/utils/online_ratings.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/text_scale.dart';
import 'package:chessever2/widgets/consultation_pair_label.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:chessever2/widgets/time_control_glyph.dart';
import 'package:smooth_sheets/smooth_sheets.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/chessboard/widgets/smooth_sheet_config.dart';
import 'package:chessever2/screens/chessboard/widgets/chess_board_from_fen_new.dart'
    show showGameShareOverlay;
import 'package:chessever2/screens/tour_detail/games_tour/utils/game_space_shortcut.dart';
import 'package:chessever2/screens/tour_detail/games_tour/widgets/game_card_wrapper/game_card_wrapper_provider.dart';
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/utils/favorite_constants.dart';
import 'package:chessever2/widgets/paywall/premium_paywall_sheet.dart';
import 'package:chessever2/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever2/screens/player_profile/player_profile_screen.dart';
import 'package:chessever2/utils/svg_asset.dart';
import 'package:chessever2/utils/favorite_limit_guard.dart';
import 'package:chessever2/widgets/auth/auth_upgrade_sheet.dart';
import 'package:chessever2/widgets/svg_widget.dart';
import 'package:chessever2/utils/share_card.dart';
import 'package:chessever2/utils/share_poster.dart';
import 'package:chessever2/widgets/player_name_share_target.dart';
import 'package:chessever2/widgets/paywall/past_event_access.dart';
import 'package:motor/motor.dart';

final selectedPlayerProvider = StateProvider<PlayerStandingModel?>(
  (ref) => null,
);

/// Provider to store the current games context for ScoreCardScreen.
/// This allows the screen to display games from the correct source (favorites, countrymen, etc.)
/// instead of falling back to fetching all player games globally.
final scoreCardGamesContextProvider = StateProvider<List<GamesTourModel>?>(
  (ref) => null,
);

/// Explicit flag to indicate whether ScoreCardScreen should display event context.
/// This is set by the navigation source (ChessBoard player tap, Favorites tabs, etc.)
/// to explicitly control whether performance/score/rating should be calculated
/// and whether games should show round numerization.
///
/// - true: Games are from a specific event (tournament), show round numbers, calculate stats
/// - false: Games are from player's full history, no round numbers, show "-" for stats
final scoreCardHasEventContextProvider = StateProvider<bool>((ref) => false);

/// Source context used when opening PlayerProfileScreen from scorecard.
/// Defaults to Supabase to preserve existing flows.
final scoreCardPlayerProfileDataSourceProvider =
    StateProvider<PlayerProfileDataSource>(
      (ref) => PlayerProfileDataSource.supabase,
    );

/// The standings the open score card pages through and looks opponents up in:
/// the selected category's, or, for a card opened from another category of a
/// Combined event (a Combined standings row or game), that category's own.
/// Without this a player of Group B could not be swiped from, and their
/// opponents would open as bare names, whenever Group A was the one selected.
final scoreCardStandingsProvider =
    Provider.autoDispose<AsyncValue<List<PlayerStandingModel>>>((ref) {
      final gamesContext = ref.watch(scoreCardGamesContextProvider);
      final tourId = gamesContext == null || gamesContext.isEmpty
          ? ''
          : gamesContext.first.tourId.trim();
      if (tourId.isNotEmpty &&
          ref.watch(selectedBroadcastModelProvider) != null &&
          ref.watch(combinedOtherCategoryProvider(tourId))) {
        return ref.watch(categoryStandingsProvider(tourId));
      }
      return ref.watch(playerTourScreenProvider);
    });

enum ScoreCardSwipeDirection { previous, next }

/// The score card always hands the board an already-filtered player-game list.
/// Event context still controls player-detail behavior, while the independent
/// list policy prevents background hydration from replacing that player list
/// with every board from the tapped tournament.
({ChessboardView viewSource, BoardNavigationListPolicy listPolicy})
scoreCardGameNavigationContext({required bool hasEventContext}) => (
  viewSource: hasEventContext
      ? ChessboardView.tour
      : ChessboardView.favScorecard,
  listPolicy: BoardNavigationListPolicy.preserve,
);

bool _isSameStandingPlayer(PlayerStandingModel a, PlayerStandingModel b) {
  if (a.fideId != null && b.fideId != null) {
    return a.fideId == b.fideId;
  }
  if (a.gamebasePlayerId != null &&
      a.gamebasePlayerId!.isNotEmpty &&
      b.gamebasePlayerId != null &&
      b.gamebasePlayerId!.isNotEmpty) {
    return a.gamebasePlayerId == b.gamebasePlayerId;
  }
  return a.name == b.name;
}

int findScoreCardPlayerIndex(
  List<PlayerStandingModel> players,
  PlayerStandingModel selectedPlayer,
) {
  return players.indexWhere(
    (player) => _isSameStandingPlayer(player, selectedPlayer),
  );
}

/// Resolves the standings entry for a tapped opponent so the opened card
/// carries the event's score, rating change and rank instead of only the row's
/// PGN data. Falls back to a model built from the game row when the opponent is
/// not part of the current standings (TWIC events, partially hydrated lists).
PlayerStandingModel scoreCardOpponentTarget({
  required List<PlayerStandingModel> players,
  required String name,
  required String countryCode,
  required String? title,
  required int rating,
  int? fideId,
  String? gamebasePlayerId,
  String? team,
}) {
  final fallback = PlayerStandingModel(
    countryCode: countryCode,
    title: title == null || title.isEmpty ? null : title,
    name: name,
    score: rating,
    scoreChange: 0,
    matchScore: null,
    fideId: fideId,
    gamebasePlayerId: gamebasePlayerId,
    team: team,
  );
  final matchingIndex = findScoreCardPlayerIndex(players, fallback);
  if (matchingIndex >= 0) return players[matchingIndex];

  final normalizedName = name.trim().toLowerCase();
  for (final player in players) {
    if (player.name.trim().toLowerCase() == normalizedName) return player;
  }
  return fallback;
}

PlayerStandingModel? adjacentScoreCardPlayerForSwipe({
  required List<PlayerStandingModel> players,
  required PlayerStandingModel selectedPlayer,
  required ScoreCardSwipeDirection direction,
}) {
  if (players.length < 2) return null;
  final currentIndex = findScoreCardPlayerIndex(players, selectedPlayer);
  if (currentIndex < 0) return null;

  final targetIndex = switch (direction) {
    ScoreCardSwipeDirection.previous => currentIndex - 1,
    ScoreCardSwipeDirection.next => currentIndex + 1,
  };
  if (targetIndex < 0 || targetIndex >= players.length) return null;
  return players[targetIndex];
}

final playerGamesProvider = FutureProvider.autoDispose
    .family<List<GamesTourModel>, PlayerStandingModel>((ref, player) async {
      try {
        final gameRepo = ref.read(gameRepositoryProvider);

        List<dynamic> games = [];

        if (player.fideId != null) {
          try {
            games = await gameRepo.getGamesByFideId(
              player.fideId.toString(),
              limit: 50,
            );
          } catch (e) {
            debugPrint('Error fetching by fideId: $e');
          }
        }

        if (games.isEmpty) {
          games = await gameRepo.getGamesByPlayerName(player.name, limit: 50);
        }
        var allGames = games
            .map((game) => GamesTourModel.fromGame(game))
            .toList();

        // Sort by date (descending) - most recent games first
        final epochFallback = DateTime.fromMillisecondsSinceEpoch(0);
        allGames.sort((a, b) {
          final aTime = a.lastMoveTime ?? epochFallback;
          final bTime = b.lastMoveTime ?? epochFallback;
          return bTime.compareTo(aTime);
        });

        return allGames;
      } catch (e) {
        debugPrint('Error: $e');
        return [];
      }
    });

final _slugDelimiterRegex = RegExp(r'[-_]+');
final _whiteEloPgnPatterns = [
  RegExp(r'\[WhiteElo "(\d+(?:\.\d+)?)"\]'),
  RegExp(r'\[WhiteElo (\d+(?:\.\d+)?)\]'),
  RegExp(r'WhiteElo\s+(\d+(?:\.\d+)?)'),
];
final _blackEloPgnPatterns = [
  RegExp(r'\[BlackElo "(\d+(?:\.\d+)?)"\]'),
  RegExp(r'\[BlackElo (\d+(?:\.\d+)?)\]'),
  RegExp(r'BlackElo\s+(\d+(?:\.\d+)?)'),
];
final _scoreValuesRegex = RegExp(r'([0-9]+(?:\.[0-9]+)?)\s*/\s*([0-9]+)');
final _roundLabelPatterns = [
  RegExp(r'round[-\s]?(\d+)', caseSensitive: false),
  RegExp(r'rapid[-\s]?(\d+)', caseSensitive: false),
  RegExp(r'blitz[-\s]?(\d+)', caseSensitive: false),
  RegExp(r'^(\d+)$'),
  RegExp(r'r(\d+)', caseSensitive: false),
  RegExp(r'game[-\s]?(\d+)', caseSensitive: false),
];
final _knockoutRoundOfRegex = RegExp(r'round[-\s_]?of[-\s_]?(\d+)');
final _knockoutGameNrRegex = RegExp(r'game[-\s_]?(\d+)');
final _roundNumberPatterns = [
  ..._roundLabelPatterns,
  // Handle tiebreak, losers rounds with game numbers
  RegExp(r'tiebreak[-\s]?(\d+)', caseSensitive: false),
  RegExp(r'losers[-\s]?r?(\d+)', caseSensitive: false),
];

/// Turns a Lichess-style event slug (e.g. `45th-chess-olympiad-2024--open`)
/// into a readable title (`45th Chess Olympiad 2024 Open`). Used as the last
/// fallback for the shared event name when no broadcast/tour name is in hand,
/// so the share card shows the real event instead of a generic placeholder.
String? _humanizeEventSlug(String? slug) {
  if (slug == null) return null;
  final words = slug
      .split(_slugDelimiterRegex)
      .where((w) => w.isNotEmpty)
      .map((w) => w[0].toUpperCase() + w.substring(1))
      .toList();
  final title = words.join(' ').trim();
  return title.isEmpty ? null : title;
}

/// PageView host for the scorecard. Renders one [_ScoreCardPage] per player in
/// the current tournament standings so horizontal swipes feel continuous,
/// finger-tracked, rubber-banded and snapping, exactly like the chessboard's
/// game PageView, instead of the old discrete "flip to next player" gesture.
///
/// Always keeps a single [PageView] host (with [NeverScrollableScrollPhysics]
/// when fewer than two players are available) so loading standings never
/// unmounts and remounts the active page.
class ScoreCardScreen extends ConsumerStatefulWidget {
  const ScoreCardScreen({super.key});

  @override
  ConsumerState<ScoreCardScreen> createState() => _ScoreCardScreenState();
}

class _ScoreCardScreenState extends ConsumerState<ScoreCardScreen> {
  PageController? _pageController;
  int _currentPage = 0;
  PlayerStandingModel? _activePlayer;
  final _currentPageNotifier = ValueNotifier<int>(0);

  /// The reader keeps looking at the same thing from player to player.
  final _tab = ValueNotifier<PerformanceTab?>(null);

  @override
  void dispose() {
    _tab.dispose();
    _currentPageNotifier.dispose();
    _pageController?.dispose();
    super.dispose();
  }

  void _syncPageAfterFrame(int targetIndex, PlayerStandingModel targetPlayer) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final controller = _pageController;
      if (controller == null || !controller.hasClients) return;
      if (_activePlayer != null &&
          !_isSameStandingPlayer(_activePlayer!, targetPlayer)) {
        return;
      }
      final current = controller.page?.round();
      if (current != targetIndex) {
        controller.jumpToPage(targetIndex);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    inAppMessageRoutes.identify(context, 'scorecard');
    final hasSelectedPlayer = ref.watch(
      selectedPlayerProvider.select((p) => p != null),
    );
    if (!hasSelectedPlayer) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final initialSelected = ref.read(selectedPlayerProvider)!;
    final anchorPlayer = _activePlayer ?? initialSelected;
    final standingsPlayers = ref.watch(scoreCardStandingsProvider).valueOrNull;

    final anchorIndex = standingsPlayers == null
        ? -1
        : findScoreCardPlayerIndex(standingsPlayers, anchorPlayer);
    final canPage =
        standingsPlayers != null &&
        standingsPlayers.length >= 2 &&
        anchorIndex >= 0;
    final pagePlayers = canPage
        ? standingsPlayers
        : <PlayerStandingModel>[
            anchorIndex >= 0 ? standingsPlayers![anchorIndex] : anchorPlayer,
          ];
    final resolvedIndex = canPage ? anchorIndex : 0;

    if (_pageController == null) {
      _currentPage = resolvedIndex;
      _currentPageNotifier.value = resolvedIndex;
      _activePlayer = pagePlayers[resolvedIndex];
      _pageController = PageController(initialPage: resolvedIndex);
    } else if (_currentPage != resolvedIndex) {
      // Reconcile the page index by player identity when standings load or
      // live results reorder the table.
      _currentPage = resolvedIndex;
      _currentPageNotifier.value = resolvedIndex;
      _activePlayer = pagePlayers[resolvedIndex];
      _syncPageAfterFrame(resolvedIndex, pagePlayers[resolvedIndex]);
    } else {
      _activePlayer = pagePlayers[resolvedIndex];
    }

    // External selection changes (player-picker sheet, next-player link,
    // favorite flows) update selectedPlayerProvider directly. Animate the page
    // to match without rebuilding the PageView host on our own swipes.
    ref.listen<PlayerStandingModel?>(selectedPlayerProvider, (_, next) {
      if (next == null) return;
      if (_activePlayer != null &&
          _isSameStandingPlayer(_activePlayer!, next)) {
        return;
      }
      final idx = findScoreCardPlayerIndex(pagePlayers, next);
      if (canPage && idx >= 0) {
        _activePlayer = pagePlayers[idx];
        if (idx == _currentPage) return;
        _currentPage = idx;
        _currentPageNotifier.value = idx;
        final controller = _pageController;
        if (controller != null && controller.hasClients) {
          controller.animateToPage(
            idx,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeInOut,
          );
        }
        return;
      }
      setState(() {
        _activePlayer = next;
        _currentPage = 0;
        _currentPageNotifier.value = 0;
      });
    });

    return PageView.builder(
      controller: _pageController,
      physics: canPage ? null : const NeverScrollableScrollPhysics(),
      itemCount: pagePlayers.length,
      onPageChanged: (page) {
        if (page < 0 || page >= pagePlayers.length) return;
        _currentPage = page;
        _activePlayer = pagePlayers[page];
        _currentPageNotifier.value = page;
        // Sync the shared selection so the app bar, sheet and share flows all
        // reflect the swiped-to player without rebuilding this host.
        ref.read(selectedPlayerProvider.notifier).state = pagePlayers[page];
      },
      itemBuilder: (context, index) {
        return _ScoreCardPage(
          player: pagePlayers[index],
          tab: _tab,
          nextPlayer: canPage ? pagePlayers.elementAtOrNull(index + 1) : null,
          isActive: true,
          activePage: _currentPageNotifier,
          pageIndex: index,
        );
      },
    );
  }
}

/// A single player's scorecard page. Rendered directly (single-player contexts)
/// or as one page inside [ScoreCardScreen]'s PageView.
class _ScoreCardPage extends HookConsumerWidget {
  const _ScoreCardPage({
    required this.player,
    required this.tab,
    this.nextPlayer,
    this.isActive = true,
    this.activePage,
    this.pageIndex,
    this.isSheet = false,
    this.onOpponentSelected,
    this.scrollController,
  });

  /// The standings player this page renders. In the PageView this is the
  /// per-index player; swipe navigation is driven by the parent PageView, not
  /// by this widget.
  final PlayerStandingModel player;

  /// The open tab of the performance card; the owner keeps it when the player
  /// changes.
  final ValueNotifier<PerformanceTab?> tab;

  /// Who a swipe to the left opens, for the link at the end of the card.
  final PlayerStandingModel? nextPlayer;

  /// Whether this is the currently-visible page. Off-screen neighbour pages
  /// (which the PageView pre-builds) must not arm the screenshot-share nudge,
  /// or a single screenshot would trigger multiple nudges.
  final bool isActive;

  /// Optional page-index listenable from [ScoreCardScreen] so active state
  /// changes on swipe without rebuilding [_ScoreCardPage].
  final ValueListenable<int>? activePage;
  final int? pageIndex;

  /// Whether this page is rendered inside [showOpponentScoreCardSheet]. The
  /// sheet owns its own dismissal affordance, so the app bar closes instead of
  /// popping back.
  final bool isSheet;

  /// Called when an opponent's name is tapped. Null on the root screen, where
  /// the tap opens the opponent's card in a bottom sheet; the sheet passes a
  /// handler so a nested tap swaps its card in place instead of stacking.
  final ValueChanged<PlayerStandingModel>? onOpponentSelected;

  /// Controller for this page's vertical scroll view. The opponent sheet
  /// passes the controller [DraggableScrollableSheet] hands out so sheet and
  /// list share one gesture chain: with the list at the top a downward drag
  /// pulls the sheet down (and dismisses it), anywhere else it scrolls.
  final ScrollController? scrollController;

  double? _extractRatingFromPGN(String? pgn, bool isWhite) {
    if (pgn == null || pgn.isEmpty) return null;

    final patterns = isWhite ? _whiteEloPgnPatterns : _blackEloPgnPatterns;

    for (final pattern in patterns) {
      final match = pattern.firstMatch(pgn);
      if (match != null && match.group(1) != null) {
        final rating = double.tryParse(match.group(1)!);
        if (rating != null && rating > 0) {
          return rating;
        }
      }
    }
    return null;
  }

  // Get player rating from game. `isWhite` must be resolved by the caller
  // (via fide/fuzzy-name matching) since some broadcasts emit the same
  // player under different name spellings across rounds.
  double _getPlayerRatingForSide(GamesTourModel game, bool isWhite) {
    final playerCard = isWhite ? game.whitePlayer : game.blackPlayer;

    if (playerCard.rating > 0) {
      return playerCard.rating.toDouble();
    }

    final pgnRating = _extractRatingFromPGN(game.pgn, isWhite);
    if (pgnRating != null && pgnRating > 0) {
      return pgnRating;
    }

    // Missing Elo is not a rated 1500 player. Leave the change unavailable so
    // an incomplete calculation cannot replace the source's event total.
    return 0;
  }

  // Calculate FIDE Elo rating change.
  // Pass [fideK] from `chess_players` for the event's time control to use
  // FIDE's published K; retain the rating published with this event's game.
  double _calculateFideRatingChange(
    double playerRating,
    double opponentRating,
    GameStatus gameStatus,
    bool isWhite,
    GamesTourModel game, {
    int? fideK,
    String? ratingPool,
  }) {
    double actualScore;

    switch (gameStatus) {
      case GameStatus.whiteWins:
        actualScore = isWhite ? 1.0 : 0.0;
        break;
      case GameStatus.blackWins:
        actualScore = isWhite ? 0.0 : 1.0;
        break;
      case GameStatus.draw:
        actualScore = 0.5;
        break;
      default:
        return 0;
    }

    final effectivePlayerRating = playerRating;
    final playerTitle = isWhite
        ? game.whitePlayer.title
        : game.blackPlayer.title;
    final fallbackKFactor = scoreCardFallbackKFactorForSelectedRating(
      effectivePlayerRating,
      title: playerTitle,
      timeControl: ratingPool ?? ratingPoolForGame(game),
    );

    return calculateFideRatingChange(
      playerRating: effectivePlayerRating,
      opponentRating: opponentRating,
      actualScore: actualScore,
      kFactor: fideK ?? fallbackKFactor,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedPlayer = this.player;
    final gamesContext = ref.watch(scoreCardGamesContextProvider);
    final String? contextTourId =
        gamesContext != null && gamesContext.isNotEmpty
        ? gamesContext.first.tourId
        : null;
    final contextEvent = contextTourId?.trim();
    // A pair side (`tours.info.consultationPairs`): every member is shown,
    // and each opens by their own FIDE id. Null for every 1v1 player.
    final pair = _scorecardConsultationPair(
      ref,
      selectedPlayer.name,
      contextEvent,
    );

    // A pair side of this tour is never backfilled or rated by its name.
    final player = watchBackfilledStandingPlayer(
      ref,
      selectedPlayer,
      pair: pair,
    );

    // FIDE per-time-control rating + K-factor for the selected player.
    // Used to drive correct Elo change calculations: a 2410 standard player
    // can have K=10 standard but K=40 rapid (e.g. U18 with rapid_rating < 2300),
    // so we must match the K to the event's time control, not guess.
    final playerRatingsAsync = ref.watch(
      allRatingsProvider(
        AllRatingsRequest(
          fideId: player.fideId,
          playerName: player.name,
          searchByName: pair == null,
        ),
      ),
    );
    final playerRatings = playerRatingsAsync.valueOrNull;

    final selectedBroadcast = ref.watch(selectedBroadcastModelProvider);
    final explicitEventContext = ref.watch(scoreCardHasEventContextProvider);
    final profileDataSource = ref.watch(
      scoreCardPlayerProfileDataSourceProvider,
    );

    List<GamesTourModel> allGames = [];
    bool isLoadingGames = false;

    // Determine event context from explicit flag or selectedBroadcast
    // - selectedBroadcast != null: definitely has event context (tournament view)
    // - explicitEventContext: set by navigation source (ChessBoard player tap with filtered games)
    final bool hasEventContext =
        selectedBroadcast != null || explicitEventContext;
    final playerGamebaseId = player.gamebasePlayerId?.trim();
    // Always prefer explicit game context tourId when present.
    // This avoids stale selectedBroadcast races causing false empty state.
    final bool hasExplicitContextEvent =
        hasEventContext && contextEvent != null && contextEvent.isNotEmpty;
    final bool shouldFetchFullTwicEventGames =
        hasExplicitContextEvent &&
        profileDataSource == PlayerProfileDataSource.twic &&
        playerGamebaseId != null &&
        playerGamebaseId.isNotEmpty;
    final bool shouldFetchFullEventGames =
        hasExplicitContextEvent &&
        profileDataSource != PlayerProfileDataSource.twic;

    // Opened from a Combined game of a category other than the selected one:
    // the merged tournament provider below only holds the selected category,
    // where this player has no game. Load the game's own category instead.
    final bool isOtherCombinedCategory =
        shouldFetchFullEventGames &&
        selectedBroadcast != null &&
        ref.watch(combinedOtherCategoryProvider(contextEvent));

    final fromHome =
        hasExplicitContextEvent &&
        profileDataSource == PlayerProfileDataSource.supabase &&
        ref.watch(chessboardViewFromProviderNew) == ChessboardView.forYou;
    final homeCategories = fromHome
        ? ref.watch(homeScorecardCombinedCategoriesProvider(contextEvent))
        : null;
    final openCategories =
        !fromHome &&
            selectedBroadcast != null &&
            profileDataSource == PlayerProfileDataSource.supabase &&
            ref.watch(combinedTabActiveProvider)
        ? ref.watch(combinedCategoriesProvider)
        : CombinedCategories.none;
    final categories = fromHome
        ? homeCategories?.valueOrNull ?? CombinedCategories.none
        : openCategories;
    final playerKey = ScoreCardPlayerKey(
      name: player.name,
      fideId: player.fideId,
    );
    final isCombined =
        categories.canCombine &&
        (fromHome ||
            contextEvent == null ||
            categories.tourIds.contains(contextEvent));
    final combinedSlice = isCombined
        ? ref.watch(
            scoreCardCombinedPlayerSliceProvider((
              categories: categories,
              player: playerKey,
              fromHome: fromHome,
            )),
          )
        : null;
    final stageLabels = combinedSlice?.stageLabels ?? const <String, String>{};
    final roundNames = combinedSlice?.roundNames ?? const <String, String>{};
    String? formatForGame(GamesTourModel game) => scorecardFormatForGame(
      game,
      roundName: roundNames[game.roundId],
      stageName:
          stageLabels[game.tourId] ??
          (game.tourSlug?.toLowerCase().contains('tiebreak') == true
              ? game.tourSlug
              : null),
    );
    final stageOrder = {
      for (final (index, id) in stageLabels.keys.indexed) id: index,
    };
    var homeCatalogComplete = !fromHome;
    Set<String>? precomputedPools;
    String? playerGamesSignature;

    if (combinedSlice != null) {
      // Home opens without a settled event snapshot. Avoid showing an older
      // stage as the first group before the remaining catalogs resolve.
      allGames = combinedSlice.games;
      isLoadingGames = combinedSlice.isLoading;
      precomputedPools = combinedSlice.visiblePools;
      playerGamesSignature = combinedSlice.signature;
    } else if (homeCategories?.isLoading == true) {
      isLoadingGames = true;
    } else if (shouldFetchFullTwicEventGames) {
      // TWIC event context: fetch full player event history from backend.
      final request = TwicScorecardEventGamesRequest(
        playerId: playerGamebaseId,
        event: contextEvent,
      );
      final twicEventGamesAsync = ref.watch(
        twicScorecardEventGamesProvider(request),
      );
      allGames = twicEventGamesAsync.when(
        data: (games) => games.isNotEmpty ? games : (gamesContext ?? []),
        loading: () {
          isLoadingGames = true;
          return gamesContext ?? [];
        },
        error: (_, __) => gamesContext ?? [],
      );
    } else if (selectedBroadcast != null && !isOtherCombinedCategory) {
      // Tournament broadcast context: use the player-scoped merged slice so
      // unrelated board moves and clock ticks never rebuild this page.
      final mergedSlice = ref.watch(
        scoreCardMergedPlayerSliceProvider(playerKey),
      );
      allGames = mergedSlice.games;
      isLoadingGames = mergedSlice.isLoading;
      precomputedPools = mergedSlice.visiblePools;
      playerGamesSignature = mergedSlice.signature;
    } else if (isOtherCombinedCategory) {
      // The game's own category, with the other pages of a board-paginated
      // tournament merged in, scoped to this player.
      final categorySlice = ref.watch(
        scoreCardCategoryPlayerSliceProvider((
          tourId: contextEvent,
          player: playerKey,
        )),
      );
      if (categorySlice.hasData && categorySlice.games.isNotEmpty) {
        allGames = categorySlice.games;
        precomputedPools = categorySlice.visiblePools;
        playerGamesSignature = categorySlice.signature;
      } else {
        isLoadingGames = categorySlice.isLoading;
        allGames = gamesContext ?? [];
      }
    } else if (shouldFetchFullEventGames) {
      // Non-broadcast event context (e.g. For You, Countryman): fetch full
      // event games by tourId scoped to this player.
      final tourSlice = ref.watch(
        scoreCardTourPlayerSliceProvider((
          tourId: contextEvent,
          player: playerKey,
        )),
      );
      if (tourSlice.complete) {
        homeCatalogComplete = true;
        if (tourSlice.games.isNotEmpty) {
          allGames = tourSlice.games;
          precomputedPools = tourSlice.visiblePools;
          playerGamesSignature = tourSlice.signature;
        } else {
          allGames = gamesContext ?? [];
        }
      } else if (tourSlice.isLoading) {
        isLoadingGames = true;
        allGames = fromHome ? [] : (gamesContext ?? []);
      } else {
        allGames = gamesContext ?? [];
      }
    } else if (gamesContext != null && gamesContext.isNotEmpty) {
      // Games context provided (from favorites, countrymen, player profile, etc.)
      // Use the provided games list directly
      allGames = gamesContext;
    } else {
      // No context available: fall back to fetching all player games
      final playerGamesAsync = ref.watch(playerGamesProvider(player));
      allGames = playerGamesAsync.when(
        data: (games) => games,
        loading: () {
          isLoadingGames = true;
          return [];
        },
        error: (_, __) => [],
      );
    }

    final playerUtils = ref.read(playerUtilsProvider);

    // Filter games for the selected player
    final filteredGames = allGames.where((game) {
      // Use fideId matching when available (more reliable), fall back to name matching
      return playerUtils.isSamePlayerWithFideId(
            game.whitePlayer.name,
            player.name,
            fideId1: game.whitePlayer.fideId,
            fideId2: player.fideId,
          ) ||
          playerUtils.isSamePlayerWithFideId(
            game.blackPlayer.name,
            player.name,
            fideId1: game.blackPlayer.fideId,
            fideId2: player.fideId,
          );
    }).toList();

    // Deduplicate games by gameId, preferring entries with more complete data
    // This handles cases where the same game appears multiple times with different
    // data quality (e.g., one with rating=0 and one with actual rating)
    final gameById = <String, GamesTourModel>{};
    for (final game in filteredGames) {
      final existing = gameById[game.gameId];
      if (existing == null) {
        gameById[game.gameId] = game;
      } else {
        // Prefer the game with more complete opponent data
        final isWhite =
            game.whitePlayer.name == player.name ||
            playerUtils.isSamePlayerWithFideId(
              game.whitePlayer.name,
              player.name,
              fideId1: game.whitePlayer.fideId,
              fideId2: player.fideId,
            );
        final opponent = isWhite ? game.blackPlayer : game.whitePlayer;
        final existingIsWhite =
            existing.whitePlayer.name == player.name ||
            playerUtils.isSamePlayerWithFideId(
              existing.whitePlayer.name,
              player.name,
              fideId1: existing.whitePlayer.fideId,
              fideId2: player.fideId,
            );
        final existingOpponent = existingIsWhite
            ? existing.blackPlayer
            : existing.whitePlayer;

        // Calculate data quality score: rating > 0, federation not empty, title not empty
        int newScore = 0;
        int existingScore = 0;

        if (opponent.rating > 0) newScore += 2;
        if (opponent.countryCode.isNotEmpty) newScore += 1;
        if (opponent.title.isNotEmpty) newScore += 1;

        if (existingOpponent.rating > 0) existingScore += 2;
        if (existingOpponent.countryCode.isNotEmpty) existingScore += 1;
        if (existingOpponent.title.isNotEmpty) existingScore += 1;

        // Keep the entry with higher quality data
        if (newScore > existingScore) {
          gameById[game.gameId] = game;
        }
      }
    }
    final playerGames = gameById.values.toList();

    // A chess.com event is shown in chess.com ratings, as on its other pages.
    // The player and the opponents opened from here keep FIDE's.
    final online = hasEventContext && pair == null
        ? {
            for (final id in {
              for (final game in playerGames)
                if (isChessComGame(game.gameId)) game.tourId,
            })
              id: ?ref.watch(eventOnlineRatingsProvider(id)),
          }
        : const <String, EventOnlineRatings>{};
    double ratingIn(GamesTourModel game, bool isWhite) {
      final event = online[game.tourId];
      if (event == null) return _getPlayerRatingForSide(game, isWhite);
      final side = isWhite ? game.whitePlayer : game.blackPlayer;
      return (event.ratingIn(game.gameId, onlineRatingKey(side)) ?? 0)
          .toDouble();
    }

    double? changeIn(GamesTourModel game, bool isWhite) => online[game.tourId]
        ?.changeIn(
          game.gameId,
          onlineRatingKey(isWhite ? game.whitePlayer : game.blackPlayer),
        )
        ?.toDouble();
    // Sort games based on context using precomputed sort keys (Schwartzian
    // transform) so round regexes run once per game instead of O(N log N).
    final epochFallback = DateTime.fromMillisecondsSinceEpoch(0);
    if (hasEventContext) {
      final keyed =
          [
            for (final game in playerGames)
              (
                game: game,
                stage: isCombined ? (stageOrder[game.tourId] ?? 9999) : 0,
                round:
                    _extractRoundNumber(game.roundSlug) ??
                    _extractRoundNumber(game.roundId) ??
                    9999,
                board: game.boardNr ?? 9999,
                time: game.lastMoveTime ?? epochFallback,
              ),
          ]..sort((a, b) {
            if (isCombined && a.stage != b.stage) {
              return a.stage.compareTo(b.stage);
            }
            if (a.round != b.round) return a.round.compareTo(b.round);
            if (a.board != b.board) return a.board.compareTo(b.board);
            return a.time.compareTo(b.time);
          });
      for (var i = 0; i < keyed.length; i++) {
        playerGames[i] = keyed[i].game;
      }
    } else {
      final keyed = [
        for (final game in playerGames)
          (game: game, time: game.lastMoveTime ?? epochFallback),
      ]..sort((a, b) => b.time.compareTo(a.time));
      for (var i = 0; i < keyed.length; i++) {
        playerGames[i] = keyed[i].game;
      }
    }

    final nameParts = player.name.split(',');
    final initials = pair != null
        ? pair.members.first.initials
        : nameParts.length > 1
        ? '${nameParts[0].trim().isNotEmpty ? nameParts[0].trim()[0] : ''}'
              '${nameParts[1].trim().isNotEmpty ? nameParts[1].trim()[0] : ''}'
        : player.name.trim().isNotEmpty
        ? player.name.trim().substring(
            0,
            math.min(2, player.name.trim().length),
          )
        : '';

    // One for every event played, in their order, and named as its own games
    // name the player.
    final onlineRuns = [
      for (final game in {
        for (final game in playerGames) game.tourId: game,
      }.values)
        ?online[game.tourId]?.runOf(
          onlineRatingKey(
            playerUtils.isSamePlayerWithFideId(
                  game.whitePlayer.name,
                  player.name,
                  fideId1: game.whitePlayer.fideId,
                  fideId2: player.fideId,
                )
                ? game.whitePlayer
                : game.blackPlayer,
          ),
        ),
    ];
    final onlineRun = onlineRuns.isEmpty
        ? null
        : OnlineRatingRun(
            start: onlineRuns.first.start,
            now: onlineRuns.last.now,
          );

    // Calculate performance rating only when we have event context.
    // Without event context (e.g., from Favorites tab), we can't calculate meaningful performance
    int? performanceRating;
    double? eventScore;
    int? eventTotalGames;

    final visiblePools = <String>{};
    if (hasEventContext) {
      if (precomputedPools != null) {
        visiblePools.addAll(precomputedPools);
      } else {
        // Include scheduled formats from the relevant stage, even when a
        // player's games for a format were forfeited or not yet played.
        final playerTourIds = playerGames.map((game) => game.tourId).toSet();
        for (final game in allGames) {
          if (!playerTourIds.contains(game.tourId)) continue;
          final pool = formatForGame(game);
          if (pool != null) visiblePools.add(pool);
        }
      }
    }
    final mixedFormats = visiblePools.length > 1;
    final aboutMeta = ref.watch(
      tourDetailScreenProvider.select((state) {
        final model = state.valueOrNull?.aboutTourModel;
        if (model == null) return null;
        final matchingTour = state.valueOrNull?.tours
            .where((t) => t.tour.id == model.id)
            .firstOrNull;
        return (
          id: model.id,
          name: model.name,
          slug: model.slug,
          groupBroadcastId: model.groupBroadcastId,
          fideTc: matchingTour?.tour.info.fideTc,
          tc: matchingTour?.tour.info.tc,
        );
      }),
    );
    final initialTourPool =
        !isCombined &&
            selectedBroadcast != null &&
            (aboutMeta?.fideTc != null ||
                aboutMeta?.tc != null ||
                selectedBroadcast.timeControl != null)
        ? resolveTourFidePool(
            declared: aboutMeta?.fideTc,
            clockText: aboutMeta?.tc,
            eventLabel: selectedBroadcast.timeControl,
            sectionName: aboutMeta?.name,
          )
        : null;
    final eventFormatPool =
        !isLoadingGames &&
            (combinedSlice?.complete ?? homeCatalogComplete) &&
            visiblePools.length == 1
        ? visiblePools.single
        : (!isCombined && visiblePools.isEmpty ? initialTourPool : null);
    final filterScope = (player.fideId, player.name, contextEvent, isCombined);
    final selection = useState<({Object scope, String pool})?>(null);
    final gameFormats = mixedFormats
        ? playerGames.map(formatForGame).toList(growable: false)
        : const <String?>[];
    final selectedPool =
        selection.value?.scope == filterScope &&
            gameFormats.contains(selection.value?.pool)
        ? selection.value?.pool
        : null;
    final visibleIndices = [
      for (var i = 0; i < playerGames.length; i++)
        if (selectedPool == null || gameFormats[i] == selectedPool) i,
    ];
    final visibleGames = selectedPool == null
        ? playerGames
        : [for (final i in visibleIndices) playerGames[i]];

    final hasArmageddon = hasEventContext && playerGames.any(isArmageddonGame);
    final ratedForView = <ScorecardRatedResult>[];
    // The whole event's, whichever time control is picked.
    final ratedForAll = <ScorecardRatedResult>[];
    var eventGamesComplete = false;
    if (hasEventContext) {
      final opponentRatings = <double>[];
      final pools = <String>{};
      var standardScore = 0.0;
      var calculatedScore = 0.0;
      var finishedGames = 0;
      var canCalculatePerformance = true;
      for (final game in playerGames) {
        if (!game.gameStatus.isFinished) continue;
        finishedGames++;
        final isWhite = playerUtils.isSamePlayerWithFideId(
          game.whitePlayer.name,
          player.name,
          fideId1: game.whitePlayer.fideId,
          fideId2: player.fideId,
        );
        final whiteScore = standardResultValueForSide(
          game.gameStatus,
          isWhite: true,
        )!;
        final blackScore = standardResultValueForSide(
          game.gameStatus,
          isWhite: false,
        )!;
        final points = aggregateBroadcastResultPoints(
          standardWhitePoints: whiteScore,
          standardBlackPoints: blackScore,
          whiteCustomPoints: game.whitePlayer.customPoints,
          blackCustomPoints: game.blackPlayer.customPoints,
        );
        calculatedScore += isCombined
            ? (isWhite ? whiteScore : blackScore)
            : (isWhite ? points.white : points.black);
        pools.add(ratingPoolForGame(game));
        final opponentRating = ratingIn(game, !isWhite);
        // A forfeit is a point in the event and no game for the rating
        // list: the performance is over the games that were played.
        if (!isUnplayedGame(game)) {
          standardScore += isWhite ? whiteScore : blackScore;
          if (opponentRating <= 0 || isArmageddonGame(game)) {
            canCalculatePerformance = false;
          }
          opponentRatings.add(opponentRating);
        }
        final pool = mixedFormats || hasArmageddon || isCombined
            ? formatForGame(game)
            : null;
        if (pool != null && isScorecardRatedGame(game)) {
          final ownRating = ratingIn(game, isWhite);
          final rated = (
            opponentRating: opponentRating,
            score: isWhite ? whiteScore : blackScore,
            ratingChange: online.containsKey(game.tourId)
                ? changeIn(game, isWhite)
                : ownRating > 0 && opponentRating > 0
                ? _calculateFideRatingChange(
                    ownRating,
                    opponentRating,
                    game.gameStatus,
                    isWhite,
                    game,
                    fideK: playerRatings?.getK(pool),
                    ratingPool: pool,
                  )
                : null,
          );
          ratedForAll.add(rated);
          if (selectedPool == null || selectedPool == pool) {
            ratedForView.add(rated);
          }
        }
      }
      final sourceScore = _parseScoreValues(player.matchScore ?? '');
      final sourcePlayed = sourceScore.$2 ?? 0;
      eventGamesComplete =
          combinedSlice?.complete ??
          (homeCatalogComplete && sourcePlayed <= finishedGames);
      // Source scores include byes and scoring adaptations that may not exist
      // on individual boards. Only use the game total when it is newer.
      final sourceCoversGames = useScorecardSourceScore(
        combined: isCombined,
        sourcePlayed: sourcePlayed,
        finishedGames: finishedGames,
        sourceScore: sourceScore.$1,
      );
      if (homeCatalogComplete || combinedSlice?.complete == true) {
        if (!isCombined || combinedSlice?.complete == true) {
          eventScore = sourceCoversGames ? sourceScore.$1 : calculatedScore;
          eventTotalGames = sourceCoversGames ? sourcePlayed : finishedGames;
        }
      }
      if (!mixedFormats &&
          !isCombined &&
          homeCatalogComplete &&
          canCalculatePerformance &&
          pools.length == 1 &&
          sourcePlayed <= finishedGames) {
        performanceRating = calculateFidePerformanceRating(
          opponentRatings: opponentRatings,
          score: standardScore,
        );
      }
    }
    // Exclude Armageddon without discarding the event's other results.
    final formatStats = selectedPool != null || eventGamesComplete
        ? summarizeScorecardFormat(ratedForView)
        : null;
    final wholeStats = selectedPool == null
        ? formatStats
        : eventGamesComplete
        ? summarizeScorecardFormat(ratedForAll)
        : null;
    if (!mixedFormats && (hasArmageddon || isCombined)) {
      performanceRating = formatStats?.performance;
    }

    // When !hasEventContext: performanceRating, eventScore, eventTotalGames remain null
    // The FIDE photo only. A downloaded player's Chess.com photo is shown on
    // screen by [ScorecardPlayerAvatar] and never reaches the share image.
    final photoFideId = (pair?.members.first.fideId ?? player.fideId)
        ?.toString();
    // Memoize the photo Future on the non-event path so ScorecardPlayerAvatar's
    // FutureBuilder never resets across rebuilds. On the PerformanceCard path
    // we do not start this Future during build at all; share loads it lazily.
    final nonEventPhotoFuture = useMemoized(
      () => hasEventContext
          ? null
          : FidePhotoService.getPhotoUrlOrNull(photoFideId),
      [hasEventContext, photoFideId],
    );
    // contextEvent is a Lichess tour ID (e.g. "GtTXd69H"), not a human name.
    // Prefer the broadcast name, then the tour's aboutTourModel name, then a
    // readable title derived from the player's games' tour slug, so the share
    // card shows the real event name instead of a generic placeholder.
    final eventName =
        selectedBroadcast?.name ??
        aboutMeta?.name ??
        _humanizeEventSlug(
          playerGames.isNotEmpty ? playerGames.first.tourSlug : null,
        );
    // Scorecard share link encodes this player so opening it pushes the event
    // and then this player's scorecard (and renders the player card on the web).
    final eventShareId = aboutMeta?.groupBroadcastId?.isNotEmpty == true
        ? aboutMeta!.groupBroadcastId!
        : (aboutMeta?.id ?? selectedBroadcast?.id);
    final playerShareUrl = buildPlayerEventShareUrl(
      hasEventContext: hasEventContext,
      canonicalEventId: eventShareId,
      eventName: eventName ?? selectedBroadcast?.name,
      tourId: aboutMeta?.id,
      tourSlug: aboutMeta?.slug,
      contextTourId: contextEvent,
      contextTourSlug: playerGames.isNotEmpty
          ? playerGames.first.tourSlug
          : null,
      playerFideId: player.fideId,
    );
    final shareRows = _buildPlayerEventShareRows(
      playerGames: playerGames,
      player: player,
      playerUtils: playerUtils,
      playerRatings: playerRatings,
      hasEventContext: hasEventContext,
      formatForGame: formatForGame,
    );
    final hasCustomScoringTour =
        hasEventContext &&
        !mixedFormats &&
        !hasArmageddon &&
        !isCombined &&
        homeCatalogComplete &&
        ref.watch(
          tourDetailScreenProvider.select((state) {
            final tours = state.valueOrNull?.tours;
            if (tours == null) return false;
            return tours.any(
              (tour) =>
                  tour.tour.info.customScoring?.isNotEmpty == true &&
                  playerGames.any((game) => game.tourId == tour.tour.id),
            );
          }),
        );
    final eventRatingDiff = online.isNotEmpty
        ? (onlineRuns.isEmpty
              ? null
              : onlineRuns.fold<int>(0, (sum, run) => sum + run.change))
        : hasEventContext &&
            !mixedFormats &&
            !hasArmageddon &&
            !isCombined &&
            homeCatalogComplete
        ? resolvePlayerEventRatingDiff(
            rows: shareRows,
            preferSource: hasCustomScoringTour,
            sourcePlayed: _parseScoreValues(player.matchScore ?? '').$2 ?? 0,
            fallbackRatingDiff: player.hasRatingDiff
                ? player.scoreChange
                : null,
          )
        : !mixedFormats && (hasArmageddon || isCombined)
        ? formatStats?.ratingDiff
        : null;
    Future<void> sharePlayerProfile() => _sharePlayerEventProfile(
      context: context,
      player: player,
      photoFuture:
          nonEventPhotoFuture ??
          FidePhotoService.getPhotoUrlOrNull(photoFideId),
      eventName: eventName,
      performanceRating: performanceRating,
      eventScore: eventScore,
      eventTotalGames: eventTotalGames,
      ratingDiff: eventRatingDiff,
      rows: shareRows,
      shareUrl: playerShareUrl,
    );

    Future<void> openGame(GamesTourModel game) async {
      // Keep board navigation aligned with the visible scorecard rows; the
      // stages of the event show all of its games whatever the filter is.
      var games = visibleGames;
      var index = games.indexWhere((other) => other.gameId == game.gameId);
      if (index < 0) {
        games = playerGames;
        index = games.indexWhere((other) => other.gameId == game.gameId);
      }
      if (index < 0) return;
      // Smart Event and Countrymen games always ask, live ones included; the
      // rest follow the event.
      final sourceGate = switch (ref.read(chessboardViewFromProviderNew)) {
        ChessboardView.smartEvent => ensureSmartEventGameAccess,
        ChessboardView.countryman => ensureCountrymenGameAccess,
        _ => null,
      };
      if (sourceGate != null) {
        final allowed = await sourceGate(context);
        if (!allowed || !context.mounted) return;
      } else if (hasEventContext) {
        final allowed = await ensureEventGameAccess(
          context,
          tourId: game.tourId,
        );
        if (!allowed || !context.mounted) return;
      }
      final navigation = scoreCardGameNavigationContext(
        hasEventContext: hasEventContext,
      );
      ref
          .read(gameCardWrapperProvider)
          .navigateToChessBoard(
            context: context,
            orderedGames: games,
            gameIndex: index,
            onReturnFromChessboard: (_) {},
            viewSource: navigation.viewSource,
            listPolicy: navigation.listPolicy,
            playerProfileDataSource: profileDataSource,
          );
    }

    void openOpponent(PlayerCard opponent) =>
        _openOpponentCard(context: context, ref: ref, opponent: opponent);

    if (hasEventContext) {
      final openTour =
          selectedBroadcast != null &&
              !isOtherCombinedCategory &&
              profileDataSource == PlayerProfileDataSource.supabase
          ? aboutMeta?.id
          : null;
      final ratingPool = selectedPool ?? eventFormatPool;
      final downloadedUrl = prepDownloadedPhotoUrl(
        playerName: player.name,
        games: playerGames,
        profiles: ref.watch(prepDownloadedPhotoProfilesProvider),
      );
      final next = nextPlayer;
      final effectiveGamesSig =
          playerGamesSignature ??
          scoreCardGamesSignature(
            playerGames,
            visiblePools: visiblePools,
            stageLabels: stageLabels,
            complete: combinedSlice?.complete ?? homeCatalogComplete,
            isLoading: isLoadingGames,
          );
      final storyKey = (
        player.name,
        player.title,
        player.countryCode,
        player.fideId,
        player.team,
        player.score,
        pair?.shortLabel,
        effectiveGamesSig,
        online.isEmpty
            ? null
            : [
                for (final game in playerGames)
                  '${ratingIn(game, true)}/${ratingIn(game, false)}',
              ].join(' '),
        eventScore,
        eventTotalGames,
        performanceRating,
        eventRatingDiff,
        mixedFormats,
        wholeStats,
      );
      final partStoryKey = selectedPool == null
          ? null
          : (storyKey, selectedPool, formatStats, visibleIndices.length);

      // [part]: only the games and numbers of the time control picked.
      PerformanceStory tell(PerformanceEvent? event, {required bool part}) {
        final games = <PerformanceGame>[];
        String? team;
        for (final (index, game)
            in (part ? visibleGames : playerGames).indexed) {
          final row = shareRows[part ? visibleIndices[index] : index];
          final opponent = row.isWhite ? game.blackPlayer : game.whitePlayer;
          final slugRound =
              _extractRoundNumber(game.roundSlug) ??
              _extractRoundNumber(game.roundId);
          team ??= (row.isWhite ? game.whitePlayer : game.blackPlayer).team;
          games.add(
            PerformanceGame(
              index: index,
              game: game,
              isWhite: row.isWhite,
              label: row.result,
              unplayed: row.isUnplayed,
              myRating: ratingIn(game, row.isWhite).round(),
              opponentRating: ratingIn(game, !row.isWhite).round(),
              score: game.isDoubleForfeit
                  ? 0
                  : standardResultValueForSide(
                      game.gameStatus,
                      isWhite: row.isWhite,
                    ),
              // A knockout's slugs count down to the final, below zero.
              round: event != null
                  ? event.roundNumbers[game.roundId]
                  : slugRound != null && slugRound > 0
                  ? slugRound
                  : null,
              ratingChange: online.containsKey(game.tourId)
                  ? changeIn(game, row.isWhite)
                  : row.ratingChange,
              pairName: resolveConsultationPair(
                opponent,
                game.tourId,
              )?.shortLabel,
            ),
          );
        }
        // Without a filter these are the event's own totals.
        final stats = part ? formatStats : wholeStats;
        return PerformanceStory(
          player: player.name,
          pairName: pair?.shortLabel,
          playerTitle: pair == null ? player.title : null,
          federation: player.countryCode,
          fideId: pair == null ? player.fideId : null,
          team: player.team ?? team,
          games: games,
          event: event,
          score: part ? stats?.score : eventScore,
          scoreGames: !part
              ? eventTotalGames
              : (stats?.totalGames ?? 0) > 0
              ? stats?.totalGames
              : null,
          performance: mixedFormats ? stats?.performance : performanceRating,
          ratingDiff: mixedFormats ? stats?.ratingDiff : eventRatingDiff,
          rating: online.isEmpty ? player.score : onlineRun?.start ?? 0,
          allGames: !part,
          estimate: mixedFormats && !part,
        );
      }

      return PerformanceCard(
        eventKey: isCombined
            ? categories.tourIds.join(',')
            : profileDataSource == PlayerProfileDataSource.twic
            ? ''
            : openTour ?? contextEvent ?? '',
        tell: (event) => tell(event, part: false),
        tellPart: selectedPool == null
            ? null
            : (event) => tell(event, part: true),
        storyKey: storyKey,
        partStoryKey: partStoryKey,
        tab: tab,
        // An event read on its own has its name; its slug is the last resort.
        eventTitle: selectedBroadcast?.name,
        fallbackTitle: eventName,
        initials: initials,
        pair: pair,
        photoFile: downloadedUrl == null
            ? null
            : ref.watch(prepCachedPhotoFileProvider(downloadedUrl)).valueOrNull,
        estimate: mixedFormats && selectedPool == null,
        loadingGames: isLoadingGames,
        // On a deep-linked cold start the games provider can briefly be empty
        // before the event itself is known: that is still loading.
        maybeLoading:
            !fromHome &&
            !isCombined &&
            profileDataSource != PlayerProfileDataSource.twic &&
            playerGames.isEmpty &&
            aboutMeta?.id.isNotEmpty != true,
        // `isActive` + `activePage`/`pageIndex` keeps the PageView's pre-built
        // neighbour pages out of the screenshot nudge without rebuilding on swipe.
        nudge: isActive,
        activePage: activePage,
        pageIndex: pageIndex,
        scrollController: scrollController,
        actions: PerformanceActions(
          openGame: (game) => openGame(game.game),
          openOpponent: openOpponent,
          shareGame: (_) {},
          profiles: pair == null
              ? [
                  (
                    'Full profile',
                    () => _navigateToPlayerProfile(context, ref, player),
                  ),
                ]
              // A pair has no one profile: each member with a FIDE id does.
              : [
                  for (final member in pair.members)
                    if (member.fideId != null)
                      (
                        member.fullLabel,
                        () => openConsultationMemberProfile(context, member),
                      ),
                ],
          nextPlayer: next == null
              ? null
              : () => ref.read(selectedPlayerProvider.notifier).state = next,
          nextPlayerName: next == null
              ? null
              : [
                  if ((next.title ?? '').isNotEmpty) next.title!,
                  formatPlayerDisplayName(next.name),
                ].join(' '),
          nextPlayerFederation: next?.countryCode,
        ),
        ratings: PerformanceRatings(
          request: AllRatingsRequest(
            fideId: player.fideId,
            playerName: player.name,
            searchByName: pair == null,
          ),
          eventPool: eventFormatPool,
          pools: mixedFormats ? gameFormats.nonNulls.toSet() : const {},
          selected: selectedPool,
          expectFilter: isCombined,
          online: onlineRun,
          onSelect: (pool) => selection.value = selectedPool == pool
              ? null
              : (scope: filterScope, pool: pool),
          onTap: pair != null
              ? null
              : () => _navigateToPlayerProfile(context, ref, player),
        ),
        stageOf: (game) => stageLabels[game.game.tourId],
        rowMenu: (game, row, lifted) => CardContextMenu(
          onPreviewTap: () => openGame(game.game),
          actions: (rowContext) => _opponentRowActions(
            rowContext,
            ref,
            game: game.game,
            opponent: game.opponent,
            onOpenGame: () => openGame(game.game),
            onOpenOpponent: () => openOpponent(game.opponent),
          ),
          previewBuilder: (previewContext) => LiftedRowSurface(
            // The row's own fill, so the plate's rounded edge anti-aliases
            // against the same colour.
            color: previewContext.colors.surface,
            child: lifted(previewContext),
          ),
          child: row,
        ),
        bar:
            (
              context, {
              required ground,
              required solid,
              required eventTitle,
              required reserveEventLine,
              required reserveShareSlot,
              required onShare,
            }) => _SliverScoreboardAppBar(
              player: player,
              consultationPair: pair,
              coachmarkEnabled: false,
              isSheet: isSheet,
              onSharePerformance: onShare,
              scorecardShareUrl: playerShareUrl,
              eventName: eventTitle,
              onEventCard: (
                ground: ground,
                solid: solid,
                reserveEventLine: reserveEventLine,
                reserveShareSlot: reserveShareSlot,
                onTitleTap: pair == null
                    ? () => _navigateToPlayerProfile(context, ref, player)
                    : null,
              ),
            ),
        onShare: (story, tab, game, title) => _sharePerformance(
          context: context,
          story: story,
          tab: tab,
          game: game,
          eventTitle: title ?? '',
          photoFuture: FidePhotoService.getPhotoUrlOrNull(photoFideId),
          initials: initials,
          ratingName: onlineRun != null
              ? 'Chess.com'
              : PerformanceRatings.names
                    .where((name) => name.$1 == ratingPool)
                    .firstOrNull
                    ?.$2,
          shareUrl:
              (game == null ? null : buildGameShareUrl(game: game.game)) ??
              playerShareUrl,
        ),
      );
    }

    // A player's games from everywhere: there is no event to tell about.
    // Consistent horizontal padding - matches chessboard screen patterns
    final horizontalPadding = ResponsiveHelper.adaptive(
      phone: 20.sp,
      tablet: 24.sp,
    );
    // Gap between avatar and rating boxes
    final avatarRatingGap = ResponsiveHelper.adaptive(
      phone: 10.w,
      tablet: 16.sp,
    );
    // Gap between rating boxes
    final ratingBoxGap = ResponsiveHelper.adaptive(phone: 6.w, tablet: 10.sp);
    // A pair has no one profile; its members' buttons are below.
    final openProfile = pair != null
        ? null
        : () => _navigateToPlayerProfile(context, ref, player);

    return Scaffold(
      key: e2eKey(E2eIds.scorecardRoot),
      backgroundColor: context.colors.background,
      body: SafeArea(
        // No bottom inset: bottom safe area shrinks the scroll viewport and
        // cuts off the last games during scroll. Clearance is restored via a
        // trailing padding sliver below instead.
        top: !isSheet,
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: ResponsiveHelper.contentMaxWidth,
            ),
            // Horizontal swipe between players is owned by the parent PageView
            // (see [ScoreCardScreen]); this page only scrolls vertically.
            child: CustomScrollView(
              controller: scrollController,
              slivers: [
                _SliverScoreboardAppBar(
                  player: player,
                  consultationPair: pair,
                  coachmarkEnabled:
                      isActive &&
                      (activePage == null ||
                          pageIndex == null ||
                          activePage!.value == pageIndex),
                  isSheet: isSheet,
                  onSharePerformance: sharePlayerProfile,
                  scorecardShareUrl: playerShareUrl,
                  eventName: eventName ?? selectedBroadcast?.name,
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: horizontalPadding,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(height: 10.h),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (pair != null)
                              ConsultationPairAvatar(
                                pair: pair,
                                size: ResponsiveHelper.isTablet ? 120.sp : 90.w,
                                borderRadius: 12.br,
                                ringColor: context.colors.background,
                              )
                            else
                              ScorecardPlayerAvatar(
                                playerName: player.name,
                                games: playerGames,
                                photoFuture: nonEventPhotoFuture,
                                initials: initials,
                                title: player.title,
                                fideId: player.fideId?.toString(),
                              ),
                            SizedBox(width: avatarRatingGap),
                            Expanded(
                              child: Row(
                                children: [
                                  Expanded(
                                    child: ScorecardRatingDisplay(
                                      label: 'Classical',
                                      playerName: player.name,
                                      fideId: player.fideId,
                                      searchByName: pair == null,
                                      timeControlType: "standard",
                                      assetPath: PngAsset.classicalIcon,
                                      onTap: openProfile,
                                    ),
                                  ),
                                  SizedBox(width: ratingBoxGap),
                                  Expanded(
                                    child: ScorecardRatingDisplay(
                                      label: 'Rapid',
                                      playerName: player.name,
                                      fideId: player.fideId,
                                      searchByName: pair == null,
                                      timeControlType: "rapid",
                                      assetPath: PngAsset.rapidIcon,
                                      onTap: openProfile,
                                    ),
                                  ),
                                  SizedBox(width: ratingBoxGap),
                                  Expanded(
                                    child: ScorecardRatingDisplay(
                                      label: 'Blitz',
                                      playerName: player.name,
                                      fideId: player.fideId,
                                      searchByName: pair == null,
                                      timeControlType: "blitz",
                                      assetPath: PngAsset.blitzIcon,
                                      onTap: openProfile,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: 12.h),
                        GestureDetector(
                          onTap: openProfile,
                          child: PerformanceStatsRow(
                            performanceRating: performanceRating,
                            score: eventScore,
                            totalGames: eventTotalGames,
                            ratingDiff: eventRatingDiff,
                          ),
                        ),
                        if (pair == null) ...[
                          SizedBox(height: 10.h),
                          _ProfileNavigationButton(onTap: openProfile!),
                        ] else if (pair.members.any(
                          (member) => member.fideId != null,
                        )) ...[
                          // A pair has no one profile: each member with a
                          // FIDE id gets their own button, side by side.
                          SizedBox(height: 10.h),
                          Row(
                            children: [
                              for (final (index, member)
                                  in pair.members
                                      .where((member) => member.fideId != null)
                                      .indexed) ...[
                                if (index > 0) SizedBox(width: ratingBoxGap),
                                Expanded(
                                  child: _ProfileNavigationButton(
                                    label: member.name,
                                    semanticsLabel:
                                        "Open ${member.name}'s profile",
                                    onTap: () => openConsultationMemberProfile(
                                      context,
                                      member,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                SliverToBoxAdapter(child: SizedBox(height: 12.h)),
                if (isLoadingGames)
                  const SliverFillRemaining(
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (playerGames.isEmpty)
                  SliverFillRemaining(
                    child: Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.info_outline,
                            size: 40.ic,
                            color: context.textInk(0.5),
                          ),
                          SizedBox(height: 12.h),
                          Text(
                            'No games available',
                            style: AppTypography.textSmMedium.copyWith(
                              color: context.colors.textPrimary.withValues(
                                alpha: 0.7,
                              ),
                            ),
                          ),
                          SizedBox(height: 6.h),
                          Text(
                            'Games will appear once they are played',
                            textAlign: TextAlign.center,
                            style: AppTypography.textXsRegular.copyWith(
                              color: context.textInk(0.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  SliverList(
                    delegate: SliverChildBuilderDelegate((context, index) {
                      final game = visibleGames[index];
                      // Fide-first, fuzzy-name-fallback match — see note in
                      // the performance loop above.
                      final isWhite = playerUtils.isSamePlayerWithFideId(
                        game.whitePlayer.name,
                        player.name,
                        fideId1: game.whitePlayer.fideId,
                        fideId2: player.fideId,
                      );
                      final opponent = isWhite
                          ? game.blackPlayer
                          : game.whitePlayer;
                      final result = _getPlayerResult(game, isWhite);

                      void open() => openGame(game);

                      // One builder for the live row and its lifted copy. In
                      // the list the row is a segment (a rule under it, only
                      // the group's ends rounded); lifted it is `whole`: no
                      // rule, and the plate rounds all four corners.
                      Widget scoreRow({bool whole = false}) =>
                          ScoreboardCardWidget(
                            countryCode: opponent.countryCode,
                            title: opponent.title,
                            name: opponent.name,
                            score: opponent.rating,
                            scoreChange:
                                shareRows[visibleIndices[index]].ratingChange,
                            matchScore: result,
                            isWhite: isWhite,
                            index: index,
                            isFirst: whole || index == 0,
                            isLast: whole || index == visibleGames.length - 1,
                            onPlayerTap: () => openOpponent(opponent),
                            onTap: open,
                            consultationPair: resolveConsultationPair(
                              opponent,
                              game.tourId,
                            ),
                          );

                      return Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: horizontalPadding,
                        ),
                        // Long-press lifts the row into the focus menu: the
                        // game and the opponent, each openable or pinnable.
                        child: CardContextMenu(
                          onPreviewTap: open,
                          actions: (rowContext) => _opponentRowActions(
                            rowContext,
                            ref,
                            game: game,
                            opponent: opponent,
                            onOpenGame: open,
                            onOpenOpponent: () => openOpponent(opponent),
                          ),
                          previewBuilder: (previewContext) => LiftedRowSurface(
                            // The row's own fill, so the plate's rounded
                            // edge anti-aliases against the same colour.
                            color: previewContext.colors.surface,
                            child: scoreRow(whole: true),
                          ),
                          child: scoreRow(),
                        ),
                      );
                    }, childCount: visibleGames.length),
                  ),
                // Bottom breathing room + restored home-indicator clearance
                // (SafeArea bottom was disabled to stop scroll cutoffs).
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 24.h + MediaQuery.paddingOf(context).bottom,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The opponent row's focus menu: open or share the game, open the
  /// opponent's card, and pin either into My Space.
  List<LibraryMenuAction> _opponentRowActions(
    BuildContext rowContext,
    WidgetRef ref, {
    required GamesTourModel game,
    required PlayerCard opponent,
    required VoidCallback onOpenGame,
    required VoidCallback onOpenOpponent,
  }) {
    final gameDraft = gameSpaceShortcutDraft(game);
    return [
      LibraryMenuAction(
        icon: Icons.open_in_new_rounded,
        label: 'Open game',
        onSelected: () {
          if (rowContext.mounted) onOpenGame();
        },
      ),
      LibraryMenuAction(
        icon: Icons.person_outline_rounded,
        label: 'Open opponent',
        onSelected: () {
          if (rowContext.mounted) onOpenOpponent();
        },
      ),
      ...headToHeadMenuActions(
        rowContext,
        game,
        me: identical(opponent, game.whitePlayer)
            ? game.blackPlayer
            : game.whitePlayer,
      ),
      LibraryMenuAction(
        icon: Icons.ios_share_rounded,
        label: 'Share game',
        onSelected: () {
          if (rowContext.mounted) {
            return showGameShareOverlay(rowContext, ref, game);
          }
        },
      ),
      if (gameDraft != null)
        labeledSpaceMenuAction(
          context: rowContext,
          ref: ref,
          draft: gameDraft,
          addLabel: 'Add game to My Space',
          removeLabel: 'Remove game from My Space',
        ),
      if (opponent.name.trim().isNotEmpty)
        labeledSpaceMenuAction(
          context: rowContext,
          ref: ref,
          draft: spacePlayerDraft(
            playerName: opponent.name,
            fideId: opponent.fideId,
            title: opponent.title,
            federation: opponent.countryCode,
            rating: opponent.rating > 0 ? opponent.rating : null,
            gamebasePlayerId: opponent.gamebasePlayerId,
          ),
          addLabel: 'Add opponent to My Space',
          removeLabel: 'Remove opponent from My Space',
        ),
    ];
  }

  /// Opens the tapped opponent's performance card. On the root screen that is
  /// a bottom sheet stacked over the current player (whose selection stays
  /// untouched); inside the sheet it swaps the sheet's card in place.
  void _openOpponentCard({
    required BuildContext context,
    required WidgetRef ref,
    required PlayerCard opponent,
  }) {
    final standings =
        ref.read(scoreCardStandingsProvider).valueOrNull ??
        const <PlayerStandingModel>[];
    final target = scoreCardOpponentTarget(
      players: standings,
      name: opponent.name,
      countryCode: opponent.countryCode,
      title: opponent.title,
      rating: opponent.rating,
      fideId: opponent.fideId,
      gamebasePlayerId: opponent.gamebasePlayerId,
      team: opponent.team,
    );

    final swapInPlace = onOpponentSelected;
    if (swapInPlace != null) {
      swapInPlace(target);
      return;
    }
    showOpponentScoreCardSheet(context: context, player: target);
  }

  (double?, int?) _parseScoreValues(String scoreText) {
    final match = _scoreValuesRegex.firstMatch(scoreText);
    if (match != null) {
      final score = double.tryParse(match.group(1) ?? '');
      final totalGames = int.tryParse(match.group(2) ?? '');
      return (score, totalGames);
    }
    // A published score without a games count ("4.5").
    return (double.tryParse(scoreText.trim()), null);
  }

  String _getPlayerResult(GamesTourModel game, bool isWhite) {
    if (isArmageddonGame(game)) {
      return customAwareResultLabelForSide(
            game.gameStatus,
            isWhite: isWhite,
            customPoints: isWhite
                ? game.whitePlayer.customPoints
                : game.blackPlayer.customPoints,
          ) ??
          '-';
    }

    return boardResultLabelForSide(game, isWhite: isWhite) ?? '-';
  }

  String? _buildRoundLabel(GamesTourModel game) {
    final slugLabel = _parseRoundLabel(game.roundSlug);
    if (slugLabel != null) return slugLabel;

    final roundIdLabel = _parseRoundLabel(game.roundId);
    return roundIdLabel;
  }

  String? _parseRoundLabel(String? source) {
    if (source == null || source.isEmpty) return null;

    final knockoutLabel = _knockoutRoundLabel(source);
    if (knockoutLabel != null) return knockoutLabel;

    for (final pattern in _roundLabelPatterns) {
      final match = pattern.firstMatch(source);
      if (match != null && match.groupCount >= 1) {
        final number = match.group(1);
        if (number != null && number.isNotEmpty) {
          return '$number.';
        }
      }
    }

    return null;
  }

  List<PlayerEventShareGameRow> _buildPlayerEventShareRows({
    required List<GamesTourModel> playerGames,
    required PlayerStandingModel player,
    required dynamic playerUtils,
    required dynamic playerRatings,
    required bool hasEventContext,
    required String? Function(GamesTourModel) formatForGame,
  }) {
    return [
      for (final game in playerGames)
        _playerEventShareRowFor(
          game: game,
          player: player,
          playerUtils: playerUtils,
          playerRatings: playerRatings,
          hasEventContext: hasEventContext,
          ratingPool: formatForGame(game),
        ),
    ];
  }

  PlayerEventShareGameRow _playerEventShareRowFor({
    required GamesTourModel game,
    required PlayerStandingModel player,
    required dynamic playerUtils,
    required dynamic playerRatings,
    required bool hasEventContext,
    required String? ratingPool,
  }) {
    final isWhite = playerUtils.isSamePlayerWithFideId(
      game.whitePlayer.name,
      player.name,
      fideId1: game.whitePlayer.fideId,
      fideId2: player.fideId,
    );
    final opponent = isWhite ? game.blackPlayer : game.whitePlayer;
    final playerRating = _getPlayerRatingForSide(game, isWhite);
    final opponentRating = _getPlayerRatingForSide(game, !isWhite);
    final outcome = _shareOutcomeFor(game.gameStatus, isWhite);
    final unplayed = isUnplayedGame(game);
    double? ratingChange;
    if (ratingPool != null &&
        !unplayed &&
        outcome != PlayerEventGameOutcome.other &&
        playerRating > 0 &&
        opponentRating > 0) {
      final fideK = playerRatings?.getK(ratingPool);
      ratingChange = _calculateFideRatingChange(
        playerRating,
        opponentRating,
        game.gameStatus,
        isWhite,
        game,
        fideK: fideK,
        ratingPool: ratingPool,
      );
    }

    return PlayerEventShareGameRow(
      roundLabel: hasEventContext ? _buildRoundLabel(game) : null,
      countryCode: opponent.countryCode,
      title: opponent.title,
      name: opponent.name,
      rating: opponent.rating,
      ratingChange: ratingChange,
      ratingPool: ratingPool,
      isUnplayed: unplayed,
      result: _getPlayerResult(game, isWhite),
      outcome: outcome,
      isWhite: isWhite,
    );
  }

  PlayerEventGameOutcome _shareOutcomeFor(GameStatus status, bool isWhite) {
    switch (status) {
      case GameStatus.whiteWins:
        return isWhite
            ? PlayerEventGameOutcome.win
            : PlayerEventGameOutcome.loss;
      case GameStatus.blackWins:
        return isWhite
            ? PlayerEventGameOutcome.loss
            : PlayerEventGameOutcome.win;
      case GameStatus.draw:
        return PlayerEventGameOutcome.draw;
      default:
        return PlayerEventGameOutcome.other;
    }
  }

  /// Sends the picture of what is on screen: the open tab, or one game.
  Future<void> _sharePerformance({
    required BuildContext context,
    required PerformanceStory story,
    required PerformanceTab tab,
    required PerformanceGame? game,
    required String eventTitle,
    required Future<String?>? photoFuture,
    required String initials,
    required String? ratingName,
    required String? shareUrl,
  }) => _sharePicture(
    context: context,
    width: PerformancePicture.width,
    photoFuture: photoFuture,
    subject: eventTitle,
    shareUrl: shareUrl,
    picture: (photo) => PerformancePicture(
      story: story,
      tab: tab,
      game: game,
      eventTitle: eventTitle,
      photo: photo,
      initials: initials,
      ratingName: ratingName,
    ),
  );

  Future<void> _sharePlayerEventProfile({
    required BuildContext context,
    required PlayerStandingModel player,
    required Future<String?>? photoFuture,
    required String? eventName,
    required int? performanceRating,
    required double? eventScore,
    required int? eventTotalGames,
    required int? ratingDiff,
    required List<PlayerEventShareGameRow> rows,
    required String? shareUrl,
  }) {
    final width = math.min(MediaQuery.sizeOf(context).width, 430.0);
    return _sharePicture(
      context: context,
      width: width,
      photoFuture: photoFuture,
      subject: eventName,
      shareUrl: shareUrl,
      picture: (photo) => PlayerEventShareImageCard(
        width: width,
        player: player,
        photo: photo,
        eventName: eventName,
        performanceRating: performanceRating,
        eventScore: eventScore,
        eventTotalGames: eventTotalGames,
        ratingDiff: ratingDiff,
        rating: player.score.round(),
        rows: rows,
      ),
    );
  }

  Future<void> _sharePicture({
    required BuildContext context,
    required double width,
    required Future<String?>? photoFuture,
    required String? subject,
    required String? shareUrl,
    required Widget Function(ImageProvider? photo) picture,
  }) => sharePicture(
    context,
    width: width,
    card: (context) async => picture(await loadSharePhoto(context, photoFuture)),
    fileName: 'chessever_player_profile.png',
    subject: subject?.trim().isNotEmpty == true ? subject! : 'ChessEver',
    // Encodes /player/<fideId> when a FIDE id is available: it opens the event
    // and then this player's scorecard, and renders the player card on the web.
    url: shareUrl,
    telemetryObject: 'scorecard',
    failure: 'Failed to share player profile',
  );

  void _navigateToPlayerProfile(
    BuildContext context,
    WidgetRef ref,
    PlayerStandingModel player,
  ) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PlayerProfileScreen(
          fideId: player.fideId,
          playerName: player.name,
          title: player.title,
          federation: player.countryCode,
          rating: player.score.round(),
          gamebasePlayerId: player.gamebasePlayerId,
        ),
      ),
    );
  }

  /// Knockout stage rank from a round slug: number of players remaining in
  /// that stage, so larger = earlier (round-of-16 -> 16, quarterfinals -> 8,
  /// semifinals -> 4, third place -> 3, finals -> 2). Null for non-KO slugs.
  /// "quarterfinals"/"semifinals" contain "final", so those tokens are
  /// checked first.
  int? _knockoutStageRank(String source) {
    final s = source.toLowerCase();
    final roundOf = _knockoutRoundOfRegex.firstMatch(s);
    if (roundOf != null) return int.tryParse(roundOf.group(1)!);
    if (s.contains('quarter')) return 8;
    if (s.contains('semi')) return 4;
    if (s.contains('third') || s.contains('3rd')) return 3;
    if (s.contains('final')) return 2;
    return null;
  }

  /// Order key for knockout round slugs like "quarterfinals-game-2" or
  /// "finals-tiebreaks": progresses by stage first, then game number within
  /// the stage, tiebreaks after regular games. Keys are negative so they
  /// never mix with plain "round-N" numbers (an event's slugs are homogeneous
  /// anyway). Null when the slug carries no knockout stage token.
  int? _knockoutRoundOrderKey(String source) {
    final stage = _knockoutStageRank(source);
    if (stage == null) return null;
    final s = source.toLowerCase();
    var gameNr =
        int.tryParse(_knockoutGameNrRegex.firstMatch(s)?.group(1) ?? '') ?? 0;
    if (s.contains('tiebreak')) gameNr += 900;
    return -stage * 1000 + gameNr;
  }

  /// Compact label for knockout rounds, e.g. "QF1.", "SF2.", "F1.", "F·TB.".
  String? _knockoutRoundLabel(String source) {
    final stage = _knockoutStageRank(source);
    if (stage == null) return null;
    final String prefix;
    switch (stage) {
      case 2:
        prefix = 'F';
      case 3:
        prefix = '3P';
      case 4:
        prefix = 'SF';
      case 8:
        prefix = 'QF';
      default:
        prefix = 'R$stage';
    }
    final s = source.toLowerCase();
    if (s.contains('tiebreak')) return '$prefix·TB.';
    final gameNr = _knockoutGameNrRegex.firstMatch(s)?.group(1);
    return gameNr == null ? '$prefix.' : '$prefix$gameNr.';
  }

  /// Extract round number from a round slug or round id string
  /// e.g., "round-2" -> 2, "round7" -> 7, "r3" -> 3
  int? _extractRoundNumber(String? source) {
    if (source == null || source.isEmpty) return null;

    final knockoutKey = _knockoutRoundOrderKey(source);
    if (knockoutKey != null) return knockoutKey;

    for (final pattern in _roundNumberPatterns) {
      final match = pattern.firstMatch(source);
      if (match != null && match.groupCount >= 1) {
        final number = match.group(1);
        if (number != null && number.isNotEmpty) {
          return int.tryParse(number);
        }
      }
    }

    return null;
  }
}

/// A refined, Motor-animated button for navigating to the player profile screen.
/// Uses spring-physics press feedback for a tactile, premium feel.
class _ProfileNavigationButton extends StatefulWidget {
  const _ProfileNavigationButton({
    required this.onTap,
    this.label,
    this.semanticsLabel,
  });

  final VoidCallback onTap;

  /// A pair member's name on their own profile button. Null keeps the
  /// single player's "View Full Profile".
  final String? label;
  final String? semanticsLabel;

  @override
  State<_ProfileNavigationButton> createState() =>
      _ProfileNavigationButtonState();
}

class _ProfileNavigationButtonState extends State<_ProfileNavigationButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) {
        setState(() => _pressed = false);
        widget.onTap();
      },
      onTapCancel: () => setState(() => _pressed = false),
      child: SingleMotionBuilder(
        motion: const CupertinoMotion.snappy(),
        value: _pressed ? 1.0 : 0.0,
        builder: (context, pressProgress, _) {
          return Transform.scale(
            scale: 1.0 - 0.03 * pressProgress,
            child: Container(
              height: 40.h,
              decoration: BoxDecoration(
                color: context.colors.textPrimary.withValues(
                  alpha: 0.05 + 0.04 * pressProgress,
                ),
                borderRadius: BorderRadius.circular(10.br),
                border: Border.all(
                  color: context.colors.textPrimary.withValues(
                    alpha: 0.10 + 0.06 * pressProgress,
                  ),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.person_outline_rounded,
                    size: 16.ic,
                    color: context.colors.textPrimary.withValues(alpha: 0.75),
                  ),
                  SizedBox(width: 7.w),
                  if (widget.label == null)
                    Text(
                      'View Full Profile',
                      style: AppTypography.textSmBold.copyWith(
                        color: context.colors.textPrimary.withValues(
                          alpha: 0.75,
                        ),
                      ),
                    )
                  else
                    // Half a row wide: a long name ends in an ellipsis
                    // instead of overflowing the button.
                    Flexible(
                      child: Text(
                        widget.label!,
                        semanticsLabel: widget.semanticsLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.textSmBold.copyWith(
                          color: context.colors.textPrimary.withValues(
                            alpha: 0.75,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The scorecard's name line: the federation's flag (or its empty slot),
/// then the title in the title accent and the player's display name, on one
/// line.
class ScorecardPlayerHeader extends StatelessWidget {
  final String countryCode;
  final String rawCountryCode;
  final String? title;
  final String name;

  /// Set for a pair side: every member with their own flag and title, full
  /// names when they fit and "GM Sarin & Ilfeld" when they do not.
  final ConsultationPair? pair;

  const ScorecardPlayerHeader({
    super.key,
    required this.countryCode,
    required this.rawCountryCode,
    required this.title,
    required this.name,
    this.pair,
  });

  @override
  Widget build(BuildContext context) {
    final pair = this.pair;
    if (pair != null) {
      return Row(
        children: [
          Expanded(
            child: ConsultationPairLine(
              pair: pair,
              titleStyle: AppTypography.textMdBold.copyWith(
                color: context.colors.titleAccent,
              ),
              nameStyle: AppTypography.textMdBold.copyWith(
                color: context.colors.textPrimary,
              ),
              separatorStyle: AppTypography.textMdBold.copyWith(
                color: context.colors.textSecondary,
              ),
              preferFull: true,
              flagWidth: 22.w,
              flagHeight: 16.h,
              flagGap: 8.w,
              flagRadius: BorderRadius.circular(2.br),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      );
    }
    final hasFederation =
        rawCountryCode.trim().isNotEmpty || countryCode.trim().isNotEmpty;
    final titleText = (title ?? '').trim();

    return Row(
      children: [
        if (hasFederation)
          FederationFlag(
            federation: rawCountryCode.trim().isNotEmpty
                ? rawCountryCode
                : countryCode,
            height: 16.h,
            width: 22.w,
            borderRadius: BorderRadius.circular(2.br),
          )
        else
          SizedBox(width: 22.w, height: 16.h),
        SizedBox(width: 8.w),
        Expanded(
          child: RichText(
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            text: TextSpan(
              children: [
                if (titleText.isNotEmpty)
                  TextSpan(
                    text: '$titleText ',
                    style: AppTypography.textMdBold.copyWith(
                      color: context.colors.titleAccent,
                    ),
                  ),
                TextSpan(
                  text: formatPlayerDisplayName(name),
                  style: AppTypography.textMdBold.copyWith(
                    color: context.colors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _SliverScoreboardAppBar extends ConsumerStatefulWidget {
  const _SliverScoreboardAppBar({
    required this.player,
    required this.coachmarkEnabled,
    required this.onSharePerformance,
    this.isSheet = false,
    this.scorecardShareUrl,
    this.eventName,
    this.consultationPair,
    this.onEventCard,
  });

  /// Set on the performance card: the event stands under the name, the
  /// picture has its own button, and the name opens the profile. [ground] is
  /// clear until [solid] becomes true as the page scrolls under the bar.
  final ({
    Color ground,
    ValueListenable<bool> solid,
    bool reserveEventLine,
    bool reserveShareSlot,
    VoidCallback? onTitleTap,
  })?
  onEventCard;

  /// The performance's share destination. Only an event-scoped
  /// `/broadcast/.../player/<fideId>` link is pinnable as "this scorecard";
  /// the profile fallback is already covered by the player row.
  final String? scorecardShareUrl;
  final String? eventName;

  /// The player this app bar belongs to. Passed explicitly rather than read
  /// from [selectedPlayerProvider] so an opponent card opened in a sheet keeps
  /// its own header while the underlying screen stays on the selected player.
  final PlayerStandingModel player;
  final bool coachmarkEnabled;
  final bool isSheet;

  /// Null while there is nothing to share yet.
  final Future<void> Function()? onSharePerformance;

  /// The members when [player] is a pair side, else null.
  final ConsultationPair? consultationPair;

  @override
  ConsumerState<_SliverScoreboardAppBar> createState() =>
      _SliverScoreboardAppBarState();
}

class _SliverScoreboardAppBarState
    extends ConsumerState<_SliverScoreboardAppBar>
    with SingleTickerProviderStateMixin {
  late AnimationController _animationController;
  late Animation<double> _scaleAnimation;

  /// Optimistic heart. Following a player is a Supabase round trip wrapped in
  /// a RevenueCat check and a full list refresh, so a heart painted straight
  /// from [favoritePlayersProviderNew] stays dead under the finger for the
  /// better part of a second. The tap sets this at once; it is dropped as
  /// soon as the provider agrees (see [build]) and reverted if the write is
  /// refused or fails.
  bool? _optimisticFavorite;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    _scaleAnimation = Tween<double>(begin: 1.0, end: 1.2).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeInOut),
    );
    widget.onEventCard?.solid.addListener(_onSolidChanged);
  }

  @override
  void didUpdateWidget(_SliverScoreboardAppBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldSolid = oldWidget.onEventCard?.solid;
    final newSolid = widget.onEventCard?.solid;
    if (!identical(oldSolid, newSolid)) {
      oldSolid?.removeListener(_onSolidChanged);
      newSolid?.addListener(_onSolidChanged);
    }
  }

  void _onSolidChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.onEventCard?.solid.removeListener(_onSolidChanged);
    _animationController.dispose();
    super.dispose();
  }

  /// The favourite state the provider currently knows about, read the same
  /// way [build] paints it so a tap always toggles away from what is on
  /// screen.
  bool _storedFavorite() {
    final selectedPlayer = widget.player;
    // A pair side of this tour is never backfilled by its name.
    final player = widget.consultationPair != null
        ? selectedPlayer
        : ref
                  .read(backfilledStandingPlayerProvider(selectedPlayer))
                  .valueOrNull ??
              selectedPlayer;
    return ref
            .read(favoritePlayersProviderNew)
            .maybeWhen(
              data: (players) => storedFavoriteFor(
                players,
                fideId: player.fideId?.toString(),
                name: player.name,
                countryCode: player.countryCode,
              ),
              orElse: () => null,
              skipLoadingOnRefresh: true,
              skipLoadingOnReload: true,
            ) !=
        null;
  }

  /// Hands the heart back to the provider after a refused or failed write.
  void _revertOptimisticFavorite() {
    _optimisticFavorite = null;
    if (mounted) setState(() {});
  }

  Future<void> _toggleFavorite() async {
    final selectedPlayer = widget.player;
    final wasFavorite = _optimisticFavorite ?? _storedFavorite();
    final nowFavorite = !wasFavorite;

    // Paint and buzz first, write after: everything below this point is
    // network work, and none of it should hold the heart hostage.
    setState(() => _optimisticFavorite = nowFavorite);
    HapticFeedback.lightImpact();
    if (nowFavorite) {
      _animationController.forward().then((_) {
        if (mounted) _animationController.reverse();
      });
    }

    final allowed = await requireFullAuthGuard(context);
    if (!allowed) {
      _revertOptimisticFavorite();
      return;
    }

    try {
      final player = widget.consultationPair != null
          ? selectedPlayer
          : await ref.read(
              backfilledStandingPlayerProvider(selectedPlayer).future,
            );
      if (!mounted) return;

      // Check if adding (not removing) and enforce limit
      final stored = ref
          .read(favoritePlayersProviderNew)
          .maybeWhen(
            data: (players) => storedFavoriteFor(
              players,
              fideId: player.fideId?.toString(),
              name: player.name,
              countryCode: player.countryCode,
            ),
            orElse: () => null,
          );
      if (stored == null) {
        if (!mounted) return;
        final canAdd = await canAddMoreFavorites(context, ref);
        if (!canAdd) {
          _revertOptimisticFavorite();
          return;
        }
      }

      if (!mounted) return;
      final isNowFavorite = await ref
          .read(favoritePlayersProviderNew.notifier)
          .toggleFavorite(
            starFlow: playerStarNotificationFlow(context),
            fideId: player.fideId?.toString(),
            // Removal matches on the stored `player_name`, so unfollowing
            // has to name the row that actually exists: the profile screen
            // writes the raw profile name and this screen writes the
            // backfilled standings name.
            playerName: stored?.playerName ?? player.name,
            countryCode: player.countryCode,
            rating: player.score,
            title: player.title,
          );
      if (!mounted) return;
      // The write is authoritative; hold the heart on what it reports until
      // the provider echoes the same value.
      setState(() => _optimisticFavorite = isNowFavorite);
    } on FavoriteLimitExceededException {
      _revertOptimisticFavorite();
      if (mounted) {
        await showPremiumPaywallSheet(
          context: context,
          allowRewarded: false,
          trigger: PaywallTrigger.favorites,
        );
      }
    } catch (e) {
      _revertOptimisticFavorite();
      debugPrint('Error toggling favorite: $e');
      if (mounted) {
        showAppSnack(
          context,
          'Failed to update favorite. Please try again.',
          tone: AppSnackTone.danger,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedPlayer = widget.player;
    final player = watchBackfilledStandingPlayer(
      ref,
      selectedPlayer,
      pair: widget.consultationPair,
    );

    final validCountryCode = ref
        .read(locationServiceProvider)
        .getValidCountryCode(player.countryCode);

    final storedFavorite = ref.watch(
      favoritePlayersProviderNew.select(
        (favoritesAsync) => favoritesAsync.maybeWhen(
          data: (players) =>
              storedFavoriteFor(
                players,
                fideId: player.fideId?.toString(),
                name: player.name,
                countryCode: player.countryCode,
              ) !=
              null,
          orElse: () => false,
          skipLoadingOnRefresh: true,
          skipLoadingOnReload: true,
        ),
      ),
    );
    // Once the provider agrees with the optimistic flip, drop the override so
    // a change made elsewhere (favourites tab, player profile) shows up here.
    // Clearing it during build paints nothing new (both values are equal),
    // so this needs no extra frame.
    if (_optimisticFavorite == storedFavorite) _optimisticFavorite = null;
    final isFavorite = _optimisticFavorite ?? storedFavorite;

    final headerRow = ScorecardPlayerHeader(
      countryCode: validCountryCode,
      rawCountryCode: player.countryCode,
      title: player.title,
      name: player.name,
      pair: widget.consultationPair,
    );

    final card = widget.onEventCard;
    final share = widget.onSharePerformance;
    final sheetTopInset = widget.isSheet ? 16.h + 4.h : 0.0;
    final baseToolbarHeight = card == null
        ? kToolbarHeight
        : context.textExtent(48.sp);
    Widget wrapSheetInset(Widget child) => sheetTopInset > 0
        ? Padding(
            padding: EdgeInsets.only(top: sheetTopInset),
            child: SizedBox(height: baseToolbarHeight, child: child),
          )
        : child;
    final barGround = card == null
        ? context.colors.background
        : (card.solid.value ? card.ground : card.ground.withValues(alpha: 0));
    return SliverAppBar(
      pinned: true,
      primary: !widget.isSheet,
      backgroundColor: barGround,
      surfaceTintColor: card == null ? null : Colors.transparent,
      scrolledUnderElevation: card == null ? null : 0,
      toolbarHeight: baseToolbarHeight + sheetTopInset,
      titleSpacing: card == null ? null : 0,
      elevation: 0,
      centerTitle: false,
      leading: wrapSheetInset(
        IconButton(
          icon: Icon(
            widget.isSheet
                ? Icons.close_rounded
                : Icons.arrow_back_ios_new_outlined,
            color: context.colors.textPrimary,
            size: 22.ic,
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      // Long-press the name for the focus menu: pin the player, their Games
      // tab or this very scorecard, or share the performance. There is no
      // three-dot in the bar on purpose: one would take ~40px from the name
      // and push the heart inward, so the menu rides a gesture instead and
      // the bar lays out exactly as before.
      title: wrapSheetInset(
        Align(
          alignment: Alignment.centerLeft,
          child: Builder(
            builder: (titleContext) => GestureDetector(
              // The name keeps its own tap (share); only the long-press is
              // ours.
              behavior: HitTestBehavior.deferToChild,
              onLongPress: () => CardContextMenu.open(
                titleContext,
                actions: (menuContext) => _menuActions(menuContext, player),
              ),
              onTap: card?.onTitleTap,
              child: card != null || share == null
                  ? PerformanceBarTitle(
                      federation: player.countryCode,
                      title: player.title,
                      name: formatPlayerDisplayName(player.name),
                      event: widget.eventName?.trim() ?? '',
                      reserveEventLine: card?.reserveEventLine ?? false,
                      pair: widget.consultationPair == null ? null : headerRow,
                    )
                  : PlayerNameShareTarget(
                      playerName: player.name,
                      onShare: share,
                      coachmarkEnabled: widget.coachmarkEnabled,
                      coachmarkMessage:
                          'Tap the player’s name to share this performance.',
                      child: headerRow,
                    ),
            ),
          ),
        ),
      ),
      actions: [
        if (card != null && share != null)
          wrapSheetInset(
            IconButton(
              tooltip: 'Share a picture',
              onPressed: share,
              icon: Icon(
                Icons.ios_share_rounded,
                size: 21.ic,
                color: context.colors.textPrimary,
              ),
            ),
          )
        else if (card != null && card.reserveShareSlot)
          wrapSheetInset(const SizedBox(width: kMinInteractiveDimension)),
        wrapSheetInset(
          InkWell(
            onTap: _toggleFavorite,
            child: Container(
              width: 48.w,
              padding: EdgeInsets.all(8.sp),
              child: ScaleTransition(
                scale: _scaleAnimation,
                child: SvgWidget(
                  isFavorite
                      ? SvgAsset.favouriteRedIcon
                      : SvgAsset.favouriteIcon2,
                  semanticsLabel: 'Favorite Icon',
                  height: 20.h,
                  width: 20.w,
                  // Red heart keeps its fill; outline heart is auto-tinted
                  // by SvgWidget so it stays visible on light surfaces.
                  preserveOriginalColors: isFavorite,
                ),
              ),
            ),
          ),
        ),
        SizedBox(width: 8.w),
      ],
    );
  }

  List<LibraryMenuAction> _menuActions(
    BuildContext menuContext,
    PlayerStandingModel player,
  ) {
    final scorecardDraft = scorecardSpaceDraft(
      shareUrl: widget.scorecardShareUrl,
      playerName: player.name,
      eventName: widget.eventName,
    );
    return playerStandingMenuActions(
      menuContext,
      ref,
      player,
      // The bar already shares the performance card, a richer share than the
      // bare profile link.
      includeShare: false,
      extra: [
        if (scorecardDraft != null)
          labeledSpaceMenuAction(
            context: menuContext,
            ref: ref,
            draft: scorecardDraft,
            addLabel: 'Add this scorecard to My Space',
            removeLabel: 'Remove this scorecard from My Space',
          ),
        if (widget.onSharePerformance case final share?)
          LibraryMenuAction(
            icon: Icons.ios_share_rounded,
            label: 'Share performance',
            onSelected: share,
          ),
      ],
    );
  }
}

/// Resolve the side in its explicit category when one was supplied, or in
/// the open event when its standings opened the scorecard without game context.
ConsultationPair? _scorecardConsultationPair(
  WidgetRef ref,
  String sideName,
  String? contextTourId,
) {
  ref.watch(consultationPairsRevisionProvider);
  final registry = ConsultationPairRegistry.instance;
  if (contextTourId != null && contextTourId.isNotEmpty) {
    return registry.lookup(contextTourId, sideName);
  }
  if (!registry.isPairSide(sideName)) return null;
  final detail = ref.read(tourDetailScreenProvider).valueOrNull;
  return registry.lookupInTours([
    detail?.aboutTourModel.id,
    ...?detail?.tours.map((tour) => tour.tour.id),
  ], sideName);
}

/// A player's scorecard in one event as a My Space `link` shortcut: the
/// scorecard has no kind of its own, and its share URL
/// (`/broadcast/<slug>/<id>/player/<fideId>`) is a route the shortcut opener
/// already follows. Null for any other URL (a profile fallback, no event).
SpaceShortcut? scorecardSpaceDraft({
  required String? shareUrl,
  required String playerName,
  String? eventName,
}) {
  final url = shareUrl?.trim() ?? '';
  final uri = Uri.tryParse(url);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host != 'chessever.com' ||
      uri.pathSegments.length < 5 ||
      uri.pathSegments.first != 'broadcast' ||
      uri.pathSegments[uri.pathSegments.length - 2] != 'player') {
    return null;
  }
  final event = eventName?.trim() ?? '';
  final name = playerName.trim();
  return SpaceShortcut.draft(
    kind: SpaceShortcutKind.link,
    targetId: url,
    title: name.isEmpty ? 'Scorecard' : formatPlayerDisplayName(name),
    subtitle: event.isEmpty ? 'Scorecard' : 'Scorecard · $event',
    params: {
      'url': url,
      'type': 'scorecard',
      if (name.isNotEmpty) 'playerName': name,
      if (event.isNotEmpty) 'eventName': event,
    },
  );
}

/// Simplified rating display that uses a cached provider to fetch all ratings
/// at once, avoiding 3 separate API calls for the same player.
class ScorecardRatingDisplay extends ConsumerWidget {
  final String label;
  final String playerName;
  final int? fideId;
  final String timeControlType;
  final String assetPath;
  final VoidCallback? onTap;

  const ScorecardRatingDisplay({
    super.key,
    required this.label,
    required this.playerName,
    this.fideId,
    required this.timeControlType,
    required this.assetPath,
    this.onTap,
    this.searchByName = true,
  });

  /// False for a pair side (`tours.info.consultationPairs`): no rating source
  /// searches by its name.
  final bool searchByName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Use allRatingsProvider which fetches all ratings at once and caches them.
    // This is efficient because the same request key (fideId + playerName) is
    // shared by all 3 rating widgets, so only ONE API call is made.
    final ratingsRequest = AllRatingsRequest(
      fideId: fideId,
      playerName: playerName,
      searchByName: searchByName,
    );
    final ratingsAsync = ref.watch(allRatingsProvider(ratingsRequest));

    // Tablet needs to match avatar height (120.sp), mobile stays at 90.w
    final containerHeight = ResponsiveHelper.isTablet ? 120.sp : 90.w;
    // Tablet-specific sizing for visual balance
    final iconSize = ResponsiveHelper.isTablet ? 22.sp : 18.w;
    final labelFontSize = ResponsiveHelper.isTablet ? 12.sp : 10.sp;
    final elementSpacing = ResponsiveHelper.isTablet ? 6.h : 4.h;

    final ink = context.colors.textPrimary;
    return Semantics(
      button: onTap != null,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: ResponsiveHelper.isTablet ? 6.sp : 3.sp,
            vertical: ResponsiveHelper.isTablet ? 12.sp : 8.sp,
          ),
          width: double.infinity,
          height: context.textExtent(containerHeight),
          decoration: BoxDecoration(
            color: context.colors.surface,
            borderRadius: BorderRadius.circular(8.br),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              TimeControlGlyph(
                assetPath,
                size: iconSize,
                fit: BoxFit.scaleDown,
              ),
              SizedBox(height: elementSpacing),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.textXsMedium.copyWith(
                  color: context.colors.textPrimaryMuted,
                  fontSize: labelFontSize,
                ),
                textAlign: TextAlign.center,
              ),
              SizedBox(height: elementSpacing),
              ratingsAsync.when(
                data: (ratings) {
                  final rating = ratings.getRating(timeControlType);
                  return Text(
                    rating?.toString() ?? '-',
                    style: ResponsiveHelper.isTablet
                        ? AppTypography.textLgBold.copyWith(color: ink)
                        : AppTypography.textMdBold.copyWith(color: ink),
                  );
                },
                loading: () => Skeletonizer(
                  enabled: true,
                  ignoreContainers: true,
                  effect: ShimmerEffect(
                    baseColor: context.colors.surfaceRecessed,
                    highlightColor: context.colors.divider,
                  ),
                  child: Text(
                    '2400',
                    style: ResponsiveHelper.isTablet
                        ? AppTypography.textLgBold.copyWith(color: ink)
                        : AppTypography.textMdBold.copyWith(color: ink),
                  ),
                ),
                error: (_, __) => Text(
                  '-',
                  style: ResponsiveHelper.isTablet
                      ? AppTypography.textLgBold.copyWith(color: ink)
                      : AppTypography.textMdBold.copyWith(color: ink),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens [player]'s performance card as a bottom sheet over the card that is
/// already on screen. Used when an opponent's name is tapped in a scorecard
/// row: [selectedPlayerProvider] is deliberately left alone so dismissing the
/// sheet returns to the original player with its swipe position intact.
Future<void> showOpponentScoreCardSheet({
  required BuildContext context,
  required PlayerStandingModel player,
}) {
  // [MotionSheetRoute] rather than `showModalBottomSheet`: the card is heavy
  // enough that the first frame of it used to outlast a curve-driven
  // transition, which left the sheet appearing at its resting place instead of
  // travelling there. The spring route holds the slide until that frame is
  // done and translates the sheet in and out instead of resizing it.
  return Navigator.of(context).push(
    MotionSheetRoute<void>(
      builder: (_) => _OpponentScoreCardSheet(player: player),
      // The popups' plain scrim, which the card's glass is solved over.
      barrierColor: ChessSheetGlass.barrierColor(context),
      barrierLabel: 'Close player card',
      // Keep the card clear of the status bar. It still reaches the bottom
      // edge, so nothing is inset away from the home indicator.
      viewportPadding: EdgeInsets.only(
        top: MediaQuery.viewPaddingOf(context).top,
      ),
      // Let a slow drag give up once roughly a third of the card is gone,
      // instead of holding on until it is nearly off-screen.
      swipeDismissSensitivity: const SwipeDismissSensitivity(
        dismissalOffset: SheetOffset(0.7),
      ),
    ),
  );
}

class _OpponentScoreCardSheet extends StatefulWidget {
  const _OpponentScoreCardSheet({required this.player});

  final PlayerStandingModel player;

  @override
  State<_OpponentScoreCardSheet> createState() =>
      _OpponentScoreCardSheetState();
}

class _OpponentScoreCardSheetState extends State<_OpponentScoreCardSheet> {
  late PlayerStandingModel _player = widget.player;
  final _tab = ValueNotifier<PerformanceTab?>(null);

  @override
  void dispose() {
    _tab.dispose();
    super.dispose();
  }

  /// Resting height of the sheet, as a fraction of the (already status-bar
  /// reduced) space the route gives it. Keeps it clear of the top edge on
  /// every inset instead of overflowing on devices whose bars eat more.
  static const double _restingSize = 0.94;

  /// The sheet-aware controller driving the card's scroll view. Held so a
  /// nested opponent swap can reset the list to the top.
  ScrollController? _scrollController;

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.sizeOf(context).height;
    final topViewPadding = MediaQuery.viewPaddingOf(context).top;
    // The route insets its viewport by the status bar already, so the resting
    // height is measured against what is left of the screen.
    final restingHeight = (screenHeight - topViewPadding) * _restingSize;

    // The card scrolls internally, and a plain fixed-height sheet loses every
    // downward drag to it: the inner Scrollable is deeper in the hit-test
    // path, so it wins the gesture arena and the sheet never moves.
    // `scrollConfiguration` hands the card a sheet-aware scroll position
    // instead, which is what makes the two gestures share one drag the way iOS
    // does — the list scrolls while it has somewhere to go, and once it is
    // parked at the top the same, uninterrupted drag carries the sheet (and
    // then the route) down with the finger.
    return Sheet(
      scrollConfiguration: const SheetScrollConfiguration(),
      // The one sheet glass, toned to the page the card used to be. The
      // card fills the screen, so it is solid (the frost rule,
      // PopupGlassStyle.frostMaxScreenShare): the glass's look without the
      // live blur, so nothing re-blurs the page behind it on every frame
      // the card scrolls.
      decoration: SheetDecorationBuilder(
        size: SheetSize.stretch,
        builder: (context, child) => ChessSheetGlass(
          radius: 20.br,
          tone: context.colors.background,
          solid: true,
          child: child,
        ),
      ),
      child: SizedBox(
        height: restingHeight,
        // The card is expensive to paint, so keep it on its own layer: the
        // slide then re-composites it rather than repainting it per frame.
        child: RepaintBoundary(
          child: MediaQuery.removePadding(
            context: context,
            // The status bar is already paid for by the route's viewport
            // padding; leaving it in would inset the card a second time.
            removeTop: true,
            child: Builder(
              builder: (context) {
                final scrollController = PrimaryScrollController.of(context);
                _scrollController = scrollController;
                return _buildSheetBody(context, scrollController);
              },
            ),
          ),
        ),
      ),
    );
  }

  /// Swaps the card in place when an opponent is tapped inside the sheet,
  /// instead of stacking a second sheet on top. The new card starts at its
  /// own top synchronously so frame 1 never flashes at the old scroll offset.
  void _showOpponent(PlayerStandingModel next) {
    final controller = _scrollController;
    if (controller != null && controller.hasClients && controller.offset != 0) {
      controller.jumpTo(0);
    }
    setState(() => _player = next);
  }

  Widget _buildSheetBody(
    BuildContext context,
    ScrollController scrollController,
  ) {
    // The rounded top clip and fill already come from ChessSheetGlass above,
    // so this only stacks the grabber over the card.
    return Stack(
      children: [
        _ScoreCardPage(
          player: _player,
          tab: _tab,
          // Neighbour-page guards: the sheet never arms the screenshot
          // nudge or the share coachmark, both of which belong to the
          // card underneath it.
          isActive: false,
          isSheet: true,
          scrollController: scrollController,
          onOpponentSelected: _showOpponent,
        ),
        Positioned(
          top: 8.h,
          left: 0,
          right: 0,
          child: Center(
            child: Container(
              width: 40.w,
              height: 4.h,
              decoration: BoxDecoration(
                color: context.colors.textPrimary.withValues(alpha: 0.22),
                borderRadius: BorderRadius.circular(2.br),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
