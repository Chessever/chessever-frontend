/// Whole-game reports produced by the `chessever-analysis` Worker.
///
/// The *classifier* is identical: the service's `container/dart/lib/vendor/` is
/// a checksummed copy of this repo's own algorithm files, and it asks the same
/// gamebase the same question to find book moves.
///
/// The *search* is not identical, and is better. On a phone this app runs
/// `go movetime 500 depth 12`, so the 500 ms budget usually binds before depth
/// 12 is reached — reports come out shallow, and because the cap is time-based
/// they differ between devices and between runs of the same game.
///
/// The server reproduces the desktop app's search configuration instead:
/// `go depth 14`, no time cap, one thread, and desktop's own hash configuration
/// down to never sending `ucinewgame` between positions. The server uses
/// Stockfish 18, the phone's own fallback Stockfish 19 and the desktop
/// fallback its bundled Stockfish 17.1, so server reports are deeper and
/// reproducible but can differ from offline fallback evaluations. Stockfish 19
/// also prints larger centipawn numbers than 18 once one side is clearly
/// ahead, so the same game can get different labels and accuracy from the two.
///
/// The engine path stays in place and is what runs if this is unavailable. That
/// is deliberate: a review that cannot run offline is a worse app than one that
/// analyses locally, so the server is an accelerator, never a dependency.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chessever2/config/app_environment.dart';
import 'package:chessever2/screens/chessboard/game_review/game_analysis_report.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/chessboard/notation/notation_tree.dart';
import 'package:chessever2/services/toby/toby_performance.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

/// The production analysis Worker.
///
/// A *different* service from the GIF Worker, which builds ship as
/// `CHESSEVER_CLOUDFLARE_API_BASE`. Only this deployment serves `/v1/reports`;
/// pointing one base URL at the other's service 404s every report and drops
/// every review to the on-device engine.
const String kDefaultAnalysisApiBase =
    'https://chessever-analysis.young-sun-69a8.workers.dev';

/// Values that turn the server path off and keep every report on this device.
///
/// A build cannot express "no analysis service" as an empty
/// `--dart-define=ANALYSIS_API_BASE=`, because [String.fromEnvironment] cannot
/// tell an empty define from an absent one, so the word is the switch.
const Set<String> _analysisDisabledValues = {
  'off',
  'none',
  'disabled',
  'local',
};

const String _analysisApiBaseDefine = String.fromEnvironment(
  'ANALYSIS_API_BASE',
);

/// Where the analysis Worker lives for this build.
///
/// Resolved once per process, in the same order `CloudflareGifService` resolves
/// its own base:
///
///  1. `--dart-define=ANALYSIS_API_BASE=…`, which is also what
///     `--dart-define-from-file=.env` feeds — so a build can be aimed at a
///     preview deployment or `http://127.0.0.1:8787` with no code change.
///  2. An `ANALYSIS_API_BASE` line in `.env`, read through dotenv. Debug only,
///     and never in the test flavor: the same gate `main.dart` uses, because a
///     release build has no `.env` to read.
///  3. [kDefaultAnalysisApiBase], so a build that defines nothing still gets
///     server reports instead of silently falling back to the phone's engine.
///
/// Empty only when the build asked for it — see [_analysisDisabledValues].
final String kAnalysisApiBase = resolveAnalysisApiBase();

/// Applies the resolution order above. Parameters exist for tests only.
@visibleForTesting
String resolveAnalysisApiBase({
  String define = _analysisApiBaseDefine,
  String Function()? debugEnvValue,
  bool? allowDebugEnv,
}) {
  final defined = define.trim();
  if (defined.isNotEmpty) return _normalizeBase(defined);

  final readEnv = allowDebugEnv ?? (kDebugMode && !AppEnvironment.isTest);
  if (readEnv) {
    final fromEnv = (debugEnvValue ?? _dotenvAnalysisApiBase)().trim();
    if (fromEnv.isNotEmpty) return _normalizeBase(fromEnv);
  }
  return kDefaultAnalysisApiBase;
}

String _dotenvAnalysisApiBase() {
  try {
    return dotenv.env['ANALYSIS_API_BASE'] ?? '';
  } catch (_) {
    // dotenv never loaded — a release build, a test, or a debug run started
    // without a `.env`. Not an error; the default below covers it.
    return '';
  }
}

