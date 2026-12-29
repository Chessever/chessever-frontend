import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show StringCharacters;

/// What a search box or a name takes at most. No player, event, opening or
/// position is longer.
///
/// Without it a pasted page of text was a search: the player lookup built an
/// address longer than any server reads, one filter per word, which froze the
/// app, and the event search asked the server once for every long word.
const int kShortTextMaxChars = 200;

/// For every text field that holds a search or a name.
final List<TextInputFormatter> shortTextOnly = [
  LengthLimitingTextInputFormatter(kShortTextMaxChars),
];

/// For a text field that holds one link.
final List<TextInputFormatter> oneLinkOnly = [
  LengthLimitingTextInputFormatter(2048),
];

/// [text] as a search: trimmed, and no longer than a search box takes.
String clipSearchText(String text) {
  final trimmed = text.trim();
  return trimmed.length <= kShortTextMaxChars
      ? trimmed
      : trimmed.characters.take(kShortTextMaxChars).toString();
}
