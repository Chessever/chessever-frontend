import 'dart:convert';

import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Opting in to Prep alerts asks the server to watch the player: every hour
/// it reads the player's game totals on Lichess and Chess.com, and when they
/// grew it pushes the same day, while the reader is awake, twice a day at
/// most. Profiles live on the device, so a starred profile's online accounts
/// are mirrored to `prep_profile_watches`
/// (`supabase/migrations/20261017120000_prep_profile_watches.sql`).

/// Whether [profile] has anything the server can watch: at least one online
/// account whose download window is still open. This holds for the reader's
/// own profile too, so starring it works like any other player.
bool prepCanWatch(PrepProfile profile) => prepWatchAccounts(profile).isNotEmpty;

/// Whether [profile] shows a star: every profile with a name does. The
/// star can optionally enable this profile's new-game pushes. It never
/// follows or favorites the player, which is the heart's job.
bool prepCanStar(PrepProfile profile) => profile.name.trim().isNotEmpty;

/// The accounts the server checks for [profile], counted over the clocks
/// each one downloads. One with a fixed end date gets no new games.
List<Map<String, Object?>> prepWatchAccounts(PrepProfile profile) => [
  for (final account in profile.accounts)
    if (account.source.online && account.preferences.untilMs == null)
      {
        'source': account.source.name,
        'username': account.username,
        'time_controls': [
          for (final clock in account.preferences.timeControls) clock.name,
        ]..sort(),
      },
];

/// What the server holds for a starred [profile], or null while it is not
/// watched. A change means the server's copy must be written again.
String? prepWatchSignature(PrepProfile profile) =>
    profile.watching && prepCanWatch(profile)
    ? jsonEncode([profile.name, profile.title, prepWatchAccounts(profile)])
    : null;

/// A starred profile as the server holds it: enough to tell every device
/// of the reader that it is starred, and to rebuild it on one that lacks it.
@immutable
class PrepWatched {
  const PrepWatched({
    required this.name,
    this.title,
    this.kind,
    this.accounts = const [],
  });

  final String name;
  final String? title;

  /// Null on rows written before the server kept it.
  final PrepKind? kind;
  final List<PrepAccount> accounts;

  /// The profile these rows describe, starred, under [id]. An older row
  /// has no kind; the id still starts with it.
  PrepProfile asProfile(String id) => PrepProfile(
    id: id,
    kind:
        kind ??
        PrepKind.values.where((k) => id.startsWith('${k.name}-')).firstOrNull ??
        PrepKind.opponent,
    name: name,
    createdAtMs: DateTime.now().millisecondsSinceEpoch,
    accounts: accounts,
    watching: true,
  );
}

/// Reads and writes the server's copy of starred profiles. A write is
/// false when it could not be made now (signed out, offline); the caller
/// keeps it to try again.
class PrepWatchRemote {
  const PrepWatchRemote();

  /// Every profile the reader stars, on any of their devices, by profile
  /// id. Null when it could not be read (signed out, offline).
  Future<Map<String, PrepWatched>?> watched() async {
    final client = _client;
    final user = client?.auth.currentUser?.id;
    if (client == null || user == null) return null;
    try {
      final rows = await client
          .from('prep_profile_watches')
          .select()
          .eq('user_id', user);
      return prepWatchedFromRows(rows);
    } catch (error) {
      debugPrint('[MyPrep] stars not read: $error');
      return null;
    }
  }

  SupabaseClient? get _client {
    try {
      final client = Supabase.instance.client;
      return client.auth.currentUser == null ? null : client;
    } catch (_) {
      // Not initialized (tests, a very early call).
      return null;
    }
  }

  Future<bool> watch(PrepProfile profile) async {
    final client = _client;
    if (client == null) return false;
    final params = <String, Object?>{
      'p_profile_id': profile.id,
      'p_profile_name': profile.name,
      'p_profile_title': profile.title,
      'p_accounts': prepWatchAccounts(profile),
      // The reader's day moves with them; every write carries it.
      'p_utc_offset_minutes': DateTime.now().timeZoneOffset.inMinutes,
      // Lets the push speak to the reader about their own games.
      'p_profile_kind': profile.kind.name,
    };
    try {
      await client.rpc('set_prep_profile_watch', params: params);
      return true;
    } on PostgrestException catch (error) {
      // A server without p_profile_kind (PGRST202: no such signature)
      // still takes the star; only the push's wording waits for it.
      if (error.code == 'PGRST202') {
        try {
          await client.rpc(
            'set_prep_profile_watch',
            params: {...params}..remove('p_profile_kind'),
          );
          return true;
        } catch (retry) {
          debugPrint('[MyPrep] star not saved: $retry');
          return false;
        }
      }
      debugPrint('[MyPrep] star not saved: $error');
      return false;
    } catch (error) {
      debugPrint('[MyPrep] star not saved: $error');
      return false;
    }
  }