/// Keeps a configured value only when it can actually be requested.
///
/// A typo'd base would fail every report and fall the review back to the engine
/// with nothing to explain why, so an unusable value yields to the production
/// deployment rather than breaking the feature quietly.
String _normalizeBase(String value) {
  if (_analysisDisabledValues.contains(value.toLowerCase())) return '';
  final uri = Uri.tryParse(value);
  if (uri != null && uri.hasScheme && uri.hasAuthority) return value;
  if (kDebugMode) {
    debugPrint(
      '[ServerGameReport] ANALYSIS_API_BASE="$value" is not a usable URL; '
      'using $kDefaultAnalysisApiBase',
    );
  }
  return kDefaultAnalysisApiBase;
}

/// A server report could not be produced.
///
/// Always carries a message fit to show a user, because every one of these ends
/// up either in the report panel or in a decision to fall back to the engine.
class ServerGameReportException implements Exception {
  const ServerGameReportException(
    this.message, {
    this.code,
    this.isTransient = false,
  });

  final String message;

  /// The Worker's machine-readable `error` / `errorCode`, when it sent one.
  final String? code;

  /// The request failed on the way (no connection, no answer in time, a busy
  /// or restarting server), which says nothing about the report itself.
  final bool isTransient;

  @override
  String toString() => 'ServerGameReportException($code): $message';
}

/// Every id shape in the Supabase `games.id` column: Lichess ids,
/// `chess.com:123`, `gb_<uuid>`. The Worker drops anything else, so an id that
/// cannot be one is not sent in the first place.
final RegExp _databaseGameIdPattern = RegExp(r'^[A-Za-z0-9_.:-]{1,64}$');

/// The progress [ServerGameReportClient] reports once the server has finished
/// and only the download of the report is left.
const double kServerReportReadyProgress = 0.99;

/// Runs a whole-game report on the server and reports progress as it goes.
class ServerGameReportClient {
  /// [accessToken] replaces the Supabase session lookup. For tests only.
  ServerGameReportClient({
    http.Client? httpClient,
    String? baseUrl,
    FutureOr<String?> Function()? accessToken,
    @visibleForTesting Duration? retryDelay,
  }) : _http = httpClient ?? http.Client(),
       _baseUrl = _trimSlash(baseUrl ?? kAnalysisApiBase),
       _readAccessToken = accessToken ?? _accessToken,
       _retryDelay = retryDelay ?? const Duration(seconds: 1);

  final http.Client _http;
  final String _baseUrl;
  final FutureOr<String?> Function() _readAccessToken;
  final Duration _retryDelay;

  /// How often a job is polled once it is older than [fastPollWindow].
  ///
  /// A report still running by then is a long one, so a tight poll buys
  /// nothing but requests. The Worker's phase-aware fraction seeds the bar;
  /// the controller's local progress simulator carries it between polls.
  static const Duration pollInterval = Duration(seconds: 2);

  /// How often a job is polled while it is younger than [fastPollWindow].
  ///
  /// Most reports finish in 5 to 20 seconds, where waiting out a 2 second poll
  /// after the job is already done is a visible share of the whole wait.
  static const Duration fastPollInterval = Duration(milliseconds: 750);

  /// How long after the job was created [fastPollInterval] applies.
  ///
  /// Past the usual 20 seconds, so a slow but normal report is not also shown
  /// late.
  static const Duration fastPollWindow = Duration(seconds: 40);

  /// The wait before the next poll of a job created [elapsed] ago.
  @visibleForTesting
  static Duration pollDelay(Duration elapsed) =>
      elapsed < fastPollWindow ? fastPollInterval : pollInterval;

  /// Ceiling on one report, matching the Workflow's own 30-minute step timeout.
  static const Duration overallTimeout = Duration(minutes: 30);

  /// How long the create call may take. The Worker holds it for up to eight
  /// seconds, to answer a short report in one go.
  static const Duration createTimeout = Duration(seconds: 25);

  /// How long one status call may take.
  static const Duration pollTimeout = Duration(seconds: 10);

  /// How long downloading the finished report may take.
  static const Duration resultTimeout = Duration(seconds: 20);

