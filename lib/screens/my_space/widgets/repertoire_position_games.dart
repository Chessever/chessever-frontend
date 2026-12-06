import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/screens/gamebase/widgets/position_games_sheet.dart'
    show mapGamebasePreviewToTourModel, openGamebaseGame;
import 'package:chessever2/screens/library/widgets/library_game_card.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_positions_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/utils/date_time_provider.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

// Repertoire's named-opening feed uses a UTC game-day key, not indexing time.
String _utcDay(DateTime now) => now.toUtc().toIso8601String().split('T').first;

class RepertoirePositionGames extends ConsumerWidget {
  const RepertoirePositionGames({
    super.key,
    required this.position,
    required this.onClear,
  });

  final RepertoirePosition position;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final day = ref.watch(
      dateTimeProvider.select(
        (value) => _utcDay(value.valueOrNull ?? DateTime.now()),
      ),
    );
    return Column(
      children: [
        ListTile(
          dense: true,
          title: Text(
            position.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: const Text('Position · Today · Finished games'),
          trailing: IconButton(
            tooltip: 'Clear position filter',
            icon: const Icon(Icons.close_rounded),
            onPressed: onClear,
          ),
        ),
        Expanded(
          child: _DayGames(key: ValueKey(day), day: day, fen: position.fen),
        ),
      ],
    );
  }
}

class _DayGames extends ConsumerStatefulWidget {
  const _DayGames({required super.key, required this.day, required this.fen});

  final String day;
  final String fen;

  @override
  ConsumerState<_DayGames> createState() => _DayGamesState();
}

class _DayGamesState extends ConsumerState<_DayGames> {
  List<GamesTourModel> _games = const [];
  bool _loading = false;
  bool _failed = false;

  /// The server answered but ignored the day: a Gamebase older than the
  /// day filter. Nothing failed; the games simply aren't offered yet.
  bool _unsupported = false;
  bool _retryRefresh = true;
  bool _hasMore = false;
  int _nextPage = 0;

  @override
  void initState() {
    super.initState();
    _load(refresh: true);
  }

  Future<void> _load({bool refresh = false}) async {
    if (_loading) return;
    final page = refresh ? 0 : _nextPage;
    setState(() {
      _loading = true;
      _failed = false;
      _unsupported = false;
    });
    try {
      final result = await ref
          .read(gamebaseRepositoryProvider)
          .getFinishedFenPositionGamesOnDate(
            fen: widget.fen,
            onDate: widget.day,
            pageNumber: page,
          );
      // Older Gamebase versions silently ignore unknown query parameters. Do
      // not render the unscoped archive on a server that hasn't deployed yet.
      if (result.status == 'success' && result.metadata.onDate == null) {
        if (mounted) setState(() => _unsupported = true);
        return;
      }
      if (result.status != 'success' ||
          result.metadata.onDate != widget.day ||
          result.metadata.pageNumber != page ||
          result.metadata.hasMoreValue == null) {
        throw const FormatException('Unconfirmed position-games day');
      }
      final byId = {
        if (!refresh)
          for (final game in _games) game.gameId: game,
      };
      for (final row in result.data) {
        if (row['id'] is! String || (row['id'] as String).isEmpty) continue;
        if (!const {'W', 'B', 'D'}.contains(row['result'])) continue;
        final game = mapGamebasePreviewToTourModel(row);
        byId.putIfAbsent(game.gameId, () => game);
      }
      if (!mounted) return;
      setState(() {
        _games = byId.values.toList(growable: false);
        _hasMore = result.metadata.hasMore;
        _nextPage = page + 1;
      });
    } catch (_) {
      if (mounted)
        setState(() {
          _failed = true;
          _retryRefresh = refresh;
        });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _games.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    final showFooter = _hasMore || _failed || _unsupported || _games.isEmpty;
    return RefreshIndicator(
      onRefresh: () => _load(refresh: true),
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        itemCount: _games.length + (showFooter ? 1 : 0),
        itemBuilder: (context, index) {
          if (index == _games.length) {
            if (_unsupported) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Text(
                    'Today’s games for saved positions aren’t available yet.',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }
            if (_failed) {
              return Column(
                children: [
                  const Text('Couldn’t load position games. Try again.'),
                  TextButton(
                    onPressed: () => _load(refresh: _retryRefresh),
                    child: const Text('Retry'),
                  ),
                ],
              );
            }
            if (_hasMore) {
              return Center(
                child: TextButton(
                  onPressed: _loading ? null : _load,
                  child: Text(_loading ? 'Loading…' : 'Load more'),
                ),
              );
            }
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text(
                  'No finished games reached this position today.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          final game = _games[index];
          return LibraryGameCard(
            game: game,
            eventName: game.tourSlug,
            eco: game.eco,
            date: game.lastMoveTime,
            onTap: () =>
                openGamebaseGame(context, ref, game, _games, index, widget.fen),
          );
        },
      ),
    );
  }
}
