import 'package:flutter/cupertino.dart';
import '../../repository/supabase/game/games.dart';
import '../core/watch_event_layout.dart';
import '../core/watch_models.dart';
import '../watch_controller.dart';
import 'watch_game_page.dart';
import 'watch_widgets.dart';
import 'watch_visuals.dart';
import 'watch_event_boards_page.dart';

Widget watchEventPage(WatchController controller, WatchEvent event) =>
    WatchEventBoardsPage(controller: controller, event: event);

Widget watchStandingsPage(WatchController controller, WatchTour initialTour) =>
    _StandingsPage(controller: controller, tour: initialTour);

class _StandingsPage extends StatefulWidget {
  const _StandingsPage({required this.controller, required this.tour});
  final WatchController controller;
  final WatchTour tour;
  @override
  State<_StandingsPage> createState() => _StandingsPageState();
}

class _StandingsPageState extends State<_StandingsPage> {
  bool _following = false;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.controller,
    builder: (context, _) => _standingsContent(
      widget.controller,
      widget.tour,
      _following && widget.controller.account.signedIn,
      () => setState(() => _following = !_following),
    ),
  );
}

Widget _standingsContent(
  WatchController controller,
  WatchTour initialTour,
  bool following,
  VoidCallback toggle,
) => WatchDataPage<WatchTour>(
  title: 'Players & scores',
  sourceKey: initialTour.id,
  updates: () => controller.repository.watchTour(initialTour.id),
  load: (_) async {
    final tours = await controller.repository.tours(initialTour.eventId);
    return tours.where((t) => t.id == initialTour.id).toList();
  },
  items: (context, tours) => [
    if (controller.account.signedIn)
      WatchRow(
        label: following ? 'Show all players' : 'Show followed players',
        onTap: toggle,
      ),
    for (final tour in tours) ...[
      if (following &&
          !tour.players.any(
            (p) => controller.account.followsPlayer(p.fideId, p.name),
          ))
        const WatchNote('No followed players in this section.'),
      if (tour.players.isEmpty)
        const WatchNote('Standings have not been published yet.'),
      for (final player in tour.standings.where(
        (p) => !following || controller.account.followsPlayer(p.fideId, p.name),
      ))
        WatchRow(
          label: player.name,
          visual: watchFederation(player.federation),
          detail: [
            if (player.rank != null) '#${player.rank}',
            if (player.title.isNotEmpty) player.title,
            if (player.rating != null) '${player.rating}',
            if (player.score != null) watchStandingScore(player),
          ].join(' · '),
          trailing: controller.account.followsPlayer(player.fideId, player.name)
              ? const Icon(
                  CupertinoIcons.star_fill,
                  semanticLabel: 'Followed on iPhone',
                  size: 14,
                  color: WatchStyle.ink,
                )
              : null,
          onTap: () =>
              watchPush(context, watchScorecardPage(controller, tour, player)),
        ),
    ],
  ],
);

class _PlayerCard {
  const _PlayerCard(this.tour, this.player, this.games);
  final WatchTour tour;
  final WatchStanding player;
  final List<Games> games;
}

Widget watchScorecardPage(
  WatchController controller,
  WatchTour tour,
  WatchStanding player,
) => WatchDataPage<_PlayerCard>(
  title: player.name,
  sourceKey: '${tour.id}/${player.fideId ?? player.name}',
  updates: () => controller.repository.watchTour(tour.id),
  load: (_) async {
    final tours = await controller.repository.tours(tour.eventId);
    final currentTour = tours.where((t) => t.id == tour.id).firstOrNull ?? tour;
    final currentPlayer =
        currentTour.players
            .where(
              (p) => player.fideId != null
                  ? p.fideId == player.fideId
                  : p.name == player.name,
            )
            .firstOrNull ??
        player;
    final games = await controller.repository.scorecard(tour.id, currentPlayer);
    return [_PlayerCard(currentTour, currentPlayer, games)];
  },
  items: (context, cards) => [
    for (final card in cards) ...[
      Semantics(
        label:
            'Published score ${watchScore(card.player.score)} '
            '${card.player.played == null ? '' : 'from ${card.player.played} games'}',
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            WatchStyle.contentInset,
            0,
            WatchStyle.contentInset,
            12,
          ),
          child: Text(
            card.player.score == null
                ? 'Score unavailable'
                : watchStandingScore(card.player),
            style: const TextStyle(
              fontSize: 32,
              color: WatchStyle.ink,
              fontWeight: FontWeight.w600,
              height: 1.2,
            ),
          ),
        ),
      ),
      if (card.player.rank != null) WatchNote('Rank ${card.player.rank}'),
      if (card.player.performance != null || card.player.ratingDiff != null)
        WatchNote(
          [
            if (card.player.performance != null)
              'Performance ${card.player.performance}',
            if (card.player.ratingDiff != null)
              'Rating ${card.player.ratingDiff! >= 0 ? '+' : ''}${card.player.ratingDiff}',
          ].join('\n'),
        ),
      if (card.games.isEmpty)
        const WatchNote('No individual games have been published.'),
      for (final game in card.games)
        WatchRow(
          label: _opponent(game, card.player),
          leading: WatchResultMark(_playerResult(game, card.player)),
          detail:
              '${watchRoundNameFromSlug(game.roundSlug)} · '
              '${_playerIsWhite(game, card.player) ? 'White' : 'Black'}',
          semanticLabel:
              '${_playerResult(game, card.player).spoken} against '
              '${_opponent(game, card.player)}, '
              '${watchRoundNameFromSlug(game.roundSlug)}, '
              '${_playerIsWhite(game, card.player) ? 'White' : 'Black'}',
          onTap: () => watchPush(
            context,
            WatchGamePage(controller: controller, game: game, tour: card.tour),
          ),
        ),
    ],
  ],
);

String _opponent(Games game, WatchStanding player) =>
    game.players
        ?.where((p) => !watchPlayerMatches(p, player))
        .firstOrNull
        ?.name ??
    'Opponent unavailable';

bool _playerIsWhite(Games game, WatchStanding player) {
  final white = game.players?.firstOrNull;
  return white != null && watchPlayerMatches(white, player);
}

/// A published pairing nobody has moved in yet carries the unfinished
/// status too; only a game with moves on it is live.
WatchOutcome _playerResult(Games game, WatchStanding player) =>
    watchGameIsFinished(game)
    ? watchOutcome(game.status, white: _playerIsWhite(game, player))
    : watchGameIsPlaying(game)
    ? WatchOutcome.live
    : WatchOutcome.pending;
