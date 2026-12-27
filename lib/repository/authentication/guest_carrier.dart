import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chessever2/providers/error_logger_provider.dart';
import 'package:chessever2/repository/authentication/guest_join.dart';
import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Carries what a guest made into the account they sign in to.
//
// A new account is the guest's own user, with a sign-in added to it: the id
// stays and nothing moves. When the account exists already, the guest's rows
// are saved on the phone before the switch and joined into the account after
// it (`guest_join.dart`), again on every start until all of it is there.

/// Goes up when a guest's things have reached the account in use, so the
/// lists on screen are read again.
final guestThingsJoinedProvider = StateProvider<int>((ref) => 0);

final guestCarrierProvider = Provider<GuestCarrier>(
  (ref) => GuestCarrier(
    store: GuestSnapshotFiles(),
    rows: GuestRowsSupabase(() => Supabase.instance.client),
    owners: ref.watch(guestOwnersProvider),
    onJoined: () => ref.read(guestThingsJoinedProvider.notifier).state++,
    onProblem: (problem) => unawaited(
      ref
          .read(errorLoggerProvider)
          .logError(GuestProblem(problem), StackTrace.current),
    ),
  ),
);

/// Something of a guest's could not be carried. Names tables and codes, never
/// what is in them.
class GuestProblem implements Exception {
  const GuestProblem(this.message);

  final String message;

  @override
  String toString() => 'GuestProblem: $message';
}

final guestOwnersProvider = Provider<GuestOwners>((ref) => const GuestOwners());

/// [user] as joining needs to know them.
GuestReader guestReaderOf(User user) => GuestReader(
  id: user.id,
  email: user.email,
  identities: {
    for (final identity in user.identities ?? const <UserIdentity>[])
      '${identity.provider}:${identity.identityData?['sub'] ?? identity.id}',
  },
  signedInAt: DateTime.tryParse(user.lastSignInAt ?? ''),
);

/// Which person each guest of this phone became. The Repertoire and Prep keep
/// a guest's things on the phone, and must not hand them to the next person.
class GuestOwners {
  const GuestOwners();

  static const _key = 'guest_accounts_v1';

  Map<String, dynamic> _read(SharedPreferences? prefs) {
    try {
      final json = jsonDecode(prefs?.getString(_key) ?? '{}');
      return json is Map ? Map<String, dynamic>.from(json) : {};
    } on FormatException {
      return {};
    }
  }

  Future<void> note(String guestId, GuestSignIn signIn) async {
    final prefs = await SharedPreferencesService.instance.ensureInitialized();
    if (prefs == null) return;
    await prefs.setString(
      _key,
      jsonEncode(_read(prefs)..[guestId] = signIn.toJson()),
    );
  }

  /// Whether guest [guestId] became [reader]; null when this phone never saw
  /// that guest sign in.
  bool? isFor(String guestId, GuestReader reader) {
    if (guestId == reader.id) return true;
    final entry = _read(SharedPreferencesService.instance.prefsOrNull)[guestId];
    return entry is Map ? GuestSignIn.fromJson(entry).isFor(reader) : null;
  }

  /// [isFor] the account in use, [accountId].
  bool? isForAccount(String guestId, String accountId) {
    User? user;
    try {
      user = Supabase.instance.client.auth.currentUser;
    } catch (_) {
      // Not initialized (tests, a very early call).
    }
    return isFor(
      guestId,
      user?.id == accountId ? guestReaderOf(user!) : GuestReader(id: accountId),
    );
  }
}

/// Where the snapshots wait.
abstract interface class GuestSnapshots {
  Future<List<GuestSnapshot>> all();
  Future<void> write(GuestSnapshot snapshot);
  Future<void> remove(String guestId);
}

/// One file per guest: saved games are too much for the preferences, and a
/// second guest on the phone never replaces the first one's.
class GuestSnapshotFiles implements GuestSnapshots {
  GuestSnapshotFiles({Future<Directory> Function()? directory})
    : _base = directory ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _base;

  Future<Directory> _folder() async =>
      Directory('${(await _base()).path}/guest_things');

  @override
  Future<List<GuestSnapshot>> all() async {
    final folder = await _folder();
    if (!await folder.exists()) return const [];
    return [
      await for (final file in folder.list())
        if (file is File && file.path.endsWith('.json'))
          ?GuestSnapshot.tryDecode(await file.readAsString()),
    ];
  }