  /// How many status or download calls may fail in a row before the report is
  /// given up. The job runs on without us, and one lost call (a phone that was
  /// locked, a change of network) used to throw it away and start the phone's
  /// own engine from the beginning.
  static const int maxFailedCalls = 5;

  static String _trimSlash(String value) =>
      value.endsWith('/') ? value.substring(0, value.length - 1) : value;

  static Future<String?> _accessToken() async {
    try {
      final auth = Supabase.instance.client.auth;
      if (auth.currentSession?.isExpired ?? false) {
        // The app was away long enough for the token to run out. The server
        // would refuse it, so wait briefly for a new one.
        try {
          await auth.refreshSession().timeout(const Duration(seconds: 5));
        } catch (_) {
          // Offline or refused: the request below reports it.
        }
      }
      final token = auth.currentSession?.accessToken;
      return (token == null || token.isEmpty) ? null : token;
    } catch (_) {
      // Supabase not initialised (tests, or a build without it).
      return null;
    }
  }

  /// Runs one request with a time limit, and names a connection that failed.
  Future<http.Response> _send(
    Future<http.Response> request,
    Duration timeout,
  ) async {
    try {
      return await request.timeout(timeout);
    } on TimeoutException {
      throw const ServerGameReportException(
        _unreachableMessage,
        code: 'request_timeout',
        isTransient: true,
      );
    } on http.ClientException {
      throw const ServerGameReportException(
        _unreachableMessage,
        code: 'network',
        isTransient: true,
      );
    } on IOException {
      throw const ServerGameReportException(
        _unreachableMessage,
        code: 'network',
        isTransient: true,
      );
    }
  }

  static const String _unreachableMessage =
      'The analysis server could not be reached. Try again in a moment.';

  /// Repeats a read of an accepted job while it fails on the way, up to
  /// [maxFailedCalls] times in a row.
  Future<T> _persistently<T>(
    Future<T> Function(String token) read,
    String token,
    bool Function()? isCancelled,
  ) async {
    for (var failed = 1; ; failed++) {
      try {
        // Read again each time: a long wait can outlive the first token.
        return await read(await _readAccessToken() ?? token);
      } on ServerGameReportException catch (error) {
        if (!error.isTransient || failed >= maxFailedCalls) rethrow;
        if (isCancelled?.call() ?? false) rethrow;
      }
      await Future<void>.delayed(_retryDelay);
    }
  }

  Map<String, String> _headers(String token) => {
    'content-type': 'application/json',
    'accept': 'application/json',
    'authorization': 'Bearer $token',
  };

