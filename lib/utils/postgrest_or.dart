/// The `or` filter for rows with [text] in any of [columns].
///
/// `.or()` takes PostgREST's grammar, not a plain value, where a comma or a
/// bracket ends a condition: "Tsolakidou, Stavroula" was refused by the
/// server. So the text is quoted, and what quoting and `ilike` read as their
/// own is escaped.
String orContains(Iterable<String> columns, String text) =>
    orLike(columns, '%${escapeLike(text.trim())}%');

/// [orContains] with [pattern] as `ilike` reads it ([escapeLike]).
String orLike(Iterable<String> columns, String pattern) {
  final quoted = pattern.replaceAll(r'\', r'\\').replaceAll('"', r'\"');
  return [for (final column in columns) '$column.ilike."$quoted"'].join(',');
}

/// [text] as `ilike` matches it letter for letter.
String escapeLike(String text) => text
    .replaceAll(r'\', r'\\')
    .replaceAll('%', r'\%')
    .replaceAll('_', r'\_');