  @override
  Future<void> write(GuestSnapshot snapshot) async {
    final folder = await (await _folder()).create(recursive: true);
    final file = File('${folder.path}/${snapshot.guestId}.json');
    // Renamed into place, so a stop half way never leaves half a file.
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(snapshot.encode(), flush: true);
    await temp.rename(file.path);
  }

  @override
  Future<void> remove(String guestId) async {
    final file = File('${(await _folder()).path}/$guestId.json');
    if (await file.exists()) await file.delete();
  }
}

/// The server's side of a join.
abstract interface class GuestRowsRemote {
  /// A guest's rows, and the tables that could not be read. Throws without a
  /// connection.
  Future<({GuestRows rows, List<String> unread})> readGuest(String guestId);

  /// What planning needs of the account: whole lists of the small tables, and
  /// of the games only those the guest has too.
  Future<GuestRows> readAccount(String accountId, GuestSnapshot guest);

  /// Writes what the server takes. [save] is given what is left after each
  /// write, and completes before the next. A plan is [fresh] when it was made
  /// just now.
  Future<GuestWriteResult> write(
    GuestJoinPlan plan, {
    required bool fresh,
    required Future<void> Function(GuestJoinPlan left) save,
  });
}

class GuestCarrier {
  GuestCarrier({
    required this.store,
    required this.rows,
    required this.owners,
    this.onJoined,
    this.onProblem,
    this.now = DateTime.now,
  });

  final GuestSnapshots store;
  final GuestRowsRemote rows;
  final GuestOwners owners;
  final VoidCallback? onJoined;
  final void Function(String problem)? onProblem;
  final DateTime Function() now;

  Future<void> _last = Future.value();

