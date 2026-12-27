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
    isCurrent: (id) => Supabase.instance.client.auth.currentUser?.id == id,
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

/// The server could not give everything just now. The guest is still signed in.
class GuestServerBusy implements Exception {
  const GuestServerBusy();

  @override
  String toString() => 'The server is busy. Please try again.';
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

/// Rows as far as they could be read. [busy] and [broken] name the tables that
/// are missing in them, with the server's code: for now, or for good.
typedef GuestReadResult = ({
  GuestRows rows,
  Map<String, String> busy,
  Map<String, String> broken,
});

/// The server's side of a join. Everything throws without a connection.
abstract interface class GuestRowsRemote {
  Future<GuestReadResult> readGuest(String guestId);

  /// What planning [guest] needs of the account: whole lists of the small
  /// tables, and of the games only those the guest has too.
  Future<GuestReadResult> readAccount(String accountId, GuestSnapshot guest);

  /// Writes what the server takes. [goOn] throws when no more may be written,
  /// [save] is given what is left after each write and completes before the
  /// next. The tables in [fresh] were planned just now.
  Future<GuestWriteResult> write(
    GuestJoinPlan plan, {
    required Set<String> fresh,
    required void Function() goOn,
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
    this.isCurrent = _always,
    this.now = DateTime.now,
  });

  static bool _always(String _) => true;

  /// How long one [deliver] may take: the app waits for it after a sign-in.
  static const _limit = Duration(minutes: 1);

  /// After this long nobody has come back to a phone for what waits there.
  static const _forgottenAfter = Duration(days: 90);

  final GuestSnapshots store;
  final GuestRowsRemote rows;
  final GuestOwners owners;
  final VoidCallback? onJoined;
  final void Function(String problem)? onProblem;

