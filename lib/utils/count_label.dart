/// "1 game", "12 games": a count and its word, which takes an s unless [many]
/// says otherwise. [format] writes the number ("1.2K games").
String countLabel(
  int count,
  String one, {
  String? many,
  String Function(int)? format,
}) =>
    '${format?.call(count) ?? count} ${count == 1 ? one : many ?? '${one}s'}';