  Future<T> _queued<T>(Future<T> Function() task) {
    final result = _last.then((_) => task());
    _last = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  /// Signs [guest] in with a provider's token, and nothing they made is lost.
  ///
  /// The sign-in is added to the guest's own user: a new account keeps the id,
  /// and so everything under it. When the server refuses because the account
  /// exists already, the guest's things are saved on the phone, the app
  /// switches to the account, and [deliver] joins them into it.
  Future<AuthResponse> signIn(
    SupabaseClient client,
    User guest,
    OAuthProvider provider, {
    required String idToken,
    String? nonce,
    String? fullName,
    VoidCallback? onSignedUp,
  }) async {
    final auth = client.auth;
    final signIn = GuestSignIn.fromIdToken(provider.name, idToken);
    Future<AuthResponse> switchTo() => auth.signInWithIdToken(
      provider: provider,
      idToken: idToken,
      nonce: nonce,
    );

    final User? known;
    try {
      if (auth.currentSession?.isExpired ?? false) await auth.refreshSession();
      known = (await auth.getUser()).user;
    } on AuthRetryableFetchException {
      rethrow;
    } on AuthException catch (error) {
      // The guest's session is over: nothing of theirs can be read any more,
      // and that must not keep anyone out.
      onProblem?.call('guest session refused: ${error.code}');
      return switchTo();
    }
    if (known != null && !known.isAnonymous) {
      // An earlier try added its sign-in, and the answer was lost. Signing in
      // finds that user again, and someone else their own account.
      await owners.note(guest.id, signIn.settled(guest.id));
      if (signIn.isFor(guestReaderOf(known))) onSignedUp?.call();
      return switchTo();
    }
    await owners.note(guest.id, signIn);

    // Adding a sign-in does not bring the name and photo along as a plain one
    // does, and the server picks the username from the name right then.
    final claims = idTokenClaims(idToken);
    final name = fullName ?? claims['name'];
    final photo = claims['picture'];
    final profile = <String, dynamic>{
      if (name is String && name.isNotEmpty) ...{
        'full_name': name,
        'name': name,
      },
      if (photo is String && photo.isNotEmpty) ...{
        'avatar_url': photo,
        'picture': photo,
      },
    }..removeWhere((key, _) => guest.userMetadata?[key] != null);
    Future<void> writeProfile(Map<String, dynamic> data) async {
      if (data.isEmpty) return;
      try {
        await auth.updateUser(UserAttributes(data: data));
      } catch (error) {
        debugPrint('[Guest] profile not written: $error');
      }
    }

    await writeProfile(profile);
    try {
      final linked = await auth.linkIdentityWithIdToken(
        provider: provider,
        idToken: idToken,
        nonce: nonce,
      );
      final id = linked.user?.id ?? guest.id;
      if (id != guest.id) onProblem?.call('linked to another user');
      await owners.note(guest.id, signIn.settled(id));
      // The client passes a new token on for a sign-in or a refresh, not for
      // this: live games would stop with the guest's old one.
      try {
        await client.realtime.setAuth(linked.session?.accessToken);
      } on FormatException catch (error) {
        debugPrint('[Guest] live updates keep the old token: $error');
      }
      onSignedUp?.call();
      return linked;
    } on AuthRetryableFetchException {
      // No connection. The guest is still here and can try again.
      rethrow;
    } on AuthException catch (error) {
      debugPrint('[Guest] joins an existing account: ${error.code}');
    }

    await writeProfile({for (final key in profile.keys) key: null});
    await capture(guest.id, signIn);
    final response = await switchTo();
    if (response.user case final user?) {
      await owners.note(guest.id, signIn.settled(user.id));
    }
    return response;
  }

  /// Saves everything [guestId] has on this phone, for the person [signIn] is
  /// for. Runs before the switch. Without a connection it throws: the sign-in
  /// then stops, and the guest still has all of it. A table the server cannot
  /// give is left out, for it must not keep the guest out of their account.
  Future<void> capture(String guestId, GuestSignIn signIn) => _queued(() async {
    final (:rows, :unread) = await this.rows.readGuest(guestId);
    if (unread.isNotEmpty) onProblem?.call('not read: ${unread.join(', ')}');
    await store.write(
      GuestSnapshot(
        guestId: guestId,
        signIn: signIn,
        savedAt: now(),
        rows: rows,
      ),
    );
  });

  /// Joins what waits on this phone for [reader] into their account. What
  /// waits for someone else stays. Never throws: what could not be written is
  /// kept and tried again on the next call.
  Future<void> deliver(GuestReader reader) => _queued(() async {
    try {
      for (final snapshot in await store.all()) {
        if (snapshot.guestId == reader.id) {
          // The guest became this account: it was all there already.
          await store.remove(snapshot.guestId);
        } else if (_isFor(snapshot, reader)) {
          await _join(snapshot, reader);
        }
      }
    } catch (error) {
      debugPrint('[Guest] not joined yet: $error');
    }
  });

  /// By the account the server answered with. An app that died before noting it
  /// goes by the person the sign-in was for.
  bool _isFor(GuestSnapshot snapshot, GuestReader reader) =>
      owners.isFor(snapshot.guestId, reader) ?? snapshot.signIn.isFor(reader);

  Future<void> _join(GuestSnapshot snapshot, GuestReader reader) async {
    var waiting = snapshot;
    Future<void> keep(GuestJoinPlan rest) =>
        store.write(waiting = waiting.withRest(rest));

    final fresh = snapshot.rest == null;
    if (fresh) {
      await keep(
        planGuestJoin(
          guest: snapshot,
          account: await rows.readAccount(reader.id, snapshot),
          reader: reader,
        ),
      );
    }
    final plan = waiting.rest!;
    try {
      final result = await rows.write(plan, fresh: fresh, save: keep);
      if (result.refused) waiting = waiting.refusedAt(now());
    } finally {
      if (waiting.rest!.length < plan.length) onJoined?.call();
    }
    final left = waiting.rest!;
    if (left.isEmpty) {
      await store.remove(waiting.guestId);
    } else if (waiting.isOver(now())) {
      onProblem?.call(
        'given up: '
        '${[for (final e in left.tables.entries) '${e.key} ${e.value.length}'].join(', ')}',
      );
      await store.remove(waiting.guestId);
    } else {
      await store.write(waiting);
    }
  }

  /// The account is deleted: nothing of it may stay on the phone.
  Future<void> forget(GuestReader reader) => _queued(() async {
    try {
      for (final snapshot in await store.all()) {
        if (_isFor(snapshot, reader)) await store.remove(snapshot.guestId);
      }
    } catch (error) {
      debugPrint('[Guest] waiting things not removed: $error');
    }
  });
}

class GuestRowsSupabase implements GuestRowsRemote {
  const GuestRowsSupabase(this._clientOf);

