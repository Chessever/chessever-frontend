import 'package:chessever2/repository/supabase/round/round.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_category.dart';
import 'package:chessever2/utils/event_time_control.dart';
import 'package:chessever2/utils/fide_time_control_pool.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';

/// One round as the schedule lists it. A match's games ("Finals | Game 1",
/// "Finals | Game 2") read as one entry at the first game's start.
@immutable
class EventScheduleRound {
  const EventScheduleRound({required this.name, this.startsAt});

  final String name;

  /// Local time; null for a round the organizer has not timed yet.
  final DateTime? startsAt;

  @override
  bool operator ==(Object other) =>
      other is EventScheduleRound &&
      other.name == name &&
      other.startsAt == startsAt;

  @override
  int get hashCode => Object.hash(name, startsAt);
}

/// A day's rounds at one time control.
@immutable
class EventScheduleDay {
  const EventScheduleDay({
    required this.date,
    required this.kind,
    required this.rounds,
  });

  /// Local midnight.
  final DateTime date;
  final TimeControlBucket? kind;
  final List<EventScheduleRound> rounds;

  DateTime get startsAt =>
      rounds.firstWhere((round) => round.startsAt != null).startsAt!;

  /// "Rounds 1–5", "Round 1", "Rounds 14–19, finals", "Semifinals, finals".
  String get summary {
    final numbers = <int>[];
    final named = <String>[];
    for (final round in rounds) {
      final number = int.tryParse(
        _roundNumber.firstMatch(round.name)?.group(1) ?? '',
      );
      if (number != null) {
        if (!numbers.contains(number)) numbers.add(number);
      } else {
        named.add(round.name);
      }
    }
    if (numbers.isEmpty) {
      if (named.length < 2) return named.firstOrNull ?? '';
      final between = named.length == 2 ? ', ' : ' – ';
      return '${named.first}$between${_midSentence(named.last)}';
    }
    numbers.sort();
    final numbered = numbers.length == 1
        ? 'Round ${numbers.single}'
        : 'Rounds ${numbers.first}–${numbers.last}';
    return named.isEmpty ? numbered : '$numbered, ${_midSentence(named.last)}';
  }

  @override
  bool operator ==(Object other) =>
      other is EventScheduleDay &&
      other.date == date &&
      other.kind == kind &&
      listEquals(other.rounds, rounds);

  @override
  int get hashCode => Object.hash(date, kind, Object.hashAll(rounds));
}

/// The days one group of players plays, across the event's stages: "Women"
/// is Rapid, then Blitz, then the Blitz finals.
@immutable
class EventScheduleLane {
  const EventScheduleLane({
    required this.label,
    required this.tourIds,
    required this.days,
  });

  /// Null when the event has one schedule for everybody.
  final String? label;
  final Set<String> tourIds;
  final List<EventScheduleDay> days;
}

final RegExp _roundNumber = RegExp(
  r'^round\s+(\d+)(?:[._-]\d+)?$',
  caseSensitive: false,
);
final RegExp _labelParts = RegExp(r'\s*[|:]\s*|\s+[-–—]\s+');
final RegExp _leadingPunctuation = RegExp(r'^[\s,;.]+');
final RegExp _timeControlWord = RegExp(
  r'\b(classical|standard|rapid|blitz|bullet)\b',
  caseSensitive: false,
);

/// Parts of a category's title that say when or how it is played, not who
/// plays: they never split the schedule.
final RegExp _stagePart = RegExp(
  r'^(?:(?:group|swiss|knockout|final|qualifying)\s+)?stage(?:\s+\w+)?$'
  r'|^(?:boards?|matches)\s*[\d\s,+–-]*$'
  r'|^days?\s*[\d\s,+–-]*$'
  r'|^(?:knock-?outs?|play-?offs?|finals?|semi-?finals?|quarter-?finals?'
  r'|tie-?breaks?|swiss|main event|chess\s?960|freestyle|fischer random)$',
  caseSensitive: false,
);

String _midSentence(String name) =>
    name.length > 1 && name[1] == name[1].toLowerCase()
    ? name[0].toLowerCase() + name.substring(1)
    : name;

/// Who plays in a category, from its title: "Rapid | Open | Boards 1-30" is
/// Open, "Blitz Women" is Women, "Rapid" is everybody (empty).
String _whoPlays(String label) => [
  for (final part in label.split(_labelParts))
    if (part
            .replaceAll(_timeControlWord, '')
            .replaceAll(RegExp(r'\s+'), ' ')
            .replaceFirst(_leadingPunctuation, '')
            .trim()
        case final who when who.isNotEmpty && !_stagePart.hasMatch(who))
      who,
].join(' · ');

/// A category's time control, from its clock ("3 min + 2 sec / move"), else
/// its own name. The feed's FIDE category is not asked: it says "standard"
/// for the World Rapid Championship.
TimeControlBucket? _kindOf(Tour tour) {
  final clock = timeControlBucketFor(fidePoolFromTimeControlText(tour.info.tc));
  if (clock != null) return clock;
  // The last part that names one, and only one: "Rapid & Blitz" is neither.
  final named = [
    for (final part in tour.name.split('|'))
      {
        for (final word in _timeControlWord.allMatches(part))
          word.group(1)!.toLowerCase(),
      },
  ].where((words) => words.isNotEmpty).lastOrNull;
  return named?.length == 1 ? timeControlBucketFor(named!.single) : null;
}

