// SHARED CORE TEST, byte for byte in both apps (hub folder
// `contracts/import-progress-core/test/`). It imports the core through the
// repo's own `core.dart`, which exports the four core files.
//
// The resume rules (contract 4.3) on an in-memory file: batches are cut by
// the splitter, deduped by `importGameKey`, appended, and only then is the
// cursor written.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'core.dart';

String _game(int i) =>
    '[Site "https://lichess.org/g${i.toString().padLeft(6, '0')}"]\n'
    '[White "W$i"]\n[Black "B$i"]\n[Result "1-0"]\n\n1. e4 e5 1-0\n';

List<int> _body(int count, {int from = 0}) => utf8.encode(
  [for (var i = from; i < from + count; i++) _game(i)].join('\n'),
);

/// A writer like both apps': loads the keys of the file once, appends the
/// new games of each batch, then writes the cursor.
class _MemoryWriter {
  final List<String> file = [];
  final Set<String> _keys = {};
  ImportCursor cursor = const ImportCursor();

  void loadKeys() {
    _keys
      ..clear()
      ..addAll(file.map(importGameKey));
  }

  /// [crashBeforeCursor]: the append lands, the cursor write does not.
  void commit(
    List<PgnStreamGame> batch,
    int consumed, {
    bool crashBeforeCursor = false,
  }) {
    for (final game in batch) {
      if (_keys.add(importGameKey(game.text))) file.add(game.text);
    }
    if (crashBeforeCursor) return;
    cursor = cursor.merged({
      'gamesConsumed': consumed,
      'committed': file.length,
    });
  }
}

/// Reads [body] into [writer] in batches of [batch] games, stopping after
/// [stopAfterBatches] (a cut connection) when given.
void _run(
  _MemoryWriter writer,
  List<int> body, {
  required int batch,
  int skip = 0,
  int? stopAfterBatches,
  bool crashOnLast = false,
  int chunk = 97,
}) {
  writer.loadKeys();
  final splitter = PgnStreamSplitter(skipGames: skip);
  final pending = <PgnStreamGame>[];
  var batches = 0;
  // Games handed to batches, not `gamesCut`: one chunk can complete games
  // that belong to the next batch, and the cursor must never count them.
  var consumed = skip;
  void flush({bool crash = false}) {
    if (pending.isEmpty) return;
    consumed += pending.length;
    writer.commit(List.of(pending), consumed, crashBeforeCursor: crash);
    pending.clear();
    batches++;
  }

  for (var i = 0; i < body.length; i += chunk) {
    final end = i + chunk > body.length ? body.length : i + chunk;
    for (final game in splitter.addBytes(body.sublist(i, end))) {
      pending.add(game);
      if (pending.length >= batch) {
        final last =
            stopAfterBatches != null && batches + 1 == stopAfterBatches;
        flush(crash: last && crashOnLast);
        if (last) return;
      }
    }
  }
  pending.addAll(splitter.close());
  flush();
}

void main() {
  test('R1: same ETag, skip by count, no duplicates', () {
    final body = _body(50);
    final writer = _MemoryWriter();
    _run(writer, body, batch: 10, stopAfterBatches: 3);
    expect(writer.cursor.gamesConsumed, 30);
    expect(writer.file, hasLength(30));
    _run(writer, body, batch: 10, skip: writer.cursor.gamesConsumed);
    expect(writer.file, hasLength(50));
    expect(writer.file.toSet(), hasLength(50));
  });

  test('R1 with chunks holding many games: the cursor counts batches', () {
    final body = _body(50);
    final writer = _MemoryWriter();
    _run(writer, body, batch: 10, stopAfterBatches: 3, chunk: 4096);
    expect(writer.cursor.gamesConsumed, 30);
    _run(writer, body, batch: 10, skip: 30, chunk: 4096);
    expect(writer.file, hasLength(50));
  });

  test('R2: a new ETag reads from the start and dedupe drops the rest', () {
    final writer = _MemoryWriter();
    _run(writer, _body(50), batch: 10, stopAfterBatches: 2);
    // The snapshot moved on: 60 games, the first 50 the same.
    _run(writer, _body(60), batch: 10);
    expect(writer.file, hasLength(60));
    final clean = _MemoryWriter();
    _run(clean, _body(60), batch: 10);
    expect(writer.file, clean.file);
  });

  test('R3: a crash between append and cursor replays as a no-op', () {
    final body = _body(40);
    final writer = _MemoryWriter();
    _run(writer, body, batch: 10, stopAfterBatches: 2, crashOnLast: true);
    expect(writer.file, hasLength(20));
    expect(writer.cursor.gamesConsumed, 10, reason: 'the cursor lags a batch');
    _run(writer, body, batch: 10, skip: writer.cursor.gamesConsumed);
    final clean = _MemoryWriter();
    _run(clean, body, batch: 10);
    expect(writer.file, clean.file);
  });
}
