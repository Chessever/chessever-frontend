import 'dart:async';

import 'package:chessever2/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever2/repository/supabase/supabase.dart';

import 'dart:convert';

import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';

import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_match.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_positions_provider.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_sync.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:chessever2/widgets/search/opening_search_suggestion.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// How many entries Repertoire saves without a paid subscription, openings
/// and positions together. A watched ad opens Games, never more room, and
/// nothing saved past the limit is removed.
const freeRepertoireEntries = 4;

/// Whether a free reader with [openings] and [positions] saved has no room
/// for another entry.
bool repertoireFull({required int openings, required int positions}) =>
    openings + positions >= freeRepertoireEntries;

enum RepertoireSave { saved, duplicate, limit, unavailable }

/// What one multi-opening add did: the openings it [added], how many were
/// already saved, whether the free limit stopped it, and whether the write
/// failed (nothing added then).
class RepertoireAddAll {
  const RepertoireAddAll({
    required this.added,
    required this.duplicates,
    required this.limited,
    this.failed = false,
  });

  final List<RepertoireOpening> added;
  final int duplicates;
  final bool limited;
  final bool failed;
}

class RepertoireOpening {
  RepertoireOpening(OpeningSearchSelection selection)
    : selection = OpeningSearchSelection(
        filter: selection.filter,
        hierarchyLabel: selection.hierarchyLabel,
        movePath: List.unmodifiable(selection.movePath),
        isAggregate: selection.isAggregate,
      );

  final OpeningSearchSelection selection;

  // Named lines sharing an ECO are distinct picks, even though their feeds
  // overlap. Aggregate choices are identified by the underlying filter.
  String get id => jsonEncode([
    selection.filter.code,
    if (!selection.isAggregate) ...[
      selection.hierarchyLabel,
      selection.movePath,
    ],
  ]);

  // A family is its codes even on a row saved without the aggregate flag.
  bool get _isCodes => selection.isAggregate || selection.filter.isFamily;

  /// What this one opening matches games by: a named line whose moves all
  /// replay is the position it ends on, a whole code or family (and a line
  /// that does not replay) is its ECO codes.
  late final RepertoireMatch match = repertoireOpeningMatch(
    ecoCodes: selection.filter.exactEcoCodes,
    moves: selection.movePath,
    aggregate: _isCodes,
  );

  /// The position a named line ends on, as a FEN: what its older games are
  /// asked by. Null for an opening matched by ECO code.
  late final String? positionFen = _isCodes
      ? null
      : repertoireLineEnd(selection.movePath)?.fen;

  Map<String, Object?> toJson() => {
    'eco': selection.filter.code,
    'label': selection.hierarchyLabel,
    'moves': selection.movePath,
    'aggregate': selection.isAggregate,
  };

  static RepertoireOpening? fromJson(Object? raw) {
    if (raw is! Map || raw['eco'] is! String || raw['label'] is! String) {
      return null;
    }
    final code = (raw['eco'] as String).trim();
    final label = (raw['label'] as String).trim();
    if (code.isEmpty || label.isEmpty) return null;
    return RepertoireOpening(
      OpeningSearchSelection(
        filter: GameEcoFilter.forCode(code),
        hierarchyLabel: label,
        movePath: switch (raw['moves']) {
          final List moves => moves.whereType<String>().toList(),
          _ => const [],
        },
        isAggregate: raw['aggregate'] == true,
      ),
    );
  }
}

enum RepertoireStarChoice { off, quiet, notify }

/// The push subscription receives the feed's exact union -- the saved
/// openings' ECO codes, the saved positions' keys, and the named lines'
/// codes for games the index cannot answer for -- never its sort or the
/// floating Live First preference. A null [match] is alerts off; a match
/// of nothing is too. [filter] carries only the pace and rating band.
/// The first five parameters are the shape builds before positions
/// travelled already send; the position keys ride as two more, which an
/// older server without the function answers PGRST202 to either way.
Map<String, dynamic> repertoireAlertParameters(
  RepertoireMatch? match,
  GameFilter? filter,
) {
  final keys = match?.positionKeys ?? const <String>[];
  final codes = match?.ecoCodes ?? const <String>[];
  final unindexed = match?.unindexedEcoCodes ?? const <String>[];
  return {
    'p_on': keys.isNotEmpty || codes.isNotEmpty || unindexed.isNotEmpty,
    'p_eco_codes': codes,
    'p_pace': filter?.timeControl.name ?? GameTimeControlFilter.all.name,
    'p_min_rating': filter?.minRating ?? GameFilter.defaultMinRating,
    'p_max_rating': filter?.maxRating ?? GameFilter.absoluteMaxRating,
    'p_position_keys': keys,
    'p_unindexed_eco_codes': unindexed,
  };
}

