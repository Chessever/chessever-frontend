import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:realtime_client/realtime_client.dart';
import '../../repository/supabase/game/games.dart';
import 'watch_models.dart';

/// Public, read-only projections from the production feed. Account queries stay
/// on the authenticated phone. Requests time out and lists paginate explicitly.
class WatchRepository {
  WatchRepository({
    required this.apiKey,
    http.Client? client,
    this.realtimeFactory,
  }) : _client = client ?? http.Client();
  static const productionUrl = 'https://oelbsuggrzyqwzmvidju.supabase.co';
  static const pageSize = 30;
  static const gameColumns =
      'id,round_id,round_slug,tour_id,tour_slug,name,fen,'
      'players,last_move,status,board_nr,last_move_time,last_clock_white,'
      'last_clock_black';
  String apiKey;
  final http.Client _client;
  final RealtimeClient Function(String apiKey)? realtimeFactory;
  final _liveStops = <Future<void> Function()>{};
  RealtimeClient? _realtime;
  int _channelId = 0;
  final _artwork = <String, Future<String?>>{};
  bool get configured => apiKey.isNotEmpty;

  /// Only visible rows request artwork. Reuse it through navigation and keep
  /// images optional so a missing tournament photo never blocks the feed.
  Future<String?> eventArtwork(String eventId) =>
      _artwork.putIfAbsent(eventId, () async {
        try {
          final rows = await _get('tours', {
            'select': 'image',
            'group_broadcast_id': 'eq.$eventId',
            'image': 'not.is.null',
            'order': 'avg_elo.desc.nullslast,id.asc',
            'limit': '1',
          });
          final image = rows.firstOrNull?['image'];
          return image is String && Uri.tryParse(image)?.scheme == 'https'
              ? image
              : null;
        } catch (_) {
          _artwork.remove(eventId);
          return null;
        }
      });

