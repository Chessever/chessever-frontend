import 'dart:async';
import 'dart:io';

import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/services/prep_repository.dart';
import 'package:chessever2/services/game_tree/game_tree_builder.dart';
import 'package:chessever2/services/game_tree/game_tree_db.dart';
import 'package:chessever2/services/game_tree/game_tree_service.dart';
import 'package:chessever2/services/game_tree/game_tree_store.dart';

/// The opening indexes behind My Prep: one per profile (every account's
/// games together, the Combined database) and, when the reader builds one
/// from the Library, one per account.
///
/// Each reads the account PGN files in place. A sync appends to those
/// files, so bringing an index up to date reads only the new games.
abstract final class PrepIndex {
  static const Map<String, String> sourceLabels = {
    'chessever': 'ChessEver',
    'manual': 'PGN',
    'lichess': 'Lichess',
    'chesscom': 'Chess.com',
  };

  static final Map<String, Completer<void>> _deleting = {};

  /// The scope of one account's own tree.
  static String accountScope(PrepAccount account) =>
      GameTreeService.scopeFor('prep-account:${account.key}');

  static Future<List<GameTreeSourceFile>> _sources(
    PrepRepository repo,
    Iterable<PrepAccount> accounts,
  ) async => [
    for (final account in accounts)
      GameTreeSourceFile(
        path: (await repo.gamesFile(account)).path,
        kind: account.source.name,
      ),
  ];

  /// The profile's Combined index, brought up to date.
  static Future<GameTreeStore> ensureProfile(
    PrepRepository repo,
    PrepProfile profile, {
    void Function(double fraction)? onProgress,
  }) => _ensure(repo, profile, profile.id, profile.accounts, onProgress);

  /// One account's own index, brought up to date.
  static Future<GameTreeStore> ensureAccount(
    PrepRepository repo,
    PrepProfile profile,
    PrepAccount account, {
    void Function(double fraction)? onProgress,
  }) => _ensure(repo, profile, accountScope(account), [account], onProgress);

  static Future<GameTreeStore> _ensure(
    PrepRepository repo,
    PrepProfile profile,
    String scope,
    Iterable<PrepAccount> accounts,
    void Function(double fraction)? onProgress,
  ) async {
    final sources = await _sources(repo, accounts);
    // While deleting, a build must not pick up the old PGN and recreate
    // its index between removing the old index and removing the PGN.
    for (
      var deletion = _deleting[scope];
      deletion != null;
      deletion = _deleting[scope]
    ) {
      await deletion.future;
    }
    return GameTreeService.ensure(
      scopeId: scope,
      sources: sources,
      aliases: profile.aliases.toList(),
      fideId: profile.fideId,
      playerScope: true,
      onProgress: onProgress,
      sourceLabels: sourceLabels,
    );
  }

  static Future<void> deleteDownload(
    PrepRepository repo,
    String profileId,
    PrepAccount account,
  ) async {
    final scopes = [profileId, accountScope(account)];
    for (
      var deletion = _deleting[profileId];
      deletion != null;
      deletion = _deleting[profileId]
    ) {
      await deletion.future;
    }
    final done = Completer<void>();
    for (final scope in scopes) {
      _deleting[scope] = done;
    }
    try {
      for (final scope in scopes) {
        await GameTreeService.cancel(scope);
      }
      await forget(profileId, accounts: [account]);
      // GameTreeService.delete treats individual cache file failures as
      // best-effort. Keep the PGN when any target index could not be removed.
      for (final scope in scopes) {
        final path = await GameTreeService.databasePath(scope);
        for (final file in gameTreeDatabaseFiles(path)) {
          final type = await FileSystemEntity.type(
            file.path,
            followLinks: false,
          );
          if (type != FileSystemEntityType.notFound) {
            throw FileSystemException('Could not remove the index', file.path);
          }
        }
      }
      await repo.deleteGames(account);
    } finally {
      for (final scope in scopes) {
        _deleting.remove(scope);
      }
      done.complete();
    }
  }

  /// Deletes every index a profile (or one of its accounts) owns.
  static Future<void> forget(
    String profileId, {
    Iterable<PrepAccount> accounts = const [],
    bool profileToo = true,
  }) async {
    if (profileToo) await GameTreeService.delete(profileId);
    for (final account in accounts) {
      await GameTreeService.delete(accountScope(account));
    }
  }
}
