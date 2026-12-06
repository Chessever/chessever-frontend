import 'dart:convert';
import 'dart:io';

import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/services/prep_repository.dart';
import 'package:chessever2/services/game_tree/game_tree_builder.dart';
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

  /// The scope of one account's own tree.
  static String accountScope(String profileId, PrepAccount account) =>
      GameTreeService.scopeFor('prep-account:$profileId:${account.key}');

  static Future<void> _pending = Future<void>.value();

  static Future<File> _exclusionsFile(String profileId) async {
    final dir = await PrepRepository.prepDirectory();
    final key = GameTreeService.scopeFor('deleted:$profileId');
    return File('${dir.path}/$key.deleted.json');
  }

  static Future<Set<String>> exclusions(String profileId) async {
    final file = await _exclusionsFile(profileId);
    if (!await file.exists()) return {};
    return (jsonDecode(await file.readAsString()) as List)
        .cast<String>()
        .toSet();
  }

  /// Returns just this operation's additions, so Undo doesn't restore older deletions.
  static Future<Set<String>> changeExclusions(
    String profileId,
    Set<String> keys, {
    bool undo = false,
  }) {
    final update = _pending.then((_) async {
      final current = await exclusions(profileId);
      final changed = undo
          ? current.intersection(keys)
          : keys.difference(current);
      if (changed.isNotEmpty) {
        if (undo) {
          current.removeAll(changed);
        } else {
          current.addAll(changed);
        }
        final file = await _exclusionsFile(profileId);
        final temp = File('${file.path}.tmp');
        await temp.writeAsString(jsonEncode(current.toList()), flush: true);
        await temp.rename(file.path);
      }
      return changed;
    });
    _pending = update.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return update;
  }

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
  }) async => GameTreeService.ensure(
    scopeId: profile.id,
    sources: await _sources(repo, profile.accounts),
    excludedGames: await exclusions(profile.id),
    aliases: profile.aliases.toList(),
    fideId: profile.fideId,
    playerScope: true,
    onProgress: onProgress,
    sourceLabels: sourceLabels,
  );

  /// One account's own index, brought up to date.
  static Future<GameTreeStore> ensureAccount(
    PrepRepository repo,
    PrepProfile profile,
    PrepAccount account, {
    void Function(double fraction)? onProgress,
  }) async => GameTreeService.ensure(
    scopeId: accountScope(profile.id, account),
    excludedGames: await exclusions(profile.id),
    sources: await _sources(repo, [account]),
    aliases: profile.aliases.toList(),
    fideId: profile.fideId,
    playerScope: true,
    onProgress: onProgress,
    sourceLabels: sourceLabels,
  );

  /// Deletes every index a profile (or one of its accounts) owns.
  static Future<void> forget(
    String profileId, {
    Iterable<PrepAccount> accounts = const [],
    bool profileToo = true,
  }) async {
    if (profileToo) await GameTreeService.delete(profileId);
    for (final account in accounts) {
      await GameTreeService.delete(accountScope(profileId, account));
    }
  }
}
