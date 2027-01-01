import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:chessever2/utils/confirmed_saved_row_edit.dart';

import 'package:chessever2/config/feature_flags.dart';
import 'package:chessever2/providers/auth_state_provider.dart';
import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/screens/my_space/defaults/space_defaults.dart';
import 'package:chessever2/screens/my_space/defaults/space_seed_gate.dart';
import 'package:chessever2/screens/my_space/models/space_shortcut.dart';
import 'package:chessever2/screens/my_space/providers/space_players_provider.dart'
    show spaceFollowShownProvider, spacePlayerPinTarget;
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The user's My Space shortcuts, newest first within each section.
///
/// Source of truth is `public.user_space_shortcuts` (one row per user, kind
/// and target). The list is cached in SQLite so My Space paints instantly on
/// launch, and a Realtime channel keeps every signed-in device in step.
/// Guests keep a device-local list under the empty user id; nothing is lost
/// if the table is not reachable, the notifier simply stays local.
final spaceShortcutsProvider =
    AsyncNotifierProvider<SpaceShortcutsNotifier, List<SpaceShortcut>>(
      SpaceShortcutsNotifier.new,
    );

/// Whether a target is already in My Space. Drives the long-press menu label
/// ("Add to My Space" vs "Remove from My Space").
///
/// A player is in My Space when pinned, and also when the user follows them
/// and has not taken them out of it ([spaceFollowShownProvider]): My Space's
/// Players show the follows by default.
///
/// Auto-disposed: callers watch a fresh key per search row or per Smart Event
/// filter combination, and a keep-alive family would hold every one of them
/// for the session, each re-scanning the list on every add or remove.
final spaceShortcutExistsProvider = Provider.autoDispose.family<bool, String>((
  ref,
  key,
) {
  final list = ref.watch(spaceShortcutsProvider).valueOrNull ?? const [];
  if (list.any((s) => s.key == key)) return true;
  if (spacePlayerPinTarget(key) == null) return false;
  return ref.watch(spaceFollowShownProvider(key));
});

/// Shortcuts grouped by section, in display order.
final spaceShortcutsBySectionProvider =
    Provider<Map<SpaceSection, List<SpaceShortcut>>>((ref) {
      final list = ref.watch(spaceShortcutsProvider).valueOrNull ?? const [];
      final out = <SpaceSection, List<SpaceShortcut>>{};
      for (final s in list) {
        (out[s.section] ??= <SpaceShortcut>[]).add(s);
      }
      return out;
    });

/// The deletes of My Space pins still on the wire, by pin key. A pin put
/// back (Undo) goes back into the list at once, but its row is written only
/// once [settled] says every delete of it has answered, so a delete never
/// lands after the put-back and takes the pin away again.
class SpacePendingDeletes {
  final Map<String, Future<void>> _open = {};

  /// Whether a delete of [key] is still on the wire.
  bool contains(String key) => _open.containsKey(key);

  /// Runs [delete] for [key] and remembers it until it has answered.
  /// Completes when this delete has.
  Future<void> run(String key, Future<void> Function() delete) async {
    final done = Completer<void>();
    final before = _open[key];
    final all = before == null
        ? done.future
        : Future.wait([before, done.future]).then((_) {});
    _open[key] = all;
    unawaited(
      all.whenComplete(() {
        if (identical(_open[key], all)) _open.remove(key);
      }),
    );
    try {
      await delete();
    } finally {
      done.complete();
    }
  }

  /// Completes once every delete of [key] begun so far has answered (at
  /// once when none is open). Never fails.
  Future<void> settled(String key) => _open[key] ?? Future<void>.value();
}

/// Sort writes run in gesture order. A queued renumber reads current pins when
/// it starts, so it never upserts a pin removed while an earlier write waited.
class SpacePendingSortWrites {
  Future<void> _tail = Future<void>.value();

  /// Every write queued so far has finished, successfully or otherwise.
  /// Deletes capture this barrier before starting their remote removal.
  Future<void> get settled => _tail;

  Future<void> run({
    required Iterable<String> keys,
    required List<SpaceShortcut> Function() current,
    required bool Function(String key) blocked,
    required Future<void> Function(List<SpaceShortcut> rows) write,
  }) {
    final wanted = keys.toSet();
    final result = _tail.then((_) async {
      final rows = [
        for (final pin in current())
          if (wanted.contains(pin.key) && !blocked(pin.key)) pin,
      ];
      if (rows.isNotEmpty) await write(rows);
    });
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }
}

class SpaceShortcutsNotifier extends AsyncNotifier<List<SpaceShortcut>> {
  static const _table = 'user_space_shortcuts';
  static const _cacheKey = 'my_space_shortcuts_v1';
  static const _unsentCacheKey = 'my_space_unsent_v1';

  SupabaseClient get _db => Supabase.instance.client;

  String? _userId;
  RealtimeChannel? _channel;
  Timer? _refetchDebounce;

  /// Set once the table answers "does not exist" so we stop hammering it and
  /// keep working from the local list until the next launch.
  bool _remoteUnavailable = false;

  /// Keys whose upsert is on the wire right now (an [add], an Undo or a
  /// retry), so a retry never races the first attempt for the same row.
  final Set<String> _syncing = {};

  /// The deletes still on the wire: a refresh that predates one never
  /// brings its pin back, and a put-back waits for it ([restore]).
  final _deletes = SpacePendingDeletes();
  final _sortWrites = SpacePendingSortWrites();
  int _sortEpoch = 0;

  /// Pins taken out here that the server may still hold, by key, and when
  /// they were taken out. Kept on the phone until the server has deleted
  /// them: one taken out without internet would be back with the next list.
  Map<String, DateTime> _removed = {};

  /// Sort values the server has not taken yet, by key, kept the same way.
  Map<String, double> _moved = {};
  int _confirmedEditEpoch = 0;
  int _confirmedEdits = 0;
  String? _confirmedEditUserId;

  /// Pins put back (Undo) whose row the server does not hold again yet: a
  /// refresh keeps them in the list meanwhile.
  final Set<String> _restoring = {};

  /// Times the server refused a retried row this session. A row it keeps
  /// refusing (as opposed to a dropped connection) is left alone after
  /// [_maxSyncRejections] tries and tried again on the next launch.
  final Map<String, int> _syncRejections = {};
  static const _maxSyncRejections = 3;

  /// The user whose unsynced pins are being pushed, while a pass runs.
  String? _syncPassFor;