  final SupabaseClient Function() _clientOf;
  SupabaseClient get _client => _clientOf();

  static const _page = 500;
  static const _chunk = 10;

  Future<List<GuestRow>> _all(
    String table,
    String userId, {
    String columns = '*',
    String owner = 'user_id',
    String order = 'id',
    PostgrestFilterBuilder<PostgrestList> Function(
      PostgrestFilterBuilder<PostgrestList> query,
    )?
    where,
  }) async {
    final rows = <GuestRow>[];
    for (var from = 0; ; from += _page) {
      final query = _client.from(table).select(columns).eq(owner, userId);
      final page = await (where?.call(query) ?? query)
          .order(order)
          .range(from, from + _page - 1);
      rows.addAll(page);
      if (page.length < _page) return rows;
    }
  }

  Future<GuestRow?> _one(String table, String userId) =>
      _client.from(table).select().eq('user_id', userId).maybeSingle();

  @override
  Future<({GuestRows rows, List<String> unread})> readGuest(
    String guestId,
  ) async {
    final unread = <String>[];
    Object? last;
    Future<T> read<T>(String table, Future<T> Function() query, T none) async {
      for (var attempt = 1; ; attempt++) {
        try {
          return await query();
        } on PostgrestException catch (error) {
          if (attempt == 1) continue;
          last = error;
          unread.add('$table (${error.code})');
          return none;
        }
      }
    }

    final rows = await _read(
      guestId,
      games: (table) => _all(
        table,
        guestId,
        columns: ['id', 'folder_id', ...kGuestGameColumns].join(','),
      ),
      read: read,
    );
    // Nothing at all: the server is down, not a table broken.
    if (unread.length == kGuestTables.length) throw last!;
    return (rows: rows, unread: unread);
  }

  @override
  Future<GuestRows> readAccount(String accountId, GuestSnapshot guest) => _read(
    accountId,
    games: (_) => _sharedGames(accountId, guest.rows.games),
    read: <T>(_, query, _) => query(),
  );

  Future<GuestRows> _read(
    String userId, {
    required Future<List<GuestRow>> Function(String table) games,
    required Future<T> Function<T>(
      String table,
      Future<T> Function() query,
      T none,
    )
    read,
  }) async {
    Future<List<GuestRow>> list(
      String table, {
      Future<List<GuestRow>> Function(String table)? query,
    }) => read<List<GuestRow>>(
      table,
      () => query?.call(table) ?? _all(table, userId),
      const [],
    );
    Future<GuestRow?> one(String table) =>
        read<GuestRow?>(table, () => _one(table, userId), null);

    final results = await Future.wait<Object?>([
      list('user_favorite_players'),
      list('user_favorite_events'),
      list('user_folders'),
      list('user_saved_analyses', query: games),
      list('user_space_shortcuts'),
      list('user_muted_events'),
      list(
        'book_subscriptions',
        query: (table) => _all(table, userId, owner: 'subscriber_id'),
      ),
      one('user_engine_settings'),
      one('user_notification_preferences'),
    ]);
    List<GuestRow> rows(int i) => results[i]! as List<GuestRow>;
    return GuestRows(
      players: rows(0),
      events: rows(1),
      folders: rows(2),
      games: rows(3),
      pins: rows(4),
      mutes: rows(5),
      books: rows(6),
      settings: results[7] as GuestRow?,
      notifications: results[8] as GuestRow?,
    );
  }

  /// The account's games that could be one of the guest's [games]: an account
  /// can hold thousands, and only these are compared.
  Future<List<GuestRow>> _sharedGames(
    String accountId,
    List<GuestRow> games,
  ) async {
    const columns =
        'id,folder_id,source_game_id,chess_game,variation_comments,move_nags,'
        'notes';
    final held = <GuestRow>[];
    for (var i = 0; i < games.length; i += 50) {
      final part = games.sublist(i, (i + 50).clamp(0, games.length));
      final sources = {
        for (final game in part)
          if (game['source_game_id'] case final String id when id.isNotEmpty)
            id,
      };
      final titles = {
        for (final game in part)
          if (game['source_game_id'] == null) game['title'] as String,
      };
      final copies = {
        for (final game in part) guestCopyId(accountId, game['id'] as String),
      };
      for (final (column, values, bare) in [
        ('id', copies, false),
        ('source_game_id', sources, false),
        ('title', titles, true),
      ]) {
        if (values.isEmpty) continue;
        held.addAll(
          await _all(
            'user_saved_analyses',
            accountId,
            columns: columns,
            where: (query) {
              final found = query.inFilter(column, values.toList());
              return bare ? found.isFilter('source_game_id', null) : found;
            },
          ),
        );
      }
    }
    return held;
  }

