import 'dart:async';
import 'dart:convert';

import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// The row is no longer this account's to write: deleted, say, or left behind
/// by a guest who signed in to an account.
class UnsavedRowGone implements Exception {
  const UnsavedRowGone();
}

/// The columns of an account's settings row that the reader changed and the
/// server has not confirmed.
///
/// A settings save sends these alone, never the whole row: the rest of what a
/// phone shows may be defaults (its cache was lost and the row did not load)
/// or older than another device's choice, and must not overwrite the account.
/// A change that could not be saved stays here, on the phone's disk too, and
/// goes with the next one or after the next load, whichever comes first.
///
/// Each account has its own record. Another account on this phone never reads
/// or sends it; it waits until its owner is signed in again.
///
/// A change that waited is dropped when the account shows that another device
/// chose something else later: the column is no longer what this phone last
/// saw there, and the row was written after the change was made. Without both
/// signs the change made here is kept, because it is the reader's own choice.
class UnsavedColumns {
  UnsavedColumns(this._name, this._database, {this.keepOnlyUnsaved = false});

  /// Tells apart the settings that share a row.
  final String _name;

  /// Leaves nothing on the disk once everything is saved. For rows an account
  /// has many of ([SavedGameEdits]); a settings row is one, and what this
  /// phone last saw on it is worth keeping.
  final bool keepOnlyUnsaved;
  final AppDatabase Function() _database;

  final _records = <String, _Record>{};
  Future<void> _tail = Future<void>.value();

  /// So a request that never answers cannot hold up every later save.
  static const _timeout = Duration(seconds: 20);

  /// [row], just read from the server, as [owner] should see it: their
  /// unsaved changes over it, but for those another device has replaced.
  Future<Map<String, dynamic>> over(
    String owner,
    Map<String, dynamic> row,
  ) async {
    final record = await _open(owner).ready;
    record.compare(row);
    record.replaced = false;
    // Not waited for: the caller is about to show what it has read.
    unawaited(_store(owner, record));
    return {...row, ...record.values};
  }

  /// Records [changes] and sends everything unsaved through [write], after the
  /// saves already under way. Nothing is sent once [isCurrent] says [owner] is
  /// no longer the signed-in account. Fails as [write] does.
  ///
  /// Changes that waited are first compared with the account's row from
  /// [read], which must fail at once offline: callers wait for a save.
  /// [onReplaced] is called when one was dropped, so that the account's choice
  /// is shown.
  Future<void> save(
    String owner,
    Map<String, Object?> changes, {
    required bool Function() isCurrent,
    required Future<Map<String, dynamic>?> Function() read,
    required Future<void> Function(Map<String, Object?> columns) write,
    required void Function() onReplaced,
  }) {
    final record = _open(owner);
    final at = DateTime.now().toUtc();
    for (final MapEntry(:key, :value) in changes.entries) {
      record.changes[key] = (value: value, at: at);
    }
    // On disk before the network, which may take its time to fail.
    final recorded = changes.isEmpty
        ? record.ready
        : record.ready.then((_) => _store(owner, record));
    final save = _tail.then((_) async {
      await recorded;
      if (record.changes.isEmpty) return;
      // Left for when the owner is back.
      bool signedOut() => !isCurrent() && (record.waited = true);
      if (signedOut()) return;
      if (record.waited) {
        final row = await read().timeout(_timeout);
        if (row != null && record.compare(row)) record.replaced = true;
        if (signedOut()) return;
      }
      final sent = record.values;
      if (sent.isNotEmpty) {
        record.sent.addAll(sent);
        await _store(owner, record);
        if (signedOut()) return;
        try {
          await write(sent).timeout(_timeout);
        } catch (e) {
          record.waited = true;
          // The database refused a value itself, or has no such row. Sending
          // it again would fail for ever, and every later change with it.
          if (e is UnsavedRowGone ||
              e is PostgrestException &&
                  RegExp(r'^2[23]\w{3}$').hasMatch(e.code ?? '')) {
            record.confirm(sent);
            await _store(owner, record);
          }
          rethrow;
        }
        record.sent.clear();
        record.seen.addAll(sent);
        record.confirm(sent);
      }
      await _store(owner, record);
      if (record.replaced && isCurrent()) {
        record.replaced = false;
        onReplaced();
      }
    });
    _tail = save.catchError((Object _) {});
    return save;
  }