  /// Analyses [game] on the server and returns the finished report.
  ///
  /// [onProgress] receives the Worker's own fraction and message. [isCancelled]
  /// is polled between requests so a user who leaves the tab stops the wait
  /// immediately — the job itself keeps running server-side and its result stays
  /// cached, so coming back is free rather than a second analysis.
  ///
  /// [gameId] is the Supabase `games.id` of [game] when it was opened from a
  /// broadcast, and null for every other game. See [_createJob].
  Future<GameAnalysisReport> analyze(
    ChessGame game, {
    String? gameId,
    int? whiteRating,
    int? blackRating,
    void Function(double progress, String message)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final token = await _readAccessToken();
    if (token == null) {
      throw const ServerGameReportException(
        'Sign in to run Game Analysis on the server.',
        code: 'unauthenticated',
      );
    }

    final job = await _createJob(
      token,
      game: game,
      gameId: gameId,
      whiteRating: whiteRating,
      blackRating: blackRating,
    );

    final deadline = DateTime.now().add(overallTimeout);
    // The job's age, which sets the poll rate. A stopwatch because a wall
    // clock corrected during the wait would stretch or cut the fast window.
    final jobAge = Stopwatch()..start();
    var status = job.status;
    var progress = job.progress;
    var message = job.message;

    while (status != 'succeeded') {
      if (isCancelled?.call() ?? false) {
        throw const ServerGameReportException(
          'Analysis canceled.',
          code: 'cancelled',
        );
      }
      if (status == 'failed') {
        throw ServerGameReportException(
          _failureMessage(job.errorCode ?? 'analysis_failed'),
          code: job.errorCode,
        );
      }
      if (DateTime.now().isAfter(deadline)) {
        throw const ServerGameReportException(
          'The server took too long to analyze this game.',
          code: 'timeout',
        );
      }

      onProgress?.call(progress, message ?? _statusMessage(status));
      await Future<void>.delayed(pollDelay(jobAge.elapsed));

      final polled = await _persistently(
        (token) => _pollJob(token, job.id),
        token,
        isCancelled,
      );
      status = polled.status;
      progress = polled.progress;
      message = polled.message;
      if (status == 'failed') {
        throw ServerGameReportException(
          _failureMessage(polled.errorCode ?? 'analysis_failed'),
          code: polled.errorCode,
        );
      }
    }

    onProgress?.call(kServerReportReadyProgress, 'Fetching report…');
    final payload = await _persistently(
      (token) => _fetchResult(token, job.id),
      token,
      isCancelled,
    );
    return gameAnalysisReportFromServerJson(
      payload,
      game: game,
      whiteRating: whiteRating,
      blackRating: blackRating,
    );
  }

  Future<_ReportJob> _createJob(
    String token, {
    required ChessGame game,
    String? gameId,
    int? whiteRating,
    int? blackRating,
  }) async {
    final response = await _send(
      _http.post(
        Uri.parse('$_baseUrl/v1/reports'),
        headers: _headers(token),
        body: jsonEncode({
          // The report travels in the PGN in both directions, and this is the
          // same writer Copy PGN uses, so the server parses exactly the game the
          // user is looking at.
          'pgn': exportGameToPgn(game),
          // Names the stored game so the Worker can keep the finished report on
          // it, and every other viewer opens the game already analysed. The
          // Worker compares that game with this PGN itself and ignores an id
          // that is unknown or names another game. Older Workers ignore the
          // field.
          if (gameId != null && _databaseGameIdPattern.hasMatch(gameId))
            'gameId': gameId,
          if (whiteRating != null) 'whiteRating': whiteRating,
          if (blackRating != null) 'blackRating': blackRating,
        }),
      ),
      createTimeout,
    );

    if (response.statusCode != 200 && response.statusCode != 202) {
      throw _errorFor(response);
    }
    return _ReportJob.fromJson(await _decode(response));
  }

  Future<_ReportJob> _pollJob(String token, String id) async {
    final response = await _send(
      _http.get(
        Uri.parse('$_baseUrl/v1/reports/$id'),
        headers: _headers(token),
      ),
      pollTimeout,
    );
    if (response.statusCode != 200) throw _errorFor(response);
    return _ReportJob.fromJson(await _decode(response));
  }

  Future<Map<String, dynamic>> _fetchResult(String token, String id) async {
    final response = await _send(
      _http.get(
        Uri.parse('$_baseUrl/v1/reports/$id/result'),
        headers: _headers(token),
      ),
      resultTimeout,
    );
    if (response.statusCode != 200) throw _errorFor(response);
    return _decode(response);
  }

  static const int _isolateDecodeThresholdBytes = 32 * 1024;

  Future<Map<String, dynamic>> _decode(http.Response response) async {
    try {
      final bytes = response.bodyBytes;
      final decoded =
          !kIsWeb && bytes.length > _isolateDecodeThresholdBytes
              ? await compute(
                _decodeUtf8JsonBytes,
                bytes,
                debugLabel: 'ServerGameReport.decode',
              )
              : _decodeUtf8JsonBytes(bytes);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {
      // Fall through to the shared error below.
    }
    throw const ServerGameReportException(
      'The analysis service returned something unreadable.',
      code: 'invalid_response',
    );
  }

  ServerGameReportException _errorFor(http.Response response) {
    String? code;
    String? detail;
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map) {
        code = decoded['error'] as String?;
        detail = decoded['message'] as String?;
      }
    } catch (_) {
      // A non-JSON body is still a failure; the status code carries it.
    }
    final status = response.statusCode;
    return ServerGameReportException(
      detail ?? _failureMessage(code ?? 'http_$status'),
      code: code ?? 'http_$status',
      isTransient: status == 408 || status == 429 || status >= 500,
    );
  }

  String _statusMessage(String status) => switch (status) {
    'queued' => 'Waiting for an analysis slot…',
    'analyzing' => 'Analyzing on the server…',
    'storing' => 'Finishing up…',
    _ => 'Analyzing…',
  };

