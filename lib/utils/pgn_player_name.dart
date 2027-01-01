/// The [side]'s ("White" or "Black") name in PGN [tags]. A PGN without names
/// has "?" there once it is read, not nothing: the side itself stands in.
String pgnPlayerName(Map<String, dynamic> tags, String side) {
  final name = tags[side]?.toString().trim() ?? '';
  return name.isEmpty || name == '?' ? side : name;
}
