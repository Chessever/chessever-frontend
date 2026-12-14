import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:chessever2/screens/my_prep/services/prep_pgn_player.dart'
    show splitPgnGames;
import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/gamebase/models/gamebase_player.dart';
import 'package:chessever2/services/fide_photo_service.dart';
import 'package:chessever2/services/game_tree/game_tree_builder.dart'
    show gameTreeExclusionKey;
import 'package:chessever2/services/game_tree/game_tree_codec.dart';
import 'package:chessever2/services/game_tree/time_control_classifier.dart';
import 'package:chessever2/services/import_jobs/pgn_stream_splitter.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

const _userAgent =
    'ChessEverMobile/1.0 (https://chessever.com; support@chessever.com)';

/// A lookup or download failure worth showing the reader as written.
class PrepException implements Exception {
  const PrepException(
    this.message, {
    this.retryAfter,
    this.permanent = false,
    this.offline = false,
    this.rateLimited = false,
    this.status,
  });
  final String message;

  /// The HTTP status that refused the request, when one did.
  final int? status;

  /// No answer came at all: the connection is gone.
  final bool offline;

  /// The provider asked to be left alone for a while (HTTP 429).
  final bool rateLimited;

  /// How long the server asked to be left alone, when it said.
  final Duration? retryAfter;

  /// Whether asking again cannot help until something changes: the
  /// username, the download options or the server.
  final bool permanent;

  @override
  String toString() => message;
}

/// Where a sync is: asking the server, waiting while it prepares the
/// snapshot, receiving the games, or writing them to the device.
enum PrepSyncStage { checking, preparing, downloading, saving }

/// One progress report from a sync. [preparedGames] and [expectedGames] are
/// the server's own counts while it prepares an online account; either may
/// be missing when the server has not reported it yet.
@immutable
class PrepSyncProgress {
  const PrepSyncProgress(
    this.stage, {
    this.preparedGames,
    this.expectedGames,
    this.expectedIsEstimate = false,
    this.monthsDone,
    this.monthsTotal,
    this.queueAhead,
    this.queued = false,
    this.receivedGames,
  });

  final PrepSyncStage stage;

  /// Games read from the body so far, while it arrives.
  final int? receivedGames;
  final int? preparedGames;
  final int? expectedGames;

  /// The server marked [expectedGames] as an estimate ("about").
  final bool expectedIsEstimate;
  final int? monthsDone;
  final int? monthsTotal;
  final int? queueAhead;

  /// Waiting in the server's queue, before collecting.
  final bool queued;
}

/// What a sync reports while it waits on the server.
typedef PrepProgress = void Function(PrepSyncProgress progress);

/// The server is still preparing an online account after the longest wait
/// worth polling through. Not a failure: the server keeps preparing, the
/// account keeps its pending download, and the next attempt (on return to
/// the app, or the next launch) picks the snapshot up.
class PrepPreparingTimeoutException implements Exception {
  const PrepPreparingTimeoutException({this.preparedGames, this.expectedGames});

  final int? preparedGames;
  final int? expectedGames;

  @override
  String toString() => 'Still being prepared on the server.';
}

/// The wait a `Retry-After` header asks for, in seconds; HTTP dates are
/// rare enough here to fall back to the retry schedule.
Duration? prepRetryAfter(Headers? headers) {
  final seconds = int.tryParse(headers?.value('retry-after')?.trim() ?? '');
  return seconds == null || seconds <= 0 ? null : Duration(seconds: seconds);
}

/// Lichess and Chess.com profile lookups, and the server-cached game
/// downloads desktop Prep uses, stored as one PGN file per account.
class PrepRepository {
  PrepRepository(
    this._gamebase, {
    http.Client? client,
    Future<String?> Function(String fideId)? fidePhotoLookup,
  }) : _client = client ?? http.Client(),
       _fidePhotoLookup = fidePhotoLookup ?? FidePhotoService.getPhotoUrlOrNull;

  final GamebaseRepository _gamebase;
  final http.Client _client;
  final Future<String?> Function(String fideId) _fidePhotoLookup;
  void dispose() => _client.close();

  Future<List<GamebasePlayer>> searchPlayers(String query) {
    final clean = query.trim();
    if (clean.length < 2) return Future.value(const []);
    return _gamebase.getPlayers(
      name: RegExp(r'^\d+$').hasMatch(clean) ? null : clean,
      fideId: RegExp(r'^\d+$').hasMatch(clean) ? clean : null,
      pageSize: 20,
    );
  }

  Future<PrepAccount> refreshDetails(PrepAccount account) async {
    if (account.source.online) return lookup(account.source, account.username);
    if (account.source == PrepSource.chessever) {
      final player = await _gamebase.getPlayerById(account.externalId!);
      if (player == null) {
        throw const PrepException('This database player is unavailable.');
      }
      return PrepAccount.fromPlayer(player);
    }
    return account;
  }

  /// How long a cold account may take to prepare before this attempt stops
  /// polling: the server keeps preparing, and the account's pending
  /// download resumes the wait on the next attempt.
  static const Duration _prepareTimeout = Duration(minutes: 20);

  // ------------------------------------------------------------ profiles

  Future<PrepAccount> lookup(PrepSource source, String username) =>
      switch (source) {
        PrepSource.lichess => _lookupLichess(username),
        PrepSource.chesscom => _lookupChessCom(username),
        _ => throw const PrepException(
          'Select a player from the database search.',
        ),
      };