  Future<bool> unwatch(String profileId) async {
    final client = _client;
    if (client == null) return false;
    try {
      await client.rpc(
        'clear_prep_profile_watch',
        params: {'p_profile_id': profileId},
      );
      return true;
    } catch (error) {
      debugPrint('[MyPrep] unstar not saved: $error');
      return false;
    }
  }
}

final prepWatchRemoteProvider = Provider<PrepWatchRemote>(
  (ref) => const PrepWatchRemote(),
);

/// Registers a download the reader asked for, so the server can say when it
/// lands while the app is away. One row per account and selection in
/// `prep_downloads` (`supabase/migrations/20261209120000_prep_downloads.sql`):
/// the client registers when the download starts, finishes it when the
/// games are on this device, and `prep-download-check` polls the server
/// snapshot meanwhile and pushes on completion or terminal failure.
///
/// Every call is best-effort: signed out or offline it simply does not
/// reach the server, and the device's own pending download (see
/// `PrepAccount.pendingDownloadAtMs`) still resumes the work next launch.
class PrepDownloadRemote {
  const PrepDownloadRemote();

  /// Registrations still on their way, by row. A warm snapshot downloads in
  /// seconds, and `finish` used to reach the server before `register` had
  /// inserted the row: it closed nothing, the row stayed pending, and the
  /// cron claimed it "ready" and pushed about games already on the phone
  /// (37 of 38 production rows on 2026-12-14, none `done`). `finish` now
  /// waits for its row's registration first.
  static final Map<String, Future<bool>> _registering = {};

  static String _row(PrepProfile profile, PrepAccount account) =>
      '${profile.id}|${account.source.name}|'
      '${account.username.toLowerCase()}';

  SupabaseClient? get _client {
    try {
      final client = Supabase.instance.client;
      return client.auth.currentUser == null ? null : client;
    } catch (_) {
      return null;
    }
  }

  Map<String, Object?> _key(PrepProfile profile, PrepAccount account) => {
    'p_profile_id': profile.id,
    'p_source': account.source.name,
    'p_username': account.username,
    'p_time_controls': [
      for (final clock in PrepTimeControl.values)
        if (account.preferences.timeControls.contains(clock)) clock.name,
    ],
    'p_date_from_ms': account.preferences.fromMs(DateTime.now()),
    'p_until_ms': account.preferences.untilMs,
  };

  /// Tells the server [profile]'s [account] download is under way. True
  /// when the row stood (or already stood) on the server.
  Future<bool> register(PrepProfile profile, PrepAccount account) {
    final row = _row(profile, account);
    final registering = _register(profile, account);
    _registering[row] = registering;
    registering.whenComplete(() {
      if (identical(_registering[row], registering)) _registering.remove(row);
    });
    return registering;
  }

  Future<bool> _register(PrepProfile profile, PrepAccount account) async {
    final client = _client;
    if (client == null || !account.source.online) return false;
    try {
      await client.rpc(
        'register_prep_download',
        params: {
          ..._key(profile, account),
          'p_profile_name': profile.name,
          'p_profile_title': profile.title,
          'p_profile_kind': profile.kind.name,
        },
      );
      return true;
    } catch (error) {
      debugPrint('[MyPrep] download not registered: $error');
      return false;
    }
  }

