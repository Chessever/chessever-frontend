/// Broadcast / game time-control categories used by the home Filter popup.
///
/// The chips store `{standard, rapid, blitz}`. The database mixes `standard`
/// with `classical`, and Blitz events are sometimes tagged `bullet`. Matching
/// is by bucket so every surface (home list, search, smart-event fetch) agrees.
enum TimeControlBucket { classical, rapid, blitz }

/// Maps a stored or UI time-control token onto a filter chip.
TimeControlBucket? timeControlBucketFor(String? raw) {
  final value = raw?.trim().toLowerCase();
  if (value == null || value.isEmpty) return null;
  switch (value) {
    case 'standard':
    case 'classical':
      return TimeControlBucket.classical;
    case 'rapid':
      return TimeControlBucket.rapid;
    case 'blitz':
    case 'bullet':
      return TimeControlBucket.blitz;
    default:
      return null;
  }
}

/// How fast the games of a section are: what the section says of itself
/// ([section], `tours.info.fideTC`) before the one word its whole event has
/// ([event], `group_broadcasts.time_control`). The World Rapid & Blitz is
/// "rapid" as an event, its blitz too.
///
/// Lichess fills the section's word in with `standard`, so that is no
/// statement (`fide_time_control_pool.dart`). Queries ask the same of the
/// database: [wherePlayedAt], and `played_speed` in its functions.
String? playedSpeed({required String? section, required String? event}) =>
    switch (section?.trim().toLowerCase()) {
      final speed? when _statedSpeeds.contains(speed) => speed,
      _ => event,
    };

const _statedSpeeds = {'rapid', 'blitz'};

/// What a query on `games` selects for [wherePlayedAt], beside its columns.
const playedAtColumns =
    'of_section:tours!games_tour_id_fkey(id),'
    'of_event:tours!games_tour_id_fkey(id,'
    'group_broadcasts!tours_group_broadcast_id_fkey!inner(id))';

/// Keeps the games of [query] whose [playedSpeed] is [speed].
dynamic wherePlayedAt(dynamic query, String speed) {
  const own = 'info->>fideTC';
  const older = 'info->>fideTc';
  final stated = '(${_statedSpeeds.join(',')})';
  return query
      .or(
        '$own.eq.$speed,and($own.is.null,$older.eq.$speed)',
        referencedTable: 'of_section',
      )
      .or(
        '$own.not.in.$stated,'
        'and($own.is.null,or($older.is.null,$older.not.in.$stated))',
        referencedTable: 'of_event',
      )
      .eq('of_event.group_broadcasts.time_control', speed)
      .or(
        _statedSpeeds.contains(speed)
            ? 'of_section.not.is.null,of_event.not.is.null'
            : 'of_event.not.is.null',
      );
}

Set<TimeControlBucket> timeControlBucketsFor(Iterable<String> tokens) {
  return {
    for (final token in tokens)
      if (timeControlBucketFor(token) case final bucket?) bucket,
  };
}

/// Selecting every Time Control chip is the same as selecting none: do not
/// hide unknown or untagged events.
bool selectsEveryTimeControlBucket(Iterable<String> tokens) {
  return timeControlBucketsFor(tokens).containsAll(TimeControlBucket.values);
}

/// Whether [timeControl] satisfies the popup's Time Control chips.
///
/// Unknown / empty values pass when no chip is selected, or when every chip
/// is selected. A partial selection (e.g. Blitz only) still drops them.
bool broadcastMatchesTimeControlFilter(
  String? timeControl,
  Iterable<String> requestedFormats,
) {
  final buckets = timeControlBucketsFor(requestedFormats);
  if (buckets.isEmpty || buckets.containsAll(TimeControlBucket.values)) {
    return true;
  }
  final actual = timeControlBucketFor(timeControl);
  if (actual == null) return false;
  return buckets.contains(actual);
}

/// Both casings PostgREST equality needs for `group_broadcasts.time_control`.
///
/// Empty when [requestedFormats] selects every bucket (or none) — callers
/// should then skip event-level time-control scoping.
List<String> postgrestTimeControlValues(Iterable<String> requestedFormats) {
  if (selectsEveryTimeControlBucket(requestedFormats)) return const [];
  final values = <String>{};
  void addBothCases(String token) {
    values.add(token);
    if (token.isEmpty) return;
    values.add('${token[0].toUpperCase()}${token.substring(1)}');
  }

  for (final bucket in timeControlBucketsFor(requestedFormats)) {
    switch (bucket) {
      case TimeControlBucket.classical:
        addBothCases('standard');
        addBothCases('classical');
      case TimeControlBucket.rapid:
        addBothCases('rapid');
      case TimeControlBucket.blitz:
        addBothCases('blitz');
        addBothCases('bullet');
    }
  }
  return values.toList(growable: false);
}