  /// Writes [rows], leaving out a column the server has begun to fill itself
  /// or no longer has.
  Future<void> _upsert(
    String table,
    List<GuestRow> rows, {
    required bool replace,
  }) async {
    var batch = rows;
    while (true) {
      try {
        return await _client
            .from(table)
            .upsert(
              batch,
              onConflict: kGuestTables[table],
              ignoreDuplicates: !replace,
            );
      } on PostgrestException catch (error) {
        final column = const {'428C9', 'PGRST204'}.contains(error.code)
            ? RegExp(
                '''["']([^"']+)["'] column|column "([^"]+)"''',
              ).firstMatch(error.message)
            : null;
        final name = column?.group(1) ?? column?.group(2);
        if (name == null || !batch.any((row) => row.containsKey(name))) {
          rethrow;
        }
        batch = [
          for (final row in batch) {...row}..remove(name),
        ];
      }
    }
  }

  /// Whether the server said no to these rows: bad data, a broken rule, no
  /// right to it. Anything else, a missing column too, can be put right.
  static bool _isRefusal(Object? error) =>
      error is PostgrestException &&
      RegExp(r'^((22|23)...|42501)$').hasMatch(error.code ?? '');

  @override
  Future<GuestWriteResult> write(
    GuestJoinPlan plan, {
    required bool fresh,
    required Future<void> Function(GuestJoinPlan left) save,
  }) async {
    var left = plan;
    var allRefused = true;
    // Folders the account lacks, and whether each was refused.
    final missing = <Object?, bool>{};
    final renamed = <Object?>{};
    for (final table in plan.tables.keys) {
      final isFolders = table == 'user_folders';
      final needs = isFolders
          ? 'parent_id'
          : table == 'user_saved_analyses'
          ? 'folder_id'
          : null;
      // Folders one by one, for each waits for its parent. The others
      // together, and one by one once the server refuses something in them.
      var size = isFolders ? 1 : _chunk;
      final kept = <GuestRow>[];
      var todo = left.of(table);
      void keep(GuestRow row, {required bool refused}) {
        kept.add(row);
        allRefused &= refused;
        if (isFolders) missing[row['id']] = refused;
      }

      while (todo.isNotEmpty) {
        final first = todo.first;
        if (needs != null && missing.containsKey(first[needs])) {
          keep(first, refused: missing[first[needs]]!);
          todo = todo.sublist(1);
          continue;
        }
        final batch = [
          for (final row in todo.take(size))
            if (needs == null || !missing.containsKey(row[needs])) row,
        ];
        Object? error;
        try {
          await _upsert(
            table,
            batch,
            replace: fresh && kGuestChoices.contains(table),
          );
        } on PostgrestException catch (e) {
          debugPrint('[Guest] $table not written: $e');
          error = e;
        }
        if (error != null && !_isRefusal(error)) {
          // Not now: the other tables may still go.
          for (final row in todo) {
            keep(row, refused: false);
          }
          break;
        }
        if (error != null && batch.length > 1) {
          size = 1;
          continue;
        }
        if (error is PostgrestException) {
          final row = batch.single;
          if (isFolders && error.code == '23505' && renamed.add(row['id'])) {
            left = resolveGuestFolderClash(
              left,
              row,
              await _all(table, row['user_id'] as String),
            );
            todo = left.of(table).sublist(kept.length);
            await save(left);
            continue;
          }
          // A book its owner no longer shares is nobody's to follow.
          if (table != 'book_subscriptions') keep(row, refused: true);
        }
        todo = [
          for (final row in todo)
            if (!batch.contains(row)) row,
        ];
        left = left.withRows(table, [...kept, ...todo]);
        await save(left);
      }
    }
    return (left: left, refused: allRefused && !left.isEmpty);
  }
}
