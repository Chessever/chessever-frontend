import 'dart:async';
import 'dart:convert';

import 'package:chessever2/providers/app_resume_signal_provider.dart';
import 'package:chessever2/repository/library/library_repository.dart';
import 'package:chessever2/repository/library/models/saved_analysis.dart';
import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/utils/unsaved_columns.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The columns of a saved game that its board writes.
Map<String, Object?> savedGameColumns(SavedAnalysis row) => {
  'chess_game': plainJson(row.chessGame.toJson()),
  'variation_comments': plainJson(row.variationComments),
  'move_nags': plainJson(row.moveNags),
  'analysis_state': plainJson(row.analysisState),
  'last_viewed_position': row.lastViewedPosition,
};

/// [value] as it comes back from the server or the disk, so the two compare.
Object? plainJson(Object? value) => jsonDecode(jsonEncode(value));

/// What the reader changed on their saved games and the server has not
/// confirmed: lines, comments and marks made on a plane, say.
///
/// They stay on the phone's disk until they are sent, and an opened game shows
/// them meanwhile. The board tries again while it is open; after that they go
/// when the app comes back to the front, and at the next start. The rules for
/// a game that was changed elsewhere too are [UnsavedColumns]'.
class SavedGameEdits {
  SavedGameEdits(this._database);

  final AppDatabase Function() _database;
  final _games = <String, UnsavedColumns>{};
  Future<void> _listed = Future<void>.value();

  UnsavedColumns _game(String id) => _games.putIfAbsent(
    id,
    () => UnsavedColumns('game:$id', _database, keepOnlyUnsaved: true),
  );

  /// [row] with what is still unsaved of it on this phone.
  Future<SavedAnalysis> over(SavedAnalysis row) async {
    final columns = savedGameColumns(row);
    final shown = await _game(row.id).over(row.userId, {
      ...columns,
      'updated_at': row.updatedAt.toIso8601String(),
    });
    if (columns.keys.every((key) => identical(shown[key], columns[key]))) {
      return row;
    }
    return row.copyWith(
      chessGame: ChessGame.fromJson(
        shown['chess_game'] as Map<String, dynamic>,
      ),
      variationComments: (shown['variation_comments'] as Map)
          .cast<String, String>(),
      moveNags: {
        for (final MapEntry(:key, :value) in (shown['move_nags'] as Map).entries)
          key as String: (value as List).cast<int>(),
      },
      analysisState: shown['analysis_state'] as Map<String, dynamic>,
      lastViewedPosition: shown['last_viewed_position'] as int,
    );
  }

  /// [rows] with what is still unsaved of them on this phone, [opened] being
  /// the one the reader opens. Never throws, and never holds up opening a game
  /// for long: a phone's disk can be busy.
  Future<List<SavedAnalysis>> overAll(
    List<SavedAnalysis> rows, {
    required int opened,
  }) async {
    if (rows.isEmpty) return rows;
    try {
      return await () async {
        final waiting = await _waiting(rows[opened].userId);
        return [
          for (final (i, row) in rows.indexed)
            i == opened || waiting.contains(row.id) ? await over(row) : row,
        ];
      }().timeout(const Duration(seconds: 2));
    } catch (error) {
      debugPrint('[SavedGameEdits] shown without unsaved edits: $error');
      return rows;
    }
  }

  /// Saves [columns] of game [id], with what is unsaved of it from before.
  /// Throws when they could not be sent; they are kept then.
  Future<void> save(
    LibraryRepository repository, {
    required String userId,
    required String id,
    Map<String, Object?> columns = const {},
  }) async {
    if (columns.isNotEmpty) await _list(userId, (ids) => ids.add(id));
    await _game(id).save(
      userId,
      columns,
      isCurrent: () => repository.supabase.auth.currentUser?.id == userId,
      read: () async {
        final row = await repository.getSavedAnalysis(id);
        return row == null
            ? null
            : {
                ...savedGameColumns(row),
                'updated_at': row.updatedAt.toIso8601String(),
              };
      },
      write: (columns) => repository.updateSavedAnalysisColumns(id, columns),
      onReplaced: () {},
    );
    await _list(userId, (ids) {
      // A later change may have failed to follow.
      if (_game(id).allSaved(userId)) ids.remove(id);
    });
  }

  /// Whether something of game [id] still waits to be sent. False after a
  /// save that failed for good: trying again would not help.
  bool waits(String userId, String id) => !_game(id).allSaved(userId);

  /// [row] was saved whole, so nothing older is left to send.
  Future<void> saved(SavedAnalysis row) =>
      _game(row.id).saved(row.userId, savedGameColumns(row));

  /// Sends what is still waiting for the signed-in account. Never throws.
  Future<void> sendWaiting(LibraryRepository repository) async {
    final userId = repository.supabase.auth.currentUser?.id;
    if (userId == null) return;
    for (final id in await _waiting(userId)) {
      try {
        await save(repository, userId: userId, id: id);
      } catch (error) {
        debugPrint('[SavedGameEdits] $id still waits: $error');
      }
    }
  }

  static String _listKey(String userId) => 'unsaved_games:$userId';

  Future<List<String>> _readList(String userId) async {
    final json = await _database().getString(_listKey(userId));
    return json == null ? [] : (jsonDecode(json) as List).cast<String>();
  }

  Future<List<String>> _waiting(String userId) async {
    try {
      return await _readList(userId);
    } catch (error) {
      debugPrint('[SavedGameEdits] list not read: $error');
      return [];
    }
  }

  /// One change of the list at a time: two boards can save at once.
  Future<void> _list(String userId, void Function(Set<String> ids) change) {
    return _listed = _listed.then((_) async {
      try {
        // Never over a list that could not be read: the others on it wait too.
        final before = await _readList(userId);
        final after = before.toSet();
        change(after);
        if (after.length == before.length) return;
        await _database().setString(
          _listKey(userId),
          jsonEncode(after.toList()),
        );
      } catch (error) {
        debugPrint('[SavedGameEdits] list not kept: $error');
      }
    });
  }
}

final savedGameEditsProvider = Provider<SavedGameEdits>((ref) {
  final edits = SavedGameEdits(() => AppDatabase.instance);
  // Back in the app is when what was done offline can usually be sent.
  ref.listen(
    appResumedSignalProvider,
    (_, _) => unawaited(edits.sendWaiting(ref.read(libraryRepositoryProvider))),
  );
  return edits;
});
