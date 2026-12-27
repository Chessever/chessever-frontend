/// The order of games that are filed together: a PGN file, a pasted
/// collection, a selection.
///
/// Every reader of the cloud Library, installed older versions included, lists
/// a database newest first by `created_at`. The server stamps that once per
/// request, so all games of a request tie and a file's later requests list
/// before its earlier ones. Each game therefore gets its own time: the file's
/// first game the newest, every next one a microsecond older, across requests.
class SavedGameFileOrder {
  SavedGameFileOrder(DateTime start) : _start = start.toUtc();

  final DateTime _start;
  int _next = 0;

  /// The save time of the file's next game.
  DateTime next() => _start.subtract(Duration(microseconds: _next++));
}

/// Where a new file starts, so that it lists above everything saved before it.
///
/// The device clock can be wrong. The session bounds it, because its token was
/// issued before now and has not expired, and [newestSaved] keeps the file
/// above games already there: a second holds a million games.
DateTime savedGameFileStart({
  required DateTime deviceNow,
  DateTime? sessionIssuedAt,
  DateTime? sessionExpiresAt,
  DateTime? newestSaved,
}) {
  var start = deviceNow.toUtc();
  if (sessionExpiresAt != null && start.isAfter(sessionExpiresAt)) {
    start = sessionExpiresAt.toUtc();
  }
  if (sessionIssuedAt != null && start.isBefore(sessionIssuedAt)) {
    start = sessionIssuedAt.toUtc();
  }
  final floor = newestSaved?.toUtc().add(const Duration(seconds: 1));
  return floor != null && start.isBefore(floor) ? floor : start;
}
