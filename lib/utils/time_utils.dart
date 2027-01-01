import 'package:intl/intl.dart';

class TimeUtils {
  static DateTime? toLocal(DateTime? dateTime) {
    return dateTime?.toLocal();
  }

  /// An event's days, always with the year: "Nov 24 - Dec 10, 2026". This is
  /// what gets saved on pins and favorites, so it must still read right next
  /// year; a screen shows [shortDateRange] or [shortDates].
  ///
  /// The days are the event's own, as on its page and on chessever.com, not
  /// the phone's: a morning start in India is the evening before in Chicago,
  /// and Home gave the event a day more than Events did. Times of rounds are
  /// the phone's ([formatRoundDateTime]).
  static String formatDateRange(DateTime? start, DateTime? end) {
    if (start != null && end != null) {
      if (start.year == end.year &&
          start.month == end.month &&
          start.day == end.day) {
        return DateFormat('MMM d, yyyy').format(start);
      }
      if (start.month == end.month && start.year == end.year) {
        return "${DateFormat('MMM d').format(start)} - ${DateFormat('d, yyyy').format(end)}";
      } else if (start.year == end.year) {
        return "${DateFormat('MMM d').format(start)} - ${DateFormat('MMM d, yyyy').format(end)}";
      } else {
        return "${DateFormat('MMM d, yyyy').format(start)} - ${DateFormat('MMM d, yyyy').format(end)}";
      }
    } else if (start != null) {
      return DateFormat('MMM d, yyyy').format(start);
    } else if (end != null) {
      return DateFormat('MMM d, yyyy').format(end);
    } else {
      return "";
    }
  }

  /// [formatDateRange] as a card shows it: this year goes without saying.
  static String shortDateRange(
    DateTime? start,
    DateTime? end, {
    DateTime? now,
  }) => shortDates(formatDateRange(start, end), now: now);

  static final _dayFirstEnd = RegExp(
    r'^([A-Za-z]{3} \d{1,2}) - (\d{1,2}) ([A-Za-z]{3}), (\d{4})$',
  );
  static final _acrossYears = RegExp(
    r'^([A-Za-z]{3}) (\d{1,2}), (\d{4}) - ([A-Za-z]{3}) (\d{1,2}), (\d{4})$',
  );
  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  /// [dates], as [formatDateRange] wrote them, for a card: without the year
  /// when it is this one, and "Dec 28 - Jan 5" over a New Year. Rows saved
  /// before 40.10.2 end day first ("Nov 24 - 10 Dec, 2026") and read the same.
  static String shortDates(String dates, {DateTime? now}) {
    final thisYear = (now ?? DateTime.now()).year;
    final text = dates.trim().replaceFirstMapped(
      _dayFirstEnd,
      (m) => '${m[1]} - ${m[3]} ${m[2]}, ${m[4]}',
    );
    final across = _acrossYears.firstMatch(text);
    if (across != null) {
      final from = int.parse(across[3]!);
      final to = int.parse(across[6]!);
      final underAYear =
          to == from + 1 &&
          _months.indexOf(across[4]!) < _months.indexOf(across[1]!);
      if (!underAYear) return text;
      final days = '${across[1]} ${across[2]} - ${across[4]} ${across[5]}';
      return from == thisYear || to == thisYear ? days : '$days, $to';
    }
    final year = ', $thisYear';
    return text.endsWith(year)
        ? text.substring(0, text.length - year.length)
        : text;
  }

  static String timeUntilStart(DateTime? startDateTime) {
    final localStart = toLocal(startDateTime);
    if (localStart == null) return "";

    final now = DateTime.now();
    if (localStart.isBefore(now)) return "Started";

    final diff = localStart.difference(now);
    final days = diff.inDays;

    if (days < 30) {
      if (days == 0) {
        final hours = diff.inHours;
        if (hours == 0) {
          final minutes = diff.inMinutes;
          return "In $minutes minute${minutes == 1 ? '' : 's'}";
        }
        return "In $hours hour${hours == 1 ? '' : 's'}";
      } else if (days == 1) {
        return "In 1 day";
      } else {
        return "In $days days";
      }
    } else if (days < 365) {
      final months = (days / 30).round();
      return "In $months month${months == 1 ? '' : 's'}";
    } else {
      final years = (days / 365).round();
      return "In $years year${years == 1 ? '' : 's'}";
    }
  }

  static String formatSingleDate(DateTime? date) {
    final localDate = toLocal(date);
    if (localDate == null) return 'TBD';
    return DateFormat('d MMMM, h:mm a').format(localDate);
  }

  /// Format for round dropdown: "29 Dec 2025 17:00"
  /// Displays in phone's local timezone
  static String formatRoundDateTime(DateTime? date) {
    if (date == null) return '';
    final localDate = date.toLocal();
    return DateFormat('d MMM yyyy HH:mm').format(localDate);
  }

  /// A round's start beside its name: "Dec 4, 16:00", in the phone's local
  /// timezone, with the year only when it is not this one.
  static String roundStart(DateTime? date, {DateTime? now}) {
    if (date == null) return '';
    final local = date.toLocal();
    final sameYear = local.year == (now ?? DateTime.now()).year;
    return DateFormat(
      sameYear ? 'MMM d, HH:mm' : 'MMM d, y, HH:mm',
    ).format(local);
  }

  /// A day over its games: "Today", "Yesterday", "Thursday, Dec 4", with the
  /// year only when it is not this one. [day] is a calendar day as the list
  /// grouped it, so nothing is converted.
  static String gameDay(DateTime? day, {DateTime? now}) {
    if (day == null || day.year < 1) return 'Unknown date';
    final today = now ?? DateTime.now();
    bool isDay(DateTime other) =>
        day.year == other.year &&
        day.month == other.month &&
        day.day == other.day;
    if (isDay(today)) return 'Today';
    if (isDay(DateTime(today.year, today.month, today.day - 1))) {
      return 'Yesterday';
    }
    return DateFormat(
      day.year == today.year ? 'EEEE, MMM d' : 'EEEE, MMM d, y',
    ).format(day);
  }

  /// [gameDay] of a list's `yyyy-MM-dd` key; `0000-00-00` is an unknown day.
  static String gameDayOfKey(String key, {DateTime? now}) =>
      gameDay(DateTime.tryParse(key), now: now);
}