  /// Resolves a missing portrait without downloading games or rating stats.
  /// Lichess publishes a linked FIDE id, rather than a direct avatar URL.
  Future<String?> lookupPhoto(PrepAccount account) async {
    if (!account.source.online) return null;
    final clean = _cleanUsername(account.username);
    final chessCom = account.source == PrepSource.chesscom;
    final response = await _get(
      chessCom
          ? Uri.https('api.chess.com', '/pub/player/${clean.toLowerCase()}')
          : Uri.https('lichess.org', '/api/user/$clean', {'fideId': 'true'}),
    );
    if (response.statusCode == 404) return null;
    _check(response, account.source.label);
    final profile = jsonDecode(response.body);
    if (profile is! Map) return null;
    if (chessCom) {
      if (profile['status']?.toString().startsWith('closed') == true) {
        return null;
      }
      return _photoUrl(profile['avatar']);
    }
    if (profile['closed'] == true || profile['disabled'] == true) return null;
    return _lichessPhoto(profile);
  }

  Future<String?> _lichessPhoto(Map profile) async {
    final fideId = profile['fideId'];
    if (fideId is! int || fideId <= 0) return null;
    return _photoUrl(await _fidePhotoLookup(fideId.toString()));
  }

  Future<PrepAccount> _lookupLichess(String username) async {
    final clean = _cleanUsername(username);
    final response = await _get(
      Uri.https('lichess.org', '/api/user/$clean', {'fideId': 'true'}),
    );
    if (response.statusCode == 404) {
      throw PrepException('No Lichess account is called "$clean".');
    }
    _check(response, 'Lichess');
    final json = jsonDecode(response.body);
    if (json is! Map || json['closed'] == true || json['disabled'] == true) {
      throw PrepException('The Lichess account "$clean" is closed.');
    }
    final ratings = <String, int>{};
    final perfs = json['perfs'];
    if (perfs is Map) {
      for (final entry in perfs.entries) {
        final perf = entry.value;
        final rating = perf is Map ? perf['rating'] : null;
        final games = perf is Map ? perf['games'] : null;
        if (rating is int && (games is! int || games > 0)) {
          ratings[_lichessPerf(entry.key.toString())] = rating;
        }
      }
    }
    final profile = json['profile'];
    final id = json['username']?.toString().trim();
    final realName = profile is Map
        ? [
            profile['firstName'],
            profile['lastName'],
          ].whereType<String>().where((s) => s.trim().isNotEmpty).join(' ')
        : '';
    String? photoUrl;
    try {
      photoUrl = await _lichessPhoto(json);
    } catch (_) {
      // A portrait lookup must not prevent attaching a valid account.
    }
    return PrepAccount(
      source: PrepSource.lichess,
      username: id?.isNotEmpty == true ? id! : clean,
      displayName: realName.isNotEmpty ? realName : null,
      avatarUrl: photoUrl,
      title: json['title']?.toString(),
      country: profile is Map ? _flagCode(profile['flag']) : null,
      ratings: ratings,
    );
  }

  Future<PrepAccount> _lookupChessCom(String username) async {
    final clean = _cleanUsername(username).toLowerCase();
    final response = await _get(
      Uri.https('api.chess.com', '/pub/player/$clean'),
    );
    if (response.statusCode == 404) {
      throw PrepException('No Chess.com account is called "$clean".');
    }
    _check(response, 'Chess.com');
    final profile = jsonDecode(response.body);
    if (profile is! Map) {
      throw const PrepException('Chess.com sent no profile.');
    }
    final status = profile['status']?.toString() ?? '';
    if (status.startsWith('closed')) {
      throw PrepException('The Chess.com account "$clean" is closed.');
    }

    final ratings = <String, int>{};
    try {
      final stats = await _get(
        Uri.https('api.chess.com', '/pub/player/$clean/stats'),
      );
      if (stats.statusCode == 200) {
        final json = jsonDecode(stats.body);
        if (json is Map) {
          for (final key in const [
            'chess_bullet',
            'chess_blitz',
            'chess_rapid',
            'chess_daily',
          ]) {
            final bucket = json[key];
            final last = bucket is Map ? bucket['last'] : null;
            final rating = last is Map ? last['rating'] : null;
            if (rating is int) ratings[key.substring(6)] = rating;
          }
        }
      }
    } catch (_) {
      // Ratings are decoration; the account itself was found.
    }

    // The API lowercases `username`; the profile URL keeps its real case.
    final url = profile['url']?.toString() ?? '';
    final cased = Uri.tryParse(url)?.pathSegments.lastOrNull ?? '';
    final name = profile['name']?.toString().trim();
    return PrepAccount(
      source: PrepSource.chesscom,
      username: cased.toLowerCase() == clean ? cased : clean,
      displayName: name?.isNotEmpty == true ? name : null,
      avatarUrl: _photoUrl(profile['avatar']),
      title: profile['title']?.toString(),
      country: _chessComCountry(profile['country']?.toString()),
      ratings: ratings,
    );
  }