  /// Whether this account is the one signed in.
  final bool Function(String accountId) isCurrent;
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
      if (error.statusCode == '429') rethrow;
      // The guest's session is over: nothing of theirs can be read any more,
      // and that must not keep anyone out.
      onProblem?.call('guest session refused: ${error.code}');
      return switchTo();
    }
    if (known != null && !known.isAnonymous) {
      // An earlier try added its sign-in, and the answer was lost. Signing in
      // finds that user again, and someone else their own account.
      await owners.note(guest.id, signIn.settled(guest.id));
      final response = await switchTo();
      if (signIn.isFor(guestReaderOf(known))) onSignedUp?.call();
      return response;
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
      if (error.statusCode == '429') rethrow;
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
  /// for. Runs before the switch, which ends the guest's session: what is not
  /// saved here is out of reach afterwards.
  ///
  /// So it throws, and the sign-in stops with the guest still there, without a
  /// connection, when nothing at all can be read, and when the server is too
  /// busy to give everything. A try some minutes later goes on with what there
  /// is, and a table that is broken is left out at once: neither may keep the
  /// guest out of their account.
  Future<void> capture(String guestId, GuestSignIn signIn) => _queued(() async {
    GuestSnapshot? former;
    for (final snapshot in await store.all()) {
      if (snapshot.guestId == guestId) former = snapshot;
    }
    final read = await rows.readGuest(guestId);

    // The second try is one after a try that stopped because the server was
    // busy, and not a second tap: the server gets time to recover.
    final time = now();
    var busySince = former?.busySince;
    if (busySince != null) {
      final age = time.difference(busySince);
      if (age.isNegative || age >= const Duration(days: 1)) busySince = null;
    }
    final isSecondTry =
        busySince != null &&
        time.difference(busySince) >= const Duration(minutes: 2);
    // What an earlier try could read and this one could not is kept, but
    // counts only for the second.
    final kept = {...?former?.rows.tables, ...read.rows.tables};
    final known = isSecondTry ? kept : read.rows.tables;
    final stops = known.isEmpty || (read.busy.isNotEmpty && !isSecondTry);
    await store.write(
      GuestSnapshot(
        guestId: guestId,
        signIn: signIn,
        savedAt: time,
        busySince: stops ? busySince ?? time : null,
        rows: GuestRows(kept),
      ),
    );
    if (stops) throw const GuestServerBusy();

    final unread = {...read.busy, ...read.broken};
    void report(String what, Iterable<String> tables) {
      if (tables.isEmpty) return;
      onProblem?.call(
        '$what: ${[for (final t in tables) '$t (${unread[t]})'].join(', ')}',
      );
    }

    report('not read', unread.keys.where((t) => !kept.containsKey(t)));
    report('from an earlier save', unread.keys.where(kept.containsKey));
  });

  /// Joins what waits on this phone for [reader] into their account. What
  /// waits for someone else stays. Never throws: what could not be written is
  /// kept and tried again on the next call.
  Future<void> deliver(GuestReader reader) => _queued(() async {
    final time = Stopwatch()..start();
    void goOn() {
      if (!isCurrent(reader.id)) throw StateError('signed out meanwhile');
      if (time.elapsed > _limit) throw TimeoutException('the next start');
    }

    try {
      for (final snapshot in await store.all()) {
        if (snapshot.guestId == reader.id) {
          // The guest became this account: it was all there already.
          await store.remove(snapshot.guestId);
        } else if (_isFor(snapshot, reader)) {
          await _join(snapshot, reader, goOn);
        } else if (now().difference(snapshot.savedAt) > _forgottenAfter) {
          await store.remove(snapshot.guestId);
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

  Future<void> _join(
    GuestSnapshot snapshot,
    GuestReader reader,
    void Function() goOn,
  ) async {
    var waiting = snapshot;
    final faults = <String>[];
    var fresh = const <String>{};
    if (waiting.rows.tables.isNotEmpty) {
      goOn();
      final account = await rows.readAccount(reader.id, waiting);
      goOn();
      for (final entry in {...account.busy, ...account.broken}.entries) {
        faults.add('${entry.key} (${entry.value})');
      }
      final join = planGuestJoin(
        guest: waiting,
        account: account.rows,
        reader: reader,
      );
      fresh = join.plan.tables.keys.toSet();
      await store.write(waiting = waiting.planned(join));
    }

    final before = waiting.rest.length;
    try {
      final result = await rows.write(
        waiting.rest,
        fresh: fresh,
        goOn: goOn,
        save: (rest) => store.write(waiting = waiting.withRest(rest)),
      );
      waiting = waiting.withRest(result.left);
      faults.addAll(result.faults);
      if (result.refused) waiting = waiting.refusedAt(now());
    } finally {
      if (waiting.rest.length < before) onJoined?.call();
    }

    if (waiting.isDone || waiting.isOver(now())) {
      if (!waiting.isDone) {
        final left = waiting.rest.tables.entries;
        onProblem?.call(
          'given up: '
          '${[for (final e in left) '${e.key} ${e.value.length}'].join(', ')}',
        );
      }
      await store.remove(waiting.guestId);
      return;
    }
    if (faults.isNotEmpty) {
      if (waiting.toReport(now()) case final reported?) {
        waiting = reported;
        onProblem?.call('waiting for: ${faults.join(', ')}');
      }
    }
    await store.write(waiting);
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
  const GuestRowsSupabase(this._clientOf, {this.pause = Future.delayed});

  final SupabaseClient Function() _clientOf;
  final Future<void> Function(Duration) pause;
  SupabaseClient get _client => _clientOf();

  static const _page = 500;

  /// Saved games are whole games, and a page must fit in [_patience].
  static const _gamesPage = 50;
  static const _chunk = 10;

  /// How long one request may take.
  static const _patience = Duration(seconds: 20);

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
    final size = table == 'user_saved_analyses' ? _gamesPage : _page;
    for (var from = 0; ; from += size) {
      final query = _client.from(table).select(columns).eq(owner, userId);
      final page = await (where?.call(query) ?? query)
          .order(order)
          .range(from, from + size - 1)
          .timeout(_patience);
      rows.addAll(page);
      if (page.length < size) return rows;
    }
  }

  /// Whether the server answered with a fault, or not in time.
  static bool _isFault(Object error) =>
      error is PostgrestException || error is TimeoutException;

  static String _code(Object error) =>
      error is PostgrestException ? '${error.code}' : 'no answer';

  /// Whether a fault passes: the database is busy or starting, or the server
  /// in front of it is. Others, a missing table or right, stay until we act.
  static bool _isPassing(Object error) =>
      error is! PostgrestException ||
      RegExp(
        r'^(57...|53...|08...|40...|55P03|PGRST00[0-3]|429|5..)$',
      ).hasMatch(error.code ?? '');

  /// Reads each of [queries] by itself, a second time after a fault.
  Future<GuestReadResult> _read(
    Map<String, Future<List<GuestRow>> Function()> queries,
  ) async {
    final tables = <String, List<GuestRow>>{};
    final busy = <String, String>{};
    final broken = <String, String>{};
    await Future.wait([
      for (final MapEntry(key: table, value: query) in queries.entries)
        () async {
          for (var attempt = 1; ; attempt++) {
            try {
              tables[table] = await query();
              return;
            } catch (error) {
              if (!_isFault(error)) rethrow;
              final passing = _isPassing(error);
              if (attempt == 2) {
                (passing ? busy : broken)[table] = _code(error);
                return;
              }
              if (passing) await pause(const Duration(seconds: 2));
            }
          }
        }(),
    ]);
    return (rows: GuestRows(tables), busy: busy, broken: broken);
  }

  static String _ownerOf(String table) =>
      table == 'book_subscriptions' ? 'subscriber_id' : 'user_id';

  static String _orderOf(String table) =>
      table == 'user_notification_preferences' ? 'user_id' : 'id';

  @override
  Future<GuestReadResult> readGuest(String guestId) => _read({
    for (final table in kGuestTables.keys)
      table: () => _all(
        table,
        guestId,
        owner: _ownerOf(table),
        order: _orderOf(table),
        columns: table == 'user_saved_analyses'
            ? ['id', 'folder_id', ...kGuestGameColumns].join(',')
            : '*',
      ),
  });

  @override
  Future<GuestReadResult> readAccount(String accountId, GuestSnapshot guest) {
    final games = guest.rows.of('user_saved_analyses');
    final needed = {
      for (final entry in guest.rows.tables.entries)
        if (entry.value.isNotEmpty) entry.key,
    };
    if (needed.contains('user_folders')) needed.add('user_saved_analyses');
    if (needed.contains('user_saved_analyses')) needed.add('user_folders');
    return _read({
      for (final table in needed)
        table: table == 'user_saved_analyses'
            ? () => _sharedGames(accountId, games)
            : () => _all(
                table,
                accountId,
                owner: _ownerOf(table),
                order: _orderOf(table),
              ),
    });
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
            )
            .timeout(_patience);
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
    required Set<String> fresh,
    required void Function() goOn,
    required Future<void> Function(GuestJoinPlan left) save,
  }) async {
    var left = plan;
    var allRefused = true;
    final faults = <String>[];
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
      // together, and one by one once something in them does not go.
      var size = isFolders ? 1 : _chunk;
      var faultsInARow = 0;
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
        goOn();
        Object? error;
        try {
          await _upsert(
            table,
            batch,
            replace: fresh.contains(table) && kGuestChoices.contains(table),
          );
          faultsInARow = 0;
        } catch (e) {
          if (!_isFault(e)) rethrow;
          debugPrint('[Guest] $table not written: $e');
          error = e;
        }
        if (error != null && batch.length > 1) {
          size = 1;
          continue;
        }
        if (error != null && !_isRefusal(error)) {
          // Not now. One bad row must not hold up the next, but two in a row
          // are the table's, or the server's.
          if (faultsInARow == 0) faults.add('$table (${_code(error)})');
          keep(batch.single, refused: false);
          todo = todo.sublist(1);
          if (++faultsInARow == 2) {
            final untried = todo;
            todo = const [];
            if (isFolders) {
              for (final row in untried) {
                keep(row, refused: false);
              }
            } else {
              // First next time, or the same two would stop it again.
              kept.insertAll(0, untried);
            }
          }
        } else {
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
        }
        // What did not go is asked last next time, folders apart: they stay
        // behind their parents.
        left = left.withRows(
          table,
          isFolders ? [...kept, ...todo] : [...todo, ...kept],
        );
        await save(left);
      }
    }
    return (left: left, refused: allRefused && !left.isEmpty, faults: faults);
  }
}