  /// Seeding runs one pass at a time; [_seedSettledFor] is the account (or
  /// '' for a guest) whose defaults are settled for this session.
  bool _seedRunning = false;
  String? _seedSettledFor;

  /// The retired default openings are taken back one pass at a time.
  /// [_trimSettledFor] is the account (or '' for a guest) whose trim is done
  /// for this session; [_trimAttemptedFor] the one whose rows were already
  /// removed once this session, so a delete the server did not take waits
  /// for the next launch instead of looping.
  bool _trimRunning = false;
  String? _trimSettledFor;
  String? _trimAttemptedFor;

  @override
  Future<List<SpaceShortcut>> build() async {
    // Only the id: a write to the account's metadata (the seed flag) must
    // never rebuild the store.
    _userId = ref.watch(currentUserProvider.select((u) => u?.id));
    ref.onDispose(_teardown);

    final uid = _userId;
    _removed = {};
    _moved = {};
    final cached = await _readCache();
    if (uid != null) {
      await _readUnsent(uid);
      unawaited(_refresh());
      _subscribe();
    } else {
      // A guest's defaults live on this device alone.
      unawaited(
        Future<void>(() async {
          await _maybeSeed(null);
          await _maybeTrimDefaults(null);
        }),
      );
    }
    return cached;
  }

  // ---------------------------------------------------------------- reads

  /// Replaces the list with the server's. True once the server has answered,
  /// which is also the moment an account can safely be given its defaults.
  Future<bool> _refresh() async {
    final editEpoch = _confirmedEditEpoch;
    final uid = _userId;
    if (uid == null || _remoteUnavailable) return false;
    try {
      final rows = await _db
          .from(_table)
          .select()
          .eq('user_id', uid)
          .order('sort_index', ascending: false)
          .order('created_at', ascending: false);
      final list = <SpaceShortcut>[];
      for (final row in rows as List) {
        final s = SpaceShortcut.fromJson(Map<String, dynamic>.from(row as Map));
        // A pin taken out here whose delete has not landed yet stays out.
        if (s == null || _isOut(s)) continue;
        list.add(s);
      }
      if (_userId != uid ||
          _confirmedEdits > 0 ||
          editEpoch != _confirmedEditEpoch) {
        return false;
      }
      final merged = _mergePendingLocals(_reconcile(list));
      state = AsyncData(merged);
      unawaited(_writeCache(merged));
      unawaited(_deleteRemoved(uid));
      unawaited(_sendMoved());
      // Any `local:` row left after the merge is one the server lacks.
      unawaited(_syncUnsyncedLocals(uid));
      unawaited(
        _maybeSeed(
          uid,
          serverKnown: true,
        ).whenComplete(() => _maybeTrimDefaults(uid, serverKnown: true)),
      );
      return true;
    } on PostgrestException catch (e) {
      if (_isMissingTable(e)) {
        _remoteUnavailable = true;
        debugPrint('[MySpace] table missing, staying local: ${e.message}');
        // No server to agree with: the defaults stay on this device.
        unawaited(_maybeSeed(uid).whenComplete(() => _maybeTrimDefaults(uid)));
      } else {
        debugPrint('[MySpace] refresh failed: ${e.message}');
      }
    } catch (e) {
      debugPrint('[MySpace] refresh failed: $e');
    }
    return false;
  }

  /// Server rows with this device's in-flight sort writes laid over them, and
  /// the existing instance kept wherever nothing changed, so a refetch does not
  /// rebuild tiles whose shortcut is the same.
  List<SpaceShortcut> _reconcile(List<SpaceShortcut> remote) {
    final current = {
      for (final s in state.valueOrNull ?? const <SpaceShortcut>[]) s.key: s,
    };
    return [
      for (final fetched in remote)
        () {
          final pending = _pendingSortFor(fetched.key);
          final row =
              pending == null || (fetched.sortIndex - pending).abs() < 1e-9
              ? fetched
              : fetched.copyWith(sortIndex: pending);
          final local = current[row.key];
          return local != null &&
                  local.id == row.id &&
                  spaceShortcutsMatch(local, row)
              ? local
              : row;
        }(),
    ];
  }

  /// Local drafts that the server has not echoed back yet survive a
  /// refresh, and so do pins put back whose row is not written again yet.
  List<SpaceShortcut> _mergePendingLocals(List<SpaceShortcut> remote) {
    final current = state.valueOrNull ?? const <SpaceShortcut>[];
    final remoteKeys = remote.map((s) => s.key).toSet();
    final pending = current.where(
      (s) =>
          (s.isLocal || _restoring.contains(s.key)) &&
          !remoteKeys.contains(s.key),
    );
    return _sorted([...pending, ...remote]);
  }