  Future<http.Response> _get(Uri uri) async {
    try {
      return await _client
          .get(
            uri,
            headers: const {
              'Accept': 'application/json',
              'User-Agent': _userAgent,
            },
          )
          .timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw const PrepException(
        'The lookup timed out. Check your connection.',
        offline: true,
      );
    } on SocketException {
      throw const PrepException(
        'No connection. Try again when you are online.',
        offline: true,
      );
    }
  }

  void _check(http.Response response, String provider) {
    if (response.statusCode == 429) {
      throw PrepException(
        '$provider is busy. Try again in a minute.',
        rateLimited: true,
      );
    }
    if (response.statusCode >= 400) {
      throw PrepException('$provider answered ${response.statusCode}.');
    }
  }

  // ------------------------------------------------------------ games

  /// Brings [account]'s stored games up to date and returns the account
  /// with its new sync record. A first sync, or a changed selection, takes
  /// the whole selected snapshot; later syncs ask only for newer games.
  Future<PrepAccount> sync(
    PrepAccount account, {
    bool forceRefresh = false,
    bool frequent = false,
    PrepProgress? onProgress,
    CancelToken? cancelToken,
    bool reinstall = false,
    PrepStreamResume? resume,
    void Function(PrepStreamCommit commit)? onBatch,
  }) async {
    if (account.source == PrepSource.manual) return account;
    if (account.source == PrepSource.chessever) {
      final now = DateTime.now();
      final prefs = account.preferences;
      if (prefs.validationError case final error?) {
        throw PrepException(error, permanent: true);
      }
      final rollingStart = prefs.range.fromDate(now);
      onProgress?.call(const PrepSyncProgress(PrepSyncStage.downloading));
      final export = await _gamebase.getPlayerGamesPgn(
        playerId: account.externalId!,
        fideId: account.fideId,
        // Gamebase can index a year-only date at January 1. Request from
        // the start of the boundary year, then keep the exact PGN selection.
        dateFrom: rollingStart == null ? null : DateTime.utc(rollingStart.year),
        cancelToken: cancelToken,
      );
      if (export == null ||
          (export.pgn.trim().isEmpty && export.gameCount > 0)) {
        throw const PrepException(
          'ChessEver game export is unavailable. Try again.',
          permanent: true,
        );
      }
      if (cancelToken?.isCancelled ?? false) throw cancelToken!.cancelError!;
      onProgress?.call(const PrepSyncProgress(PrepSyncStage.saving));
      final file = await gamesFile(account);
      final count = await compute(
        _writeGames,
        // The server only prefilters rolling dates using its stored dates.
        // Keep the PGN date and clock rules (including imprecise dates).
        _WriteRequest(
          path: file.path,
          incoming: export.pgn,
          merge: false,
          fromMs: prefs.fromMs(now),
          untilMs: prefs.untilMs,
          clocks: {for (final t in prefs.timeControls) t.name},
        ),
      );
      return account.copyWith(
        lastSyncAtMs: now.millisecondsSinceEpoch,
        syncedScope: account.downloadScope(now),
        gameCount: count,
        clearError: true,
      );
    }
    final now = DateTime.now();
    final prefs = account.preferences;
    if (prefs.validationError case final error?) {
      throw PrepException(error, permanent: true);
    }
    final scope = prefs.scopeKey(now);
    final file = await gamesFile(account);
    final sameScope =
        !reinstall && account.syncedScope == scope && await file.exists();
    final since = sameScope ? account.lastSyncAtMs : null;

    onProgress?.call(const PrepSyncProgress(PrepSyncStage.checking));
    var refresh = forceRefresh;
    final deadline = now.add(_prepareTimeout);
    GamebasePlayerPgnStream? export;
    while (true) {
      try {
        export = await _gamebase.openExternalPlayerGamesPgn(
          source: account.source.gamebase,
          username: account.username,
          refresh: refresh,
          // An overlapping cursor, so a game finishing during the last sync
          // still arrives; duplicates are dropped on merge.
          sinceMs: since == null
              ? null
              : since - const Duration(hours: 1).inMilliseconds,
          dateFromMs: prefs.fromMs(now),
          untilMs: prefs.untilMs,
          timeControls: {for (final t in prefs.timeControls) t.name},
          cadence: frequent ? 'frequent' : null,
          cancelToken: cancelToken,
        );
        break;
      } on GamebaseExternalPlayerPgnPreparingException catch (preparing) {
        // Only the first request asks for a refresh; polls must not keep
        // restarting the job they are waiting on.
        refresh = false;
        if (DateTime.now().isAfter(deadline)) {
          throw PrepPreparingTimeoutException(
            preparedGames: preparing.preparedGameCount,
            expectedGames: preparing.expectedGameCount,
          );
        }
        onProgress?.call(
          PrepSyncProgress(
            PrepSyncStage.preparing,
            preparedGames: preparing.preparedGameCount,
            expectedGames: preparing.expectedGameCount,
            expectedIsEstimate: preparing.expectedIsEstimate,
            monthsDone: preparing.monthsDone,
            monthsTotal: preparing.monthsTotal,
            queueAhead: preparing.queueAhead,
            queued: preparing.queued,
          ),
        );
        await _sleep(preparing.retryAfter, cancelToken);
      } on DioException catch (error) {
        if (CancelToken.isCancel(error)) rethrow;
        final code = error.response?.statusCode;
        if (code == 404) {
          throw PrepException(
            '${account.source.label} has no account "${account.username}".',
            permanent: true,
            status: 404,
          );
        }
        if (code == 413) {
          throw const PrepException(
            'That selection is too large. Choose fewer time controls or a '
            'shorter period.',
            permanent: true,
            status: 413,
          );
        }
        if (code == 429) {
          throw PrepException(
            '${account.source.label} is limiting downloads. Try again in a minute.',
            retryAfter: prepRetryAfter(error.response?.headers),
            rateLimited: true,
          );
        }
        if (code == null) {
          throw const PrepException(
            'No connection. It keeps trying when you are back online.',
            offline: true,
          );
        }
        throw PrepException(
          'Could not reach ChessEver ($code). Try again shortly.',
        );
      }
    }
    if (export == null) {
      throw const PrepException(
        'Game downloads are not available right now.',
        permanent: true,
      );
    }
    if (prefs.isFiltered && export.filterVersion != '1') {
      throw const PrepException(
        'Download options need a server update. Choose All time controls and '
        'All time for now.',
        permanent: true,
      );
    }

    if (cancelToken?.isCancelled ?? false) throw cancelToken!.cancelError!;
    // The body is written batch by batch as it arrives (contract 4.2). A
    // delta, or a full snapshot of the same selection, only ever adds games
    // to the file, so every stored game keeps its place and the opening
    // index reads just the new tail. A first download writes straight into
    // the file, so the library fills batch by batch. A changed selection is
    // staged beside it and replaces it once complete.
    final staging = '${file.path}.next.pgn';
    final String mode;
    if (sameScope) {
      mode = PrepStreamCommit.merge;
    } else if (!await file.exists() ||
        (resume?.mode == PrepStreamCommit.direct && !reinstall)) {
      mode = PrepStreamCommit.direct;
    } else {
      mode = PrepStreamCommit.staged;
    }
    final etag = export.etag;
    final sameSnapshot =
        resume != null &&
        resume.mode == mode &&
        etag != null &&
        resume.etag == etag &&
        (mode != PrepStreamCommit.staged || await File(staging).exists());
    // A snapshot that moved on is read again from its start; dedupe drops
    // what the file already holds (contract 4.3).
    if (mode == PrepStreamCommit.staged && !sameSnapshot) {
      final stale = File(staging);
      if (await stale.exists()) await stale.delete();
    }
    final skip = sameSnapshot ? resume.consumed : 0;
    final total = export.gameCount;
    onProgress?.call(
      PrepSyncProgress(
        PrepSyncStage.downloading,
        receivedGames: skip,
        expectedGames: total,
      ),
    );
    final writer = await PrepStreamWriter.start(
      path: file.path,
      stagingPath: mode == PrepStreamCommit.staged ? staging : null,
      mode: mode == PrepStreamCommit.merge
          ? PrepStreamMode.merge
          : PrepStreamMode.snapshot,
      skip: skip,
    );
    void commit(PrepStreamBatch batch, {bool last = false}) {
      if (mode != PrepStreamCommit.staged) {
        if (last) {
          PrepCommittedLengths.clear(file.path);
        } else {
          PrepCommittedLengths.set(file.path, batch.bytes);
        }
      }
      onBatch?.call(
        PrepStreamCommit(
          mode: mode,
          etag: etag,
          consumed: batch.consumed,
          committed: batch.committed,
          total: total,
          last: last,
        ),
      );
      if (!last) {
        onProgress?.call(
          PrepSyncProgress(
            PrepSyncStage.downloading,
            receivedGames: batch.consumed,
            expectedGames: total,
          ),
        );
      }
    }

    final batches = writer.batches.listen(commit);
    final PrepStreamBatch done;
    try {
      await for (final chunk in export.body) {
        writer.add(chunk);
      }
      onProgress?.call(
        PrepSyncProgress(
          PrepSyncStage.saving,
          receivedGames: total,
          expectedGames: total,
        ),
      );
      done = await writer.close();
    } catch (error) {
      final stopped =
          (cancelToken?.isCancelled ?? false) ||
          (error is DioException && CancelToken.isCancel(error));
      // Committed batches stay; a staged file stays for a resume unless the
      // reader stopped the download (contract 4.5).
      final kept = await writer.stop(keepStaging: !stopped);
      await batches.cancel();
      if (kept != null) commit(kept);
      PrepCommittedLengths.clear(file.path);
      if (error is DioException && !CancelToken.isCancel(error)) {
        throw const PrepException(
          'No connection. It keeps trying when you are back online.',
          offline: true,
        );
      }
      rethrow;
    } finally {
      await batches.cancel();
    }
    commit(done, last: true);
    return account.copyWith(
      lastSyncAtMs: now.millisecondsSinceEpoch,
      syncedScope: scope,
      gameCount: done.committed,
      clearError: true,
    );
  }