  String _failureMessage(String code) => switch (code) {
    'active_job_limit' =>
      'A report is already running. Wait for it to finish before starting '
          'another.',
    'daily_job_limit' => 'Daily report limit reached. Try again tomorrow.',
    'invalid_token' ||
    'unauthenticated' => 'Sign in to run Game Analysis on the server.',
    'invalid_pgn' => 'This game could not be read by the analysis service.',
    'result_expired' => 'That report has expired. Run it again.',
    _ => 'Server analysis failed.',
  };

  void close() => _http.close();
}

/// Top-level UTF-8 JSON decoder used with [compute] for large report payloads.
Object? _decodeUtf8JsonBytes(Uint8List bytes) =>
    jsonDecode(utf8.decode(bytes));

/// The controller-facing form of [ServerGameReportClient].
///
/// Returns null when the build turned the service off, which leaves the
/// controller on its local engine path with nothing to fall back from.
///
/// [gameId] is the Supabase `games.id` of the game this runner reports on, for
/// a board opened from a broadcast. Leave it null for any other game: its id
/// is not a `games` row.
GameReportRemoteRunner? serverGameReportRunner({
  ServerGameReportClient Function()? clientFactory,
  String? gameId,
}) {
  if (kAnalysisApiBase.isEmpty) return null;
  final create = clientFactory ?? ServerGameReportClient.new;
  return (
    ChessGame game, {
    int? whiteRating,
    int? blackRating,
    required void Function(double progress, String message) onProgress,
    required bool Function() isCancelled,
  }) async {
    // One client per report, closed when that report ends. A report is a
    // minutes-long operation, so a per-run connection pool costs nothing — and
    // it means no widget or provider has to own an HTTP client's lifetime just
    // to avoid leaking one.
    final client = create();
    try {
      return await client.analyze(
        game,
        gameId: gameId,
        whiteRating: whiteRating,
        blackRating: blackRating,
        onProgress: onProgress,
        isCancelled: isCancelled,
      );
    } finally {
      client.close();
    }
  };
}

class _ReportJob {
  const _ReportJob({
    required this.id,
    required this.status,
    required this.progress,
    this.message,
    this.errorCode,
  });

  factory _ReportJob.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    if (id is! String || id.isEmpty) {
      throw const ServerGameReportException(
        'The analysis service did not return a job.',
        code: 'invalid_response',
      );
    }
    return _ReportJob(
      id: id,
      status: json['status'] as String? ?? 'queued',
      progress: (json['progress'] as num?)?.toDouble() ?? 0,
      message: json['message'] as String?,
      errorCode: json['errorCode'] as String?,
    );
  }

  final String id;
  final String status;
  final double progress;
  final String? message;
  final String? errorCode;
}