bool _playsInADay(TimeControlBucket? kind) =>
    kind == TimeControlBucket.rapid || kind == TimeControlBucket.blitz;

/// "Finals" for "Finals | Game 1".
String _nameOf(Round round) => round.name.split('|').first.trim();

DateTime _dayOf(DateTime time) => DateTime(time.year, time.month, time.day);

List<EventScheduleDay> _daysOf(
  Iterable<Tour> tours,
  Map<String, List<Round>> roundsByTourId,
) {
  final days = <(DateTime, TimeControlBucket?), Map<String, DateTime?>>{};
  for (final tour in tours) {
    final kind = _kindOf(tour);
    final rounds = [
      for (final round in roundsByTourId[tour.id] ?? const <Round>[])
        if (_nameOf(round).isNotEmpty) round,
    ];
    final dates = {
      for (final round in rounds)
        if (round.startsAt case final startsAt?) _dayOf(startsAt.toLocal()),
    };
    for (final round in rounds) {
      final startsAt = round.startsAt?.toLocal();
      // An untimed round belongs to a day only when there is just one, and
      // only in fast chess: a classical event is not played in a day, its
      // other rounds have no time yet.
      final date = startsAt == null
          ? (dates.length == 1 && _playsInADay(kind) ? dates.single : null)
          : _dayOf(startsAt);
      if (date == null) continue;
      final name = _nameOf(round);
      final day = days.putIfAbsent((date, kind), () => {});
      final known = day[name];
      if (!day.containsKey(name) ||
          startsAt != null && (known == null || startsAt.isBefore(known))) {
        day[name] = startsAt;
      }
    }
  }
  return [
    for (final MapEntry(key: (date, kind), value: rounds) in days.entries)
      EventScheduleDay(
        date: date,
        kind: kind,
        rounds: [
          for (final MapEntry(:key, :value) in rounds.entries)
            EventScheduleRound(name: key, startsAt: value),
        ]..sort(_byStart),
      ),
  ]..sort((a, b) => a.startsAt.compareTo(b.startsAt));
}

int _byStart(EventScheduleRound a, EventScheduleRound b) {
  final byStart = switch ((a.startsAt, b.startsAt)) {
    (null, null) => 0,
    (null, _) => 1,
    (_, null) => -1,
    (final first?, final second?) => first.compareTo(second),
  };
  if (byStart != 0) return byStart;
  int number(EventScheduleRound round) =>
      int.tryParse(_roundNumber.firstMatch(round.name)?.group(1) ?? '') ?? 0;
  return number(a).compareTo(number(b));
}

/// The event's days for each group of players in [categories].
///
/// Sections of one group that play side by side (Boards 1-30, Boards 31+)
/// are one lane, and so are its stages. A category open to everybody (a
/// festival's blitz evening) is in every lane. Lanes that turn out to play
/// at the same times fold into one, so the page only offers a choice that
/// changes what it shows.
List<EventScheduleLane> buildEventSchedule({
  required List<TourModel> categories,
  required Map<String, List<Round>> roundsByTourId,
  String? groupName,
}) {
  final tours = [for (final model in categories) model.tour];
  if (tours.isEmpty) return const [];
  final titles = combinedGroupLabels([
    for (final tour in tours) tour.name,
  ], groupName: groupName);
  final names = <String, String>{};
  final members = <String, List<Tour>>{};
  final everybody = <Tour>[];
  for (final (index, tour) in tours.indexed) {
    final who = tours.length == 1 ? '' : _whoPlays(titles[index]);
    if (who.isEmpty) {
      everybody.add(tour);
      continue;
    }
    names.putIfAbsent(who.toLowerCase(), () => who);
    members.putIfAbsent(who.toLowerCase(), () => []).add(tour);
  }
  EventScheduleLane whole() => EventScheduleLane(
    label: null,
    tourIds: {for (final tour in tours) tour.id},
    days: _daysOf(tours, roundsByTourId),
  );
  if (members.length < 2) return [whole()];

  final lanes = [
    for (final MapEntry(:key, :value) in members.entries)
      EventScheduleLane(
        label: names[key],
        tourIds: {for (final tour in value) tour.id},
        days: _daysOf([...value, ...everybody], roundsByTourId),
      ),
  ].where((lane) => lane.days.isNotEmpty).toList();
  if (lanes.isEmpty ||
      lanes.every((lane) => listEquals(lane.days, lanes.first.days))) {
    return [whole()];
  }
  // The main group leads; the others keep the picker's order.
  bool isOpen(EventScheduleLane lane) => lane.label?.toLowerCase() == 'open';
  return [...lanes.where(isOpen), ...lanes.whereNot(isOpen)];
}