  /// The account's stored PGN, or empty when it has never synced.
  Future<String> readGames(PrepAccount account) async {
    final file = await gamesFile(account);
    if (!await file.exists()) return '';
    return file.readAsString();
  }

  Future<void> deleteGames(PrepAccount account) async {
    final file = await gamesFile(account);
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type != FileSystemEntityType.notFound) await file.delete();
  }

  Future<File> gamesFile(PrepAccount account) async {
    final dir = await prepDirectory();
    return File('${dir.path}/${gamesFileName(account)}');
  }

  /// The account's PGN file name inside [prepDirectory].
  static String gamesFileName(PrepAccount account) {
    final id = sha1.convert(utf8.encode(account.key)).toString();
    return '${account.source.name}_$id.pgn';
  }

  static Future<Directory> prepDirectory() async {
    final support = await getApplicationSupportDirectory();
    final dir = Directory('${support.path}/prep');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<void> _sleep(Duration delay, CancelToken? token) async {
    final done = Completer<void>();
    final timer = Timer(delay, () {
      if (!done.isCompleted) done.complete();
    });
    unawaited(
      token?.whenCancel.then((_) {
        timer.cancel();
        if (!done.isCompleted) {
          done.completeError(
            DioException.requestCancelled(
              requestOptions: RequestOptions(),
              reason: 'Prep sync canceled',
            ),
          );
        }
      }),
    );
    await done.future;
  }
}

