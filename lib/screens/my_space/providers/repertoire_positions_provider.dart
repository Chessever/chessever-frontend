import 'dart:convert';

import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/screens/my_space/providers/my_repertoire_provider.dart';

import 'dart:async';

import 'package:chessever2/screens/my_space/providers/repertoire_match.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_sync.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'package:dartchess/dartchess.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class RepertoirePosition {
  RepertoirePosition({
    required this.fen,
    required this.title,
    required List<String> moves,
  }) : moves = List.unmodifiable(moves);

  final String fen;
  final String title;
  final List<String> moves;

  // The clock counters aren't part of the chess position. Legal en-passant
  // rights, castling rights and the side to move are part of the identity.
  static String keyOf(String fen) => repertoirePositionKey(fen);
  String get id => keyOf(fen);

  /// What this one position matches games by: every game whose mainline
  /// passes through it, whatever the move order.
  late final RepertoireMatch match = repertoirePositionMatch(fen);

  Map<String, Object?> toJson() => {'fen': fen, 'title': title, 'moves': moves};

  static RepertoirePosition? fromJson(Object? raw) {
    if (raw is! Map || raw['fen'] is! String || raw['title'] is! String) {
      return null;
    }
    final title = (raw['title'] as String).trim();
    if (title.isEmpty) return null;
    try {
      final fen = Chess.fromSetup(Setup.parseFen(raw['fen'] as String)).fen;
      return RepertoirePosition(
        fen: fen,
        title: title,
        moves: switch (raw['moves']) {
          final List moves => moves.whereType<String>().toList(),
          _ => const [],
        },
      );
    } on FormatException {
      return null;
    } on PositionSetupException {
      return null;
    }
  }
}

enum PositionSave { saved, duplicate, limit, unavailable }

// Keep positions separate from the existing named-opening data and push
// subscriptions. Older clients must not drop positions when editing openings.
final repertoirePositionsProvider =
    NotifierProvider.family<
      RepertoirePositionsNotifier,
      List<RepertoirePosition>,
      String?
    >(RepertoirePositionsNotifier.new);

class RepertoirePositionsNotifier
    extends FamilyNotifier<List<RepertoirePosition>, String?> {
  String get _key => 'my_repertoire_positions_v1:${arg ?? ''}';
  SharedPreferences? get _prefs =>
      SharedPreferencesService.instance.prefsOrNull;
  bool _writing = false;

  /// The account sync, when this scope is the synced account.
  RepertoireSync? get _sync {
    final account = arg;
    if (account == null || ref.read(repertoireSyncAccountProvider) != account) {
      return null;
    }
    return ref.read(repertoireSyncProvider(account));
  }

  /// Shows what the account sync merged; a local write still landing wins
  /// for now (it records itself and syncs again).
  Future<void> applySynced(List<RepertoirePosition> next) async {
    if (_writing) return;
    String encode(List<RepertoirePosition> items) =>
        jsonEncode([for (final item in items) item.toJson()]);
    final raw = encode(next);
    if (raw == encode(state)) return;
    state = List.unmodifiable(next);
    await _prefs?.setString(_key, raw);
  }

  @override
  List<RepertoirePosition> build(String? arg) {
    final raw = _prefs?.getString(_key);
    if (raw == null) return const [];
    try {
      final values = jsonDecode(raw);
      if (values is! List) return const [];
      final seen = <String>{};
      return List.unmodifiable([
        for (final value in values)
          if (RepertoirePosition.fromJson(value) case final position?)
            if (seen.add(position.id)) position,
      ]);
    } on FormatException {
      return const [];
    }
  }

  /// Saves [position]; without [premium] only within
  /// [freeRepertoireEntries], counted with the saved openings.
  Future<PositionSave> save(
    RepertoirePosition position, {
    required bool premium,
  }) async {
    if (state.any((item) => item.id == position.id)) {
      return PositionSave.duplicate;
    }
    if (!premium &&
        repertoireFull(
          openings: ref.read(myRepertoireProvider(arg)).openings.length,
          positions: state.length,
        )) {
      return PositionSave.limit;
    }
    final saved = await _write([...state, position]);
    _logEdit('add_position', saved);
    return saved ? PositionSave.saved : PositionSave.unavailable;
  }

  Future<bool> remove(String id) async {
    final removed = await _write(state.where((item) => item.id != id).toList());
    _logEdit('remove_position', removed);
    return removed;
  }

  void _logEdit(String action, bool saved) {
    if (!saved) return;
    Telemetry.log(TelemetryEvents.repertoireEdited, {
      'action': action,
      'openings_count': ref.read(myRepertoireProvider(arg)).openings.length,
      'positions_count': state.length,
      'is_guest': arg == null,
    });
  }

  Future<bool> _write(List<RepertoirePosition> next) async {
    final prefs = _prefs;
    if (prefs == null || _writing) return false;
    _writing = true;
    final sync = _sync;
    var savedLocally = false;
    try {
      savedLocally = await prefs.setString(
        _key,
        jsonEncode([for (final item in next) item.toJson()]),
      );
      if (!savedLocally) return false;
      if (sync != null) {
        final previous = state;
        state = List.unmodifiable(next);
        sync.recordPositions(previous, state);
        _writing = false;
        final repertoire = ref.read(myRepertoireProvider(arg));
        if (repertoire.star == RepertoireStarChoice.notify &&
            repertoire.openings.isEmpty &&
            next.isEmpty) {
          await ref
              .read(myRepertoireProvider(arg).notifier)
              .setStar(RepertoireStarChoice.off);
        }
        return true;
      }
      if (repertoireIsGuestScope(ref, arg)) {
        unawaited(rememberRepertoireGuestScope(arg));
      }
      // A repertoire starred for notifications carries its positions in
      // the subscription too: saving or removing one updates the same
      // rows, and a failed update leaves the saved position where it was.
      final repertoire = ref.read(myRepertoireProvider(arg));
      if (repertoire.star == RepertoireStarChoice.notify) {
        final account = arg;
        if (account == null) throw StateError('No repertoire account');
        await ref.read(repertoireAlertWriterProvider)(
          account,
          repertoireMatchOf(openings: repertoire.openings, positions: next),
          repertoire.filters,
        );
      }
      state = List.unmodifiable(next);
      // The star comes off with the last entry, as it does for openings:
      // the subscription above is already off, and this lands the choice.
      if (repertoire.star == RepertoireStarChoice.notify &&
          repertoire.openings.isEmpty &&
          next.isEmpty) {
        await ref
            .read(myRepertoireProvider(arg).notifier)
            .setStar(RepertoireStarChoice.off);
      }
      return true;
    } catch (_) {
      if (savedLocally) {
        try {
          await prefs.setString(
            _key,
            jsonEncode([for (final item in state) item.toJson()]),
          );
        } catch (_) {
          // Keep the previous visible state rather than claiming the
          // alert change succeeded.
        }
      }
      return false;
    } finally {
      _writing = false;
    }
  }
}
