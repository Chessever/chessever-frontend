import 'package:intl/intl.dart';

class TimeUtils {
  static DateTime? toLocal(DateTime? dateTime) {
    return dateTime?.toLocal();
  }

  static String formatDateRange(DateTime? start, DateTime? end) {
    final localStart = toLocal(start);
    final localEnd = toLocal(end);

    if (localStart != null && localEnd != null) {
      if (localStart.year == localEnd.year &&
          localStart.month == localEnd.month &&
          localStart.day == localEnd.day) {
        return DateFormat('MMM d, yyyy').format(localStart);
      }
      if (localStart.month == localEnd.month &&
          localStart.year == localEnd.year) {
        return "${DateFormat('MMM d').format(localStart)} - ${DateFormat('d, yyyy').format(localEnd)}";
      } else if (localStart.year == localEnd.year) {
        return "${DateFormat('MMM d').format(localStart)} - ${DateFormat('d MMM, yyyy').format(localEnd)}";
      } else {
        return "${DateFormat('MMM d, yyyy').format(localStart)} - ${DateFormat('MMM d, yyyy').format(localEnd)}";
      }
    } else if (localStart != null) {
      return DateFormat('MMM d, yyyy').format(localStart);
    } else if (localEnd != null) {
      return DateFormat('MMM d, yyyy').format(localEnd);
    } else {
      return "";
    }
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

  /// Short round time for a one-line header: "12 Nov 17:00", in the phone's
  /// local timezone. The year is left out; the list is about this event.
  static String formatShortRoundDateTime(DateTime? date) {
    if (date == null) return '';
    return DateFormat('d MMM HH:mm').format(date.toLocal());
  }
}
