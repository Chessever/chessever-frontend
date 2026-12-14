// The PGN stream splitter, the batch policy and the shared dedupe key of the
// hub's import-progress contract (sections 4.2 and 4.4).
//
// SHARED CORE, byte for byte in both apps. Edit it in the hub folder
// `contracts/import-progress-core/` first, then copy it verbatim to:
//   chessever-frontend:          lib/services/import_jobs/pgn_stream_splitter.dart
//   chessever_frontend_desktop:  lib/desktop/services/import_jobs/pgn_stream_splitter.dart
// and update `SHA256SUMS`. Pure Dart plus package:crypto.

import 'dart:convert';

import 'package:crypto/crypto.dart';

/// A batch closes at 1,000 games, 4 MB or 3 s, whichever comes first, on
/// every platform (contract 4.2).
const int kImportBatchMaxGames = 1000;
const int kImportBatchMaxBytes = 4 * 1024 * 1024;
const Duration kImportBatchMaxAge = Duration(seconds: 3);

/// Whether a batch holding [games] games of [bytes] bytes, opened [ageMs]
/// ago, is full.
bool importBatchIsFull({
  required int games,
  required int bytes,
  required int ageMs,
}) =>
    games >= kImportBatchMaxGames ||
    bytes >= kImportBatchMaxBytes ||
    (games > 0 && ageMs >= kImportBatchMaxAge.inMilliseconds);

/// One game cut from a stream, with where it sits in the bytes.
class PgnStreamGame {
  const PgnStreamGame({
    required this.text,
    required this.startOffset,
    required this.endOffset,
  });

  /// The game, trimmed, with `\n` line ends and no `%` escape lines.
  final String text;

  /// Byte offset of the game's first line in the whole stream.
  final int startOffset;

  /// Byte offset where the next game starts (or the end of the stream).
  /// A PGN file resumes here (contract 4.3, step 5).
  final int endOffset;
}

final RegExp _tagLine = RegExp(r'^\s*\[\s*([A-Za-z0-9_]+)\s+"');

/// Cuts a PGN byte stream into games, chunk by chunk (contract 4.2).
///
/// A game is a tag section and the movetext after it, so a new one starts
/// at the first tag line once movetext has begun. No tag is required: files
/// whose games open with `[Date` or `[White` and never name an `[Event` are
/// common. Brace comments may run over lines and `;` comments to the end of
/// one; neither starts a game. `%` lines are escapes and are left out. Two
/// more cuts at a tag line that follows a blank line: when the game already
/// has that tag (the game before had no movetext, not even a result), and
/// when a comment is still open (its `}` is missing).
///
/// The same games come out wherever the chunk boundaries fall, including
/// inside a multi-byte UTF-8 character: lines are cut at `\n` bytes and only
/// whole lines are decoded. `\r\n` and a leading BOM are handled.
///
/// [startOffset] is the byte offset of the first byte fed (a resumed PGN
/// file starts at its saved offset). The first [skipGames] games are cut
/// and counted but not returned: a resume against the same ETag skips what
/// it already read without parsing it (contract 4.3, step 3).
class PgnStreamSplitter {
  PgnStreamSplitter({int startOffset = 0, this.skipGames = 0})
    : _lineStart = startOffset,
      _atStreamStart = startOffset == 0;

  final int skipGames;

  /// Games cut so far, skipped ones included.
  int gamesCut = 0;

  final List<int> _partial = <int>[];
  int _lineStart;
  bool _atStreamStart;

  final StringBuffer _current = StringBuffer();
  final Set<String> _tags = <String>{};
  int? _gameStart;
  bool _moves = false;
  bool _inComment = false;
  bool _afterBlank = false;
  bool _closed = false;

  /// Byte offset of everything handled so far (whole lines only).
  int get bytesConsumed => _lineStart;

  /// Feeds the next chunk; returns the games it completed.
  List<PgnStreamGame> addBytes(List<int> bytes) {
    if (_closed) throw StateError('The splitter is closed.');
    final out = <PgnStreamGame>[];
    var from = 0;
    while (from < bytes.length) {
      final newline = bytes.indexOf(0x0A, from);
      if (newline < 0) {
        _partial.addAll(bytes.sublist(from));
        break;
      }
      final List<int> lineBytes;
      if (_partial.isEmpty) {
        lineBytes = bytes.sublist(from, newline);
      } else {
        _partial.addAll(bytes.sublist(from, newline));
        lineBytes = List<int>.of(_partial);
        _partial.clear();
      }
      _line(lineBytes, lineBytes.length + 1, out);
      from = newline + 1;
    }
    return out;
  }