/// Writes one repertoire subscription: the union [match] (null when the
/// star is off or just quiet) with the feed filters' pace and band.
typedef RepertoireAlertWriter =
    Future<void> Function(
      String account,
      RepertoireMatch? match,
      GameFilter? filter,
    );

final repertoireAlertWriterProvider = Provider<RepertoireAlertWriter>((ref) {
  return (account, match, filter) async {
    final supabase = ref.read(supabaseProvider);
    final user = supabase.auth.currentUser;
    if (user == null || user.isAnonymous || user.id != account) {
      throw StateError('Repertoire account changed');
    }
    try {
      await supabase.rpc(
        'set_repertoire_alerts',
        params: repertoireAlertParameters(match, filter),
      );
    } on PostgrestException catch (error) {
      // Older servers have no subscription to clear. Never report a new
      // subscription as saved when the server cannot accept it.
      if (error.code != 'PGRST202' || match != null) rethrow;
    }
  };
});

/// Whether this server takes Repertoire alerts. Only a true answer is
/// cached for the session: a false from before the server gained the
/// function must not hide Notify me until the app restarts.
final repertoireAlertsAvailableProvider = StateProvider<bool?>((ref) => null);

/// Asks the server whether it takes `set_repertoire_alerts`. Null when the
/// answer is unknown (offline, an unexpected error).
typedef RepertoireAlertProbe = Future<bool?> Function(String account);

/// Read-only: asks `repertoire_alerts_supported` and writes nothing. The
/// probe this replaces sent alerts-off through the subscription write,
/// which could cancel a subscription another session had set up.
final repertoireAlertProbeProvider = Provider<RepertoireAlertProbe>((ref) {
  return (account) async {
    try {
      final supabase = ref.read(supabaseProvider);
      final user = supabase.auth.currentUser;
      if (user == null || user.isAnonymous || user.id != account) return null;
      await supabase.rpc('repertoire_alerts_supported');
      return true;
    } on PostgrestException catch (error) {
      return error.code == 'PGRST202' ? false : null;
    } catch (_) {
      return null;
    }
  };
});

class RepertoireState {
  RepertoireState({
    List<RepertoireOpening> openings = const [],
    GameFilter? filters,
    this.star = RepertoireStarChoice.off,
  }) : openings = List.unmodifiable(openings),
       filters = GameFilter().copyWith(
         eco: GameEcoFilter.all,
         timeControl: filters?.timeControl,
         minRating: filters?.minRating,
         maxRating: filters?.maxRating,
         sorts: filters?.sorts,
       );

  final List<RepertoireOpening> openings;
  final GameFilter filters;
  final RepertoireStarChoice star;

  GameFilter? get gamesFilter => openings.isEmpty
      ? null
      : filters.copyWith(
          eco: GameEcoFilter.anyOf(
            openings.map((opening) => opening.selection.filter),
          ),
        );

  String encode() => jsonEncode({
    'openings': openings.map((opening) => opening.toJson()).toList(),
    'star': star.name,
    'filters': {
      'timeControl': filters.timeControl.name,
      'minRating': filters.minRating,
      'maxRating': filters.maxRating,
      'sorts': [
        for (final sort in filters.sorts)
          {'field': sort.field.name, 'direction': sort.direction.name},
      ],
    },
  });

  factory RepertoireState.decode(String? raw) {
    if (raw == null) return RepertoireState();
    try {
      final doc = jsonDecode(raw);
      if (doc is! Map) return RepertoireState();
      final data = doc['filters'];
      final filter = data is Map
          ? GameFilter(
              timeControl: _enumValue(
                GameTimeControlFilter.values,
                data['timeControl'],
              ),
              sorts: _decodeSorts(data['sorts']),
              minRating:
                  (data['minRating'] as int?) ?? GameFilter.defaultMinRating,
              maxRating:
                  (data['maxRating'] as int?) ?? GameFilter.absoluteMaxRating,
            )
          : null;
      final seen = <String>{};
      final items = doc['openings'];
      return RepertoireState(
        openings: items is List
            ? [
                for (final item in items)
                  if (RepertoireOpening.fromJson(item) case final opening?)
                    if (seen.add(opening.id)) opening,
              ]
            : const [],
        filters: filter,
        star: _enumValue(RepertoireStarChoice.values, doc['star']),
      );
    } on FormatException {
      return RepertoireState();
    } on TypeError {
      return RepertoireState();
    }
  }

  static List<GameSortCriterion> _decodeSorts(Object? raw) {
    if (raw is! List) return const [];
    return [
      for (final sort in raw.whereType<Map>())
        for (final field in GamebaseSortField.values)
          if (sort['field'] == field.name)
            GameSortCriterion(
              field: field,
              direction: sort['direction'] == 'asc'
                  ? GamebaseSortDirection.asc
                  : GamebaseSortDirection.desc,
            ),
    ];
  }

