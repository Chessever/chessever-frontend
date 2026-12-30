import 'package:chessever2/widgets/paywall/premium_game_access.dart';
import 'package:chessever2/widgets/star_notifications.dart';
import 'package:share_plus/share_plus.dart';
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/utils/favorite_constants.dart';
import 'package:chessever2/utils/favorite_limit_guard.dart';
import 'package:chessever2/utils/user_error_message.dart';
import 'package:chessever2/widgets/auth/auth_upgrade_sheet.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/paywall/premium_paywall_sheet.dart';
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/widgets/figma_player_card.dart';
import 'package:chessever2/screens/for_you/discovery/models/discovery_models.dart';
import 'package:chessever2/screens/for_you/discovery/providers/discovery_hub_provider.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/discovery_common.dart';
import 'package:chessever2/screens/player_profile/player_profile_screen.dart';
import 'package:chessever2/screens/player_profile/utils/player_menu_actions.dart';
import 'package:chessever2/screens/player_profile/widgets/lifted_row_menu.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/tablet_safe_menu.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';

Future<bool> ensureMostLikedContentAccess(BuildContext context) =>
    ensurePremiumGameAccess(
      context,
      featureId: 'most_liked_rankings',
      returnTo: discoveryReturnTo('most_liked'),
    );

/// Whether [game] is the one Discovery shows, the week's most liked. It opens
/// for everyone, from Discovery and from the ranking alike; the others are
/// Premium.
Future<bool> isFreeLikedGame(BuildContext context, GamesTourModel game) async {
  final lead = ProviderScope.containerOf(
    context,
    listen: false,
  ).listen(discoveryLikedLeadProvider.future, (_, _) {});
  try {
    return (await lead.read())?.game.gameId == game.gameId;
  } catch (_) {
    return false;
  } finally {
    lead.close();
  }
}

/// Long-press menu for a ranking section or its selected date.
Future<void> showMostLikedShareMenu(
  BuildContext context, {
  required MostLikedPeriod period,
  required MostLikedView view,
  DateTime? date,
}) async {
  final box = context.findRenderObject() as RenderBox?;
  final overlay =
      Navigator.of(context).overlay?.context.findRenderObject() as RenderBox?;
  if (box == null || overlay == null) return;
  final origin = box.localToGlobal(Offset.zero) & box.size;
  HapticFeedbackService.medium();
  // The one glass popup menu (tablet-safe against the phantom tap that
  // follows a long-press).
  final selected = await showTabletSafeMenu<bool>(
    context: context,
    position: RelativeRect.fromRect(origin, Offset.zero & overlay.size),
    items: const [PopupMenuItem(value: true, child: Text('Share'))],
  );
  if (selected != true || !context.mounted) return;
  try {
    final shareResult = await Share.share(
      mostLikedShareUri(period, date: date, view: view).toString(),
      subject: 'ChessEver Likes · ${period.label}',
      sharePositionOrigin: origin,
    );
    Telemetry.log(TelemetryEvents.contentShared, {
      'object': 'most_liked',
      'method': 'system_sheet',
      'result': shareResult.status.name,
    });
  } catch (error) {
    if (context.mounted) {
      showAppSnack(context, userFacingError(error), tone: AppSnackTone.danger);
    }
  }
}

/// "‹  21–27 Sep  ›": walks the picked period one day, week, month or year
/// at a time. Earlier periods stop at the first day there were likes; the
/// next arrow is disabled on the current period, since the future has no
/// ranking. The page's one date control ([DiscoveryDateStepper]), so it
/// reads exactly like the Miniatures one.
class MostLikedDateControl extends StatelessWidget {
  const MostLikedDateControl({
    super.key,
    required this.query,
    required this.now,
    required this.onPrevious,
    required this.onNext,
    this.edgeInset = 0,
    this.view = MostLikedView.games,
  });

  final MostLikedQuery query;
  final MostLikedView view;
  final DateTime now;

  /// Null when there is no earlier period to go to.
  final VoidCallback? onPrevious;