  /// Ends the stream; returns the last games.
  List<PgnStreamGame> close() {
    if (_closed) return const [];
    final out = <PgnStreamGame>[];
    if (_partial.isNotEmpty) {
      final lineBytes = List<int>.of(_partial);
      _partial.clear();
      _line(lineBytes, lineBytes.length, out);
    }
    _cut(_lineStart, out);
    _closed = true;
    return out;
  }

  void _line(List<int> lineBytes, int byteLength, List<PgnStreamGame> out) {
    final start = _lineStart;
    _lineStart += byteLength;
    var line = utf8.decode(lineBytes, allowMalformed: true);
    if (line.endsWith('\r')) line = line.substring(0, line.length - 1);
    if (_atStreamStart) {
      _atStreamStart = false;
      if (line.startsWith('\uFEFF')) line = line.substring(1);
    }
    final blank = line.trim().isEmpty;
    final tag = _inComment && !_afterBlank
        ? null
        : _tagLine.firstMatch(line)?.group(1);
    if (tag != null) {
      _inComment = false;
      if (_moves || (_afterBlank && _tags.contains(tag))) _cut(start, out);
      _tags.add(tag);
      _append(line, start);
      _afterBlank = false;
      return;
    }
    _afterBlank = blank;
    if (!_inComment && line.startsWith('%')) return;
    for (var i = 0; i < line.length; i++) {
      final c = line.codeUnitAt(i);
      if (_inComment) {
        if (c == 0x7D) _inComment = false;
      } else if (c == 0x7B) {
        _inComment = true;
      } else if (c == 0x3B) {
        break;
      } else if (c != 0x20 && c != 0x09) {
        _moves = true;
      }
    }
    _append(line, start);
  }

  void _append(String line, int start) {
    if (_gameStart == null && line.trim().isNotEmpty) _gameStart = start;
    _current.writeln(line);
  }

  void _cut(int end, List<PgnStreamGame> out) {
    final text = _current.toString().trim();
    final start = _gameStart ?? end;
    _current.clear();
    _tags.clear();
    _moves = false;
    _gameStart = null;
    if (text.isEmpty) return;
    gamesCut++;
    if (gamesCut <= skipGames) return;
    out.add(PgnStreamGame(text: text, startOffset: start, endOffset: end));
  }
}

/// Every game of a whole text, by the same rule.
List<String> splitPgnText(String text) {
  final splitter = PgnStreamSplitter();
  return [
    for (final game in splitter.addBytes(utf8.encode(text))) game.text,
    for (final game in splitter.close()) game.text,
  ];
}

// ---- Dedupe key (contract 4.4) ---------------------------------------------

/// The key that decides whether two copies are one game: the provider URL
/// when the game names Lichess or Chess.com in `[Site]` or `[Link]`
/// (lowercase host, no `www.`, no trailing slash, no query or fragment; the
/// path keeps its case), else a fingerprint of the identifying tags and the
/// mainline moves (a copy of desktop's `localChessPgnFingerprint`).
String importGameKey(String game) {
  final normalized = game.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final headers = <String, String>{};
  var headerEnd = 0;
  for (final match in _headerRegex.allMatches(normalized)) {
    final key = match.group(1)?.trim();
    final value = match.group(2)?.trim();
    if (key == null || key.isEmpty || value == null) continue;
    final lower = key.toLowerCase();
    if (lower == 'site' || lower == 'link') {
      headers['raw:$lower'] = value;
    }
    headers[lower] = _normalizeHeaderValue(value);
    if (match.end > headerEnd) headerEnd = match.end;
  }
  for (final raw in [headers['raw:site'], headers['raw:link']]) {
    final url = _providerUrl(raw);
    if (url != null) return 'url:$url';
  }
  final identity = <String>[
    for (final key in const <String>[
      'event',
      'site',
      'date',
      'round',
      'white',
      'black',
      'result',
      'fen',
      'setup',
    ])
      '$key=${headers[key] ?? ''}',
  ];
  final moves = _mainlineTokens(normalized.substring(headerEnd)).join(' ');
  return 'fp:${sha1.convert(utf8.encode('${identity.join('|')}|moves=$moves'))}';
}

