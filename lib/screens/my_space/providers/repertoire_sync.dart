import 'dart:async';
import 'dart:convert';

import 'package:chessever2/providers/auth_state_provider.dart';
import 'package:chessever2/repository/authentication/guest_carrier.dart';
import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/screens/my_space/providers/my_repertoire_provider.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_positions_provider.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_sync_ledger.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Repertoire on the account, in step with the reader's other phones, the
// desktop app and app.chessever.com. The rules are in
// `repertoire_sync_ledger.dart`; this file is the phone's side: the server,
// realtime, and how the merged rows become the two lists on screen.
//
// The lists stay in `my_repertoire_v1:<uid>` and
// `my_repertoire_positions_v1:<uid>` exactly as before, so an older build on
// the device reads them as it always did. What sync adds is kept apart in
// `my_repertoire_sync_v1:<uid>`.
//
// A synced account never calls set_repertoire_alerts: the server derives the
// push subscription from the synced rows, so no device can overwrite
// another's.

/// The fallback interval between syncs while the app is open. Realtime,
/// launch, resume and every local change sync sooner.
const kRepertoireSyncEvery = Duration(minutes: 3);

/// Scopes that saved entries signed out or as a guest (`""` for signed
/// out, else the anonymous user's id). The account that guest became adopts
/// them; the first one signed in on the device, when nobody noted which.
const repertoireGuestScopesKey = 'my_repertoire_guest_scopes_v1';

String repertoireOpeningsKey(String? scope) =>
    'my_repertoire_v1:${scope ?? ''}';
String repertoirePositionsKey(String? scope) =>
    'my_repertoire_positions_v1:${scope ?? ''}';
String repertoireSyncKey(String account) => 'my_repertoire_sync_v1:$account';

bool _supabaseReady() {
  try {
    Supabase.instance.client;
    return true;
  } catch (_) {
    // Not initialized (tests, a very early call).
    return false;
  }
}

/// The account whose Repertoire syncs: signed in and not a guest. Null
/// keeps Repertoire on the device, exactly as before sync.
final repertoireSyncAccountProvider = Provider<String?>((ref) {
  final user = ref.watch(currentUserProvider);
  if (user == null || user.isAnonymous || !_supabaseReady()) return null;
  return user.id;
});

/// The sync clock: UTC, microseconds. A provider so tests can set it.
final repertoireSyncClockProvider = Provider<DateTime Function()>(
  (ref) =>
      () => DateTime.now().toUtc(),
);

/// The server for [account]. A provider so tests can stand in for it.
final repertoireSyncRemoteProvider =
    Provider.family<RepertoireSyncRemote, String>(
      (ref, account) => RepertoireSyncSupabase(account),
    );

/// The sync of [account]'s Repertoire on this device.
final repertoireSyncProvider = Provider.family<RepertoireSync, String>((
  ref,
  account,
) {
  final sync = RepertoireSync(ref, account);
  ref.onDispose(sync.stop);
  return sync;
});

/// Watched from the home shell: keeps the signed-in account's Repertoire
/// in step while the app is open.
final repertoireSyncRunnerProvider = Provider<void>((ref) {
  final account = ref.watch(repertoireSyncAccountProvider);
  if (account == null) return;
  final sync = ref.watch(repertoireSyncProvider(account));
  sync.start();
  final observer = _RepertoireResumeObserver(sync.schedule);
  WidgetsBinding.instance.addObserver(observer);
  ref.onDispose(() {
    WidgetsBinding.instance.removeObserver(observer);
    sync.stop();
  });
});

class _RepertoireResumeObserver extends WidgetsBindingObserver {
  _RepertoireResumeObserver(this.onResume);

  final void Function() onResume;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) onResume();
  }
}

/// A saved opening as a synced row.
RepertoireEntryDraft repertoireOpeningDraft(RepertoireOpening opening) =>
    RepertoireEntryDraft(
      kind: RepertoireEntryKind.opening,
      key: opening.id,
      data: opening.toJson(),
      positionKey: opening.match.positionKeys.firstOrNull,
      matchPositionKeys: opening.match.positionKeys,
      matchEcoCodes: opening.match.ecoCodes,
      matchUnindexedEcoCodes: opening.match.unindexedEcoCodes,
    );