String? _photoUrl(Object? value) {
  if (value is! String) return null;
  final clean = value.trim();
  final uri = Uri.tryParse(clean);
  return uri != null &&
          (uri.scheme == 'https' || uri.scheme == 'http') &&
          uri.host.isNotEmpty
      ? clean
      : null;
}

String _cleanUsername(String raw) {
  var clean = raw.trim();
  // Accept a pasted profile link as well as a bare name.
  final link = RegExp(
    r'(?:lichess\.org/@/|chess\.com/(?:member|players?)/)([A-Za-z0-9_-]+)',
  ).firstMatch(clean);
  if (link != null) clean = link.group(1)!;
  clean = clean.replaceFirst(RegExp(r'^@'), '');
  if (!RegExp(r'^[A-Za-z0-9_-]{2,30}$').hasMatch(clean)) {
    throw const PrepException('Usernames use letters, numbers, - and _ only.');
  }
  return clean;
}

/// Lichess perf keys to the names Prep shows.
String _lichessPerf(String key) => switch (key) {
  'ultraBullet' => 'ultrabullet',
  'correspondence' => 'daily',
  _ => key,
};

String? _flagCode(Object? flag) {
  final text = flag?.toString().trim().toUpperCase() ?? '';
  return RegExp(r'^[A-Z]{2}$').hasMatch(text) ? text : null;
}

String? _chessComCountry(String? url) {
  final code = url?.split('/').lastOrNull?.toUpperCase() ?? '';
  return RegExp(r'^[A-Z]{2}$').hasMatch(code) ? code : null;
}

class _WriteRequest {
  const _WriteRequest({
    required this.path,
    required this.incoming,
    required this.merge,
    this.fromMs,
    this.untilMs,
    this.clocks = const {},
  });
  final String path;
  final String incoming;
  final bool merge;
  final int? fromMs;
  final int? untilMs;
  final Set<String> clocks;
}

/// Writes (or adds to) one account's PGN file and returns its game count:
/// the games the opening index will read from it, so a source never counts
/// a game its profile cannot show. Adding appends only games whose provider
/// URL the file does not hold yet, leaving every stored byte where it was.
/// Runs off the UI isolate.
int _writeGames(_WriteRequest request) => writePrepGames(
  path: request.path,
  incoming: request.incoming,
  merge: request.merge,
  fromMs: request.fromMs,
  untilMs: request.untilMs,
  clocks: request.clocks,
);

/// [fromMs], [untilMs] and [clocks] keep only the games inside a selection
/// the provider could not apply itself.
int writePrepGames({
  required String path,
  required String incoming,
  required bool merge,
  int? fromMs,
  int? untilMs,
  Set<String> clocks = const {},
}) {
  final file = File(path);
  final games = [
    for (final game in splitPrepPgn(incoming))
      if (_inSelection(game, fromMs, untilMs, clocks) && _indexReads(game))
        game,
  ];
  if (!merge || !file.existsSync()) {
    final seen = <String>{};
    final unique = <String>[];
    for (final game in games) {
      final key = _snapshotGameKey(game);
      if (seen.add(key)) unique.add(game);
    }
    _atomicWrite(file, unique.join('\n\n'));
    return unique.length;
  }
  final existing = file.readAsStringSync();
  final known = <String>{
    for (final m in _siteTag.allMatches(existing))
      if (_isProviderUrl(m.group(1)!)) m.group(1)!,
  };
  final stored = _countIndexed(existing);
  final fresh = <String>[];
  for (final game in games) {
    final key = prepGameKey(game);
    if (key == null || known.add(key)) fresh.add(game);
  }
  if (fresh.isEmpty) return stored;
  final raf = file.openSync(mode: FileMode.append);
  try {
    raf.writeStringSync('${stored == 0 ? '' : '\n\n'}${fresh.join('\n\n')}');
    raf.flushSync();
  } finally {
    raf.closeSync();
  }
  return stored + fresh.length;
}

bool _isProviderUrl(String url) =>
    url.contains('lichess.org/') || url.contains('chess.com/');

/// Whether the opening index keeps [game]: only its first move is looked
/// for, the rest of the rule being [treeReadsGame]'s.
bool _indexReads(String game) => treeReadsGame(scanPgnGame(game, sanLimit: 1));

