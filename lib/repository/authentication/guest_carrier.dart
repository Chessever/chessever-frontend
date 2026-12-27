import 'dart:async';
import 'dart:convert';
import 'dart:io';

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
  ),
);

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
  /// All of a guest's rows. Throws when they cannot be read.
  Future<GuestRows> readGuest(String guestId);

  /// What planning needs of the account: whole lists of the small tables, and
  /// of the games only those the guest has too.
  Future<GuestRows> readAccount(String accountId, GuestSnapshot guest);

  /// Writes what the server takes. A refused row does not keep the others away.
  Future<GuestWriteResult> write(GuestJoinPlan plan);
}

class GuestCarrier {
  GuestCarrier({
    required this.store,
    required this.rows,
    required this.owners,
    this.onJoined,
  });

  final GuestSnapshots store;
  final GuestRowsRemote rows;
  final GuestOwners owners;
  final VoidCallback? onJoined;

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
    GoTrueClient auth,
    User guest,
    OAuthProvider provider, {
    required String idToken,
    String? nonce,
    String? fullName,
    VoidCallback? onSignedUp,
  }) async {
    final signIn = GuestSignIn.fromIdToken(provider.name, idToken);
    await owners.note(guest.id, signIn);
    if (auth.currentSession?.isExpired ?? false) await auth.refreshSession();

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
      await owners.note(guest.id, signIn.settled(guest.id));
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
    final response = await auth.signInWithIdToken(
      provider: provider,
      idToken: idToken,
      nonce: nonce,
    );
    if (response.user case final user?) {
      await owners.note(guest.id, signIn.settled(user.id));
    }
    return response;
  }

  /// Saves everything [guestId] has on this phone, for the person [signIn] is
  /// for. Runs before the switch and throws when anything cannot be read: the
  /// sign-in then stops, and the guest still has all of it.
  Future<void> capture(String guestId, GuestSignIn signIn) => _queued(
    () async => store.write(
      GuestSnapshot(
        guestId: guestId,
        signIn: signIn,
        rows: await rows.readGuest(guestId),
      ),
    ),
  );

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
    var changed = false;
    try {
      for (var attempt = 1; attempt <= 3; attempt++) {
        final plan =
            waiting.rest ??
            planGuestJoin(
              guest: waiting,
              account: await rows.readAccount(reader.id, waiting),
              reader: reader,
            );
        final result = plan.isEmpty
            ? GuestWriteResult(left: plan)
            : await rows.write(plan);
        int size(GuestJoinPlan plan) =>
            plan.tables.values.fold(0, (sum, rows) => sum + rows.length);
        changed |= size(result.left) < size(plan);
        final next = waiting.after(plan, result);
        if (next == null) {
          await store.remove(waiting.guestId);
          return;
        }
        // Kept at once, so that a stop here repeats nothing already done.
        await store.write(waiting = next);
        if (!result.replan) return;
      }
    } finally {
      if (changed) onJoined?.call();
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
  Future<GuestRows> readGuest(String guestId) async {
    final games = ['id', 'folder_id', ...kGuestGameColumns].join(',');
    return _read(
      guestId,
      games: _all('user_saved_analyses', guestId, columns: games),
    );
  }

  @override
  Future<GuestRows> readAccount(String accountId, GuestSnapshot guest) =>
      _read(accountId, games: _sharedGames(accountId, guest.rows.games));

  Future<GuestRows> _read(
    String userId, {
    required Future<List<GuestRow>> games,
  }) async {
    final results = await Future.wait<Object?>([
      _all('user_favorite_players', userId),
      _all('user_favorite_events', userId),
      _all('user_folders', userId),
      games,
      _all('user_space_shortcuts', userId),
      _all('user_muted_events', userId),
      _all('book_subscriptions', userId, owner: 'subscriber_id'),
      _one('user_engine_settings', userId),
      _one('user_notification_preferences', userId),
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
  Future<void> _upsert(String table, List<GuestRow> rows) async {
    var batch = rows;
    while (true) {
      try {
        return await _client
            .from(table)
            .upsert(
              batch,
              onConflict: kGuestTables[table],
              ignoreDuplicates: !kGuestChoices.contains(table),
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

  /// Whether asking again gives the same answer: bad data, a broken rule, no
  /// right to it. Anything else can pass.
  static bool _isRefusal(Object error) =>
      error is PostgrestException &&
      RegExp(r'^(22|23|42)...$').hasMatch(error.code ?? '');

  Future<Object?> _errorOf(String table, List<GuestRow> rows) async {
    try {
      if (rows.isNotEmpty) await _upsert(table, rows);
      return null;
    } catch (error) {
      debugPrint('[Guest] $table not written: $error');
      return error;
    }
  }

  @override
  Future<GuestWriteResult> write(GuestJoinPlan plan) async {
    final left = {...plan.tables};
    for (final MapEntry(key: table, value: rows) in plan.tables.entries) {
      final isFolders = table == 'user_folders';
      final refused = <GuestRow>[];
      // A folder without its parent and a game without its folder would only
      // be refused too.
      final missing = <Object?>{
        if (table == 'user_saved_analyses')
          for (final folder in left['user_folders'] ?? const <GuestRow>[])
            folder['id'],
      };
      final needs = isFolders ? 'parent_id' : 'folder_id';

      // Folders one by one, for each waits for its parent.
      final chunk = isFolders ? 1 : _chunk;
      for (var i = 0; i < rows.length; i += chunk) {
        final open = <GuestRow>[];
        for (final row in rows.skip(i).take(chunk)) {
          (missing.contains(row[needs]) ? refused : open).add(row);
        }
        final error = await _errorOf(table, open);
        if (error == null) continue;
        // One bad row refuses all it came with: find it.
        for (final row in open) {
          final why = open.length == 1 ? error : await _errorOf(table, [row]);
          if (why == null) continue;
          final replan =
              isFolders && why is PostgrestException && why.code == '23505';
          if (replan || !_isRefusal(why)) {
            left[table] = [...refused, ...rows.skip(i)];
            return GuestWriteResult(
              left: GuestJoinPlan(left),
              stopped: replan ? null : why,
              replan: replan,
            );
          }
          // A book its owner no longer shares is nobody's to follow.
          if (table != 'book_subscriptions') refused.add(row);
          if (isFolders) missing.add(row['id']);
        }
      }
      left[table] = refused;
    }
    return GuestWriteResult(left: GuestJoinPlan(left));
  }
}
