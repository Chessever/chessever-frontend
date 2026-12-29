import 'package:supabase_flutter/supabase_flutter.dart';

/// Saves [patch] into the `metadata` of the reader's favorites row whose
/// [column] is [value]. The rest comes from the account, not from this
/// phone's list: that may be older than what another device chose there. A
/// row that is gone stays gone.
Future<void> patchFavoriteMetadata(
  SupabaseClient client, {
  required String table,
  required String userId,
  required String column,
  required String value,
  required Map<String, dynamic> patch,
}) async {
  // So a request that never answers cannot hold up every later save.
  const patience = Duration(seconds: 20);
  final row = await client
      .from(table)
      .select('metadata')
      .eq('user_id', userId)
      .eq(column, value)
      .maybeSingle()
      .timeout(patience);
  if (row == null) return;
  await client
      .from(table)
      .update({
        'metadata': {...?row['metadata'] as Map<String, dynamic>?, ...patch},
      })
      .eq('user_id', userId)
      .eq(column, value)
      .timeout(patience);
}

/// Changes to the `metadata` of the favorites rows of one list: shown at once,
/// sent one after another, so quick taps land in order.
class FavoriteMetadataWrites {
  Future<void> _tail = Future.value();
  final _rows = <String, _RowWrites>{};
  int _changes = 0;

  /// Asked before a list is read again, answers after it: whether that list
  /// can be shown, with no change made or saved in the meantime.
  bool Function() untouched() {
    final idle = _rows.isEmpty;
    final changes = _changes;
    return () => idle && changes == _changes;
  }

  /// Shows [patch] on [row], whose metadata is [current], and saves it with
  /// [send]. After the row's last change what the account has is shown again:
  /// a failed change goes back, and a list that loaded meanwhile may be older.
  Future<void> write(
    String row, {
    required Map<String, dynamic> current,
    required Map<String, dynamic> patch,
    required void Function(Map<String, dynamic> changes) show,
    required Future<void> Function() send,
  }) {
    final writes = _rows[row] ??= _RowWrites();
    writes.waiting++;
    _changes++;
    for (final key in patch.keys) {
      writes.saved.putIfAbsent(key, () => current[key]);
    }
    show(patch);
    final write = _tail.then((_) async {
      try {
        await send();
        writes.saved.addAll(patch);
      } finally {
        if (--writes.waiting == 0) {
          _rows.remove(row);
          show(writes.saved);
        }
      }
    });
    _tail = write.catchError((Object _) {});
    return write;
  }
}

class _RowWrites {
  int waiting = 0;

  /// What the account has under each changed key.
  final saved = <String, dynamic>{};
}