/// How many of a stored file's games the index reads. A file written before
/// games were sifted on the way in may still hold some it does not. Games
/// are cut out one at a time, so a large file is never held twice.
int _countIndexed(String stored) {
  if (stored.trim().isEmpty) return 0;
  final starts = [for (final m in _eventStart.allMatches(stored)) m.start];
  if (starts.isEmpty) return _indexReads(stored) ? 1 : 0;
  var count = 0;
  for (var i = 0; i < starts.length; i++) {
    final end = i + 1 < starts.length ? starts[i + 1] : stored.length;
    if (_indexReads(stored.substring(starts[i], end))) count++;
  }
  return count;
}

/// Exports Combined one source at a time. Run off the UI isolate.
int writeCombinedPrepGames({
  required String path,
  required List<String> sources,
  Set<String> excludedGames = const {},
}) {
  final temporary = File('$path.tmp');
  final output = temporary.openSync(mode: FileMode.write);
  final seen = <String>{};
  try {
    for (final sourcePath in sources) {
      final source = File(sourcePath);
      if (!source.existsSync()) continue;
      for (final pgn in splitPrepPgn(source.readAsStringSync())) {
        if (excludedGames.isNotEmpty &&
            excludedGames.contains(gameTreeExclusionKey(scanPgnGame(pgn)))) {
          continue;
        }
        if (!seen.add(_snapshotGameKey(pgn))) continue;
        output.writeStringSync('${seen.length == 1 ? '' : '\n\n'}$pgn');
      }
    }
    output.flushSync();
  } finally {
    output.closeSync();
  }
  temporary.renameSync(path);
  return seen.length;
}

String _snapshotGameKey(String game) =>
    prepGameKey(game) ??
    sha1
        .convert(utf8.encode(game.replaceAll(RegExp(r'\s+'), ' ').trim()))
        .toString();

/// An imported player source: the playable games [playerNames] play,
/// read from [pgn] with the full PGN game grammar.
int writeImportedPrepGames({
  required String path,
  required String pgn,
  required List<String> playerNames,
}) {
  // Compared as the index compares names: `Carlsen,M.` is `Carlsen, M`.
  final keys = {for (final name in playerNames) treePlayerKey(name)};
  final matching = splitPgnGames(pgn).where((game) {
    final scan = scanPgnGame(game, sanLimit: 1);
    return scan.sans.isNotEmpty &&
        [
          scan.tag('White'),
          scan.tag('Black'),
        ].any((name) => name != null && keys.contains(treePlayerKey(name)));
  }).toList();
  if (matching.isEmpty) {
    throw PrepException('No games by ${playerNames.first} in this PGN.');
  }
  return writePrepGames(
    path: path,
    incoming: matching.join('\n\n'),
    merge: false,
  );
}

final RegExp _dateTag = RegExp(
  r'^\[Date\s+"(\d{4})(?:\.(\d{2}|\?\?))?(?:\.(\d{2}|\?\?))?"\]',
  multiLine: true,
);
final RegExp _clockTags = RegExp(
  r'^\[(TimeControl|Event|Site)\s+"([^"]*)"\]',
  multiLine: true,
);

/// Whether a game falls inside the chosen period and clocks. A partial date
/// counts for every day it could be; a game with no date or no recognisable
/// clock is left out of a selection that asks for one.
bool _inSelection(String game, int? fromMs, int? untilMs, Set<String> clocks) {
  if (fromMs != null || untilMs != null) {
    final date = _dateTag.firstMatch(game);
    if (date == null) return false;
    final year = int.parse(date.group(1)!);
    final month = int.tryParse(date.group(2) ?? '');
    final day = int.tryParse(date.group(3) ?? '');
    final earliest = DateTime.utc(year, month ?? 1, day ?? 1);
    final latest = month != null && day != null
        ? earliest
        // Day zero of the following month is the last day of this one.
        : DateTime.utc(year, (month ?? 12) + 1, 0);
    if (fromMs != null && latest.millisecondsSinceEpoch < fromMs) return false;
    if (untilMs != null && earliest.millisecondsSinceEpoch >= untilMs) {
      return false;
    }
  }
  if (clocks.isEmpty) return true;
  final tags = {
    for (final m in _clockTags.allMatches(game)) m.group(1)!: m.group(2)!,
  };
  return clocks.contains(
    classifyTimeControlCategory(
      tags['TimeControl'],
      event: tags['Event'],
      site: tags['Site'],
    ),
  );
}

void _atomicWrite(File file, String text) {
  final temp = File('${file.path}.tmp');
  temp.writeAsStringSync(text, flush: true);
  temp.renameSync(file.path);
}

final RegExp _eventStart = RegExp(r'^\[Event\s', multiLine: true);

/// Splits a PGN blob into games at each `[Event` header.
List<String> splitPrepPgn(String text) {
  final normalized = text.replaceAll('\r\n', '\n').trim();
  if (normalized.isEmpty) return const [];
  final starts = _eventStart
      .allMatches(normalized)
      .map((m) => m.start)
      .toList();
  if (starts.isEmpty) return [normalized];
  return [
    for (var i = 0; i < starts.length; i++)
      normalized
          .substring(starts[i], i + 1 < starts.length ? starts[i + 1] : null)
          .trim(),
  ];
}

final RegExp _siteTag = RegExp(
  r'^\[(?:Site|Link)\s+"([^"]+)"\]',
  multiLine: true,
);

/// A provider game's stable identity: its URL.
String? prepGameKey(String pgn) {
  final match = _siteTag
      .allMatches(pgn)
      .map((m) => m.group(1)!)
      .where(
        (url) => url.contains('lichess.org/') || url.contains('chess.com/'),
      );
  return match.isEmpty ? null : match.last;
}