String? _providerUrl(String? raw) {
  if (raw == null) return null;
  final uri = Uri.tryParse(raw.trim());
  if (uri == null || !uri.hasAuthority) return null;
  var host = uri.host.toLowerCase();
  if (host.startsWith('www.')) host = host.substring(4);
  final provider =
      host == 'lichess.org' ||
      host.endsWith('.lichess.org') ||
      host == 'chess.com' ||
      host.endsWith('.chess.com');
  if (!provider) return null;
  var path = uri.path;
  while (path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  if (path.isEmpty) return null;
  return '$host$path';
}

final RegExp _headerRegex = RegExp(
  r'^\s*\[([A-Za-z0-9_]+)\s+"((?:\\.|[^"\\])*)"\]\s*$',
  multiLine: true,
);

String _normalizeHeaderValue(String value) {
  return value
      .replaceAll(r'\"', '"')
      .replaceAll(r'\\', r'\')
      .replaceAll(_whitespaceRun, ' ')
      .trim()
      .toLowerCase();
}

final RegExp _whitespaceRun = RegExp(r'\s+');
final RegExp _moveNumberPrefix = RegExp(r'^\d+\.(\.\.)?');
final RegExp _leadingDots = RegExp(r'^\.+');
final RegExp _nag = RegExp(r'\$[0-9]+');
final RegExp _trailingAnnotation = RegExp(r'[!?]+$');
final RegExp _trailingCheck = RegExp(r'[+#]+$');
final RegExp _digitsOnly = RegExp(r'^\d+$');

Iterable<String> _mainlineTokens(String movetext) sync* {
  var variationDepth = 0;
  var inBraceComment = false;
  var inLineComment = false;
  final token = StringBuffer();

  for (var i = 0; i <= movetext.length; i++) {
    final code = i < movetext.length ? movetext.codeUnitAt(i) : 0x20;

    if (inLineComment) {
      if (code == 0x0A) inLineComment = false;
      continue;
    }
    if (inBraceComment) {
      if (code == 0x7D) inBraceComment = false;
      continue;
    }

    if (code == 0x7B) {
      final cleaned = _cleanMoveToken(token.toString());
      token.clear();
      if (variationDepth == 0 && cleaned != null) yield cleaned;
      inBraceComment = true;
      continue;
    }
    if (code == 0x3B) {
      final cleaned = _cleanMoveToken(token.toString());
      token.clear();
      if (variationDepth == 0 && cleaned != null) yield cleaned;
      inLineComment = true;
      continue;
    }
    if (code == 0x28) {
      final cleaned = _cleanMoveToken(token.toString());
      token.clear();
      if (variationDepth == 0 && cleaned != null) yield cleaned;
      variationDepth++;
      continue;
    }
    if (code == 0x29) {
      if (variationDepth > 0) variationDepth--;
      token.clear();
      continue;
    }
    if (_isAsciiWhitespace(code)) {
      final cleaned = _cleanMoveToken(token.toString());
      token.clear();
      if (variationDepth == 0 && cleaned != null) yield cleaned;
      continue;
    }
    if (variationDepth > 0) continue;
    token.writeCharCode(code);
  }
}

String? _cleanMoveToken(String raw) {
  var token = raw.trim();
  if (token.isEmpty) return null;
  final first = token.codeUnitAt(0);
  final startsWithDigit = first >= 0x30 && first <= 0x39;
  if (startsWithDigit) token = token.replaceAll(_moveNumberPrefix, '');
  if (token.startsWith('.')) token = token.replaceAll(_leadingDots, '');
  if (token.contains(r'$')) token = token.replaceAll(_nag, '');
  if (token.endsWith('!') || token.endsWith('?')) {
    token = token.replaceAll(_trailingAnnotation, '');
  }
  if (token.endsWith('+') || token.endsWith('#')) {
    token = token.replaceAll(_trailingCheck, '');
  }
  token = token.trim();
  if (token.isEmpty) return null;
  if (_resultTokens.contains(token)) return null;
  if (_digitsOnly.hasMatch(token)) return null;
  return _normalizeMoveSpelling(token).toLowerCase();
}

bool _isAsciiWhitespace(int code) =>
    code == 0x20 || code == 0x09 || code == 0x0A || code == 0x0D;

const Set<String> _resultTokens = <String>{'1-0', '0-1', '1/2-1/2', '½-½', '*'};

String _normalizeMoveSpelling(String token) {
  final upper = token.toUpperCase();
  if (upper == '0-0') return 'O-O';
  if (upper == '0-0-0') return 'O-O-O';
  return token;
}