/// A saved position as a synced row.
RepertoireEntryDraft repertoirePositionDraft(RepertoirePosition position) =>
    RepertoireEntryDraft(
      kind: RepertoireEntryKind.position,
      key: position.id,
      data: position.toJson(),
      positionKey: position.id,
      matchPositionKeys: position.match.positionKeys,
      matchEcoCodes: position.match.ecoCodes,
      matchUnindexedEcoCodes: position.match.unindexedEcoCodes,
    );

/// The star and filters of [state] as the synced settings hold them.
RepertoireSettingsDraft repertoireSettingsDraft(RepertoireState state) {
  final filters = (jsonDecode(state.encode()) as Map)['filters'] as Map;
  return (
    star: state.star.name,
    filters: RepertoireSyncFilters(
      pace: state.filters.timeControl.name,
      minRating: state.filters.minRating,
      maxRating: state.filters.maxRating,
      sorts: RepertoireSyncFilters.sortsFrom(filters['sorts']),
    ),
  );
}

/// The lists the ledger's live rows make: what the screen shows. A row
/// this build cannot read is skipped and left on the server.
({RepertoireState repertoire, List<RepertoirePosition> positions})
repertoireFromLedger(RepertoireSyncLedger ledger, RepertoireState fallback) {
  final settings = ledger.settings;
  final fallbackSettings = repertoireSettingsDraft(fallback);
  final repertoire = RepertoireState.decode(
    jsonEncode({
      'openings': [
        for (final entry in ledger.live(RepertoireEntryKind.opening))
          entry.data,
      ],
      'star': settings?.star ?? fallbackSettings.star,
      'filters': {
        'timeControl': settings?.filters.pace ?? fallbackSettings.filters.pace,
        'minRating':
            settings?.filters.minRating ?? fallbackSettings.filters.minRating,
        'maxRating':
            settings?.filters.maxRating ?? fallbackSettings.filters.maxRating,
        'sorts': settings?.filters.sorts ?? fallbackSettings.filters.sorts,
      },
    }),
  );
  final seen = <String>{};
  final positions = [
    for (final entry in ledger.live(RepertoireEntryKind.position))
      if (RepertoirePosition.fromJson(entry.data) case final position?)
        if (seen.add(position.id)) position,
  ];
  return (repertoire: repertoire, positions: positions);
}

/// What the server holds for the reader.
class RepertoireRemoteSnapshot {
  const RepertoireRemoteSnapshot({required this.entries, this.settings});

  final List<RepertoireSyncEntry> entries;
  final RepertoireSyncSettings? settings;
}

abstract class RepertoireSyncRemote {
  /// Every row of the reader, or null when the server cannot be read.
  Future<RepertoireRemoteSnapshot?> fetch();

  /// Upserts [entries]. Returns the ids the server settled (applied, or
  /// refused for good), or null when it could not be reached: those stay
  /// to be sent again.
  Future<Set<String>?> pushEntries(List<RepertoireSyncEntry> entries);

  /// Upserts the settings row; false when it could not be written.
  Future<bool> pushSettings(RepertoireSyncSettings settings);

  /// Calls [onChange] whenever the reader's rows change on the server,
  /// and when the channel (re)joins. Returns the way to stop.
  void Function() listen(void Function() onChange);
}

class RepertoireSyncSupabase implements RepertoireSyncRemote {
  const RepertoireSyncSupabase(this.userId);

  final String userId;
  static const _entries = 'repertoire_entries';
  static const _settings = 'repertoire_settings';
  static const _page = 1000;

