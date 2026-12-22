/// The columns of an account's settings row that the reader changed and the
/// server has not confirmed.
///
/// A settings save sends these alone, never the whole row: the rest of what a
/// phone shows may be defaults (its cache was lost and the row did not load)
/// or older than another device's choice, and must not overwrite the account.
/// A change that could not be saved stays here, and goes with the next one or
/// after the next load, whichever comes first.
class UnsavedColumns {
  final _values = <String, Object?>{};
  String? _owner;
  Future<void> _tail = Future<void>.value();

  /// So a request that never answers cannot hold up every later save.
  static const _timeout = Duration(seconds: 20);

  /// [row] as [owner] should see it: their unsaved changes over the server's.
  Map<String, dynamic> over(String owner, Map<String, dynamic> row) =>
      owner == _owner ? {...row, ..._values} : row;

  /// Whether [owner] has a change the server has not confirmed. Once a load
  /// has shown the server answers, it is worth sending again.
  bool isPending(String owner) => owner == _owner && _values.isNotEmpty;

  /// Records [changes] and sends everything unsaved through [write], after the
  /// saves already under way. Nothing is sent once [isCurrent] says [owner] is
  /// no longer the signed-in account. Fails as [write] does.
  Future<void> save(
    String owner,
    Map<String, Object?> changes, {
    required bool Function() isCurrent,
    required Future<void> Function(Map<String, Object?> columns) write,
  }) {
    if (owner != _owner) {
      _owner = owner;
      _values.clear();
    }
    _values.addAll(changes);
    final save = _tail.then((_) async {
      if (owner != _owner || _values.isEmpty || !isCurrent()) return;
      final sent = Map.of(_values);
      await write(sent).timeout(_timeout);
      if (owner != _owner) return;
      // A column changed again meanwhile is still unsaved.
      _values.removeWhere(
        (column, value) => sent.containsKey(column) && sent[column] == value,
      );
    });
    _tail = save.catchError((Object _) {});
    return save;
  }

  /// [column] was saved on its own, so an older unsaved value is obsolete.
  void forget(String column) => _values.remove(column);
}