// ------------------------------------------------------------ streaming

/// Where a download picks up (the job's cursor, contract 4.1): the mode it
/// was writing in, the snapshot it was reading and how many of its games
/// it had read.
@immutable
class PrepStreamResume {
  const PrepStreamResume({required this.mode, this.etag, this.consumed = 0});

  final String mode;
  final String? etag;
  final int consumed;
}

/// One committed batch of a download, for its cursor.
@immutable
class PrepStreamCommit {
  const PrepStreamCommit({
    required this.mode,
    required this.consumed,
    required this.committed,
    this.etag,
    this.total,
    this.last = false,
  });

  /// Into the account's own file: a first (or resumed) download.
  static const direct = 'direct';

  /// Into a staged file that replaces the old one when complete.
  static const staged = 'staged';

  /// New games on top of a file of the same selection.
  static const merge = 'merge';

  final String mode;
  final String? etag;
  final int consumed;
  final int committed;

  /// `X-Game-Count`: the games the body holds.
  final int? total;

  /// The body is complete and the file final.
  final bool last;
}

/// How a stream writer adds to its file.
enum PrepStreamMode {
  /// A first download (or a resumed one): every game is deduped, by its
  /// provider URL or, without one, by its text.
  snapshot,

  /// New games on top of a file already downloaded: only games whose
  /// provider URL the file holds are dropped, as [writePrepGames] merges.
  merge,
}

/// What a writer has committed: games read from the body ([consumed],
/// skipped ones included), games in the file ([committed]) and the file's
/// length at that commit ([bytes]), which the opening index never reads
/// past while the download runs.
@immutable
class PrepStreamBatch {
  const PrepStreamBatch({
    required this.consumed,
    required this.committed,
    required this.bytes,
  });

  final int consumed;
  final int committed;
  final int bytes;
}

/// Lengths of account files a download is still appending to: the opening
/// index reads each only up to its last committed batch, never into one
/// half written (contract 4.7).
abstract final class PrepCommittedLengths {
  static final Map<String, int> _lengths = {};
  static int? of(String path) => _lengths[path];
  static void set(String path, int bytes) => _lengths[path] = bytes;
  static void clear(String path) => _lengths.remove(path);
}

/// Splits, sifts, dedupes and appends one download's body, batch by batch,
/// in a long-lived isolate of its own (contract 4.2): the UI isolate only
/// hands it bytes. A batch closes at 1,000 games, 4 MB or 3 s; each is
/// flushed to the file before it is reported, so the cursor written after
/// it never runs ahead of the games.
///
/// [path] is the file the games end in. With [stagingPath] they go there
/// first and replace [path] only when the body is complete (a changed
/// selection keeps showing the old games until then). [skip] games of the
/// body are dropped unread: a resume against the same snapshot.
class PrepStreamWriter {
  PrepStreamWriter._(this._isolate, this._port, this._send, this._batches);

  final Isolate _isolate;
  final ReceivePort _port;
  final SendPort _send;
  final StreamController<PrepStreamBatch> _batches;
  Completer<PrepStreamBatch>? _closing;
  String? _failure;

  /// Every committed batch, as it lands.
  Stream<PrepStreamBatch> get batches => _batches.stream;

  static Future<PrepStreamWriter> start({
    required String path,
    String? stagingPath,
    required PrepStreamMode mode,
    int skip = 0,
  }) async {
    final port = ReceivePort();
    final ready = Completer<SendPort>();
    final isolate = await Isolate.spawn(
      _prepStreamWriterMain,
      (port.sendPort, path, stagingPath, mode.name, skip),
      onError: port.sendPort,
      onExit: port.sendPort,
      errorsAreFatal: true,
    );
    final batches = StreamController<PrepStreamBatch>.broadcast();
    late final PrepStreamWriter writer;
    port.listen((message) {
      if (message is SendPort) {
        ready.complete(message);
        return;
      }
      if (message is (String, int, int, int)) {
        final batch = PrepStreamBatch(
          consumed: message.$2,
          committed: message.$3,
          bytes: message.$4,
        );
        if (message.$1 == 'batch') {
          batches.add(batch);
        } else {
          // 'done' or 'stopped': every batch before it was already added.
          writer._finish(batch: batch);
        }
        return;
      }
      // A failure the isolate sent, an uncaught error ([error, stack]), or
      // its exit (null).
      final failure = message is String
          ? message
          : message is List && message.isNotEmpty
          ? 'Could not save games: ${message.first}'
          : 'Could not save games.';
      if (!ready.isCompleted) {
        ready.completeError(PrepException(failure));
      } else {
        writer._finish(failure: message == 'aborted' ? null : failure);
      }
    });
    try {
      final send = await ready.future;
      writer = PrepStreamWriter._(isolate, port, send, batches);
      return writer;
    } catch (_) {
      port.close();
      await batches.close();
      isolate.kill(priority: Isolate.immediate);
      rethrow;
    }
  }

  void _finish({PrepStreamBatch? batch, String? failure}) {
    if (_batches.isClosed) return;
    _failure ??= failure;
    final closing = _closing;
    if (closing != null && !closing.isCompleted) {
      if (batch != null) {
        closing.complete(batch);
      } else {
        closing.completeError(
          PrepException(_failure ?? 'Could not save games.'),
        );
      }
    }
    _port.close();
    unawaited(_batches.close());
  }