  /// [columns] were saved on their own, so older unsaved values are obsolete.
  Future<void> saved(String owner, Map<String, Object?> columns) async {
    final record = await _open(owner).ready;
    columns.keys.forEach(record.changes.remove);
    record.seen.addAll(columns);
    await _store(owner, record);
  }

  /// Whether nothing of [owner]'s waits, as far as this run of the app knows.
  bool allSaved(String owner) => _records[owner]?.changes.isEmpty ?? true;

  String _key(String owner) => 'unsaved_settings:$_name:$owner';

  _Record _open(String owner) => _records.putIfAbsent(owner, () {
    final record = _Record();
    record.ready = _restore(owner, record).then((_) => record);
    return record;
  });

  Future<void> _restore(String owner, _Record record) async {
    try {
      final json = await _database().getString(_key(owner));
      if (record.restored) return;
      record.restored = true;
      if (json != null) record.restore(jsonDecode(json) as Map<String, dynamic>);
    } catch (e) {
      debugPrint('[UnsavedColumns] $_name: not restored: $e');
    }
  }

  Future<void> _store(String owner, _Record record) async {
    // Never over a record that could not be read.
    if (!record.restored) await _restore(owner, record);
    if (!record.restored) return;
    try {
      if (keepOnlyUnsaved && record.changes.isEmpty) {
        await _database().remove(_key(owner));
        return;
      }
      await _database().setString(_key(owner), jsonEncode(record.toJson()));
    } catch (e) {
      debugPrint('[UnsavedColumns] $_name: not stored: $e');
    }
  }
}

/// Columns can hold JSON, whose maps and lists are never `==`.
bool _same(Object? a, Object? b) => const DeepCollectionEquality().equals(a, b);

/// What one account has not saved yet.
class _Record {
  /// Done once what an earlier run of the app left is back.
  late final Future<_Record> ready;
  bool restored = false;

  final changes = <String, ({Object? value, DateTime at})>{};

  /// The account's row as this phone last saw it.
  var seen = <String, Object?>{};

  /// What this phone sent without an answer yet. Finding it on the account is
  /// no sign of another device.
  final sent = <String, Object?>{};

  /// Whether a change has waited since the account was last looked at.
  bool waited = false;

  /// Whether another device's choice took the place of one still shown.
  bool replaced = false;

  Map<String, Object?> get values => {
    for (final e in changes.entries) e.key: e.value.value,
  };

  /// The server has [saved]. A column changed again meanwhile is still unsaved.
  void confirm(Map<String, Object?> saved) => changes.removeWhere(
    (column, change) =>
        saved.containsKey(column) && _same(saved[column], change.value),
  );

  /// Drops the changes another device replaced on [row], and remembers [row].
  /// Returns whether there were any.
  bool compare(Map<String, dynamic> row) {
    final before = changes.length;
    final written = DateTime.tryParse('${row['updated_at']}');
    changes.removeWhere((column, change) {
      final theirs = row[column];
      return row.containsKey(column) &&
          seen.containsKey(column) &&
          !_same(theirs, seen[column]) &&
          !_same(theirs, change.value) &&
          !(sent.containsKey(column) && _same(theirs, sent[column])) &&
          written != null &&
          written.isAfter(change.at);
    });
    seen = Map.of(row);
    waited = false;
    return changes.length != before;
  }

  Map<String, Object?> toJson() => {
    'seen': seen,
    'sent': sent,
    'changes': {
      for (final MapEntry(key: column, value: change) in changes.entries)
        column: {
          'value': change.value,
          'at': change.at.millisecondsSinceEpoch,
        },
    },
  };

  void restore(Map<String, dynamic> json) {
    seen = {...json['seen'] as Map<String, dynamic>, ...seen};
    (json['sent'] as Map<String, dynamic>).forEach((column, value) {
      sent.putIfAbsent(column, () => value);
    });
    for (final MapEntry(key: column, value: change)
        in (json['changes'] as Map<String, dynamic>).entries) {
      waited = true;
      // A change made while this was read is the newer one.
      changes.putIfAbsent(
        column,
        () => (
          value: change['value'] as Object?,
          at: DateTime.fromMillisecondsSinceEpoch(
            change['at'] as int,
            isUtc: true,
          ),
        ),
      );
    }
  }
}