  SupabaseClient? get _client {
    try {
      final client = Supabase.instance.client;
      return client.auth.currentUser?.id == userId ? client : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<RepertoireRemoteSnapshot?> fetch() async {
    final client = _client;
    if (client == null) return null;
    try {
      final entries = <RepertoireSyncEntry>[];
      for (var from = 0; ; from += _page) {
        final rows = await client
            .from(_entries)
            .select()
            .eq('user_id', userId)
            .order('kind')
            .order('entry_key')
            .range(from, from + _page - 1);
        for (final row in rows) {
          if (RepertoireSyncEntry.fromRow(row) case final entry?) {
            entries.add(entry);
          }
        }
        if (rows.length < _page) break;
      }
      final settings = await client
          .from(_settings)
          .select()
          .eq('user_id', userId)
          .maybeSingle();
      return RepertoireRemoteSnapshot(
        entries: entries,
        settings: settings == null
            ? null
            : RepertoireSyncSettings.fromRow(settings),
      );
    } catch (error) {
      debugPrint('[Repertoire] not read from the server: $error');
      return null;
    }
  }

  @override
  Future<Set<String>?> pushEntries(List<RepertoireSyncEntry> entries) async {
    final client = _client;
    if (client == null) return null;
    final settled = <String>{};
    Future<void> upsert(List<RepertoireSyncEntry> rows) =>
        client.from(_entries).upsert([
          for (final entry in rows) entry.toRow(userId),
        ], onConflict: 'user_id,kind,entry_key');
    try {
      for (var i = 0; i < entries.length; i += 200) {
        final chunk = entries.sublist(i, (i + 200).clamp(0, entries.length));
        try {
          await upsert(chunk);
          settled.addAll(chunk.map((entry) => entry.id));
        } on PostgrestException {
          // One row the server refuses must not hold back the others.
          for (final entry in chunk) {
            try {
              await upsert([entry]);
            } on PostgrestException catch (error) {
              debugPrint('[Repertoire] row refused: ${error.code}');
            }
            settled.add(entry.id);
          }
        }
      }
      return settled;
    } catch (error) {
      debugPrint('[Repertoire] not written to the server: $error');
      return settled.isEmpty ? null : settled;
    }
  }

  @override
  Future<bool> pushSettings(RepertoireSyncSettings settings) async {
    final client = _client;
    if (client == null) return false;
    try {
      await client
          .from(_settings)
          .upsert(settings.toRow(userId), onConflict: 'user_id');
      return true;
    } catch (error) {
      debugPrint('[Repertoire] settings not written to the server: $error');
      return false;
    }
  }

  @override
  void Function() listen(void Function() onChange) {
    final client = _client;
    if (client == null) return () {};
    RealtimeChannel? channel;
    try {
      final filter = PostgresChangeFilter(
        type: PostgresChangeFilterType.eq,
        column: 'user_id',
        value: userId,
      );
      channel = client
          .channel('repertoire-sync:$userId')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: _entries,
            filter: filter,
            callback: (_) => onChange(),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: _settings,
            filter: filter,
            callback: (_) => onChange(),
          )
          .subscribe((status, _) {
            // Joined, or joined again after the connection came back: catch
            // up on what changed meanwhile.
            if (status == RealtimeSubscribeStatus.subscribed) onChange();
          });
    } catch (error) {
      debugPrint('[Repertoire] realtime not joined: $error');
    }
    return () {
      final joined = channel;
      if (joined == null) return;
      unawaited(
        client.removeChannel(joined).then<void>((_) {}, onError: (_) {}),
      );
    };
  }
}

/// One account's Repertoire sync on this device.
class RepertoireSync {
  RepertoireSync(this._ref, this.account);

  final Ref _ref;
  final String account;

  RepertoireSyncLedger? _ledger;
  Future<void> _saving = Future.value();
  Future<void>? _inflight;
  bool _again = false;
  bool _started = false;
  Timer? _debounce;
  Timer? _timer;
  void Function()? _stopListening;

  SharedPreferences? get _prefs =>
      SharedPreferencesService.instance.prefsOrNull;

  RepertoireSyncRemote get _remote =>
      _ref.read(repertoireSyncRemoteProvider(account));

  DateTime _now() => _ref.read(repertoireSyncClockProvider)();

  RepertoireSyncLedger get ledger => _ledger ??= RepertoireSyncLedger.decode(
    _prefs?.getString(repertoireSyncKey(account)),
  );

  void _setLedger(RepertoireSyncLedger next) {
    _ledger = next;
    final prefs = _prefs;
    if (prefs == null) return;
    final raw = next.encode();
    _saving = _saving.then((_) async {
      try {
        await prefs.setString(repertoireSyncKey(account), raw);
      } catch (error) {
        debugPrint('[Repertoire] sync state not saved: $error');
      }
    });
  }