  void _subscribe() {
    final uid = _userId;
    if (uid == null || _channel != null) return;
    try {
      _channel = _db
          .channel('space-shortcuts:$uid')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: _table,
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'user_id',
              value: uid,
            ),
            callback: _onRealtime,
          )
          .subscribe((status, _) {
            // The channel rejoins once the connection is back; that is
            // the moment to push pins added while it was down.
            if (status != RealtimeSubscribeStatus.subscribed) return;
            try {
              _retryUnsyncedSoon();
            } catch (e) {
              debugPrint('[MySpace] rejoin retry skipped: $e');
            }
          });
    } catch (e) {
      debugPrint('[MySpace] realtime subscribe failed: $e');
    }
  }

  /// Every write this device makes comes straight back over the channel. An
  /// echo that only repeats what the list already shows is dropped: a full
  /// refetch would rebuild every tile's board and avatar for nothing, and an
  /// older echo racing a newer write would snap a moved tile back.
  void _onRealtime(PostgresChangePayload payload) {
    try {
      if (_isOwnEcho(payload)) return;
    } catch (e) {
      debugPrint('[MySpace] realtime payload unreadable: $e');
    }
    _scheduleRefetch();
  }

  bool _isOwnEcho(PostgresChangePayload payload) {
    final current = state.valueOrNull ?? const <SpaceShortcut>[];
    if (payload.eventType == PostgresChangeEvent.delete) {
      final old = SpaceShortcut.fromJson(payload.oldRecord);
      // Our own delete: the target is already gone here.
      return old != null && !current.any((s) => s.key == old.key);
    }
    final row = SpaceShortcut.fromJson(payload.newRecord);
    if (row == null) return false;
    final local = current.where((s) => s.key == row.key).firstOrNull;
    if (local == null) return false;
    final pending = _pendingSortFor(row.key);
    if (pending != null) {
      if ((row.sortIndex - pending).abs() < 1e-9) _pendingSort.remove(row.key);
      // A newer sort write is still in flight: this echo carries an older
      // value and must not undo it.
      return spaceShortcutsMatch(local, row.copyWith(sortIndex: pending));
    }
    return spaceShortcutsMatch(local, row);
  }

  void _scheduleRefetch() {
    _refetchDebounce?.cancel();
    _refetchDebounce = Timer(const Duration(milliseconds: 400), _refresh);
  }

  void _teardown() {
    _sortEpoch++;
    _refetchDebounce?.cancel();
    final ch = _channel;
    _channel = null;
    if (ch != null) unawaited(_db.removeChannel(ch));
  }

  // ---------------------------------------------------------------- seed

  /// Gives a new My Space its defaults (the elite openings, GM and Classical
  /// Smart Events) once per account, or once per device for a guest. They
  /// arrive as ordinary shortcuts, after anything already pinned, so remove,
  /// reorder and Undo work on them like on any pin. Never removes anything.
  Future<void> _maybeSeed(String? uid, {bool serverKnown = false}) async {
    if (!FeatureFlags.mySpaceDefaults) return;
    if (_seedRunning || _seedSettledFor == (uid ?? '')) return;
    _seedRunning = true;
    try {
      try {
        await future;
      } catch (_) {
        return;
      }
      if (_userId != uid) return;
      final gate = ref.read(spaceSeedGateProvider);
      final local = gate.readLocal(uid);
      final signedIn = uid != null && !_remoteUnavailable;
      var remoteFlag = false;
      if (signedIn && local != SpaceSeedMark.synced) {
        remoteFlag = await gate.readRemote();
        if (_userId != uid) return;
      }
      final current = state.valueOrNull ?? const <SpaceShortcut>[];
      final step = planSpaceSeed(
        signedIn: signedIn,
        local: local,
        serverKnown: serverKnown,
        remoteFlag: remoteFlag,
        serverHasSeededRows: current.any((s) => !s.isLocal && isSpaceSeeded(s)),
      );
      switch (step) {
        case SpaceSeedStep.skip:
          // Settled for good, or waiting for the server to answer first.
          if (local == SpaceSeedMark.synced || !signedIn) {
            _seedSettledFor = uid ?? '';
          }
        case SpaceSeedStep.markOnly:
          final flagged = remoteFlag || await gate.writeRemote();
          if (flagged && _userId == uid) {
            await gate.writeLocal(uid, SpaceSeedMark.synced);
            _seedSettledFor = uid ?? '';
          }
        case SpaceSeedStep.seed:
          await _seed(uid, gate, signedIn: signedIn);
      }
    } catch (e) {
      debugPrint('[MySpace] seeding skipped: $e');
    } finally {
      _seedRunning = false;
    }
  }

  Future<void> _seed(
    String? uid,
    SpaceSeedGate gate, {
    required bool signedIn,
  }) async {
    final current = state.valueOrNull ?? const <SpaceShortcut>[];
    final plan = planSeed(current, spaceSeedDrafts());
    if (plan.isNotEmpty) {
      final next = _sorted([...current, ...plan]);
      state = AsyncData(next);
      unawaited(_writeCache(next));
    }
    await gate.writeLocal(uid, SpaceSeedMark.seeded);
    if (!signedIn || uid == null) {
      _seedSettledFor = uid ?? '';
      return;
    }
    if (plan.isNotEmpty && !await _pushSeed(uid, plan)) return;
    if (_userId != uid) return;
    if (await gate.writeRemote()) {
      await gate.writeLocal(uid, SpaceSeedMark.synced);
      _seedSettledFor = uid;
    }
  }

  /// Takes back, once per account (or per device for a guest), the retired
  /// default openings older builds seeded and the user never touched (see
  /// [planSpaceDefaultTrim]). Each goes through [remove], the same path a
  /// swipe takes, so the server row is deleted by its natural key. An account
  /// decides only from the server's rows, never a cached list; its flag is
  /// written by the refresh that confirms nothing is left to take.
  Future<void> _maybeTrimDefaults(
    String? uid, {
    bool serverKnown = false,
  }) async {
    final who = uid ?? '';
    if (_trimRunning || _trimSettledFor == who) return;
    final signedIn = uid != null && !_remoteUnavailable;
    if (signedIn && !serverKnown) return;
    _trimRunning = true;
    try {
      try {
        await future;
      } catch (_) {
        return;
      }
      if (_userId != uid) return;
      final gate = ref.read(spaceSeedGateProvider);
      if (gate.readTrimmed(uid)) {
        _trimSettledFor = who;
        return;
      }
      final plan = planSpaceDefaultTrim(
        state.valueOrNull ?? const <SpaceShortcut>[],
      );
      if (plan.isEmpty) {
        await gate.writeTrimmed(uid);
        _trimSettledFor = who;
        return;
      }
      if (_trimAttemptedFor == who) return;
      _trimAttemptedFor = who;
      for (final s in plan) {
        if (_userId != uid) return;
        await remove(s.id);
      }
      if (_userId != uid) return;
      if (uid == null || _remoteUnavailable) {
        await gate.writeTrimmed(uid);
        _trimSettledFor = who;
      } else {
        _scheduleRefetch();
      }
    } catch (e) {
      debugPrint('[MySpace] default trim skipped: $e');
    } finally {
      _trimRunning = false;
    }
  }

  /// One insert for every seeded row. A row the account already holds is left
  /// exactly as it is. On failure the rows stay local and the unsynced pass
  /// pushes them with the next refresh.
  Future<bool> _pushSeed(String uid, List<SpaceShortcut> rows) async {
    final keys = [for (final s in rows) s.key];
    _syncing.addAll(keys);
    try {
      final saved = await _db
          .from(_table)
          .upsert(
            [
              for (final s in rows) {...s.toInsert(), 'user_id': uid},
            ],
            onConflict: 'user_id,kind,target_id',
            ignoreDuplicates: true,
          )
          .select();
      for (final row in saved as List) {
        final s = SpaceShortcut.fromJson(Map<String, dynamic>.from(row as Map));
        if (s != null) _adoptSaved(uid, s);
      }
      return true;
    } on PostgrestException catch (e) {
      if (_isMissingTable(e)) _remoteUnavailable = true;
      debugPrint('[MySpace] seed write failed: ${e.message}');
      return false;
    } catch (e) {
      debugPrint('[MySpace] seed write failed: $e');
      return false;
    } finally {
      _syncing.removeAll(keys);
      _retryUnsyncedSoon();
    }
  }

  /// The defaults still missing from [current], placed after everything
  /// already there (sort values below the lowest) and in their own order,
  /// each with its own local id. Pins made later take max + 1 and so land in
  /// front of them.
  @visibleForTesting
  static List<SpaceShortcut> planSeed(
    List<SpaceShortcut> current,
    List<SpaceShortcut> defaults,
  ) {
    final have = {for (final s in current) s.key};
    final floor = math.min(
      0.0,
      current.isEmpty ? 0.0 : current.map((s) => s.sortIndex).reduce(math.min),
    );
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final out = <SpaceShortcut>[];
    for (final d in defaults) {
      if (!have.add(d.key)) continue;
      final i = out.length;
      out.add(d.copyWith(id: 'local:seed:$i:$stamp', sortIndex: floor - 1 - i));
    }
    return out;
  }

  // ---------------------------------------------------------------- writes

  void beginConfirmedSmartEventEdit() {
    if (_confirmedEdits == 0) _confirmedEditUserId = _userId;
    _confirmedEdits++;
    _confirmedEditEpoch++;
  }

  void endConfirmedSmartEventEdit() {
    _confirmedEdits--;
    _confirmedEditEpoch++;
    _retryUnsyncedSoon();
  }

  /// Explicit edits await the cache, then require a server answer when signed
  /// in. Unsynced local pins stay local. Reading never backfills a shortcut.
  Future<List<SpaceShortcut>> readForSmartEventEdit() async {
    await future;
    final uid = _userId;
    if (_confirmedEdits > 0 && uid != _confirmedEditUserId) {
      throw const SavedRowConflict();
    }
    if (uid == null) return state.requireValue;
    if (_remoteUnavailable) throw const SavedRowConflict();
    final rows = await _db.from(_table).select().eq('user_id', uid);
    if (_userId != uid) throw const SavedRowConflict();
    final list = _mergePendingLocals(
      _reconcile([
        for (final row in rows)
          if (SpaceShortcut.fromJson(row) case final pin? when !_isOut(pin))
            pin,
      ]),
    );
    state = AsyncData(list);
    await _writeCache(list);
    return list;
  }

  /// Strict counterpart of best-effort add/remove for coordinated criteria
  /// edits. Guard both remote and local snapshots, including compensation.
  Future<void> writeSmartEventEdit(
    SpaceShortcut? before,
    SpaceShortcut? after,
  ) async {
    await future;
    final uid = _userId;
    if (_confirmedEdits > 0 && uid != _confirmedEditUserId) {
      throw const SavedRowConflict();
    }
    for (final row in [before, after]) {
      if (row != null &&
          (row.kind != SpaceShortcutKind.smartEvent ||
              _syncing.contains(row.key) ||
              _restoring.contains(row.key) ||
              _deletes.contains(row.key))) {
        throw const SavedRowConflict();
      }
    }
    await _sortWrites.settled;
    bool localAlreadyDone() {
      final list = state.requireValue;
      final old = list.where((s) => s.key == before?.key).firstOrNull;
      final target = list.where((s) => s.key == after?.key).firstOrNull;
      if (after == null) return old == null;
      return target != null &&
          spaceShortcutsMatch(target, after) &&
          (before == null || before.key == after.key || old == null);
    }

    void checkLocal() {
      if (localAlreadyDone()) return;
      final list = state.requireValue;
      final current = list
          .where((s) => s.key == (before ?? after!).key)
          .firstOrNull;
      if (before == null
          ? current != null
          : current == null || !spaceShortcutsMatch(current, before)) {
        throw const SavedRowConflict();
      }
      if (after != null &&
          before?.key != after.key &&
          list.any((s) => s.key == after.key)) {
        throw const SavedRowConflict();
      }
    }

    checkLocal();
    Map<String, dynamic>? fields(SpaceShortcut? row) => row == null
        ? null
        : {
            ...row.toInsert(),
            // Compensation may reinsert a deleted duplicate source. Keep its
            // server ID/history so subsequent Remove/Undo cannot use a stale ID.
            if (!row.isLocal) 'id': row.id,
            if (row.createdAt != null)
              'created_at': row.createdAt!.toUtc().toIso8601String(),
            'open_count': row.openCount,
            'last_opened_at': row.lastOpenedAt?.toUtc().toIso8601String(),
          };
    if (uid != null && !(before ?? after!).isLocal) {
      if (_remoteUnavailable) throw const SavedRowConflict();
      await writeConfirmedSavedRow(
        client: _db,
        userId: uid,
        table: _table,
        keyColumns: const ['kind', 'target_id'],
        before: fields(before),
        after: fields(after),
      );
    }
    if (_userId != uid) throw const SavedRowConflict();
    checkLocal();
    if (localAlreadyDone()) return;
    final list = state.requireValue;
    final next = _sorted([
      for (final pin in list)
        if (pin.key != before?.key && pin.key != after?.key) pin,
      if (after != null) after,
    ]);
    state = AsyncData(next);
    await _writeCache(next);
  }

  bool contains(SpaceShortcutKind kind, String targetId) =>
      pinFor(kind, targetId) != null;

  /// The pin for a target as the list holds it now, or null.
  SpaceShortcut? pinFor(SpaceShortcutKind kind, String targetId) {
    final key = SpaceShortcut.keyFor(kind, targetId);
    return (state.valueOrNull ?? const <SpaceShortcut>[]).firstWhereOrNull(
      (s) => s.key == key,
    );
  }

  /// Adds [draft] to the front of its section. Returns false when the target
  /// is already in My Space (the caller shows "Already in My Space").
  Future<bool> add(SpaceShortcut draft) async {
    // Enforced at the write boundary too: deep links, alternate menus and
    // add sheets cannot create unsupported pins. Legacy rows are untouched.
    if (!draft.canAddToMySpace) return false;
    final current = state.valueOrNull ?? const <SpaceShortcut>[];
    if (current.any((s) => s.key == draft.key)) return false;

    final top = current.isEmpty
        ? 0.0
        : current.map((s) => s.sortIndex).reduce((a, b) => a > b ? a : b);
    final item = draft.copyWith(sortIndex: top + 1);
    final next = _sorted([item, ...current]);
    state = AsyncData(next);
    unawaited(_writeCache(next));
    unawaited(_wantedAgain(item.key));

    final uid = _userId;
    if (uid == null || _remoteUnavailable) return true;
    // A failed upsert leaves the pin in place under its `local:` id; the next
    // refresh, channel rejoin or successful write pushes it again.
    _syncing.add(item.key);
    try {
      // Taken out a moment ago: that delete must not land on the new row.
      await _deletes.settled(item.key);
      final row = await _db
          .from(_table)
          .upsert({
            ...item.toInsert(),
            'user_id': uid,
          }, onConflict: 'user_id,kind,target_id')
          .select()
          .single();
      final saved = SpaceShortcut.fromJson(Map<String, dynamic>.from(row));
      if (saved != null) _adoptSaved(uid, saved);
      _retryUnsyncedSoon();
    } on PostgrestException catch (e) {
      if (_isMissingTable(e)) {
        _remoteUnavailable = true;
      } else {
        debugPrint('[MySpace] add failed: ${e.message}');
      }
    } catch (e) {
      debugPrint('[MySpace] add failed: $e');
    } finally {
      _syncing.remove(item.key);
    }
    return true;
  }

  /// Removes a shortcut and returns it so the caller can offer Undo. It
  /// leaves the list at once; the returned future waits for the server.
  Future<SpaceShortcut?> remove(String id) async {
    final current = state.valueOrNull ?? const <SpaceShortcut>[];
    final idx = current.indexWhere((s) => s.id == id);
    if (idx < 0) return null;
    final removed = current[idx];
    final next = [...current]..removeAt(idx);
    state = AsyncData(next);
    unawaited(_writeCache(next));

    final uid = _userId;
    if (uid != null && !_remoteUnavailable) {
      _noteRemoved(removed);
      unawaited(_writeUnsent(uid));
      final sorted = _sortWrites.settled;
      await _deletes.run(removed.key, () async {
        await sorted;
        await _deleteRemote(uid, removed.key);
      });
    }
    return removed;
  }

  /// Removes the shortcut for a target (used by "Remove from My Space" on the
  /// long-press menus, which only know the target).
  Future<SpaceShortcut?> removeTarget(SpaceShortcutKind kind, String targetId) {
    final key = SpaceShortcut.keyFor(kind, targetId);
    final match = (state.valueOrNull ?? const <SpaceShortcut>[]).where(
      (s) => s.key == key,
    );
    if (match.isEmpty) return Future.value(null);
    return remove(match.first.id);
  }

  /// Puts a removed shortcut back exactly where it was (snack Undo). A seeded
  /// default comes back marked kept ([spaceRestoredShortcut]): putting it
  /// back is a choice, so the one-time trim of retired defaults leaves it.
  ///
  /// It is back in the list at once. Its row is written once the delete
  /// that took it out has answered ([SpacePendingDeletes]), so the delete
  /// never lands after it; the row written is the pin as the list holds it
  /// then (moved meanwhile, it is stored where it now stands), and nothing
  /// is written if it was taken out again. The future completes with the
  /// write.
  Future<void> restore(SpaceShortcut item) async {
    final current = state.valueOrNull ?? const <SpaceShortcut>[];
    if (current.any((s) => s.key == item.key)) return;
    final back = spaceRestoredShortcut(item);
    final next = _sorted([back, ...current]);
    state = AsyncData(next);
    unawaited(_writeCache(next));
    unawaited(_wantedAgain(back.key));
    final uid = _userId;
    if (uid == null || _remoteUnavailable) return;
    _syncing.add(back.key);
    _restoring.add(back.key);
    final epoch = _sortEpoch;
    SpaceShortcut? stored;
    try {
      await _deletes.settled(back.key);
      final now = pinFor(back.kind, back.targetId);
      if (now == null || _userId != uid || epoch != _sortEpoch) return;
      await _db.from(_table).upsert({
        ...now.toInsert(),
        'user_id': uid,
      }, onConflict: 'user_id,kind,target_id');
      stored = now;
    } catch (e) {
      debugPrint('[MySpace] restore failed: $e');
    } finally {
      _syncing.remove(back.key);
      _restoring.remove(back.key);
    }
    if (stored != null && _userId == uid && epoch == _sortEpoch) {
      // Sort writes skip a restoring pin until its upsert has settled. A
      // drag during that upsert still needs to follow it with the latest sort.
      final latest = pinFor(back.kind, back.targetId);
      if (latest != null &&
          !_deletes.contains(back.key) &&
          latest.sortIndex != stored.sortIndex) {
        await _writeSort([latest]);
      }
      _retryUnsyncedSoon();
    }
  }

  /// Moves a shortcut to the front of its row.
  Future<void> moveToFront(String id) async {
    final current = state.valueOrNull ?? const <SpaceShortcut>[];
    final idx = current.indexWhere((s) => s.id == id);
    if (idx < 0) return;
    final top = current.map((s) => s.sortIndex).reduce((a, b) => a > b ? a : b);
    final moved = current[idx].copyWith(sortIndex: top + 1);
    final next = _sorted([...current]..[idx] = moved);
    state = AsyncData(next);
    unawaited(_writeCache(next));
    await _writeSort([moved]);
  }

  /// Moves the shortcut with [key] to [toIndex] within its own row (a drag
  /// in a rail or the "See all" grid, or a Move left / right action).
  ///
  /// The list updates at once; one row is written, by its natural key, with a
  /// sort value halfway between its new neighbours. Only when those two
  /// already share a value is the row renumbered, in a single upsert.
  Future<void> moveWithinSection(String key, int toIndex) async {
    final plan = planSectionMove(
      state.valueOrNull ?? const <SpaceShortcut>[],
      key,
      toIndex,
    );
    if (plan == null) return;
    state = AsyncData(plan.list);
    unawaited(_writeCache(plan.list));
    await _writeSort(plan.changed);
  }

  /// Moves a saved item across types in the home screen's visible order.
  /// The plan reads the latest store, so a pin added or removed during the
  /// gesture is preserved rather than replaced by a stale screen snapshot.
  Future<void> moveWithinVisible(String key, List<String> visibleOrder) async {
    final plan = planVisibleMove(
      state.valueOrNull ?? const <SpaceShortcut>[],
      key,
      visibleOrder,
    );
    if (plan == null) return;
    state = AsyncData(plan.list);
    unawaited(_writeCache(plan.list));
    await _writeSort(plan.changed);
  }

  /// Places [key] after its nearest surviving predecessor in [visibleOrder],
  /// or before its successor when it leads. Only this pin moves; hidden pins
  /// and pins added concurrently keep their order. Deleted keys are ignored.
  @visibleForTesting
  static ({List<SpaceShortcut> list, List<SpaceShortcut> changed})?
  planVisibleMove(
    List<SpaceShortcut> list,
    String key,
    List<String> visibleOrder,
  ) {
    final row = _sorted(list);
    final item = row.where((pin) => pin.key == key).firstOrNull;
    if (item == null) return null;
    final known = {for (final pin in row) pin.key};
    final seen = <String>{};
    final visible = [
      for (final candidate in visibleOrder)
        if (known.contains(candidate) && seen.add(candidate)) candidate,
    ];
    final at = visible.indexOf(key);
    if (at < 0 || visible.length < 2) return null;
    final currentVisible = [
      for (final pin in row)
        if (seen.contains(pin.key)) pin.key,
    ];
    if (listEquals(visible, currentVisible)) return null;
    final others = [
      for (final pin in row)
        if (pin.key != key) pin,
    ];
    final to = at > 0
        ? others.indexWhere((pin) => pin.key == visible[at - 1]) + 1
        : others.indexWhere((pin) => pin.key == visible[at + 1]);
    return _planRowMove(list, item, row, to);
  }

  /// The list after moving [key] to [toIndex] inside its section, and the
  /// rows whose sort value changed. Null when nothing moves.
  ///
  /// Sort values run high to low along a row. A move to the front takes the
  /// global top + 1 (like [add] and [moveToFront]); to the end, the last value
  /// - 1; anywhere else, the midpoint of its new neighbours. Neighbours that
  /// collide (the column defaults to 0) renumber the section.
  @visibleForTesting
  static ({List<SpaceShortcut> list, List<SpaceShortcut> changed})?
  planSectionMove(List<SpaceShortcut> list, String key, int toIndex) {
    final item = list.where((s) => s.key == key).firstOrNull;
    if (item == null) return null;
    final row = [
      for (final s in list)
        if (s.section == item.section) s,
    ];
    return _planRowMove(list, item, row, toIndex);
  }

  static ({List<SpaceShortcut> list, List<SpaceShortcut> changed})?
  _planRowMove(
    List<SpaceShortcut> list,
    SpaceShortcut item,
    List<SpaceShortcut> row,
    int toIndex,
  ) {
    final key = item.key;
    final from = row.indexWhere((s) => s.key == key);
    if (row.length < 2) return null;
    final to = toIndex.clamp(0, row.length - 1);
    if (from == to) return null;

    row.removeAt(from);
    final prev = to > 0 ? row[to - 1] : null;
    final next = to < row.length ? row[to] : null;

    double? value;
    if (prev == null) {
      value = list.map((s) => s.sortIndex).reduce(math.max) + 1;
    } else if (next == null) {
      value = prev.sortIndex - 1;
    } else {
      final mid = (prev.sortIndex + next.sortIndex) / 2;
      final roomy = prev.sortIndex - next.sortIndex > 1e-6;
      if (roomy && mid < prev.sortIndex && mid > next.sortIndex) value = mid;
    }

    final changed = <SpaceShortcut>[];
    final byKey = <String, SpaceShortcut>{};
    if (value != null) {
      final moved = item.copyWith(sortIndex: value);
      changed.add(moved);
      byKey[key] = moved;
    } else {
      row.insert(to, item);
      final top =
          row.map((s) => s.sortIndex).reduce(math.max).floorToDouble() +
          row.length;
      for (var i = 0; i < row.length; i++) {
        final v = top - i;
        if (row[i].sortIndex == v) continue;
        final updated = row[i].copyWith(sortIndex: v);
        changed.add(updated);
        byKey[updated.key] = updated;
      }
    }
    return (
      list: _sorted([for (final s in list) byKey[s.key] ?? s]),
      changed: changed,
    );
  }

  /// Merges [values] into the params of the pin with [key], here and on the
  /// server: a game pin keeps the card its game was looked up as, so it is
  /// drawn from the pin next time instead of looked up again.
  Future<void> mergeParams(String key, Map<String, dynamic> values) async {
    final current = state.valueOrNull ?? const <SpaceShortcut>[];
    final idx = current.indexWhere((s) => s.key == key);
    if (idx < 0) return;
    final params = {...current[idx].params, ...values};
    if (const DeepCollectionEquality().equals(params, current[idx].params)) {
      return;
    }
    final updated = current[idx].copyWith(params: params);
    final next = [...current]..[idx] = updated;
    state = AsyncData(next);
    unawaited(_writeCache(next));
    await _patch(updated, {'params': params});
  }

  /// Records an open so "recently used" ordering and analytics stay honest.
  Future<void> markOpened(String id) async {
    final current = state.valueOrNull ?? const <SpaceShortcut>[];
    final idx = current.indexWhere((s) => s.id == id);
    if (idx < 0) return;
    final now = DateTime.now();
    final updated = current[idx].copyWith(
      lastOpenedAt: now,
      openCount: current[idx].openCount + 1,
    );
    final next = [...current]..[idx] = updated;
    state = AsyncData(next);
    unawaited(_writeCache(next));
    await _patch(updated, {
      'last_opened_at': now.toUtc().toIso8601String(),
      'open_count': updated.openCount,
    });
  }

  /// Writes by the row's natural key, never its id: a row put back by Undo
  /// gets a new uuid on the server while this list keeps the old one.
  Future<void> _patch(SpaceShortcut s, Map<String, dynamic> values) async {
    final uid = _userId;
    if (uid == null || _remoteUnavailable || s.isLocal) return;
    try {
      await _db
          .from(_table)
          .update({
            ...values,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('user_id', uid)
          .eq('kind', s.kind.name)
          .eq('target_id', s.targetId);
    } catch (e) {
      debugPrint('[MySpace] update failed: $e');
    }
  }

  /// Sort values this device wrote and has not yet seen come back. While one
  /// is pending, an echo or a refetch still carrying the old value keeps the
  /// new one, and an add that lands after a move keeps the move.
  final Map<String, ({double value, DateTime at})> _pendingSort = {};

  static const _pendingSortTtl = Duration(seconds: 10);

  double? _pendingSortFor(String key) {
    final entry = _pendingSort[key];
    if (entry == null) return _moved[key];
    if (DateTime.now().difference(entry.at) > _pendingSortTtl) {
      _pendingSort.remove(key);
      return _moved[key];
    }
    return entry.value;
  }

  /// Persists new sort values: one row as a single update, several (a
  /// renumbered section) as one upsert. Guests and an unreachable table keep
  /// the local list only.
  Future<void> _writeSort(List<SpaceShortcut> rows) async {
    if (rows.isEmpty) return;
    final now = DateTime.now();
    for (final s in rows) {
      _pendingSort[s.key] = (value: s.sortIndex, at: now);
    }
    final uid = _userId;
    if (uid == null || _remoteUnavailable) return;
    for (final s in rows) {
      _moved[s.key] = s.sortIndex;
    }
    unawaited(_writeUnsent(uid));
    final epoch = _sortEpoch;
    try {
      await _sortWrites.run(
        keys: rows.map((pin) => pin.key),
        current: () =>
            epoch == _sortEpoch && _userId == uid && !_remoteUnavailable
            ? state.valueOrNull ?? const []
            : const [],
        blocked: (key) => _deletes.contains(key) || _restoring.contains(key),
        write: (latest) async {
          final now = DateTime.now();
          final stamp = now.toUtc().toIso8601String();
          for (final pin in latest) {
            _pendingSort[pin.key] = (value: pin.sortIndex, at: now);
          }
          if (latest.length == 1) {
            final s = latest.single;
            await _db
                .from(_table)
                .update({'sort_index': s.sortIndex, 'updated_at': stamp})
                .eq('user_id', uid)
                .eq('kind', s.kind.name)
                .eq('target_id', s.targetId);
          } else {
            await _db.from(_table).upsert([
              for (final s in latest)
                {...s.toInsert(), 'user_id': uid, 'updated_at': stamp},
            ], onConflict: 'user_id,kind,target_id');
          }
          if (_userId != uid) return;
          for (final pin in latest) {
            if (_moved[pin.key] == pin.sortIndex) _moved.remove(pin.key);
          }
          unawaited(_writeUnsent(uid));
        },
      );
    } on PostgrestException catch (e) {
      if (_isMissingTable(e)) {
        _remoteUnavailable = true;
      } else {
        debugPrint('[MySpace] reorder failed: ${e.message}');
      }
    } catch (e) {
      debugPrint('[MySpace] reorder failed: $e');
    }
  }

  /// Writes the moves the server did not take, straight after a refresh.
  Future<void> _sendMoved() async {
    if (_moved.isEmpty) return;
    final pins = [
      for (final pin in state.valueOrNull ?? const <SpaceShortcut>[])
        if (_moved.containsKey(pin.key)) pin,
    ];
    _moved.removeWhere((key, _) => !pins.any((pin) => pin.key == key));
    await _writeSort(pins);
  }

  void _replaceByKey(SpaceShortcut saved) {
    // A move made while the add was still in flight wins over the value the
    // insert came back with.
    final pending = _pendingSortFor(saved.key);
    var row = saved;
    if (pending != null && (saved.sortIndex - pending).abs() > 1e-9) {
      row = saved.copyWith(sortIndex: pending);
      unawaited(_writeSort([row]));
    }
    final current = state.valueOrNull ?? const <SpaceShortcut>[];
    final next = _sorted([for (final s in current) s.key == row.key ? row : s]);
    state = AsyncData(next);
    unawaited(_writeCache(next));
  }

  /// Takes the row the server stored for a pin this device wrote. If the pin
  /// was removed while that write was in flight, the row it just created is
  /// deleted again so the next refresh does not bring it back.
  void _adoptSaved(String uid, SpaceShortcut saved) {
    if (_userId != uid) return;
    final current = state.valueOrNull ?? const <SpaceShortcut>[];
    if (current.any((s) => s.key == saved.key)) {
      _replaceByKey(saved);
    } else {
      _noteRemoved(saved);
      unawaited(_deleteRemote(uid, saved.key));
    }
  }

  /// Deletes the row of the pin [key]. One the server did not answer for is
  /// kept in [_removed] and deleted after the next refresh.
  Future<void> _deleteRemote(String uid, String key) async {
    final split = key.indexOf(':');
    final at = _removed[key];
    try {
      await _db
          .from(_table)
          .delete()
          .eq('user_id', uid)
          .eq('kind', key.substring(0, split))
          .eq('target_id', key.substring(split + 1));
      // Not when it was put back and taken out once more meanwhile.
      if (_userId == uid && _removed[key] == at) _removed.remove(key);
    } catch (e) {
      debugPrint('[MySpace] remove failed: $e');
    }
    if (_userId == uid) await _writeUnsent(uid);
  }

  /// The phone's clock can be behind the server's, which dated the row.
  void _noteRemoved(SpaceShortcut s) {
    final now = DateTime.now();
    final made = s.createdAt;
    _removed[s.key] = made != null && made.isAfter(now) ? made : now;
  }

  /// Whether the server's row [s] is one this phone has taken out. A row made
  /// after that was added again elsewhere and stays.
  bool _isOut(SpaceShortcut s) {
    if (contains(s.kind, s.targetId)) return false;
    if (_deletes.contains(s.key)) return true;
    final at = _removed[s.key];
    if (at == null) return false;
    final made = s.createdAt;
    if (made == null || !made.isAfter(at)) return true;
    _removed.remove(s.key);
    return false;
  }

  /// Deletes what was taken out while the server could not be reached. Called
  /// straight after a refresh: the server answers again.
  Future<void> _deleteRemoved(String uid) async {
    for (final key in [..._removed.keys]) {
      if (_userId != uid || _remoteUnavailable) return;
      if (!_removed.containsKey(key) || _deletes.contains(key)) continue;
      await _deletes.run(key, () => _deleteRemote(uid, key));
    }
  }

  /// The pin [key] is back in My Space: its row must not be deleted later.
  Future<void> _wantedAgain(String key) async {
    final uid = _userId;
    if (_removed.remove(key) == null || uid == null) return;
    await _writeUnsent(uid);
  }

  // ---------------------------------------------------------------- retry

  /// Pins that never reached the server: still on a `local:` id, not being
  /// written right now, and not refused too often this session.
  Iterable<SpaceShortcut> _unsyncedLocals() =>
      (state.valueOrNull ?? const <SpaceShortcut>[]).where(
        (s) =>
            s.isLocal &&
            !_syncing.contains(s.key) &&
            (_syncRejections[s.key] ?? 0) < _maxSyncRejections,
      );

  /// Queues a refresh when unsynced pins are waiting. The refresh confirms
  /// which of them the server really lacks before anything is written again,
  /// so a pin already stored (its reply was lost) is adopted, not rewritten.
  void _retryUnsyncedSoon() {
    if (_userId == null || _remoteUnavailable) return;
    if (_unsyncedLocals().isEmpty && _removed.isEmpty && _moved.isEmpty) return;
    _scheduleRefetch();
  }

  /// Upserts again every pin still on a `local:` id: added offline, or whose
  /// first write failed. Called straight after a refresh, when those are
  /// exactly the rows the server does not have. The upsert is idempotent on
  /// (user_id, kind, target_id), so a repeat never duplicates. A dropped
  /// connection ends the pass; the next refresh, rejoin or write resumes it.
  Future<void> _syncUnsyncedLocals(String uid) async {
    if (_confirmedEdits > 0) return;
    if (_syncPassFor == uid) return;
    final keys = [for (final s in _unsyncedLocals()) s.key];
    if (keys.isEmpty) return;
    _syncPassFor = uid;
    try {
      for (final key in keys) {
        if (_userId != uid || _remoteUnavailable) return;
        final item = (state.valueOrNull ?? const <SpaceShortcut>[])
            .where((s) => s.key == key)
            .firstOrNull;
        if (item == null || !item.isLocal || _syncing.contains(key)) continue;
        _syncing.add(key);
        final openedAt = item.lastOpenedAt?.toUtc().toIso8601String();
        try {
          final row = await _db
              .from(_table)
              .upsert({
                ...item.toInsert(),
                'user_id': uid,
                // Opens made while the pin was local were never written.
                if (item.openCount > 0) 'open_count': item.openCount,
                if (openedAt != null) 'last_opened_at': openedAt,
              }, onConflict: 'user_id,kind,target_id')
              .select()
              .single();
          _syncRejections.remove(key);
          final saved = SpaceShortcut.fromJson(Map<String, dynamic>.from(row));
          if (saved != null) _adoptSaved(uid, saved);
        } on PostgrestException catch (e) {
          if (_isMissingTable(e)) {
            _remoteUnavailable = true;
            return;
          }
          _syncRejections[key] = (_syncRejections[key] ?? 0) + 1;
          debugPrint('[MySpace] retry refused for $key: ${e.message}');
        } catch (e) {
          debugPrint('[MySpace] retry paused: $e');
          return;
        } finally {
          _syncing.remove(key);
        }
      }
    } finally {
      if (_syncPassFor == uid) _syncPassFor = null;
    }
  }

  // ---------------------------------------------------------------- cache

  Future<List<SpaceShortcut>> _readCache() async {
    try {
      final entry = await AppDatabase.instance.getCache(
        key: _cacheKey,
        userId: _userId,
      );
      if (entry == null) return const [];
      final raw = jsonDecode(entry.value);
      if (raw is! List) return const [];
      final list = <SpaceShortcut>[];
      for (final m in raw) {
        if (m is Map) {
          final s = SpaceShortcut.fromJson(Map<String, dynamic>.from(m));
          if (s != null) list.add(s);
        }
      }
      return _sorted(list);
    } catch (e) {
      debugPrint('[MySpace] cache read failed: $e');
      return const [];
    }
  }

  /// What this phone did that the server has not taken yet.
  Future<void> _readUnsent(String uid) async {
    try {
      final entry = await AppDatabase.instance.getCache(
        key: _unsentCacheKey,
        userId: uid,
      );
      if (entry == null || _userId != uid) return;
      final kept = jsonDecode(entry.value) as Map;
      _removed = {
        for (final MapEntry(:key, :value) in (kept['removed'] as Map).entries)
          '$key': DateTime.parse('$value'),
        ..._removed,
      };
      _moved = {
        for (final MapEntry(:key, :value) in (kept['moved'] as Map).entries)
          '$key': (value as num).toDouble(),
        ..._moved,
      };
    } catch (e) {
      debugPrint('[MySpace] unsent changes unreadable: $e');
    }
  }

  Future<void> _writeUnsent(String uid) async {
    try {
      await AppDatabase.instance.setCache(
        key: _unsentCacheKey,
        value: jsonEncode({
          'removed': {
            for (final MapEntry(:key, :value) in _removed.entries)
              key: value.toUtc().toIso8601String(),
          },
          'moved': _moved,
        }),
        userId: uid,
      );
    } catch (e) {
      debugPrint('[MySpace] unsent changes not kept: $e');
    }
  }

  Future<void> _writeCache(List<SpaceShortcut> list) async {
    try {
      await AppDatabase.instance.setCache(
        key: _cacheKey,
        value: jsonEncode(list.map((s) => s.toJson()).toList()),
        userId: _userId,
      );
    } catch (e) {
      debugPrint('[MySpace] cache write failed: $e');
    }
  }

  /// [list] in the order the store keeps it (sort index high to low, then
  /// the newest first): the order every write leaves the list in.
  static List<SpaceShortcut> inDisplayOrder(List<SpaceShortcut> list) =>
      _sorted(list);

  static List<SpaceShortcut> _sorted(List<SpaceShortcut> list) {
    final out = [...list];
    out.sort((a, b) {
      final bySort = b.sortIndex.compareTo(a.sortIndex);
      if (bySort != 0) return bySort;
      final at = a.createdAt?.millisecondsSinceEpoch ?? 0;
      final bt = b.createdAt?.millisecondsSinceEpoch ?? 0;
      return bt.compareTo(at);
    });
    return out;
  }

  static bool _isMissingTable(PostgrestException e) =>
      e.code == '42P01' ||
      e.code == 'PGRST205' ||
      (e.message.contains('user_space_shortcuts') &&
          e.message.contains('does not exist'));
}

/// Whether two copies of a shortcut would show and behave the same: same
/// target, copy, params, place and open history. The id is not compared; a
/// row restored by Undo keeps its old local id.
bool spaceShortcutsMatch(SpaceShortcut a, SpaceShortcut b) {
  if (a.key != b.key ||
      a.title != b.title ||
      a.subtitle != b.subtitle ||
      (a.sortIndex - b.sortIndex).abs() > 1e-9 ||
      a.openCount != b.openCount ||
      !const DeepCollectionEquality().equals(a.params, b.params)) {
    return false;
  }
  final at = a.lastOpenedAt;
  final bt = b.lastOpenedAt;
  if (at == null || bt == null) return at == bt;
  return at.difference(bt).inMilliseconds.abs() < 1000;
}