  static T _enumValue<T extends Enum>(List<T> values, Object? name) =>
      values.where((value) => value.name == name).firstOrNull ?? values.first;
}

/// What a whole repertoire matches games by: every opening and every
/// position together, each as [RepertoireOpening.match] and
/// [RepertoirePosition.match] read it. Order does not matter, and entries
/// that reach one position share one key.
RepertoireMatch repertoireMatchOf({
  Iterable<RepertoireOpening> openings = const [],
  Iterable<RepertoirePosition> positions = const [],
}) => RepertoireMatch.union([
  for (final opening in openings) opening.match,
  for (final position in positions) position.match,
]);

/// The match of everything [account] saved, for the feed of the whole
/// repertoire. Empty when nothing is saved; a repertoire of positions alone
/// has one. One entry's feed takes that entry's own `match`.
final repertoireMatchProvider = Provider.family<RepertoireMatch, String?>(
  (ref, account) => repertoireMatchOf(
    openings: ref.watch(
      myRepertoireProvider(account).select((state) => state.openings),
    ),
    positions: ref.watch(repertoirePositionsProvider(account)),
  ),
);

/// The reader's openings, star and feed filters. A signed-in account keeps
/// them in step with its other devices (`repertoire_sync.dart`); signed out
/// or as a guest they stay on the device. The null scope is signed out.
final myRepertoireProvider =
    NotifierProvider.family<MyRepertoireNotifier, RepertoireState, String?>(
      MyRepertoireNotifier.new,
    );

class MyRepertoireNotifier extends FamilyNotifier<RepertoireState, String?> {
  bool _writing = false;

  String get _storageKey => 'my_repertoire_v1:${arg ?? ''}';
  SharedPreferences? get _prefs =>
      SharedPreferencesService.instance.prefsOrNull;

  @override
  RepertoireState build(String? arg) =>
      RepertoireState.decode(_prefs?.getString(_storageKey));

  /// The account sync, when this scope is the synced account.
  RepertoireSync? get _sync {
    final account = arg;
    if (account == null || ref.read(repertoireSyncAccountProvider) != account) {
      return null;
    }
    return ref.read(repertoireSyncProvider(account));
  }

  /// Shows what the account sync merged. A local write still landing wins
  /// for now: it records itself and syncs again, which shows both.
  Future<void> applySynced(RepertoireState next) async {
    if (_writing || next.encode() == state.encode()) return;
    state = next;
    await _prefs?.setString(_storageKey, next.encode());
  }

  Future<RepertoireSave> save(
    OpeningSearchSelection selection, {
    required bool premium,
    String? replaceId,
    GameFilter? firstFilters,
  }) async {
    if (selection.filter.code == null) return RepertoireSave.unavailable;
    final opening = RepertoireOpening(selection);
    final items = state.openings.toList();
    final replaceIndex = items.indexWhere((item) => item.id == replaceId);
    if (replaceId != null && replaceIndex < 0) {
      return RepertoireSave.unavailable;
    }
    if (items.asMap().entries.any(
      (entry) => entry.key != replaceIndex && entry.value.id == opening.id,
    )) {
      return RepertoireSave.duplicate;
    }
    if (replaceIndex >= 0) {
      items[replaceIndex] = opening;
    } else {
      if (!premium &&
          repertoireFull(
            openings: items.length,
            positions: ref.read(repertoirePositionsProvider(arg)).length,
          )) {
        return RepertoireSave.limit;
      }
      items.add(opening);
    }
    final next = RepertoireState(
      openings: items,
      star: state.star,
      filters: state.openings.isEmpty
          ? firstFilters ?? state.filters
          : state.filters,
    );
    final saved = await _write(next);
    _logEdit(replaceIndex >= 0 ? 'replace_opening' : 'add_opening', saved);
    return saved ? RepertoireSave.saved : RepertoireSave.unavailable;
  }