  /// Null on the current period.
  final VoidCallback? onNext;

  /// See [DiscoveryDateStepper.edgeInset].
  final double edgeInset;

  String get _unit => switch (query.period) {
    MostLikedPeriod.today => 'day',
    MostLikedPeriod.week => 'week',
    MostLikedPeriod.month => 'month',
    MostLikedPeriod.year => 'year',
  };

  @override
  Widget build(BuildContext context) {
    final label = query.label(now);
    return DiscoveryDateStepper(
      label: label,
      labelBuilder: (label) => Builder(
        builder: (labelContext) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPress: () => showMostLikedShareMenu(
            labelContext,
            period: query.period,
            date: query.start,
            view: view,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Tooltip(
              message: 'Resets at 00:00 UTC',
              triggerMode: TooltipTriggerMode.tap,
              child: label,
            ),
          ),
        ),
      ),
      labelSemantics: 'Most liked, $label. Resets at 00:00 UTC',
      previousSemantics: 'Previous $_unit',
      nextSemantics: 'Next $_unit',
      onPrevious: onPrevious,
      onNext: onNext,
      edgeInset: edgeInset,
    );
  }
}

/// The Players view: everyone with a game in the ranking, most-liked first.
/// Uses the same player card as Favorites, Countrymen and standings, with
/// likes beneath the rating and the same working favorite heart. A tap opens
/// the player's profile; a long press lifts the row into its focus menu (profile,
/// My Space, share, favourites).
class MostLikedPlayersList extends StatelessWidget {
  const MostLikedPlayersList({
    super.key,
    required this.players,
    this.onPick,
    this.sliver = false,
  });

  final List<MostLikedPlayer> players;

  /// When set, tapping a row picks them (the page narrows Games to them)
  /// instead of opening their profile.
  final ValueChanged<MostLikedPlayer>? onPick;

  /// Inside a scroll view's own slivers: only the rows near the screen are
  /// built.
  final bool sliver;

  /// Who a row is, whatever their rank: a page that loads more can move them.
  static Key _keyOf(MostLikedPlayer row) {
    final p = row.player;
    final fide = p.fideId;
    final gamebase = p.gamebasePlayerId?.trim() ?? '';
    final id = fide != null && fide > 0
        ? 'fide:$fide'
        : gamebase.isNotEmpty
        ? 'gamebase:$gamebase'
        : 'name:${p.name.trim().toLowerCase()}';
    return ValueKey('most_liked_player_$id');
  }

  Widget _row(MostLikedPlayer row) =>
      _PlayerRow(key: _keyOf(row), row: row, onPick: onPick);

  /// A row's height at the default text size.
  static double get rowHeight => 80.w;

  /// The rank column.
  static double get rankWidth => 24.w;

  /// The profile circle's diameter.
  static double get avatarSize => 56.w;

  @override
  Widget build(BuildContext context) {
    final padding = EdgeInsets.symmetric(horizontal: discoveryGutter);
    if (sliver) {
      final at = {for (final (i, row) in players.indexed) _keyOf(row): i};
      return SliverPadding(
        padding: padding,
        sliver: SliverList.builder(
          itemCount: players.length,
          findChildIndexCallback: (key) => at[key],
          itemBuilder: (context, index) => _row(players[index]),
        ),
      );
    }
    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [for (final row in players) _row(row)],
      ),
    );
  }
}

class _PlayerRow extends ConsumerWidget {
  const _PlayerRow({super.key, required this.row, this.onPick});

  final MostLikedPlayer row;
  final ValueChanged<MostLikedPlayer>? onPick;

  void _tap(BuildContext context) {
    final pick = onPick;
    if (pick != null) {
      HapticFeedbackService.cardTap();
      pick(row);
      return;
    }
    _open(context);
  }