  /// Closes [profile]'s [account] download row: `done` when its games are
  /// on this device, `failed` when asking again cannot help, `cancelled`
  /// when the reader stopped it, after its registration has landed.
  ///
  /// True when it closed the pending row, so no server push follows. False
  /// when there was no pending row: the cron already claimed it, and its
  /// push is queued (contract 6.4: the device then posts no notification of
  /// its own). Null when the server was not reached or the row was never
  /// registered, so nothing will push either.
  Future<bool?> finish(
    PrepProfile profile,
    PrepAccount account, {
    required String status,
    int? gameCount,
  }) async {
    final client = _client;
    if (client == null || !account.source.online) return null;
    var registered = true;
    final registering = _registering[_row(profile, account)];
    if (registering != null) {
      try {
        registered = await registering;
      } catch (_) {
        registered = false;
      }
    }
    try {
      final closed = await client.rpc(
        'finish_prep_download',
        params: {
          ..._key(profile, account),
          'p_status': status,
          'p_game_count': gameCount,
        },
      );
      debugPrint('[MyPrep] download row $status: closed=$closed');
      if (!registered) return null;
      return closed == true;
    } catch (error) {
      debugPrint('[MyPrep] download not finished server-side: $error');
      return null;
    }
  }
}

extension PrepDownloadRows on PrepDownloadRemote {
  /// The caller's download rows for [profileIds], newest first: what the
  /// server knows of each (pending with its counts, ready, failed, done),
  /// read after the app was killed so a job shows where it really ended
  /// (import contract 6.4). Null when the server was not reached.
  Future<List<Map<String, dynamic>>?> rows(Set<String> profileIds) async {
    final client = _client;
    if (client == null || profileIds.isEmpty) return null;
    try {
      final rows = await client
          .from('prep_downloads')
          .select()
          .inFilter('profile_id', profileIds.toList())
          .order('requested_at', ascending: false)
          .limit(100);
      return [for (final row in rows) Map<String, dynamic>.from(row)];
    } catch (error) {
      debugPrint('[MyPrep] download rows not read: $error');
      return null;
    }
  }
}

extension PrepDownloadLease on PrepDownloadRemote {
  static final Map<String, int> _beatAtMs = {};
  static bool _unsupported = false;

  /// Says this device is working on [profile]'s [account] download, so the
  /// server's cron leaves the row alone and pushes nothing while the app
  /// does the work (import contract 6.4, the lease). At most every 60 s; a
  /// [release] lets go at once (iOS hide). Best effort: a server without
  /// the lease yet (PGRST202, 42883) turns it off for the session.
  Future<void> heartbeat(
    PrepProfile profile,
    PrepAccount account, {
    String? stage,
    int? games,
    bool release = false,
  }) async {
    if (_unsupported || !account.source.online) return;
    final client = _client;
    if (client == null) return;
    final row = PrepDownloadRemote._row(profile, account);
    final now = DateTime.now().millisecondsSinceEpoch;
    if (!release && now - (_beatAtMs[row] ?? 0) < 60000) return;
    if (release) {
      _beatAtMs.remove(row);
    } else {
      _beatAtMs[row] = now;
    }
    try {
      await PrepDownloadRemote._registering[row];
    } catch (_) {}
    try {
      await client.rpc(
        'heartbeat_prep_download',
        params: {
          ..._key(profile, account),
          'p_stage': stage,
          'p_games': games,
          'p_release': release,
        },
      );
    } catch (error) {
      final text = '$error';
      if (text.contains('PGRST202') || text.contains('42883')) {
        _unsupported = true;
      }
      debugPrint('[MyPrep] download lease not sent: $error');
    }
  }
}

final prepDownloadRemoteProvider = Provider<PrepDownloadRemote>(
  (ref) => const PrepDownloadRemote(),
);

/// The server's rows (one per watched account) as starred profiles.
Map<String, PrepWatched> prepWatchedFromRows(List<dynamic> rows) {
  final watched = <String, PrepWatched>{};
  for (final row in rows) {
    if (row is! Map) continue;
    final id = row['profile_id']?.toString() ?? '';
    final name = row['profile_name']?.toString() ?? '';
    final source = PrepSource.tryParse(row['source']);
    final username = row['username']?.toString().trim() ?? '';
    if (id.isEmpty || name.isEmpty || source == null || username.isEmpty) {
      continue;
    }
    final title = row['profile_title']?.toString();
    final clocks = row['time_controls'];
    final kind = row['profile_kind'];
    final before = watched[id];
    watched[id] = PrepWatched(
      name: name,
      title: title,
      kind: kind == null ? before?.kind : PrepKind.tryParse(kind),
      accounts: [
        ...?before?.accounts,
        PrepAccount(
          source: source,
          username: username,
          title: title,
          preferences: PrepDownloadPreferences(
            timeControls: {
              for (final clock in PrepTimeControl.values)
                if (clocks is List && clocks.contains(clock.name)) clock,
            },
          ),
        ),
      ],
    );
  }
  return watched;
}