  /// Adds [selections] in one write, in their order, through the path
  /// [save] takes (so the account sync records them). Openings already
  /// saved are skipped; a free reader's adds stop at the limit.
  Future<RepertoireAddAll> saveAll(
    List<OpeningSearchSelection> selections, {
    required bool premium,
  }) async {
    final items = state.openings.toList();
    final ids = {for (final item in items) item.id};
    final positions = ref.read(repertoirePositionsProvider(arg)).length;
    final added = <RepertoireOpening>[];
    var duplicates = 0;
    var limited = false;
    for (final selection in selections) {
      if (selection.filter.code == null) continue;
      final opening = RepertoireOpening(selection);
      if (ids.contains(opening.id)) {
        duplicates++;
        continue;
      }
      if (!premium &&
          repertoireFull(openings: items.length, positions: positions)) {
        limited = true;
        break;
      }
      ids.add(opening.id);
      items.add(opening);
      added.add(opening);
    }
    if (added.isEmpty) {
      return RepertoireAddAll(
        added: const [],
        duplicates: duplicates,
        limited: limited,
      );
    }
    final saved = await _write(
      RepertoireState(
        openings: items,
        star: state.star,
        filters: state.filters,
      ),
    );
    if (saved) {
      for (var i = 0; i < added.length; i++) {
        _logEdit('add_opening', true);
      }
    }
    return RepertoireAddAll(
      added: saved ? added : const [],
      duplicates: duplicates,
      limited: limited,
      failed: !saved,
    );
  }

  Future<bool> remove(String id) async {
    final removed = await _write(
      RepertoireState(
        openings: state.openings.where((item) => item.id != id).toList(),
        filters: state.filters,
        star: state.star,
      ),
    );
    _logEdit('remove_opening', removed);
    return removed;
  }

  Future<bool> setFilters(GameFilter filter) async {
    final saved = await _write(
      RepertoireState(
        openings: state.openings,
        filters: filter,
        star: state.star,
      ),
    );
    if (saved) {
      Telemetry.log(TelemetryEvents.listFilterChanged, {
        'list': 'repertoire',
        'filter_key': 'filters',
        'filter_value': 'applied',
      });
    }
    return saved;
  }

  void _logEdit(String action, bool saved) {
    if (!saved) return;
    Telemetry.log(TelemetryEvents.repertoireEdited, {
      'action': action,
      'openings_count': state.openings.length,
      'positions_count': ref.read(repertoirePositionsProvider(arg)).length,
      'is_guest': arg == null,
    });
  }

  Future<bool> setStar(RepertoireStarChoice choice) {
    if (arg == null ||
        (choice != RepertoireStarChoice.off &&
            state.openings.isEmpty &&
            ref.read(repertoirePositionsProvider(arg)).isEmpty)) {
      return Future.value(false);
    }
    return _write(
      RepertoireState(
        openings: state.openings,
        filters: state.filters,
        star: choice,
      ),
    );
  }

  Future<bool> _write(RepertoireState next) async {
    final prefs = _prefs;
    if (prefs == null || _writing) return false;
    _writing = true;
    final previous = state;
    final positions = ref.read(repertoirePositionsProvider(arg));
    // A repertoire with nothing saved in it cannot stay starred: the star
    // comes off with the last entry, as it did when openings were all
    // there was.
    final effective =
        next.openings.isEmpty &&
            positions.isEmpty &&
            next.star != RepertoireStarChoice.off
        ? RepertoireState(
            openings: next.openings,
            filters: next.filters,
            star: RepertoireStarChoice.off,
          )
        : next;
    RepertoireMatch? unionOf(RepertoireState value) =>
        value.star == RepertoireStarChoice.notify
        ? repertoireMatchOf(openings: value.openings, positions: positions)
        : null;
    final beforeMatch = unionOf(previous);
    final afterMatch = unionOf(effective);
    final beforeFilter = previous.star == RepertoireStarChoice.notify
        ? previous.filters
        : null;
    final afterFilter = effective.star == RepertoireStarChoice.notify
        ? effective.filters
        : null;
    final updateAlerts =
        beforeMatch != afterMatch ||
        beforeFilter?.timeControl != afterFilter?.timeControl ||
        beforeFilter?.minRating != afterFilter?.minRating ||
        beforeFilter?.maxRating != afterFilter?.maxRating;
    final sync = _sync;
    var savedLocally = false;
    try {
      savedLocally = await prefs.setString(_storageKey, effective.encode());
      if (!savedLocally) return false;
      if (sync != null) {
        // The server derives the subscription from the synced rows: no
        // device writes it, so none can overwrite another's.
        state = effective;
        sync.recordRepertoire(previous, effective);
        return true;
      }
      if (repertoireIsGuestScope(ref, arg)) {
        unawaited(rememberRepertoireGuestScope(arg));
      }
      if (updateAlerts) {
        final account = arg;
        if (account == null) throw StateError('No repertoire account');
        await ref.read(repertoireAlertWriterProvider)(
          account,
          afterMatch,
          afterFilter,
        );
      }
      state = effective;
      return true;
    } catch (_) {
      if (savedLocally) {
        try {
          await prefs.setString(_storageKey, previous.encode());
        } catch (_) {
          // Keep the previous visible state rather than claiming the alert
          // change succeeded.
        }
      }
      return false;
    } finally {
      _writing = false;
    }
  }
}