  Future<void> _open(BuildContext context) async {
    HapticFeedbackService.cardTap();
    if (!await ensureMostLikedContentAccess(context) || !context.mounted) {
      return;
    }
    final p = row.player;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerProfileScreen(
          fideId: p.fideId,
          playerName: p.name,
          title: p.title.trim().isEmpty ? null : p.title.trim(),
          federation: p.countryCode.trim().isEmpty
              ? null
              : p.countryCode.trim(),
          rating: p.rating > 0 ? p.rating : null,
          gamebasePlayerId: p.gamebasePlayerId,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = row.player;
    final title = p.title.trim();
    final flag = p.countryCode.trim();
    final games = row.games == 1 ? '1 game' : '${row.games} games';
    final detail = [if (p.rating > 0) '${p.rating}', games].join(' · ');
    // Only this player's own star: another one's leaves the row alone.
    final favorite = ref.watch(
      favoritePlayersProviderNew.select(
        (favorites) => favorites.valueOrNull
            ?.where(
              (f) => favoritePlayerMatchesIdentity(
                f,
                fideId: p.fideId?.toString(),
                playerName: p.name,
              ),
            )
            .firstOrNull,
      ),
    );
    final isFavorite = favorite != null;

    Future<void> toggleFavorite() async {
      final allowed = await requireFullAuthGuard(context);
      if (!allowed || !context.mounted) return;
      try {
        if (!isFavorite) {
          final canAdd = await canAddMoreFavorites(context, ref);
          if (!canAdd || !context.mounted) return;
        }
        HapticFeedbackService.medium();
        final notifier = ref.read(favoritePlayersProviderNew.notifier);
        if (favorite != null) {
          await notifier.removeFavorite(
            favorite.playerName,
            fideId: favorite.fideId,
          );
        } else {
          await notifier.setFavorite(
            isFavorited: true,
            analyticsSource: 'most_liked',
            starFlow: playerStarNotificationFlow(context),
            fideId: p.fideId?.toString(),
            playerName: p.name,
            countryCode: flag,
            rating: p.rating,
            title: title,
            gamebasePlayerId: p.gamebasePlayerId,
          );
        }
      } on FavoriteLimitExceededException {
        if (context.mounted) {
          await showPremiumPaywallSheet(
            context: context,
            allowRewarded: false,
            trigger: PaywallTrigger.favorites,
          );
        }
      } catch (error) {
        if (context.mounted) {
          showAppSnack(
            context,
            userFacingError(error),
            tone: AppSnackTone.danger,
          );
        }
      }
    }

    // Long-press lifts the row into the shared focus menu. The row's one
    // semantics node sits above the menu and carries both actions, so a
    // screen reader can open the profile and reach the menu from the row.
    final menu = LiftedRowMenu(
      onPreviewTap: () => _open(context),
      actions: (rowContext) => playerMenuActions(
        rowContext,
        ref,
        playerName: p.name,
        fideId: p.fideId,
        title: title.isEmpty ? null : title,
        federation: flag.isEmpty ? null : flag,
        rating: p.rating > 0 ? p.rating : null,
        gamebasePlayerId: p.gamebasePlayerId,
        onOpen: () {
          if (context.mounted) _open(context);
        },
      ),
      child: FigmaPlayerCard(
        player: PlayerStandingModel(
          name: p.name,
          fideId: p.fideId,
          gamebasePlayerId: p.gamebasePlayerId,
          title: title.isEmpty ? null : title,
          countryCode: flag,
          score: p.rating,
          scoreChange: 0,
          hasRatingDiff: false,
          matchScore: null,
        ),
        rank: row.rank,
        onTap: () => _tap(context),
        hideMissingRating: true,
        detail: discoveryLikes(row.likes),
        isFavorite: isFavorite,
        onToggleFavorite: toggleFavorite,
      ),
    );
    final likes = discoveryLikes(row.likes);
    return Builder(
      builder: (rowContext) => Semantics(
        container: true,
        button: true,
        label:
            '${row.rank}, ${[if (title.isNotEmpty) title, p.name].join(' ')}, '
            '$detail, $likes',
        onTap: () => _tap(context),
        onLongPress: () => menu.open(rowContext),
        onLongPressHint: 'More actions',
        explicitChildNodes: true,
        child: menu,
      ),
    );
  }
}
