/// "1 game", "12 games": a count and its word, for words that only take an s.
/// [format] writes the number ("1.2K games").
String countLabel(int count, String one, {String Function(int)? format}) =>
    '${format?.call(count) ?? count} ${count == 1 ? one : '${one}s'}';
