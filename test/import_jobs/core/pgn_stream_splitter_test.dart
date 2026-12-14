// SHARED CORE TEST, byte for byte in both apps (hub folder
// `contracts/import-progress-core/test/`). It imports the core through the
// repo's own `core.dart`, which exports the four core files.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'core.dart';

const _three = '''[Event "Rapid"]
[Site "https://lichess.org/AbCdEf12"]
[White "Carlsen"]
[Black "Nakamura"]
[Result "1-0"]

1. e4 e5 2. Nf3 {a [Event "inside a comment"] note} Nc6 1-0

[Event "Rapid"]
[White "Nakamura"]
[Black "Carlsen"]
[Result "0-1"]

1. d4 d5 ; a line comment [Event "no"]
2. c4 0-1

[Event "Blitz"]
[White "Ériksson"]
[Black "Łukasz"]
[Result "1/2-1/2"]

1. c4 c5 1/2-1/2
''';

List<String> _feed(List<int> bytes, int chunk) {
  final splitter = PgnStreamSplitter();
  final out = <String>[];
  for (var i = 0; i < bytes.length; i += chunk) {
    final end = i + chunk > bytes.length ? bytes.length : i + chunk;
    out.addAll(splitter.addBytes(bytes.sublist(i, end)).map((g) => g.text));
  }
  out.addAll(splitter.close().map((g) => g.text));
  return out;
}

void main() {
  test('the same games wherever the chunk boundaries fall', () {
    final bytes = utf8.encode(_three);
    final whole = _feed(bytes, bytes.length);
    expect(whole, hasLength(3));
    expect(whole[0], contains('inside a comment'));
    expect(whole[1], contains('a line comment'));
    expect(whole[2], contains('Ériksson'));
    for (var chunk = 1; chunk <= 64; chunk++) {
      expect(_feed(bytes, chunk), whole, reason: 'chunk $chunk');
    }
  });

  test('a multi-byte character split across chunks survives', () {
    final bytes = utf8.encode(_three);
    final at = utf8.encode(_three.substring(0, _three.indexOf('É'))).length;
    final splitter = PgnStreamSplitter();
    final games = [
      ...splitter.addBytes(bytes.sublist(0, at + 1)),
      ...splitter.addBytes(bytes.sublist(at + 1)),
      ...splitter.close(),
    ];
    expect(games.last.text, contains('Ériksson'));
  });

  test('CRLF, a BOM and % escape lines', () {
    final text = '﻿${_three.replaceAll('\n', '\r\n')}%escape line\r\n';
    final games = splitPgnText(text);
    expect(games, hasLength(3));
    expect(games.first.startsWith('[Event'), isTrue);
    expect(games.any((g) => g.contains('\r')), isFalse);
    expect(games.any((g) => g.contains('%escape')), isFalse);
  });

  test('games with no Event tag still split', () {
    const text = '''[Date "2024.01.01"]
[White "A"]
[Black "B"]

1. e4 e5 1-0

[Date "2024.01.02"]
[White "C"]
[Black "D"]

1. d4 d5 0-1
''';
    final games = splitPgnText(text);
    expect(games, hasLength(2));
    expect(games.last, startsWith('[Date "2024.01.02"]'));
  });

  test('a game with no movetext ends at the repeated tag after a blank', () {
    const text = '''[Event "A"]
[White "x"]

[Event "B"]
[White "y"]

1. e4 *
''';
    expect(splitPgnText(text), hasLength(2));
  });

  test('a trailing incomplete game waits for more bytes', () {
    final splitter = PgnStreamSplitter();
    final bytes = utf8.encode(_three);
    final cut = _three.lastIndexOf('1. c4');
    final first = splitter.addBytes(bytes.sublist(0, cut));
    expect(first, hasLength(2));
    final rest = [
      ...splitter.addBytes(bytes.sublist(cut)),
      ...splitter.close(),
    ];
    expect(rest, hasLength(1));
    expect(rest.single.text, endsWith('1/2-1/2'));
  });

  test('offsets: resuming at a game end gives exactly the rest', () {
    final bytes = utf8.encode(_three);
    final splitter = PgnStreamSplitter();
    final games = [...splitter.addBytes(bytes), ...splitter.close()];
    final resumeAt = games.first.endOffset;
    final tail = PgnStreamSplitter(startOffset: resumeAt);
    final rest = [...tail.addBytes(bytes.sublist(resumeAt)), ...tail.close()];
    expect(rest.map((g) => g.text), games.skip(1).map((g) => g.text));
    expect(rest.first.startOffset, greaterThanOrEqualTo(resumeAt));
    expect(games.last.endOffset, bytes.length);
  });

  test('skip by count reproduces the same tail', () {
    final bytes = utf8.encode(_three);
    final all = _feed(bytes, 7);
    final splitter = PgnStreamSplitter(skipGames: 2);
    final tail = [
      ...splitter.addBytes(bytes).map((g) => g.text),
      ...splitter.close().map((g) => g.text),
    ];
    expect(tail, all.skip(2));
    expect(splitter.gamesCut, 3);
  });

  test('batch policy: 1,000 games, 4 MB or 3 s', () {
    expect(importBatchIsFull(games: 999, bytes: 10, ageMs: 10), isFalse);
    expect(importBatchIsFull(games: 1000, bytes: 10, ageMs: 10), isTrue);
    expect(
      importBatchIsFull(games: 1, bytes: 4 * 1024 * 1024, ageMs: 10),
      isTrue,
    );
    expect(importBatchIsFull(games: 1, bytes: 10, ageMs: 3000), isTrue);
    expect(importBatchIsFull(games: 0, bytes: 0, ageMs: 9000), isFalse);
  });

  group('dedupe key (contract 4.4)', () {
    test('provider URLs are normalized, the path keeps its case', () {
      const a = '[Site "https://lichess.org/AbCdEf12/"]\n\n1. e4 *';
      const b = '[Site "https://LICHESS.org/AbCdEf12?ref=x#m3"]\n\n1. d4 *';
      expect(importGameKey(a), importGameKey(b));
      expect(importGameKey(a), 'url:lichess.org/AbCdEf12');
      const c = '[Site "https://lichess.org/abcdef12"]\n\n1. e4 *';
      expect(importGameKey(c), isNot(importGameKey(a)));
      const site =
          '[Site "Chess.com"]\n[Link "https://www.chess.com/game/live/123"]\n\n1. e4 *';
      expect(importGameKey(site), 'url:chess.com/game/live/123');
    });

    test('the fingerprint ignores comments, NAGs, variations, spacing', () {
      const plain = '[White "A"]\n[Black "B"]\n\n1. e4 e5 2. Nf3 1-0';
      const noisy =
          '[White "A"]\n[Black "B"]\n\n1. e4 {best} e5 \$1 (1... c5) 2.  Nf3! 1-0';
      expect(importGameKey(plain), importGameKey(noisy));
      expect(importGameKey(plain), startsWith('fp:'));
      const other = '[White "A"]\n[Black "B"]\n\n1. d4 1-0';
      expect(importGameKey(other), isNot(importGameKey(plain)));
    });
  });
}
