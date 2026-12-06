import 'package:chessever2/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever2/repository/supabase/supabase.dart';
import 'dart:convert';

import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_positions_provider.dart';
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

/// The push subscription receives the feed's exact union, never its sort or
/// the floating Live First preference. No code set means alerts are off.
Map<String, dynamic> repertoireAlertParameters(GameFilter? filter) {
  final codes = filter?.eco.exactEcoCodes ?? const <String>[];
  return {
    'p_on': codes.isNotEmpty,
    'p_eco_codes': codes,
    'p_pace': filter?.timeControl.name ?? GameTimeControlFilter.all.name,
    'p_min_rating': filter?.minRating ?? GameFilter.defaultMinRating,
    'p_max_rating': filter?.maxRating ?? GameFilter.absoluteMaxRating,
  };
}

typedef RepertoireAlertWriter =
    Future<void> Function(String account, GameFilter? filter);

final repertoireAlertWriterProvider = Provider<RepertoireAlertWriter>((ref) {
  return (account, filter) async {
    final supabase = ref.read(supabaseProvider);
    final user = supabase.auth.currentUser;
    if (user == null || user.isAnonymous || user.id != account) {
      throw StateError('Repertoire account changed');
    }
    try {
      await supabase.rpc(
        'set_repertoire_alerts',
        params: repertoireAlertParameters(filter),
      );
    } on PostgrestException catch (error) {
      // A server without Repertoire alerts yet (PGRST202: no such function)
      // has nothing to subscribe; the repertoire itself still saves.
      if (error.code != 'PGRST202') rethrow;
    }
  };
});

class RepertoireState {
  RepertoireState({
    List<RepertoireOpening> openings = const [],
    GameFilter? filters,
    RepertoireStarChoice star = RepertoireStarChoice.off,
  }) : openings = List.unmodifiable(openings),
       star = openings.isEmpty ? RepertoireStarChoice.off : star,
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

/// The saved names and presentation stay local. Only the opted-in, private
/// alert criteria are sent to the server. The null scope is guest.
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
    return await _write(next)
        ? RepertoireSave.saved
        : RepertoireSave.unavailable;
  }

  Future<bool> remove(String id) => _write(
    RepertoireState(
      openings: state.openings.where((item) => item.id != id).toList(),
      filters: state.filters,
      star: state.star,
    ),
  );

  Future<bool> setFilters(GameFilter filter) => _write(
    RepertoireState(
      openings: state.openings,
      filters: filter,
      star: state.star,
    ),
  );

  Future<bool> setStar(RepertoireStarChoice choice) {
    if (arg == null || state.openings.isEmpty) return Future.value(false);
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
    final before = previous.star == RepertoireStarChoice.notify
        ? previous.gamesFilter
        : null;
    final after = next.star == RepertoireStarChoice.notify
        ? next.gamesFilter
        : null;
    final updateAlerts =
        before?.eco != after?.eco ||
        before?.timeControl != after?.timeControl ||
        before?.minRating != after?.minRating ||
        before?.maxRating != after?.maxRating;
    var savedLocally = false;
    try {
      savedLocally = await prefs.setString(_storageKey, next.encode());
      if (!savedLocally) return false;
      if (updateAlerts) {
        final account = arg;
        if (account == null) throw StateError('No repertoire account');
        await ref.read(repertoireAlertWriterProvider)(account, after);
      }
      state = next;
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