/// Rebuilds a [GameAnalysisReport] from the Worker's JSON.
///
/// [game] is the local game the report was requested for. Its fingerprint is
/// checked against the one the server computed: everything downstream — the
/// badges, the graph, the export — is keyed on that fingerprint, so a mismatch
/// would silently paint one game's verdicts onto another.
///
/// [whiteRating] and [blackRating] are the ratings the Worker was sent; the
/// report's Toby estimate is kept under them (see
/// [TobyPerformanceMemory.storeFromReport]).
GameAnalysisReport gameAnalysisReportFromServerJson(
  Map<String, dynamic> json, {
  required ChessGame game,
  int? whiteRating,
  int? blackRating,
}) {
  final expected = gameReportFingerprint(game);
  final fingerprint = json['fingerprint'] as String?;
  if (fingerprint != expected) {
    throw const ServerGameReportException(
      'The server analyzed a different game.',
      code: 'fingerprint_mismatch',
    );
  }

  final rawMoves = json['moves'];
  final rawPositions = json['positions'];
  if (rawMoves is! List || rawPositions is! List) {
    throw const ServerGameReportException(
      'The analysis service returned an incomplete report.',
      code: 'invalid_response',
    );
  }
  if (rawMoves.length != game.mainline.length ||
      rawPositions.length != game.mainline.length + 1) {
    throw const ServerGameReportException(
      'The analysis service returned a report of the wrong length.',
      code: 'invalid_response',
    );
  }

  final positions = <GameReportPosition>[
    for (final raw in rawPositions.cast<Map<String, dynamic>>())
      GameReportPosition(
        fen: raw['fen'] as String,
        // The wire format carries one line per position — the principal
        // variation — because that is all the graph and the labels need. The
        // alternatives that MultiPV found are already resolved server-side into
        // each move's `bestAlternative`.
        lines: [_lineFromJson(raw['evaluation'])],
        search: _nativeSearchFromJson(raw['search']),
        uncertainty: raw['uncertainty'] as String?,
      ),
  ];

  final moves = <GameReportMove>[
    for (final raw in rawMoves.cast<Map<String, dynamic>>())
      GameReportMove(
        ply: (raw['ply'] as num).toInt(),
        san: raw['san'] as String,
        uci: raw['uci'] as String,
        isWhite: raw['isWhite'] as bool,
        classification: _classificationFromName(raw['classification']),
        evaluation: _lineFromJson(raw['evaluation']),
        bestAlternative: raw['bestAlternative'] as String?,
      ),
  ];

  final accuracy = json['accuracy'] as Map<String, dynamic>? ?? const {};
  final ratings = json['estimatedRating'] as Map<String, dynamic>? ?? const {};
  final generatedAt = DateTime.tryParse(json['generatedAt'] as String? ?? '');

  // Toby's level estimate rides beside the report, never inside the report
  // model. The sheet reads it from memory first, when it asks with the same
  // ratings, and saves it beside the stored report.
  final toby = tobyPerformanceFromServerJson(json);
  if (toby != null) {
    tobyPerformanceMemory.storeFromReport(
      expected,
      toby,
      whiteRating: whiteRating,
      blackRating: blackRating,
    );
  }

  return GameAnalysisReport(
    fingerprint: expected,
    positions: List.unmodifiable(positions),
    moves: List.unmodifiable(moves),
    whiteAccuracy: (accuracy['white'] as num?)?.toDouble(),
    blackAccuracy: (accuracy['black'] as num?)?.toDouble(),
    whiteEstimatedRating: (ratings['white'] as num?)?.toInt(),
    blackEstimatedRating: (ratings['black'] as num?)?.toInt(),
    generatedAt: generatedAt ?? DateTime.now(),
  );
}

/// The report's optional top-level `tobyPerformance` (the Gamebase
/// `/api/toby-performance` 200 body). Null when absent or malformed: the
/// sheet then asks Gamebase itself.
TobyPerformance? tobyPerformanceFromServerJson(Map<String, dynamic> json) =>
    TobyPerformance.fromJson(json['tobyPerformance']);

GameReportSearchEvidence? _nativeSearchFromJson(Object? raw) {
  if (raw is! Map ||
      raw['engineId'] is! String ||
      raw['searchId'] is! String ||
      raw['complete'] is! bool) {
    return null;
  }
  return GameReportSearchEvidence(
    engineId: raw['engineId'] as String,
    searchId: raw['searchId'] as String,
    complete: raw['complete'] as bool,
  );
}

GameReportLine _lineFromJson(Object? raw) {
  if (raw is! Map) {
    // A position with no evaluation is only possible on the hydrate path, which
    // this client never requests. Keep it representable rather than throwing:
    // a zero-depth empty line reads as "no information", which is true.
    return const GameReportLine(moves: <String>[], depth: 0);
  }
  return GameReportLine(
    moves: List<String>.unmodifiable(
      (raw['moves'] as List?)?.whereType<String>() ?? const <String>[],
    ),
    depth: (raw['depth'] as num?)?.toInt() ?? 0,
    centipawns: (raw['centipawns'] as num?)?.toInt(),
    mate: (raw['mate'] as num?)?.toInt(),
  );
}

/// Maps the wire name back onto the enum.
///
/// Null is a real value — the algorithm returns it for an ordinary move — so an
/// absent classification is not an error. An *unknown* name is: it means the
/// server is running a classifier with a category this build has never heard
/// of, and silently dropping it would show the move as unremarkable.
GameMoveClassification? _classificationFromName(Object? raw) {
  if (raw == null) return null;
  final name = raw as String;
  for (final value in GameMoveClassification.values) {
    if (value.name == name) return value;
  }
  if (kDebugMode) {
    debugPrint('[ServerGameReport] unknown classification "$name"');
  }
  return null;
}
