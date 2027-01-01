import 'package:chessever2/utils/string_utils.dart';

/// The published name of every tour this app has read, by tour id.
///
/// `Tour.fromJson` records each one, so a surface that only holds a game (its
/// `tourId` and a slug such as "3-0-thursday-december-24-2026") can print the
/// event's real name without a fetch.
abstract final class TourNames {
  static final Map<String, String> _names = {};

  static void record(String tourId, String name) {
    if (tourId.isEmpty || name.trim().isEmpty) return;
    _names[tourId] = name.trim();
  }

  /// The event's name without its sections ("3+0 Thursday | December 24, 2026"
  /// is "3+0 Thursday"), or null when this tour was never read.
  static String? eventOf(String tourId) {
    final event = _names[tourId]?.split(' | ').first.trim() ?? '';
    return event.isEmpty ? null : event;
  }

  /// The name to print for a game's event, section and all: the tour's own, as
  /// read by this app or carried by the game ([sectionName]), else what its
  /// [slug] spells. Null when the game names no event.
  static String? titleOf(String tourId, {String? sectionName, String? slug}) {
    final name = _names[tourId] ?? sectionName?.trim() ?? '';
    if (name.isNotEmpty) return name;
    final spelled = StringUtils.titleFromSlugOrName(
      timeControlFirst(slug?.trim() ?? ''),
    );
    return spelled.isEmpty ? null : spelled;
  }

  /// A broadcast slug that opens with two short numbers starts with its time
  /// control: "3-0-thursday" is "3+0-thursday". Only a leading pair of a
  /// spaceless slug; "12-13 March" is not one.
  static String timeControlFirst(String slug) => slug.contains(' ')
      ? slug
      : slug.replaceFirstMapped(
          RegExp(r'^(\d{1,2})-(\d{1,2})-'),
          (m) => '${m[1]}+${m[2]}-',
        );
}