  /// Hands the next bytes of the body over.
  void add(List<int> bytes) => _send.send((
    'chunk',
    TransferableTypedData.fromList([
      bytes is Uint8List ? bytes : Uint8List.fromList(bytes),
    ]),
  ));

  /// The body is complete: the last batch is committed, a staged file
  /// replaces the old one, and the final count comes back.
  Future<PrepStreamBatch> close() {
    final closing = _closing ??= Completer<PrepStreamBatch>();
    if (_batches.isClosed) {
      if (!closing.isCompleted) {
        closing.completeError(
          PrepException(_failure ?? 'Could not save games.'),
        );
      }
    } else {
      _send.send(('close', null));
    }
    return closing.future;
  }

  /// Stops without finishing: every whole game already received is
  /// committed first and reported (so the cursor holds it), the trailing
  /// half game is dropped. A staged file stays only when [keepStaging],
  /// for a resume against the same snapshot; committed games in the
  /// account's own file always stay (they are the reader's).
  Future<PrepStreamBatch?> stop({bool keepStaging = false}) async {
    if (_batches.isClosed) return null;
    final closing = _closing ??= Completer<PrepStreamBatch>();
    _send.send(('stop', keepStaging));
    Future<void>.delayed(const Duration(seconds: 10), () {
      if (!_batches.isClosed) {
        _isolate.kill(priority: Isolate.beforeNextEvent);
        _finish(failure: 'Could not save games.');
      }
    });
    try {
      return await closing.future;
    } catch (_) {
      return null;
    }
  }
}

void _prepStreamWriterMain((SendPort, String, String?, String, int) config) {
  final (reply, path, stagingPath, modeName, skip) = config;
  final inbox = ReceivePort();
  final target = File(stagingPath ?? path);
  final merge = modeName == PrepStreamMode.merge.name;
  try {
    final existing = target.existsSync() ? target.readAsStringSync() : '';
    final known = <String>{
      if (merge)
        for (final m in _siteTag.allMatches(existing))
          if (_isProviderUrl(m.group(1)!)) m.group(1)! else ...const <String>[]
      else
        for (final game in splitPrepPgn(existing)) _snapshotGameKey(game),
    };
    var committed = _countIndexed(existing);
    final raf = target.openSync(mode: FileMode.append);
    var length = raf.lengthSync();
    final splitter = PgnStreamSplitter(skipGames: skip);
    final pending = <String>[];
    var pendingBytes = 0;
    var openedAt = DateTime.now().millisecondsSinceEpoch;
    var handed = 0;

    void flush({required bool last}) {
      if (pending.isNotEmpty) {
        final fresh = <String>[];
        for (final raw in pending) {
          // The opening index splits stored files at `[Event`.
          final game = raw.startsWith('[Event ') ? raw : '[Event "?"]\n$raw';
          if (!_indexReads(game)) continue;
          final key = merge ? prepGameKey(game) : _snapshotGameKey(game);
          if (key == null || known.add(key)) fresh.add(game);
        }
        handed += pending.length;
        pending.clear();
        pendingBytes = 0;
        if (fresh.isNotEmpty) {
          raf.writeStringSync(
            '${length == 0 ? '' : '\n\n'}${fresh.join('\n\n')}',
          );
          raf.flushSync();
          length = raf.lengthSync();
          committed += fresh.length;
        }
      }
      openedAt = DateTime.now().millisecondsSinceEpoch;
      if (!last) reply.send(('batch', skip + handed, committed, length));
    }

    void take(List<PgnStreamGame> games) {
      for (final game in games) {
        pending.add(game.text);
        pendingBytes += game.text.length;
        if (importBatchIsFull(
          games: pending.length,
          bytes: pendingBytes,
          ageMs: DateTime.now().millisecondsSinceEpoch - openedAt,
        )) {
          flush(last: false);
        }
      }
    }

    inbox.listen((message) {
      if (message is! (String, Object?)) return;
      try {
        switch (message.$1) {
          case 'chunk':
            take(
              splitter.addBytes(
                (message.$2! as TransferableTypedData)
                    .materialize()
                    .asUint8List(),
              ),
            );
            if (pending.isNotEmpty &&
                DateTime.now().millisecondsSinceEpoch - openedAt >=
                    kImportBatchMaxAge.inMilliseconds) {
              flush(last: false);
            }
          case 'close':
            take(splitter.close());
            flush(last: true);
            raf.closeSync();
            if (stagingPath != null) target.renameSync(path);
            reply.send(('done', skip + handed, committed, length));
            inbox.close();
          case 'stop':
            flush(last: true);
            raf.closeSync();
            if (stagingPath != null && message.$2 != true) {
              try {
                target.deleteSync();
              } on FileSystemException {
                // Already gone.
              }
            }
            reply.send(('stopped', skip + handed, committed, length));
            inbox.close();
        }
      } catch (error) {
        try {
          raf.closeSync();
        } catch (_) {}
        reply.send('Could not save games: $error');
        inbox.close();
      }
    });
    reply.send(inbox.sendPort);
  } catch (error) {
    reply.send('Could not save games: $error');
    inbox.close();
  }
}