  void start() {
    if (_started) return;
    _started = true;
    _stopListening = _remote.listen(schedule);
    _timer = Timer.periodic(kRepertoireSyncEvery, (_) => schedule());
    schedule(delay: Duration.zero);
  }

  void stop() {
    _started = false;
    _debounce?.cancel();
    _timer?.cancel();
    _stopListening?.call();
    _stopListening = null;
  }

  /// Syncs soon; requests close together become one sync.
  void schedule({Duration delay = const Duration(milliseconds: 400)}) {
    _debounce?.cancel();
    _debounce = Timer(delay, () => unawaited(sync()));
  }

  /// Records an edit of the openings, the star or the filters.
  void recordRepertoire(RepertoireState previous, RepertoireState next) {
    if (ledger.adopted) {
      final now = _now();
      var updated = recordRepertoireList(
        ledger,
        RepertoireEntryKind.opening,
        [for (final opening in previous.openings) opening.id],
        [for (final opening in next.openings) repertoireOpeningDraft(opening)],
        now: now,
      );
      updated = recordRepertoireSettings(
        updated,
        repertoireSettingsDraft(next),
        now: now,
      );
      _setLedger(updated);
    }
    schedule(delay: const Duration(milliseconds: 150));
  }

  /// Records an edit of the positions.
  void recordPositions(
    List<RepertoirePosition> previous,
    List<RepertoirePosition> next,
  ) {
    if (ledger.adopted) {
      _setLedger(
        recordRepertoireList(
          ledger,
          RepertoireEntryKind.position,
          [for (final position in previous) position.id],
          [for (final position in next) repertoirePositionDraft(position)],
          now: _now(),
        ),
      );
    }
    schedule(delay: const Duration(milliseconds: 150));
  }

  /// One sync at a time; a request during one runs one more after it.
  Future<void> sync() {
    final running = _inflight;
    if (running != null) {
      _again = true;
      return running;
    }
    final done = Completer<void>();
    _inflight = done.future;
    unawaited(() async {
      try {
        do {
          _again = false;
          await _syncOnce();
        } while (_again);
      } catch (error) {
        debugPrint('[Repertoire] sync failed: $error');
      } finally {
        _inflight = null;
        done.complete();
      }
    }());
    return done.future;
  }

  Future<void> _syncOnce() async {
    if (!ledger.adopted && !await _adopt()) return;
    await _adoptLaterGuests();

    final dirty = ledger.dirtyEntries;
    if (dirty.isNotEmpty) {
      final settled = await _remote.pushEntries(dirty);
      if (settled == null) return;
      _setLedger(
        markRepertoirePushed(
          ledger,
          entries: [
            for (final entry in dirty)
              if (settled.contains(entry.id)) entry,
          ],
        ),
      );
      if (settled.length < dirty.length) return;
    }
    final settings = ledger.settings;
    if (settings != null && settings.dirty) {
      if (!await _remote.pushSettings(settings)) return;
      _setLedger(markRepertoirePushed(ledger, settings: settings));
    }

    final snapshot = await _remote.fetch();
    if (snapshot == null) return;
    _setLedger(
      mergeRepertoireRemote(ledger, snapshot.entries, snapshot.settings),
    );
    await _apply();
  }

  /// The first sync of the account here: everything on the device joins
  /// what the server holds, nothing is removed.
  Future<bool> _adopt() async {
    final snapshot = await _remote.fetch();
    if (snapshot == null) return false;
    // Read the device after the server answered: an edit made while the
    // read was out is part of what is adopted.
    final own = _ref.read(myRepertoireProvider(account));
    final ownPositions = _ref.read(repertoirePositionsProvider(account));
    final guests = _guestScopes();
    final guestOpenings = <RepertoireOpening>[];
    final guestPositions = <RepertoirePosition>[];
    for (final scope in guests) {
      final arg = scope.isEmpty ? null : scope;
      guestOpenings.addAll(_ref.read(myRepertoireProvider(arg)).openings);
      guestPositions.addAll(_ref.read(repertoirePositionsProvider(arg)));
    }
    _setLedger(
      adoptRepertoire(
        remoteEntries: snapshot.entries,
        remoteSettings: snapshot.settings,
        localOpenings: [
          for (final opening in [...own.openings, ...guestOpenings])
            repertoireOpeningDraft(opening),
        ],
        localPositions: [
          for (final position in [...ownPositions, ...guestPositions])
            repertoirePositionDraft(position),
        ],
        localSettings: repertoireSettingsDraft(own),
        now: _now(),
      ),
    );
    await _saving;
    await _apply();
    await _forgetGuests(guests);
    return true;
  }

