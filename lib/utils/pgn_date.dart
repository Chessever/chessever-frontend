/// A game's date as PGN writes it: "2027.01.31".
String pgnDate(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}.'
    '${day.month.toString().padLeft(2, '0')}.'
    '${day.day.toString().padLeft(2, '0')}';

final RegExp _pgnDate = RegExp(
  r'^(\d{4}|\?+)(?:[.\-/](\d{1,2}|\?+)(?:[.\-/](\d{1,2}|\?+))?)?',
);

/// Year, month and day of a PGN date, each empty when it is not known.
///
/// Also reads "2027-01-31" and "2027-01-31.??.??": games from the explorer,
/// the board editor and an empty board carried the first, and the save sheet
/// stored the second for them.
({String year, String month, String day}) pgnDateParts(String? date) {
  final found = _pgnDate.firstMatch(date?.trim() ?? '');
  String part(int group) {
    final text = found?.group(group) ?? '';
    return text.contains('?') ? '' : text;
  }

  return (year: part(1), month: part(2), day: part(3));
}

/// The day a PGN date names, or null when it is not a whole, real day.
DateTime? parsePgnDate(String? date) {
  final parts = pgnDateParts(date);
  final year = int.tryParse(parts.year);
  final month = int.tryParse(parts.month);
  final day = int.tryParse(parts.day);
  if (year == null || month == null || day == null || year == 0) return null;
  final parsed = DateTime(year, month, day);
  return parsed.month == month && parsed.day == day ? parsed : null;
}