  Future<List<Map<String, dynamic>>> _get(
    String table,
    Map<String, String> query,
  ) async {
    if (!configured) {
      throw const WatchDataException('Open ChessEver on iPhone to connect.');
    }
    final response = await _client
        .get(
          Uri.parse(
            '$productionUrl/rest/v1/$table',
          ).replace(queryParameters: query),
          headers: {'apikey': apiKey, 'Authorization': 'Bearer $apiKey'},
        )
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw const WatchDataException(
        'The live feed is unavailable. Try again.',
      );
    }
    final rows = jsonDecode(response.body) as List;
    return rows.map((r) => Map<String, dynamic>.from(r as Map)).toList();
  }

  Future<List<WatchEvent>> events({int offset = 0}) async =>
      (await _get('group_broadcasts_current', {
        'select': 'id,name,time_control,date_closest_round',
        'order': 'max_avg_elo.desc.nullslast,id.asc',
        'offset': '$offset',
        'limit': '$pageSize',
      })).map(WatchEvent.fromJson).toList();

  /// PostgREST `in.(…)` filter. Every id is quoted, so an id with a comma or
  /// a space still reads as one value.
  static String inList(Iterable<String> ids) =>
      'in.(${ids.map((id) => '"${id.replaceAll('"', '\\"')}"').join(',')})';

  Future<List<WatchTour>> tours(String eventId) async {
    // Sections are usually few, but do not silently drop large team events.
    final rows = <Map<String, dynamic>>[];
    for (var offset = 0; ; offset += pageSize) {
      final page = await _get('tours', {
        'select':
            'id,name,slug,avg_elo,dates,is_mirror,group_broadcast_id,players',
        'group_broadcast_id': 'eq.$eventId',
        'order': 'avg_elo.desc.nullslast,id.asc',
        'offset': '$offset',
        'limit': '$pageSize',
      });
      rows.addAll(page);
      if (page.length < pageSize) break;
    }
    return rows.map(WatchTour.fromJson).toList();
  }

  Future<List<WatchRound>> rounds(String tourId) async {
    final rows = <Map<String, dynamic>>[];
    for (var offset = 0; ; offset += pageSize) {
      final page = await _get('rounds', {
        'select': 'id,name,starts_at',
        'tour_id': 'eq.$tourId',
        'order': 'created_at.asc,id.asc',
        'offset': '$offset',
        'limit': '$pageSize',
      });
      rows.addAll(page);
      if (page.length < pageSize) break;
    }
    return rows.map(WatchRound.fromJson).toList();
  }

  /// Every round of [tourIds] in one request, schedule order within a tour.
  Future<List<WatchRound>> eventRounds(Iterable<String> tourIds) async {
    final ids = tourIds.toList();
    if (ids.isEmpty) return const [];
    final rows = <Map<String, dynamic>>[];
    for (var offset = 0; ; offset += layoutPageSize) {
      final page = await _get('rounds', {
        'select': 'id,name,starts_at,tour_id',
        'tour_id': inList(ids),
        'order': 'tour_id.asc,created_at.asc,id.asc',
        'offset': '$offset',
        'limit': '$layoutPageSize',
      });
      rows.addAll(page);
      if (page.length < layoutPageSize) break;
    }
    return rows.map(WatchRound.fromJson).toList();
  }

  /// The compact layout of every board of [tourIds]: who plays whom on which
  /// board of which round, and whether it is being played, without the
  /// position. It lays the whole event out in one round trip; positions and
  /// clocks follow per board through [gamesByIds] as boards come on screen.
  static const layoutPageSize = 1000;
  static const layoutColumns =
      'id,round_id,round_slug,tour_id,tour_slug,status,board_nr,'
      'last_move,last_move_time,players';
  Future<List<Games>> eventBoards(Iterable<String> tourIds) async {
    final ids = tourIds.toList();
    if (ids.isEmpty) return const [];
    final rows = <Map<String, dynamic>>[];
    for (var offset = 0; ; offset += layoutPageSize) {
      final page = await _get('games', {
        'select': layoutColumns,
        'tour_id': inList(ids),
        'order': 'board_nr.asc.nullslast,id.asc',
        'offset': '$offset',
        'limit': '$layoutPageSize',
      });
      rows.addAll(page);
      if (page.length < layoutPageSize) break;
    }
    return rows.map(Games.fromJson).toList();
  }

  /// Full rows (position, clocks, last move) for up to [pageSize] boards.
  Future<List<Games>> gamesByIds(Iterable<String> gameIds) async {
    final ids = gameIds.toList();
    if (ids.isEmpty) return const [];
    return (await _get('games', {
      'select': gameColumns,
      'id': inList(ids),
      'limit': '${ids.length}',
    })).map(Games.fromJson).toList();
  }

  Future<List<Games>> games(String roundId, {int offset = 0}) async =>
      (await _get('games', {
        'select': gameColumns,
        'round_id': 'eq.$roundId',
        'order': 'board_nr.asc.nullslast,id.asc',
        'offset': '$offset',
        'limit': '$pageSize',
      })).map(Games.fromJson).toList();

  /// Load history only on demand; board lists and live snapshots stay compact.
  Future<String?> gamePgn(String id) async {
    final rows = await _get('games', {
      'select': 'pgn',
      'id': 'eq.$id',
      'limit': '1',
    });
    return rows.firstOrNull?['pgn'] as String?;
  }

  Future<Games?> game(String id) async {
    final rows = await _get('games', {
      'select': gameColumns,
      'id': 'eq.$id',
      'limit': '1',
    });
    return rows.isEmpty ? null : Games.fromJson(rows.first);
  }

  /// A shared socket carries scoped table changes for all visible surfaces.
  /// A join event asks the consumer to reconcile once, including after reconnect.
  Stream<WatchChange> watchChanges(List<WatchTable> tables) {
    if (tables.isEmpty || !configured) return const Stream.empty();
    late final StreamController<WatchChange> updates;
    RealtimeChannel? channel;
    var stopped = false;
    Future<void> stop() async {
      if (stopped) return;
      stopped = true;
      _liveStops.remove(stop);
      final client = _realtime;
      if (channel != null) await client?.removeChannel(channel!);
      if (_liveStops.isEmpty) {
        await client?.disconnect();
        if (identical(client, _realtime)) _realtime = null;
      }
    }

    updates = StreamController<WatchChange>(
      onListen: () {
        _liveStops.add(stop);
        try {
          final client = _realtime ??=
              realtimeFactory?.call(apiKey) ??
              RealtimeClient(
                Uri.parse(
                  '$productionUrl/realtime/v1',
                ).replace(scheme: 'wss').toString(),
                params: {'apikey': apiKey},
                timeout: const Duration(seconds: 8),
                disconnectOnEmptyChannelsAfter: Duration.zero,
              );
          channel = client.channel('watch-${_channelId++}');
          for (final table in tables) {
            channel!.onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: table.name,
              filter: table.column == null
                  ? null
                  : PostgresChangeFilter(
                      type: table.value is Iterable
                          ? PostgresChangeFilterType.inFilter
                          : PostgresChangeFilterType.eq,
                      column: table.column!,
                      value: table.value,
                    ),
              callback: (payload) {
                if (!stopped) {
                  if (payload.table == 'tours' ||
                      payload.table == 'group_broadcasts') {
                    final eventId = payload.table == 'tours'
                        ? payload.newRecord['group_broadcast_id']
                        : payload.newRecord['id'];
                    if (eventId is String) _artwork.remove(eventId);
                  }
                  updates.add(
                    WatchChange(
                      payload.table,
                      payload.newRecord,
                      oldRow: payload.oldRecord,
                    ),
                  );
                }
              },
            );
          }
          channel!.subscribe((status, error) {
            if (stopped) return;
            if (status == RealtimeSubscribeStatus.subscribed) {
              if (tables.any(
                (t) => t.name == 'tours' || t.name == 'group_broadcasts',
              )) {
                _artwork.clear();
              }
              updates.add(const WatchChange.joined());
            } else if (status == RealtimeSubscribeStatus.channelError ||
                status == RealtimeSubscribeStatus.timedOut) {
              updates.addError(
                const WatchDataException('Live connection interrupted.'),
              );
            }
          });
        } catch (error, stack) {
          updates.addError(error, stack);
        }
      },
      onCancel: stop,
    );
    return updates.stream;
  }

  Stream<WatchChange> watchCurrent() => watchChanges(const [
    WatchTable('group_broadcasts'),
    WatchTable('tours'),
    WatchTable('rounds'),
    WatchTable('settings'),
  ]);

  Stream<WatchChange> watchTour(String tourId) {
    final seen = <String, String>{};
    return watchChanges([
      WatchTable('tours', column: 'id', value: tourId),
      WatchTable('games', column: 'tour_id', value: tourId),
      WatchTable('rounds', column: 'tour_id', value: tourId),
    ]).where((change) {
      if (change.connected) {
        seen.clear();
        return true;
      }
      if (change.table != 'games' || change.row.isEmpty) return true;
      final row = change.row;
      final id = row['id'] as String;
      final signature = jsonEncode([
        row['status'],
        row['round_id'],
        row['board_nr'],
        (row['players'] as List?)
            ?.map((p) => Map<String, dynamic>.from(p as Map)..remove('clock'))
            .toList(),
      ]);
      if (seen[id] == signature) return false;
      seen[id] = signature;
      return true;
    });
  }

  /// Watch the displayed position's stored evaluations, including a position
  /// first analysed after this page opened. The primary Gamebase answer still
  /// wins; these rows also provide a live fallback when it has no answer.
  Stream<WatchChange> watchEvaluation(String fen) {
    final key = fen.trim().split(RegExp(r'\s+')).take(4).join(' ');
    late final StreamController<WatchChange> updates;
    StreamSubscription<WatchChange>? positions;
    StreamSubscription<WatchChange>? evals;
    var stopped = false;
    var revision = 0;
    String? positionKey;
    Future<void> load() async {
      final request = ++revision;
      try {
        final rows = await _get('positions', {
          'select': 'id',
          'fen': 'like.$key %',
          'limit': '30',
        });
        if (stopped || request != revision) return;
        final ids = rows.map((r) => r['id']).toList();
        final nextKey = ids.join(',');
        if (nextKey == positionKey) return;
        positionKey = nextKey;
        await evals?.cancel();
        if (stopped || ids.isEmpty) return;
        evals =
            watchChanges([
              WatchTable('evals', column: 'position_id', value: ids),
            ]).listen(
              (change) async {
                if (stopped) return;
                if (!change.connected) {
                  revision++;
                  updates.add(change);
                  return;
                }
                final before = revision;
                try {
                  final values = await _get('evals', {
                    'select': 'depth,pvs',
                    'position_id': inList(ids.map((id) => '$id')),
                    'order': 'depth.desc',
                    'limit': '1',
                  });
                  if (!stopped && revision == before && values.isNotEmpty) {
                    updates.add(WatchChange('evals', values.first));
                  }
                } catch (error, stack) {
                  if (!stopped) updates.addError(error, stack);
                }
              },
              onError: (Object error, StackTrace stack) {
                if (!stopped) updates.addError(error, stack);
              },
            );
      } catch (error, stack) {
        if (!stopped) updates.addError(error, stack);
      }
    }

    updates = StreamController<WatchChange>(
      onListen: () {
        positions =
            watchChanges([
              WatchTable('positions', column: 'fen', value: fen),
            ]).listen(
              (change) {
                if (stopped) return;
                if (change.connected) updates.add(change);
                unawaited(load());
              },
              onError: (Object error, StackTrace stack) {
                if (!stopped) updates.addError(error, stack);
              },
            );
      },
      onCancel: () async {
        stopped = true;
        await positions?.cancel();
        await evals?.cancel();
      },
    );
    return updates.stream;
  }

  /// Full atomic game rows, plus one snapshot per successful socket join.
  /// An in-flight snapshot cannot overwrite a newer pushed row.
  Stream<Games> watchGames(Iterable<String> gameIds) {
    final ids = gameIds.toSet().take(pageSize).toList()..sort();
    if (ids.isEmpty || !configured) return const Stream.empty();
    late final StreamController<Games> updates;
    StreamSubscription<WatchChange>? subscription;
    var stopped = false;
    final revisions = <String, int>{};
    Future<void> reconcile() async {
      final before = Map.of(revisions);
      try {
        final games = await gamesByIds(ids);
        if (stopped) return;
        for (final game in games) {
          if (revisions[game.id] == before[game.id]) {
            updates.add(game);
          }
        }
      } catch (error, stack) {
        if (!stopped) updates.addError(error, stack);
      }
    }

    updates = StreamController<Games>(
      onListen: () {
        subscription =
            watchChanges([
              WatchTable('games', column: 'id', value: ids),
            ]).listen(
              (change) {
                if (change.connected) {
                  unawaited(reconcile());
                  return;
                }
                if (change.row.isEmpty || !ids.contains(change.row['id'])) {
                  return;
                }
                try {
                  final game = Games.fromJson(change.row);
                  revisions[game.id] = (revisions[game.id] ?? 0) + 1;
                  updates.add(game);
                } catch (error, stack) {
                  updates.addError(error, stack);
                }
              },
              onError: (Object error, StackTrace stack) {
                updates.addError(error, stack);
              },
            );
      },
      onCancel: () async {
        stopped = true;
        await subscription?.cancel();
      },
    );
    return updates.stream;
  }

  /// Fetch complete results, including every page, before calculating a
  /// player's round-by-round card. Never infer scores from a partial list.
  Future<List<Games>> scorecard(String tourId, WatchStanding player) async {
    final games = <Games>[];
    for (var offset = 0; ; offset += 1000) {
      final fideId = int.tryParse(player.fideId ?? '');
      final page = await _get('games', {
        'select': gameColumns,
        'tour_id': 'eq.$tourId',
        'order': 'round_id.asc,board_nr.asc.nullslast,id.asc',
        'players':
            'cs.${jsonEncode([
              fideId != null && fideId > 0 ? {'fideId': fideId} : {'name': player.name},
            ])}',
        'offset': '$offset',
        'limit': '1000',
      });
      games.addAll(
        page
            .map(Games.fromJson)
            .where(
              (game) =>
                  game.players?.any((p) => watchPlayerMatches(p, player)) ??
                  false,
            ),
      );
      if (page.length < 1000) break;
    }
    final schedule = await rounds(tourId);
    final order = {for (var i = 0; i < schedule.length; i++) schedule[i].id: i};
    games.sort(
      (a, b) => (order[a.roundId] ?? schedule.length).compareTo(
        order[b.roundId] ?? schedule.length,
      ),
    );
    return games;
  }

  Future<String?> eventFor({
    String? tourId,
    String? roundId,
    String? gameId,
  }) async {
    if (gameId != null) tourId = (await game(gameId))?.tourId;
    if (tourId == null && roundId != null) {
      final rows = await _get('rounds', {
        'select': 'tour_id',
        'id': 'eq.$roundId',
        'limit': '1',
      });
      tourId = rows.isEmpty ? null : rows.first['tour_id'] as String?;
    }
    if (tourId == null) return null;
    final rows = await _get('tours', {
      'select': 'group_broadcast_id',
      'id': 'eq.$tourId',
      'limit': '1',
    });
    return rows.isEmpty ? null : rows.first['group_broadcast_id'] as String?;
  }

  Future<WatchEvent?> currentEvent(String id) async {
    final rows = await _get('group_broadcasts_current', {
      'select': 'id,name,time_control,date_closest_round',
      'id': 'eq.$id',
      'limit': '1',
    });
    return rows.isEmpty ? null : WatchEvent.fromJson(rows.first);
  }

  void dispose() {
    for (final stop in _liveStops.toList()) {
      unawaited(stop());
    }
    _client.close();
  }
}

class WatchDataException implements Exception {
  const WatchDataException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// A filter on a public table. Iterable values use an IN filter.
class WatchTable {
  const WatchTable(this.name, {this.column, this.value});
  final String name;
  final String? column;
  final Object? value;
}

class WatchChange {
  const WatchChange(this.table, this.row, {this.oldRow = const {}})
    : connected = false;
  const WatchChange.joined()
    : table = '',
      row = const {},
      oldRow = const {},
      connected = true;
  final String table;
  final Map<String, dynamic> row;
  final Map<String, dynamic> oldRow;
  final bool connected;
}