  /// The entries of a guest who signed in to this account after it was synced
  /// here before.
  Future<void> _adoptLaterGuests() async {
    final guests = _guestScopes(noted: true);
    if (guests.isEmpty) return;
    _setLedger(
      adoptRepertoire(
        remoteEntries: ledger.entries.values.toList(),
        remoteSettings: ledger.settings,
        localOpenings: [
          for (final scope in guests)
            for (final opening
                in _ref.read(myRepertoireProvider(scope)).openings)
              repertoireOpeningDraft(opening),
        ],
        localPositions: [
          for (final scope in guests)
            for (final position in _ref.read(
              repertoirePositionsProvider(scope),
            ))
              repertoirePositionDraft(position),
        ],
        localSettings: repertoireSettingsDraft(
          _ref.read(myRepertoireProvider(account)),
        ),
        now: _now(),
      ),
    );
    await _saving;
    await _apply();
    await _forgetGuests(guests);
  }

  /// The guests whose entries are this account's: never those of a guest who
  /// became someone else. With [noted], only guests known to have become it.
  List<String> _guestScopes({bool noted = false}) {
    final owners = _ref.read(guestOwnersProvider);
    bool ours(String scope) =>
        owners.isForAccount(scope, account) ?? !noted;
    return [
      for (final scope in _notedScopes(_prefs))
        if (scope != account && ours(scope)) scope,
    ];
  }

  /// The guest entries are the account's now: take them off the device's
  /// guest lists so another account never adopts them again.
  Future<void> _forgetGuests(List<String> scopes) async {
    final prefs = _prefs;
    if (prefs == null) return;
    for (final scope in scopes) {
      final arg = scope.isEmpty ? null : scope;
      await prefs.remove(repertoireOpeningsKey(arg));
      await prefs.remove(repertoirePositionsKey(arg));
      _ref.invalidate(myRepertoireProvider(arg));
      _ref.invalidate(repertoirePositionsProvider(arg));
    }
    final left = [
      for (final scope in _notedScopes(prefs))
        if (scope != account && !scopes.contains(scope)) scope,
    ];
    if (left.isEmpty) {
      await prefs.remove(repertoireGuestScopesKey);
    } else {
      await prefs.setString(repertoireGuestScopesKey, jsonEncode(left));
    }
  }

  /// Shows the ledger's live rows.
  Future<void> _apply() async {
    final current = _ref.read(myRepertoireProvider(account));
    final view = repertoireFromLedger(ledger, current);
    await _ref
        .read(myRepertoireProvider(account).notifier)
        .applySynced(view.repertoire);
    await _ref
        .read(repertoirePositionsProvider(account).notifier)
        .applySynced(view.positions);
  }
}

List<String> _notedScopes(SharedPreferences? prefs) {
  try {
    final list = jsonDecode(prefs?.getString(repertoireGuestScopesKey) ?? '[]');
    return list is List ? list.whereType<String>().toList() : const [];
  } on FormatException {
    return const [];
  }
}

/// Notes that [scope] saved entries without a synced account, so the
/// first account signed in on the device adopts them.
Future<void> rememberRepertoireGuestScope(String? scope) async {
  final prefs = SharedPreferencesService.instance.prefsOrNull;
  if (prefs == null) return;
  final name = scope ?? '';
  final scopes = _notedScopes(prefs);
  if (scopes.contains(name)) return;
  await prefs.setString(
    repertoireGuestScopesKey,
    jsonEncode([...scopes, name]),
  );
}

/// Whether [scope] belongs to no synced account: signed out, or the guest
/// account the app signs in anonymously.
bool repertoireIsGuestScope(Ref ref, String? scope) {
  if (scope == null) return true;
  final user = ref.read(currentUserProvider);
  return user != null && user.id == scope && user.isAnonymous;
}
