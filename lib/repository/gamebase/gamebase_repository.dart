import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_safe_interceptor.dart';
import 'package:chessever2/repository/gamebase/collections/collection_search_query.dart';
import 'package:chessever2/repository/gamebase/gamebase_connection.dart';
import 'dart:convert';
import 'dart:io' show HttpClient;

import 'package:chessever2/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:chessever2/main.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:dart_mappable/dart_mappable.dart';
import 'package:chessever2/screens/gamebase/models/models.dart';
import 'package:chessever2/repository/gamebase/collections/collections_models.dart';
import 'package:chessever2/repository/gamebase/collections/collection_sales_channel.dart';
import 'package:chessever2/repository/gamebase/miniatures/miniatures_models.dart';
import 'package:chessever2/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever2/repository/gamebase/search/gamebase_search_models_extra.dart';
import 'package:chessever2/repository/gamebase/memorial_player.dart';

import 'explorer_query.dart';
import 'youtube_video_search.dart';

part 'gamebase_repository.mapper.dart';

@MappableClass()
class GamebaseResponse with GamebaseResponseMappable {
  const GamebaseResponse({required this.status, required this.data});

  final String status;
  final GamebaseData data;

  static const fromJson = GamebaseResponseMapper.fromJson;
}

@MappableClass()
class GamebaseData with GamebaseDataMappable {
  const GamebaseData({required this.moves});

  final List<MoveAggregate> moves;

  static const fromJson = GamebaseDataMapper.fromJson;
}

class MissingGamebaseApiKeyException implements Exception {
  const MissingGamebaseApiKeyException();

  @override
  String toString() {
    return 'Gamebase proxy is not configured. Supply the public '
        'SUPABASE_ANON_KEY; upstream Gamebase credentials stay server-side.';
  }
}

/// One HTTP request exactly as a [GamebaseRepository] method sends it: the
/// method, the full URL (base URL included) and the body or query map.
@immutable
class GamebaseWireRequest {
  const GamebaseWireRequest({
    required this.method,
    required this.url,
    required this.payload,
  });

  /// `GET` or `POST`.
  final String method;
  final String url;

  /// The POST body, or the GET query parameters.
  final Map<String, dynamic> payload;

  /// A stable text form of the whole request, with map keys sorted at every
  /// level, so two requests that would put the same bytes on the wire always
  /// produce the same identity whatever order their fields were built in.
  String get identity => jsonEncode(<String, Object?>{
    'method': method,
    'url': url,
    'payload': _canonicalJson(payload),
  });

  static Object? _canonicalJson(Object? value) {
    if (value is Map) {
      final keys = value.keys.map((key) => key.toString()).toList()..sort();
      return <String, Object?>{
        for (final key in keys) key: _canonicalJson(value[key]),
      };
    }
    if (value is Iterable) {
      return value.map(_canonicalJson).toList(growable: false);
    }
    return value;
  }

  @override
  String toString() => 'GamebaseWireRequest($method $url $payload)';
}

/// What one Toby reading poll got back (see
/// [GamebaseRepository.getTobyReading]). [statusCode] is null when no HTTP
/// answer arrived.
typedef GamebaseTobyReply = ({
  int? statusCode,
  Map<String, dynamic>? data,
  Duration? retryAfter,
});

class GamebaseRepository {
  final Dio _dio;
  final GamebaseConnection _connection;
  String get _baseUrl => _connection.baseUrl;

  GamebaseRepository(this._dio, {String? baseUrl, String? apiKey})
    : _connection = GamebaseConnection(baseUrl: baseUrl, apiKey: apiKey);

  bool get hasApiKey => _connection.isConfigured;

  /// Whether the server files a game under its event the way the event chips
  /// group it: `GET /api/search` takes an exact `event`, which reaches a
  /// broadcast tournament whose games carry only pairings. Learned from the
  /// first [searchEvents] answer (only such servers send `playerMatchCount`);
  /// until then callers keep the `event:` token, which older servers read.
  bool get filesEventsExactly => _filesEventsExactly;
  bool _filesEventsExactly = false;

  /// Set once a collections read with `offers` came back 400 and the same
  /// read without it succeeded: a gamebase from before paid collections,
  /// whose strict queries refuse a parameter they do not know. Such a
  /// server has no paid collection to hide, so its reads go without it.
  bool _offersRefused = false;

  /// The `offers=<channel>` every collections read carries (CONTRACT §2.2),
  /// so the server shows this build the paid collections it may sell here.
  /// Empty off the phone stores, and for a server that refuses it.
  Map<String, String> get _collectionOffers {
    if (_offersRefused) return const {};
    final channel = currentCollectionSalesChannel();
    return channel == null ? const {} : {'offers': channel.apiValue};
  }

  /// Cold replay-backed aggregate queries (any position past the server's
  /// fast indexed window) can legitimately outlast the repository-wide
  /// 30s receive timeout, so this endpoint gets a wider per-request window
  /// and one retry. Without it a slow deep position surfaces as an error
  /// instead of a move table.
  static const Duration _aggregateReceiveTimeout = Duration(seconds: 75);
  static const Duration _aggregateTimeoutRetryDelay = Duration(
    milliseconds: 400,
  );
  static const int _aggregateReceiveTimeoutRetries = 1;

  Map<String, String> get _headers => _connection.headers;

  /// Filter keys shared by aggregates and position-games requests.
  /// Null / empty values are omitted so the backend ANDs only present keys.
  @visibleForTesting
  static Map<String, dynamic> buildExplorerQueryFilterFields({
    TimeControl? timeControl,
    String? playerId,
    String? color,
    String? result,
    int? minRating,
    int? maxRating,
    int? yearFrom,
    int? yearTo,
    bool? isOnline,
  }) {
    return gamebaseExplorerFilterFields(
      timeControl: timeControl?.name,
      playerId: playerId,
      minRating: minRating,
      maxRating: maxRating,
      color: color,
      result: result,
      yearFrom: yearFrom,
      yearTo: yearTo,
      isOnline: isOnline,
    );
  }

  /// POST body for `/api/game-position/aggregates/query`.
  @visibleForTesting
  static Map<String, dynamic> buildMoveAggregatesQueryBody({
    required String fen,
    List<String> moves = const [],
    String? playerId,
    TimeControl? timeControl,
    int? minRating,
    int? maxRating,
    String? color,
    String? result,
    int? yearFrom,
    int? yearTo,
    bool? isOnline,
  }) {
    final position = GamebaseExplorerPosition.resolve(fen, moves);
    final normalizedMoves = position.moves;
    return <String, dynamic>{
      'fen': position.fen,
      'moves': normalizedMoves,
      ...buildExplorerQueryFilterFields(
        timeControl: timeControl,
        playerId: playerId,
        color: color,
        result: result,
        minRating: minRating,
        maxRating: maxRating,
        yearFrom: yearFrom,
        yearTo: yearTo,
        isOnline: isOnline,
      ),
    };
  }

  /// Request map for position-games: POST body when [moves] survive
  /// sanitization, otherwise GET query parameters.
  @visibleForTesting
  static Map<String, dynamic> buildPositionGamesQueryBody({
    required String fen,
    List<String> moves = const [],
    String? uci,
    TimeControl? timeControl,
    String? playerId,
    String? color,
    String? result,
    int? minRating,
    int? maxRating,
    int? yearFrom,
    int? yearTo,
    GamebaseSortField? sortBy,
    GamebaseSortDirection? sortDirection,
    bool? isOnline,
    int notationPlies = 0,
    int pageNumber = 0,
    int pageSize = 20,
  }) {
    final position = GamebaseExplorerPosition.resolve(fen, moves);
    final normalizedMoves = position.moves;
    final trimmedPlayerId = playerId?.trim();
    final trimmedUci = position.continuationUci(uci);
    final filters = buildExplorerQueryFilterFields(
      timeControl: timeControl,
      playerId: trimmedPlayerId != null && trimmedPlayerId.isNotEmpty
          ? trimmedPlayerId
          : null,
      color: color,
      result: result,
      minRating: minRating,
      maxRating: maxRating,
      yearFrom: yearFrom,
      yearTo: yearTo,
      isOnline: isOnline,
    );

    if (normalizedMoves.isNotEmpty) {
      final orderBy = sortBy != null
          ? [
              {
                'field': sortBy.name,
                'direction': sortDirection == GamebaseSortDirection.asc
                    ? 'asc'
                    : 'desc',
              },
            ]
          : null;
      return <String, dynamic>{
        'fen': position.fen,
        'moves': normalizedMoves,
        ...gamebaseExplorerPageFields(
          pageNumber: pageNumber,
          pageSize: pageSize,
          notationPlies: notationPlies,
        ),
        if (trimmedUci != null && trimmedUci.isNotEmpty) 'uci': trimmedUci,
        ...filters,
        if (orderBy != null) 'orderBy': orderBy,
        if (sortBy != null) 'sortBy': sortBy.name,
        if (sortDirection != null) 'sortDirection': sortDirection.name,
      };
    }

    return <String, dynamic>{
      'fen': position.fen,
      ...gamebaseExplorerPageFields(
        pageNumber: pageNumber,
        pageSize: pageSize,
        notationPlies: notationPlies,
      ),
      if (trimmedUci != null && trimmedUci.isNotEmpty) 'uci': trimmedUci,
      ...filters,
      if (sortBy != null) 'sortBy': sortBy.name,
      if (sortDirection != null) 'sortDirection': sortDirection.name,
    };
  }

  /// Query parameters for the exact-FEN position-search games endpoint.
  ///
  /// Kept as a pure builder so the FEN surface is covered by the same complete
  /// filter/sort matrix as the move-line Opening Explorer surface.
  @visibleForTesting
  static Map<String, dynamic> buildFenPositionGamesQueryParameters({
    required String fen,
    String? uci,
    TimeControl? timeControl,
    String? playerId,
    String? color,
    String? result,
    int? minRating,
    int? maxRating,
    int? yearFrom,
    int? yearTo,
    String? onDate,
    GamebaseSortField? sortBy,
    GamebaseSortDirection? sortDirection,
    bool? isOnline,
    int notationPlies = 0,
    int pageNumber = 0,
    int pageSize = 20,
  }) {
    final position = GamebaseExplorerPosition.resolve(fen, const []);
    final trimmedPlayerId = playerId?.trim();
    final trimmedUci = position.continuationUci(uci);
    return <String, dynamic>{
      'fen': position.fen,
      if (onDate != null) 'onDate': onDate,
      ...gamebaseExplorerPageFields(
        pageNumber: pageNumber,
        pageSize: pageSize,
        notationPlies: notationPlies,
      ),
      if (trimmedUci != null && trimmedUci.isNotEmpty) 'uci': trimmedUci,
      ...buildExplorerQueryFilterFields(
        timeControl: timeControl,
        playerId: trimmedPlayerId != null && trimmedPlayerId.isNotEmpty
            ? trimmedPlayerId
            : null,
        color: color,
        result: result,
        minRating: minRating,
        maxRating: maxRating,
        yearFrom: yearFrom,
        yearTo: yearTo,
        isOnline: isOnline,
      ),
      if (sortBy != null) 'sortBy': sortBy.name,
      if (sortDirection != null) 'sortDirection': sortDirection.name,
    };
  }

  /// How long one Toby reading request may wait for its answer. Gamebase
  /// holds a poll for up to 8 s before it answers "pending", so this must
  /// outlast that.
  static const Duration tobyReceiveTimeout = Duration(seconds: 15);

  /// One poll for Toby's reading of a position (`POST /api/next-move`,
  /// protocol 2). [body] is the whole request, built by the caller.
  ///
  /// Returns what came back without judging it: the status code (null when
  /// no HTTP answer arrived: a lost connection, a timeout, [cancelToken] or
  /// an unconfigured proxy), the JSON body when there was one, and
  /// `Retry-After`. [recheckAccess] asks the service to read the reader's
  /// membership fresh rather than from its short-lived cache.
  Future<GamebaseTobyReply> getTobyReading(
    Map<String, Object?> body,
    CancelToken cancelToken, {
    bool recheckAccess = false,
  }) => _postToby(
    '/api/next-move',
    body,
    cancelToken,
    recheckAccess: recheckAccess,
  );

  /// One poll for Toby's estimate of the level each side played at
  /// (`POST /api/toby-performance`, version 1). [body] is the whole request,
  /// built by the caller. The answer comes back unjudged, exactly as
  /// [getTobyReading]'s does: 200 with the estimate, 202 with progress and
  /// `Retry-After` while Gamebase is still reading the game.
  Future<GamebaseTobyReply> getTobyPerformance(
    Map<String, Object?> body,
    CancelToken cancelToken, {
    bool recheckAccess = false,
  }) => _postToby(
    '/api/toby-performance',
    body,
    cancelToken,
    recheckAccess: recheckAccess,
  );

  Future<GamebaseTobyReply> _postToby(
    String path,
    Map<String, Object?> body,
    CancelToken cancelToken, {
    required bool recheckAccess,
  }) async {
    // No proxy key configured: nothing can be sent.
    if (!hasApiKey) return (statusCode: null, data: null, retryAfter: null);
    try {
      final response = await _dio.post<Object?>(
        '$_baseUrl$path',
        data: body,
        cancelToken: cancelToken,
        options: Options(
          headers: <String, String>{
            ..._headers,
            if (recheckAccess) 'Cache-Control': 'no-cache',
          },
          receiveTimeout: tobyReceiveTimeout,
        ),
      );
      return (
        statusCode: response.statusCode,
        data: _tobyJson(response.data),
        retryAfter: _retryAfter(response.headers.value('retry-after')),
      );
    } on DioException catch (error) {
      final response = error.response;
      return (
        statusCode: response?.statusCode,
        data: _tobyJson(response?.data),
        retryAfter: _retryAfter(response?.headers.value('retry-after')),
      );
    }
  }

  static Map<String, dynamic>? _tobyJson(Object? data) {
    var value = data;
    if (value is String && value.isNotEmpty) {
      try {
        value = jsonDecode(value);
      } on FormatException {
        return null;
      }
    }
    return value is Map ? Map<String, dynamic>.from(value) : null;
  }

  /// `Retry-After` in whole seconds. The HTTP-date form is not used by
  /// Gamebase and reads as absent.
  static Duration? _retryAfter(String? header) {
    final seconds = int.tryParse(header?.trim() ?? '');
    if (seconds == null || seconds < 0) return null;
    return Duration(seconds: seconds);
  }

  Future<GamebaseResponse> getMoveAggregates({
    required String fen,
    List<String> moves = const [],
    String? playerId,
    TimeControl? timeControl,
    int? minRating,
    int? maxRating,
    String? color,
    String? result,
    int? yearFrom,
    int? yearTo,
    bool? isOnline,
  }) async {
    try {
      final body = buildMoveAggregatesQueryBody(
        fen: fen,
        moves: moves,
        playerId: playerId,
        timeControl: timeControl,
        minRating: minRating,
        maxRating: maxRating,
        color: color,
        result: result,
        yearFrom: yearFrom,
        yearTo: yearTo,
        isOnline: isOnline,
      );

      // Deep in a game the next moves' game lists cost the server too much to
      // prepare ahead.
      if (moves.length > 20) body['prewarmGames'] = false;

      if (kDebugMode &&
          moves.isNotEmpty &&
          (body['moves'] as List).length != moves.length) {
        debugPrint(
          '[GamebaseRepository] Dropping mismatched move path for aggregates query',
        );
      }

      if (kDebugMode) {
        debugPrint('[GamebaseRepository] getMoveAggregates:');
        debugPrint('  URL: $_baseUrl/api/game-position/aggregates/query');
        debugPrint(
          '  Body: ${{
            ...body,
            // Avoid dumping huge move lists in logs
            if (moves.length > 8) 'moves': '[${moves.length} moves]',
          }}',
        );
      }

      // Use POST /aggregates/query so the backend can compute deep move trees
      // beyond the pre-indexed opening window.
      late final Response<dynamic> response;
      for (var attempt = 0; ; attempt++) {
        try {
          response = await _dio.post(
            '$_baseUrl/api/game-position/aggregates/query',
            data: body,
            options: Options(
              headers: _headers,
              receiveTimeout: _aggregateReceiveTimeout,
            ),
          );
          break;
        } on DioException catch (e) {
          // Treat "no data for this position" as an empty result, not an
          // error. This is common for uncommon/midgame positions.
          if (e.response?.statusCode == 404) {
            return const GamebaseResponse(
              status: 'success',
              data: GamebaseData(moves: []),
            );
          }

          if (e.type == DioExceptionType.receiveTimeout &&
              attempt < _aggregateReceiveTimeoutRetries) {
            if (kDebugMode) {
              debugPrint(
                '[GamebaseRepository] aggregates receive timeout; retrying once',
              );
            }
            await Future<void>.delayed(_aggregateTimeoutRetryDelay);
            continue;
          }
          rethrow;
        }
      }

      if (kDebugMode) {
        final moves = response.data['data']?['moves'] as List?;
        debugPrint('  Response: ${moves?.length ?? 0} moves returned');
      }

      return GamebaseResponseMapper.fromMap(response.data);
    } on DioException catch (e) {
      // Treat "no data for this position" as an empty result, not an error.
      // This is common for uncommon/midgame positions.
      if (e.response?.statusCode == 404) {
        return const GamebaseResponse(
          status: 'success',
          data: GamebaseData(moves: []),
        );
      }
      throw Exception('Failed to load gamebase stats: $e');
    } catch (e) {
      throw Exception('Failed to load gamebase stats: $e');
    }
  }

  /// The other classical/dartchess spelling of a castling move.
  static String? alternateCastlingUci(String uci) =>
      alternateGamebaseCastlingUci(uci);

  /// Search players by name.
  /// Note: pageNumber is 0-indexed per the API spec.
  Future<List<GamebasePlayer>> getPlayers({
    String? name,
    String? fideId,
    int pageNumber = 0,
    int pageSize = 20,
  }) async {
    try {
      final queryParams = {
        'pageNumber': pageNumber,
        'pageSize': pageSize,
        if (name != null && name.isNotEmpty) 'name': name,
        if (fideId != null && fideId.isNotEmpty) 'fideId': fideId,
      };

      if (kDebugMode) {
        debugPrint(
          '[GamebaseRepository] getPlayers: name="$name" page=$pageNumber',
        );
      }

      final response = await _dio.get(
        '$_baseUrl/api/player',
        queryParameters: queryParams,
        options: Options(headers: _headers),
      );

      final List data = response.data['data'] ?? [];
      return data.map((e) => GamebasePlayer.fromJson(e)).toList();
    } on DioException catch (e) {
      if (kDebugMode) {
        debugPrint('[GamebaseRepository] getPlayers DioException:');
        debugPrint('  Status: ${e.response?.statusCode}');
        debugPrint('  Message: ${e.message}');
        debugPrint('  Response: ${e.response?.data}');
      }
      throw Exception(
        'Failed to search players: ${e.response?.statusCode ?? 'network error'} - ${e.message}',
      );
    } catch (e) {
      throw Exception('Failed to search players: $e');
    }
  }

  Future<GamebasePlayer?> getPlayerById(String id) async {
    try {
      final response = await _dio.get(
        '$_baseUrl/api/player/$id',
        options: Options(headers: _headers),
      );

      return GamebasePlayer.fromJson(response.data['data']);
    } catch (e) {
      return null;
    }
  }

  /// What a full download of [playerId]'s games holds, before downloading
  /// (gamebase 1.36.0, `GET /api/player/{id}/download-preview`): the
  /// download's exact count, first and last year, per time control, peak
  /// game rating, current ratings and top openings. Null when the server
  /// does not have it yet (an older gamebase answers 404), is busy (503) or
  /// cannot be reached.
  Future<Map<String, dynamic>?> getPlayerDownloadPreview(
    String playerId,
  ) async {
    try {
      final response = await _dio.get(
        '$_baseUrl/api/player/$playerId/download-preview',
        options: Options(
          headers: _headers,
          receiveTimeout: const Duration(seconds: 12),
        ),
      );
      final data = response.data is Map ? response.data['data'] : null;
      return data is Map ? Map<String, dynamic>.from(data) : null;
    } catch (_) {
      return null;
    }
  }

  Future<List<MemorialPlayer>> getMemorialPlayers({
    String? name,
    String? federation,
    bool includeWithoutGames = false,
    int pageNumber = 0,
    int pageSize = 20,
  }) async {
    final response = await _dio.get(
      '$_baseUrl/api/player/memorial',
      queryParameters: <String, dynamic>{
        if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
        if (federation != null && federation.trim().isNotEmpty)
          'fed': federation.trim().toUpperCase(),
        'includeWithoutGames': includeWithoutGames,
        'pageNumber': pageNumber,
        'pageSize': pageSize,
      },
      options: Options(headers: _headers),
    );
    final data = response.data['data'];
    if (data is! List) return const [];
    return data
        .whereType<Map>()
        .map((row) => MemorialPlayer.fromJson(Map<String, dynamic>.from(row)))
        .toList(growable: false);
  }

  Future<GamebaseGame?> getGameById(String id) async {
    try {
      final response = await _dio.get(
        '$_baseUrl/api/game/$id',
        options: Options(headers: _headers),
      );

      return GamebaseGame.fromJson(response.data['data']);
    } catch (e) {
      return null;
    }
  }

  /// Fetch a game by ID with full PGN included.
  /// Returns a [GamebaseGameWithPgn] containing the game data and raw PGN.
  Future<GamebaseGameWithPgn?> getGameWithPgn(String id) async {
    if (GamebaseLocalGames.isLocalId(id)) {
      return GamebaseLocalGames.gameResolver?.call(id);
    }
    if (kDebugMode) {
      debugPrint('[GamebaseRepository] getGameWithPgn called with id: $id');
    }
    try {
      final response = await _dio.get(
        '$_baseUrl/api/game/$id',
        queryParameters: {'includePgn': true},
        options: Options(headers: _headers),
      );

      final data = response.data['data'];
      if (data == null) {
        if (kDebugMode) {
          debugPrint('[GamebaseRepository] API returned null data for id: $id');
        }
        return null;
      }

      if (kDebugMode) {
        final dataMap = Map<String, dynamic>.from(data);
        debugPrint(
          '[GamebaseRepository] API response keys: ${dataMap.keys.toList()}',
        );
        debugPrint(
          '[GamebaseRepository] pgn present: ${dataMap['pgn'] != null}, length: ${(dataMap['pgn'] as String?)?.length ?? 0}',
        );
        debugPrint(
          '[GamebaseRepository] data field present: ${dataMap['data'] != null}',
        );
        if (dataMap['data'] != null) {
          final innerData = dataMap['data'];
          if (innerData is Map) {
            debugPrint(
              '[GamebaseRepository] inner data keys: ${innerData.keys.toList()}',
            );
          }
        }
      }

      return GamebaseGameWithPgn.fromJson(Map<String, dynamic>.from(data));
    } on DioException catch (e) {
      if (kDebugMode) {
        debugPrint('[GamebaseRepository] getGameWithPgn DioException:');
        debugPrint('  Status: ${e.response?.statusCode}');
        debugPrint('  Message: ${e.message}');
        debugPrint('  URL: $_baseUrl/api/game/$id');
      }
      return null;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[GamebaseRepository] getGameWithPgn error: $e');
      }
      return null;
    }
  }

  /// Fetch decisive short games from the Gamebase miniatures index.
  ///
  /// The backend defines miniatures as decisive games ending by move 25.
  /// Pagination is offset-based; sorting/filtering happens server-side via
  /// [MiniatureGamesFilter.queryParameters] (mirrors the desktop app).
  Future<GamebaseMiniaturesPage> getMiniatures({
    MiniatureGamesFilter filter = MiniatureGamesFilter.defaultFilter,
    int limit = 50,
    int offset = 0,
  }) async {
    try {
      final response = await _dio.get(
        '$_baseUrl/api/miniatures',
        queryParameters: filter.queryParameters(limit: limit, offset: offset),
        options: Options(headers: _headers),
      );

      final data = response.data;
      if (data is! Map) {
        throw Exception('Unexpected response format');
      }
      return GamebaseMiniaturesPage.fromJson(Map<String, dynamic>.from(data));
    } on DioException catch (e) {
      if (kDebugMode) {
        debugPrint('[GamebaseRepository] getMiniatures DioException:');
        debugPrint('  Status: ${e.response?.statusCode}');
        debugPrint('  Message: ${e.message}');
      }
      throw Exception(
        'Failed to load miniatures: ${e.response?.statusCode ?? 'network error'} - ${e.message}',
      );
    } catch (e) {
      throw Exception('Failed to load miniatures: $e');
    }
  }

  /// Aggregate figures for the Miniatures About tab.
  ///
  /// The backend applies the same filter builder as the list endpoint, so the
  /// stats always describe the slice the user is currently looking at.
  Future<MiniatureStats> getMiniatureStats({
    MiniatureGamesFilter filter = MiniatureGamesFilter.defaultFilter,
    int dailyDays = 30,
    int openingLimit = 12,
    int notableLimit = 5,
  }) async {
    try {
      // Reuse the list query params, then drop the paging/sorting keys the
      // stats endpoint does not accept.
      final params =
          Map<String, dynamic>.from(filter.queryParameters(limit: 1, offset: 0))
            ..removeWhere(
              (key, _) =>
                  const {'limit', 'offset', 'sort', 'order'}.contains(key),
            );
      params['dailyDays'] = dailyDays;
      params['openingLimit'] = openingLimit;
      params['notableLimit'] = notableLimit;

      final response = await _dio.get(
        '$_baseUrl/api/miniatures/stats',
        queryParameters: params,
        options: Options(headers: _headers),
      );

      final data = response.data;
      if (data is! Map) {
        throw Exception('Unexpected response format');
      }
      return MiniatureStats.fromJson(Map<String, dynamic>.from(data));
    } on DioException catch (e) {
      if (kDebugMode) {
        debugPrint('[GamebaseRepository] getMiniatureStats DioException:');
        debugPrint('  Status: ${e.response?.statusCode}');
        debugPrint('  Message: ${e.message}');
      }
      throw Exception(
        'Failed to load miniature stats: ${e.response?.statusCode ?? 'network error'} - ${e.message}',
      );
    } catch (e) {
      throw Exception('Failed to load miniature stats: $e');
    }
  }

  /// Leaderboard of the players appearing in the most miniatures.
  Future<MiniaturePlayersPage> getMiniaturePlayers({
    MiniatureGamesWindow window = MiniatureGamesWindow.all,
    MiniaturePlayerSort sort = MiniaturePlayerSort.games,
    Set<MiniaturePlayerTitle> titles = const {},
    String? search,
    int limit = 50,
    int offset = 0,
  }) async {
    try {
      final searchClean = (search ?? '').trim();
      final response = await _dio.get(
        '$_baseUrl/api/miniatures/players',
        queryParameters: {
          'window': window.apiValue,
          'sort': sort.apiValue,
          'limit': limit,
          'offset': offset,
          if (titles.isNotEmpty)
            'title': titles.map((t) => t.apiValue).join(','),
          if (searchClean.isNotEmpty) 'q': searchClean,
        },
        options: Options(headers: _headers),
      );

      final data = response.data;
      if (data is! Map) {
        throw Exception('Unexpected response format');
      }
      return MiniaturePlayersPage.fromJson(Map<String, dynamic>.from(data));
    } on DioException catch (e) {
      if (kDebugMode) {
        debugPrint('[GamebaseRepository] getMiniaturePlayers DioException:');
        debugPrint('  Status: ${e.response?.statusCode}');
        debugPrint('  Message: ${e.message}');
      }
      throw Exception(
        'Failed to load miniature players: ${e.response?.statusCode ?? 'network error'} - ${e.message}',
      );
    } catch (e) {
      throw Exception('Failed to load miniature players: $e');
    }
  }

  Future<String> uploadProfileAvatar(
    Uint8List bytes, {
    required String bearer,
  }) async {
    try {
      final response = await _dio.post(
        '$_baseUrl/api/collections/account/avatar',
        data: Stream.value(bytes),
        options: Options(
          headers: {
            ..._headers,
            'Authorization': 'Bearer $bearer',
            'Content-Type': 'image/png',
            'Content-Length': bytes.length.toString(),
          },
          followRedirects: false,
        ),
      );
      final data = unwrapCollectionsEnvelope(
        response.data,
        statusCode: response.statusCode,
      );
      if (data is! Map || data['avatarUrl'] is! String) {
        throw const FormatException('Invalid profile photo response');
      }
      return data['avatarUrl'] as String;
    } on DioException catch (error) {
      if (error.response?.data is Map) {
        unwrapCollectionsEnvelope(
          error.response!.data,
          statusCode: error.response?.statusCode,
        );
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> recordCollectionEngagement(
    String slug,
    Map<String, dynamic> body, {
    String? bearer,
    bool star = false,
  }) async {
    final response = await _dio.request(
      '$_baseUrl/api/collections/${Uri.encodeComponent(slug)}/${star ? 'star' : 'view'}',
      data: body,
      queryParameters: _collectionOffers,
      options: Options(
        method: star ? 'PUT' : 'POST',
        headers: {
          ..._headers,
          if (bearer != null) 'Authorization': 'Bearer $bearer',
        },
      ),
    );
    return Map<String, dynamic>.from(
      unwrapCollectionsEnvelope(response.data) as Map,
    );
  }

  /// Folder publishing uses the existing native API transport. Browser
  /// challenges on the public website must not block Library operations.
  Future<Map<String, dynamic>> requestLibraryBookPublication({
    required String folderId,
    required String method,
    required String bearer,
    Map<String, dynamic>? body,
    Map<String, dynamic>? query,
    String resource = 'book',
  }) async {
    // An image upload: the collection's cover, or its credited author photo.
    final upload = resource == 'book/cover' || resource == 'book/author-photo';
    if (!(upload
        ? const {'POST', 'DELETE'}.contains(method)
        : const {'GET', 'PUT', 'DELETE'}.contains(method))) {
      throw ArgumentError.value(method, 'method');
    }
    final response = await _dio.request<Map<String, dynamic>>(
      '$_baseUrl/api/library/folders/${Uri.encodeComponent(folderId)}/${upload ? resource : 'book'}',
      data: body,
      queryParameters: query,
      options: Options(
        method: method,
        followRedirects: false,
        receiveTimeout: const Duration(minutes: 5),
        headers: {..._headers, 'Authorization': 'Bearer $bearer'},
      ),
    );
    final data = response.data;
    if (data == null) throw const FormatException('Missing publication');
    return data;
  }

  /// Existing published author names a word of [name] starts
  /// (`GET /api/library/authors`), for the collection editor.
  Future<Map<String, dynamic>> requestLibraryAuthorSuggestions({
    required String name,
    required int limit,
    required String bearer,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '$_baseUrl/api/library/authors',
      queryParameters: {'name': name, 'limit': limit},
      options: Options(
        followRedirects: false,
        headers: {..._headers, 'Authorization': 'Bearer $bearer'},
      ),
    );
    final data = response.data;
    if (data == null) throw const FormatException('Missing author names');
    return data;
  }

  /// One page of the published collections (`GET /api/collections`),
  /// ordered by the team's sort order, newest first within it.
  Future<CollectionsPage> getCollections({
    CollectionKind? kind,
    String? query,
    int limit = 30,
    int offset = 0,
  }) async {
    final q = (query ?? '').trim();
    final data = await _getCollectionsData(
      '/api/collections',
      what: 'collections',
      queryParameters: {
        if (kind != null) 'kind': kind.apiValue,
        if (q.isNotEmpty) 'q': q,
        'limit': limit,
        'offset': offset,
      },
    );
    return CollectionsPage.fromJson(data);
  }

  /// A published collection with its About text and section tree
  /// (`GET /api/collections/:slug`; an id works too). [bearer] is the
  /// viewer's session token: with it the server judges a Premium
  /// collection's `contentLocked` for them. [fresh] asks it to judge anew
  /// rather than repeat a "not Premium" it still holds (right after a
  /// purchase).
  Future<Collection> getCollection(
    String slug, {
    String? bearer,
    bool fresh = false,
  }) async {
    final data = await _getCollectionsData(
      '/api/collections/${Uri.encodeComponent(slug)}',
      what: 'collection',
      bearer: bearer,
      fresh: fresh,
    );
    if (data is! Map) {
      throw const FormatException('Unexpected collection response format');
    }
    return Collection.fromJson(Map<String, dynamic>.from(data));
  }

  /// One page of a collection's games in section-tree order
  /// (`GET /api/collections/:slug/games`). [includePgn] adds each game's
  /// whole PGN, which the board needs to replay it. A Premium collection
  /// answers only a [bearer] whose account is entitled; anyone else gets a
  /// [CollectionsRequestException] with [CollectionsRequestException.isPremiumGate].
  /// [fresh] as for [getCollection].
  Future<CollectionGamesPage> getCollectionGames(
    String slug, {
    String? section,
    String? playerKey,
    String? eco,
    CollectionSearchQuery search = const CollectionSearchQuery(),
    bool includePgn = false,
    int limit = 100,
    int offset = 0,
    String? bearer,
    bool fresh = false,
  }) async {
    final data = await _getCollectionsData(
      '/api/collections/${Uri.encodeComponent(slug)}/games',
      what: 'collection games',
      bearer: bearer,
      fresh: fresh,
      queryParameters: {
        ...search.parameters,
        if (section != null && section.isNotEmpty) 'section': section,
        if (playerKey != null && playerKey.isNotEmpty) 'player': playerKey,
        if (eco != null && eco.isNotEmpty) 'eco': eco,
        if (includePgn) 'include': 'pgn',
        'limit': limit,
        'offset': offset,
      },
    );
    return CollectionGamesPage.fromJson(data);
  }

  /// The Today stories' games of a collection for [day] (the reader's own
  /// date, `yyyy-MM-dd`), each with its PGN, in the order the stories read
  /// them: the collection's latest game, then the day's picks
  /// (`GET /api/collections/:slug/games?include=story&day=`). The server
  /// picks them and answers every reader alike, Premium or not, signed in
  /// or a guest: it needs only the app's key, never an account, so [bearer]
  /// changes nothing. Watching a story is free; opening its game is what
  /// Premium is for. A server from before this read refuses the `include`
  /// with a 400.
  Future<CollectionGamesPage> getCollectionStoryGames(
    String slug, {
    required String day,
    String? bearer,
  }) async {
    final data = await _getCollectionsData(
      '/api/collections/${Uri.encodeComponent(slug)}/games',
      what: 'collection stories',
      bearer: bearer,
      queryParameters: {'include': 'story', 'day': day},
    );
    return CollectionGamesPage.fromJson(data);
  }

  Future<({List<String> items, int total})> getCollectionAuthors({
    int offset = 0,
    int limit = 100,
  }) async {
    final data = await _getCollectionsData(
      '/api/collections/catalog/authors',
      what: 'collection authors',
      queryParameters: {'offset': offset, 'limit': limit},
    );
    if (data is! Map || data['items'] is! List || data['total'] is! num) {
      throw const FormatException('Invalid collection authors response');
    }
    return (
      items: [for (final item in data['items'] as List) item['name'] as String],
      total: (data['total'] as num).toInt(),
    );
  }

  Future<({List<CollectionAuthor> items, int total})> searchCollectionAuthors({
    CollectionSearchQuery search = const CollectionSearchQuery(),
    int offset = 0,
    int limit = 40,
  }) async {
    final data = await _getCollectionsData(
      '/api/collections/catalog/authors',
      what: 'collection authors',
      queryParameters: {...search.parameters, 'offset': offset, 'limit': limit},
    );
    if (data is! Map || data['items'] is! List || data['total'] is! num) {
      throw const FormatException('Invalid collection authors response');
    }
    return (
      items: [
        for (final item in data['items'] as List)
          if (item is Map)
            CollectionAuthor.fromJson(Map<String, dynamic>.from(item)),
      ],
      total: (data['total'] as num).toInt(),
    );
  }

  Future<CollectionsPage> searchCollectionBooks({
    CollectionSearchQuery search = const CollectionSearchQuery(),
    int limit = 40,
    int offset = 0,
  }) async => CollectionsPage.fromJson(
    await _getCollectionsData(
      '/api/collections/catalog/books',
      what: 'collection search',
      queryParameters: {...search.parameters, 'limit': limit, 'offset': offset},
    ),
  );

  Future<CollectionOpeningsPage> getCollectionOpenings({
    String? slug,
    CollectionSearchQuery search = const CollectionSearchQuery(),
    int limit = 100,
    int offset = 0,
  }) async {
    final data = await _getCollectionsData(
      slug == null
          ? '/api/collections/openings'
          : '/api/collections/${Uri.encodeComponent(slug)}/openings',
      what: 'collection openings',
      queryParameters: {...search.parameters, 'limit': limit, 'offset': offset},
    );
    return CollectionOpeningsPage.fromJson(data);
  }

  Future<CollectionsPage> getBooksForOpening(
    String eco, {
    int limit = 100,
    int offset = 0,
  }) async {
    final data = await _getCollectionsData(
      '/api/collections/for-opening',
      what: 'books for opening',
      queryParameters: {'eco': eco, 'limit': limit, 'offset': offset},
    );
    return CollectionsPage.fromJson(data);
  }

  /// A bounded page of readable games across published books. The server
  /// enforces access before including a PGN and supplies its source book.
  Future<CollectionGamesPage> getPublishedCollectionGames({
    CollectionSearchQuery search = const CollectionSearchQuery(),
    int limit = 40,
    int offset = 0,
    String? bearer,
  }) async {
    final data = await _getCollectionsData(
      '/api/collections/games',
      what: 'published collection games',
      bearer: bearer,
      queryParameters: {
        ...search.parameters,
        'include': 'pgn',
        'limit': limit,
        'offset': offset,
      },
    );
    return CollectionGamesPage.fromJson(data);
  }

  /// Everyone who played in a collection, most games first
  /// (`GET /api/collections/:slug/players`). Gated like the games;
  /// [fresh] as for [getCollection].
  Future<List<CollectionPlayer>> getCollectionPlayers(
    String slug, {
    String? bearer,
    bool fresh = false,
  }) async {
    final data = await _getCollectionsData(
      '/api/collections/${Uri.encodeComponent(slug)}/players',
      what: 'collection players',
      bearer: bearer,
      fresh: fresh,
    );
    return CollectionPlayer.listFromJson(data);
  }

  /// The published collections (books unless [kind] says otherwise) bound
  /// to the event [anchors] name (`GET /api/collections/for-event`), each
  /// with the team's note for the binding. Public: covers and titles are
  /// the preview.
  Future<List<Collection>> getCollectionsForEvent(
    CollectionEventAnchors anchors, {
    CollectionKind kind = CollectionKind.book,
  }) async {
    if (anchors.isEmpty) return const [];
    final data = await _getCollectionsData(
      '/api/collections/for-event',
      what: 'event collections',
      queryParameters: anchors.toQuery(kind: kind),
    );
    return collectionsForEventFromJson(data);
  }

  /// GETs a collections endpoint and returns its envelope's `data`. List
  /// values in [queryParameters] repeat their key (`?tour=a&tour=b`).
  /// [fresh] sends `Cache-Control: no-cache` (and `Pragma` for proxies that
  /// only read that), which gamebase takes as "check my Premium again".
  /// Sends a video for review (Gamebase 1.21.0+: any signed-in account with a
  /// verified email). Answers the row as stored; [existing] when the reader
  /// had already sent this video for the game. A refusal throws a
  /// [CollectionsRequestException] carrying Gamebase's own message.
  Future<({String id, String status, bool existing})> submitGameAnalysisVideo({
    required String gameId,
    required String pgn,
    required String url,
    required String authorName,
    String? language,
    String? submissionId,
  }) async {
    final token = Supabase.instance.client.auth.currentSession?.accessToken;
    if (token == null) throw StateError('Sign in to submit a video.');
    final path =
        '$_baseUrl/api/collections/videos${submissionId == null ? '' : '/${Uri.encodeComponent(submissionId)}'}';
    final data = {
      if (gameId.isNotEmpty) 'gameId': gameId,
      'pgn': pgn,
      'url': url,
      'authorName': authorName,
      if (language != null) 'language': language,
    };
    final options = Options(
      headers: {..._headers, 'Authorization': 'Bearer $token'},
    );
    final Response<dynamic> response;
    try {
      response = submissionId == null
          ? await _dio.post(path, data: data, options: options)
          : await _dio.put(path, data: data, options: options);
    } on DioException catch (e) {
      final body = e.response?.data;
      if (body is Map && body['status'] == 'error') {
        unwrapCollectionsEnvelope(body, statusCode: e.response?.statusCode);
      }
      rethrow;
    }
    final result = unwrapCollectionsEnvelope(
      response.data,
      statusCode: response.statusCode,
    );
    final row = result is Map ? result : const {};
    return (
      id: row['id'] is String ? row['id'] as String : (submissionId ?? ''),
      status: row['status'] is String ? row['status'] as String : 'pending',
      existing: row['existing'] == true,
    );
  }

  /// Searches YouTube through Gamebase (1.22.0); the key never ships in the
  /// app. With no [query] Gamebase searches the game's players and event,
  /// and answers the words it used. Refusals (a search limit, search off,
  /// YouTube down) throw a [CollectionsRequestException] with Gamebase's own
  /// message; an older Gamebase answers 404.
  Future<YoutubeSearchAnswer> searchGameAnalysisVideos({
    String? query,
    required String pgn,
  }) async {
    final token = Supabase.instance.client.auth.currentSession?.accessToken;
    if (token == null) {
      throw const CollectionsRequestException(
        'Sign in to search for videos.',
        statusCode: 401,
        code: 'auth_required',
      );
    }
    final asked = query?.trim();
    final headers = youtubeSearchPgnHeaders(pgn);
    final Response<dynamic> response;
    try {
      response = await _dio.post(
        '$_baseUrl/api/collections/videos/search',
        data: {
          if (asked != null && asked.isNotEmpty) 'q': asked,
          if (headers.isNotEmpty) 'pgn': headers,
        },
        options: Options(
          headers: {..._headers, 'Authorization': 'Bearer $token'},
        ),
      );
    } on DioException catch (e) {
      final body = e.response?.data;
      if (body is Map && body['status'] == 'error') {
        unwrapCollectionsEnvelope(body, statusCode: e.response?.statusCode);
      }
      rethrow;
    }
    return readYoutubeSearchAnswer(
      unwrapCollectionsEnvelope(response.data, statusCode: response.statusCode),
      asked,
    );
  }

  /// Who may attach analysis. [canAttach]: superadmins anywhere, collection
  /// owners on games in their own collections. [canSubmit] (Gamebase
  /// 1.21.0+): every signed-in account may send a video for review;
  /// [verifiedEmail] says whether the submit will be taken yet. An older
  /// Gamebase sends neither, which reads as false.
  Future<GameVideoRights> getGameVideoRights({
    String gameId = '',
    String? pgn,
  }) async {
    const none = noGameVideoRights;
    final token = Supabase.instance.client.auth.currentSession?.accessToken;
    if (token == null) return none;
    final response = await _dio.post(
      '$_baseUrl/api/collections/videos/eligibility',
      data: {
        if (gameId.isNotEmpty) 'gameId': gameId,
        if (pgn != null && pgn.isNotEmpty && pgn.length <= 250000) 'pgn': pgn,
      },
      options: Options(
        headers: {..._headers, 'Authorization': 'Bearer $token'},
      ),
    );
    final data = unwrapCollectionsEnvelope(
      response.data,
      statusCode: response.statusCode,
    );
    if (data is! Map) return none;
    return (
      superadmin: data['superadmin'] == true,
      ownsCollections: data['ownsCollections'] == true,
      canAttach: data['canAttach'] == true,
      canSubmit: data['canSubmit'] == true,
      verifiedEmail: data['verifiedEmail'] == true,
    );
  }

  Future<List<Map<String, dynamic>>> getOwnGameAnalysisVideos(
    String gameId,
  ) async {
    final token = Supabase.instance.client.auth.currentSession?.accessToken;
    if (token == null) return const [];
    final data = await _getCollectionsData(
      '/api/collections/videos/mine',
      what: 'video submissions',
      queryParameters: {if (gameId.isNotEmpty) 'gameId': gameId},
      bearer: token,
    );
    return data is Map && data['items'] is List
        ? [
            for (final row in data['items'])
              if (row is Map) Map<String, dynamic>.from(row),
          ]
        : const [];
  }

  Future<void> followGameVideoAuthor(String authorId, bool followed) async {
    final token = Supabase.instance.client.auth.currentSession?.accessToken;
    if (token == null) throw StateError('Sign in to follow authors.');
    final response = await _dio.put(
      '$_baseUrl/api/collections/video-authors/follow',
      data: {'authorId': authorId, 'followed': followed},
      options: Options(
        headers: {..._headers, 'Authorization': 'Bearer $token'},
      ),
    );
    unwrapCollectionsEnvelope(response.data, statusCode: response.statusCode);
  }

  /// Author-attributed videos for this game, regardless of its entry point.
  Future<List<Map<String, dynamic>>> getGameAnalysisVideos({
    required String gameId,
    String? pgn,
    String? bearer,
  }) async {
    final response = await _dio.post(
      '$_baseUrl/api/collections/game-videos',
      queryParameters: _collectionOffers,
      data: {
        if (gameId.isNotEmpty) 'gameId': gameId,
        if (pgn != null && pgn.isNotEmpty && pgn.length <= 250000) 'pgn': pgn,
      },
      options: Options(
        headers: {
          ..._headers,
          if (bearer != null && bearer.isNotEmpty)
            'Authorization': 'Bearer $bearer',
        },
      ),
    );
    final data = unwrapCollectionsEnvelope(
      response.data,
      statusCode: response.statusCode,
    );
    if (data is! Map || data['streams'] is! List) return const [];
    return [
      for (final item in data['streams'] as List)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
  }

  Future<Object?> _getCollectionsData(
    String path, {
    required String what,
    Map<String, dynamic>? queryParameters,
    String? bearer,
    bool fresh = false,
  }) async {
    final offers = _collectionOffers;
    if (offers.isEmpty) {
      return _readCollectionsData(
        path,
        what: what,
        queryParameters: queryParameters,
        bearer: bearer,
        fresh: fresh,
      );
    }
    try {
      return await _readCollectionsData(
        path,
        what: what,
        queryParameters: {...?queryParameters, ...offers},
        bearer: bearer,
        fresh: fresh,
      );
    } on CollectionsRequestException catch (error) {
      if (error.statusCode != 400) rethrow;
      // A server from before paid collections refuses the parameter. Ask
      // once without it; only an answer proves that was the reason.
      final data = await _readCollectionsData(
        path,
        what: what,
        queryParameters: queryParameters,
        bearer: bearer,
        fresh: fresh,
      );
      _offersRefused = true;
      return data;
    }
  }

  Future<Object?> _readCollectionsData(
    String path, {
    required String what,
    Map<String, dynamic>? queryParameters,
    String? bearer,
    bool fresh = false,
  }) async {
    try {
      final response = await _dio.get(
        '$_baseUrl$path',
        queryParameters: queryParameters,
        options: Options(
          headers: {
            ..._headers,
            if (bearer != null && bearer.isNotEmpty)
              'Authorization': 'Bearer $bearer',
            if (fresh) ...{'Cache-Control': 'no-cache', 'Pragma': 'no-cache'},
          },
          listFormat: ListFormat.multi,
        ),
      );
      return unwrapCollectionsEnvelope(
        response.data,
        statusCode: response.statusCode,
      );
    } on DioException catch (e) {
      if (kDebugMode) {
        debugPrint('[GamebaseRepository] $what DioException:');
        debugPrint('  Status: ${e.response?.statusCode}');
        debugPrint('  Message: ${e.message}');
      }
      // Gamebase answers every refusal (404 unpublished slug, 400 validation)
      // with a 4xx/5xx `{status: "error"}` envelope, which Dio throws on.
      // Surface that message; fall back only when the body is not one.
      final body = e.response?.data;
      if (body is Map && body['status'] == 'error') {
        unwrapCollectionsEnvelope(body, statusCode: e.response?.statusCode);
      }
      throw Exception(
        'Failed to load $what: ${e.response?.statusCode ?? 'network error'} - ${e.message}',
      );
    }
  }

  Future<CloudEval?> getEvalByFen(String fen) async {
    try {
      final normalizedFen = _normalizeEvalFenForLookup(fen);
      final response = await _dio.get(
        '$_baseUrl/api/eval',
        queryParameters: {'fen': normalizedFen},
        options: Options(headers: _headers),
      );

      if (response.data['status'] == 'success') {
        return CloudEval.fromJson(
          Map<String, dynamic>.from(response.data['data']),
        );
      }
      return null;
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return null;
      if (kDebugMode) {
        debugPrint('[GamebaseRepository] getEvalByFen error: $e');
      }
      return null;
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[GamebaseRepository] getEvalByFen error: $e');
      }
      return null;
    }
  }

  /// Canonicalize FEN for the eval endpoint.
  ///
  /// The backend accepts either 6-field or normalized 4-field FENs, but the
  /// client always sends the canonical 4-field form for stable cache keys.
  ///
  /// The eval service keys positions by the first four FEN fields only:
  /// board, side to move, castling rights, en passant square.
  static String _normalizeEvalFenForLookup(String fen) {
    final parts = fen.trim().split(RegExp(r'\s+'));
    if (parts.length < 4) return fen.trim();
    return parts.take(4).join(' ');
  }

  Future<GamebaseSearchMetadata> getSearchMetadata() async {
    try {
      final response = await _dio.get(
        '$_baseUrl/api/search/metadata',
        options: Options(headers: _headers),
      );

      final data = response.data;
      if (data is! Map) {
        throw Exception('Unexpected response format');
      }

      final map = Map<String, dynamic>.from(data);
      // The backend returns { status: "success", data: { resources: [...] } }
      // So we need to dig into 'data' first.
      final payload = map['data'];
      if (payload is! Map) {
        throw Exception('Unexpected response payload');
      }

      return GamebaseSearchMetadata.fromJson(
        Map<String, dynamic>.from(payload),
      );
    } catch (e) {
      throw Exception('Failed to load search metadata: $e');
    }
  }

  /// The country archive returns exact score groups and one page of previews.
  Future<Map<String, dynamic>> getFederationGames(
    Map<String, dynamic> query,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '$_baseUrl/api/search/query',
      data: {'resource': 'federationGames', ...query},
      options: Options(headers: _headers),
    );
    final page = response.data;
    if (page == null ||
        page['status'] != 'success' ||
        page['evidencePolicy'] != 'corroborated-v1' ||
        page['data'] is! List ||
        (!query.containsKey('after') &&
            (page['overall'] is! List ||
                page['tally'] is! List ||
                page['coveredBroadcastIds'] is! List))) {
      throw const FormatException('Invalid federation archive response');
    }
    return page;
  }

  Future<GamebaseSearchQueryResponse> queryResource({
    required Map<String, dynamic> body,
  }) async {
    try {
      final response = await _dio.post(
        '$_baseUrl/api/search/query',
        data: body,
        options: Options(headers: _headers),
      );

      final data = response.data;
      if (data is! Map) {
        throw Exception('Unexpected response format');
      }
      return GamebaseSearchQueryResponse.fromJson(
        Map<String, dynamic>.from(data),
      );
    } catch (e) {
      throw Exception('Failed to query resource: $e');
    }
  }

  /// Fetch the synthesized event view for an exact event [name] from the
  /// gamebase (`GET /api/event`). Returns null when the event has no games.
  /// [refresh] forces a server-side rebuild + cache rewarm — used while
  /// verifying the view before the one-week cache is trusted.
  Future<GamebaseEventView?> getEventView(
    String name, {
    String? site,
    String? slug,
    bool refresh = false,
  }) async {
    try {
      final trimmedSite = site?.trim();
      final trimmedSlug = slug?.trim();
      final response = await _dio.get(
        '$_baseUrl/api/event',
        queryParameters: {
          'name': name,
          if (trimmedSite != null && trimmedSite.isNotEmpty)
            'site': trimmedSite,
          if (trimmedSlug != null && trimmedSlug.isNotEmpty)
            'slug': trimmedSlug,
          if (refresh) 'refresh': true,
        },
        options: Options(headers: _headers),
      );

      final body = response.data;
      if (body is! Map) return null;
      final data = body['data'];
      if (data is! Map) return null;
      return GamebaseEventView.fromData(Map<String, dynamic>.from(data));
    } on DioException catch (e) {
      // 404 = event not present in the gamebase. Treat as "no view".
      if (e.response?.statusCode == 404) return null;
      rethrow;
    }
  }

  Future<GamebaseGlobalSearchResponse> globalSearch({
    required String query,
    List<String>? resources,
    int pageNumber = 1,
    int pageSize = 20,
    String? result,
    String? color,
    String? timeControl,
    int? yearFrom,
    int? yearTo,
    int? ratingFrom,
    int? ratingTo,
    bool? isOnline,
    String? event,
  }) async {
    try {
      final queryParams = {
        'q': query,
        'pageNumber': pageNumber,
        'pageSize': pageSize,
        if (resources != null) 'resources': resources,
        if (result != null) 'result': result,
        if (color != null) 'color': color,
        if (timeControl != null) 'timeControl': timeControl,
        if (yearFrom != null) 'yearFrom': yearFrom,
        if (yearTo != null) 'yearTo': yearTo,
        if (ratingFrom != null) 'ratingFrom': ratingFrom,
        if (ratingTo != null) 'ratingTo': ratingTo,
        if (isOnline != null) 'isOnline': isOnline,
        if (event != null) 'event': event,
      };

      if (kDebugMode) {
        debugPrint(
          '[GamebaseRepository] globalSearch: q="$query" page=$pageNumber',
        );
      }

      final response = await _dio.get(
        '$_baseUrl/api/search',
        queryParameters: queryParams,
        options: Options(headers: _headers),
      );

      final data = response.data;
      if (data is! Map) {
        throw Exception('Unexpected response format');
      }
      return GamebaseGlobalSearchResponse.fromJson(
        Map<String, dynamic>.from(data),
      );
    } on DioException catch (e) {
      if (kDebugMode) {
        debugPrint('[GamebaseRepository] globalSearch DioException:');
        debugPrint('  Status: ${e.response?.statusCode}');
        debugPrint('  Message: ${e.message}');
        debugPrint('  Response: ${e.response?.data}');
      }
      throw Exception(
        'Failed to perform global search: ${e.response?.statusCode ?? 'network error'} - ${e.message}',
      );
    } catch (e) {
      throw Exception('Failed to perform global search: $e');
    }
  }

  Future<GamebaseEventSearchResponse> searchEvents({
    required String query,
    int pageNumber = 1,
    int pageSize = 20,
    String? sort,
    String? result,
    String? color,
    String? timeControl,
    int? yearFrom,
    int? yearTo,
    int? ratingFrom,
    int? ratingTo,
    bool? isOnline,
  }) async {
    try {
      final queryParams = {
        'q': query,
        'pageNumber': pageNumber,
        'pageSize': pageSize,
        if (sort != null) 'sort': sort,
        if (result != null) 'result': result,
        if (color != null) 'color': color,
        if (timeControl != null) 'timeControl': timeControl,
        if (yearFrom != null) 'yearFrom': yearFrom,
        if (yearTo != null) 'yearTo': yearTo,
        if (ratingFrom != null) 'ratingFrom': ratingFrom,
        if (ratingTo != null) 'ratingTo': ratingTo,
        if (isOnline != null) 'isOnline': isOnline,
      };

      final response = await _dio.get(
        '$_baseUrl/api/search/events',
        queryParameters: queryParams,
        options: Options(headers: _headers),
      );

      final data = response.data;
      if (data is! Map) {
        throw Exception('Unexpected response format');
      }
      final parsed = GamebaseEventSearchResponse.fromJson(
        Map<String, dynamic>.from(data),
      );
      if (parsed.events.any((e) => e.playerMatchCount != null)) {
        _filesEventsExactly = true;
      }
      return parsed;
    } on DioException catch (e) {
      if (kDebugMode) {
        debugPrint('[GamebaseRepository] searchEvents DioException:');
        debugPrint('  Status: ${e.response?.statusCode}');
        debugPrint('  Message: ${e.message}');
        debugPrint('  Response: ${e.response?.data}');
      }
      throw Exception(
        'Failed to search events: ${e.response?.statusCode ?? 'network error'} - ${e.message}',
      );
    } catch (e) {
      throw Exception('Failed to search events: $e');
    }
  }

  /// Fetch events for a specific player using player-id scoped aggregation.
  /// Maps to GET /api/player/{playerId}/events.
  ///
  /// [pageNumber] is 0-indexed, matching the other player endpoints.
  Future<GamebaseEventSearchResponse> getPlayerEvents({
    required String playerId,
    String? q,
    String color = 'all',
    String? timeControl,
    String? outcome,
    String? eco,
    String? opening,
    String? variation,
    String? event,
    String? site,
    String? dateFrom,
    String? dateTo,
    String? opponentId,
    int? ratingFrom,
    int? ratingTo,
    bool? isOnline,
    int pageNumber = 0,
    int pageSize = 24,
  }) async {
    final queryParams = <String, dynamic>{
      'color': color,
      if (q != null && q.isNotEmpty) 'q': q,
      'pageNumber': pageNumber,
      'pageSize': pageSize,
      if (timeControl != null) 'timeControl': timeControl,
      if (outcome != null) 'outcome': outcome,
      if (eco != null) 'eco': eco,
      if (opening != null) 'opening': opening,
      if (variation != null) 'variation': variation,
      if (event != null) 'event': event,
      if (site != null) 'site': site,
      if (dateFrom != null) 'dateFrom': dateFrom,
      if (dateTo != null) 'dateTo': dateTo,
      if (opponentId != null) 'opponentId': opponentId,
      if (ratingFrom != null) 'ratingFrom': ratingFrom,
      if (ratingTo != null) 'ratingTo': ratingTo,
      if (isOnline != null) 'isOnline': isOnline,
    };

    if (kDebugMode) {
      debugPrint(
        '[GamebaseRepository] getPlayerEvents: playerId=$playerId filters=$queryParams',
      );
    }

    try {
      final response = await _dio.get(
        '$_baseUrl/api/player/$playerId/events',
        queryParameters: queryParams,
        options: Options(headers: _headers),
      );

      final data = response.data;
      if (data is! Map) {
        throw Exception('Unexpected response format');
      }
      return GamebaseEventSearchResponse.fromJson(
        Map<String, dynamic>.from(data),
      );
    } on DioException catch (e) {
      if (kDebugMode) {
        debugPrint('[GamebaseRepository] getPlayerEvents DioException:');
        debugPrint('  Status: ${e.response?.statusCode}');
        debugPrint('  Message: ${e.message}');
        debugPrint('  Response: ${e.response?.data}');
      }
      throw Exception(
        'Failed to load player events: ${e.response?.statusCode ?? 'network error'} - ${e.message}',
      );
    } catch (e) {
      throw Exception('Failed to load player events: $e');
    }
  }

  /// Fetch games for a specific player with server-side filtering.
  /// Maps to GET /api/player/{playerId}/games.
  ///
  /// [pageNumber] is 0-indexed (unlike globalSearch which is 1-indexed).
  /// [outcome] uses 'win'/'loss'/'draw' (player perspective, not W/B/D).
  Future<Map<String, dynamic>> getPlayerGames({
    required String playerId,
    String? q,
    String color = 'all',
    String? timeControl,
    String? outcome,
    String? eco,
    String? opening,
    String? variation,
    String? event,
    String? site,
    String? dateFrom,
    String? dateTo,
    String? opponentId,
    int? ratingFrom,
    int? ratingTo,
    bool? isOnline,
    int pageNumber = 0,
    int pageSize = 100,
    bool includeData = false,
  }) async {
    final queryParams = <String, dynamic>{
      'color': color,
      if (q != null && q.isNotEmpty) 'q': q,
      'pageNumber': pageNumber,
      'pageSize': pageSize,
      if (includeData) 'includeData': true,
      if (timeControl != null) 'timeControl': timeControl,
      if (outcome != null) 'outcome': outcome,
      if (eco != null) 'eco': eco,
      if (opening != null) 'opening': opening,
      if (variation != null) 'variation': variation,
      if (event != null) 'event': event,
      if (site != null) 'site': site,
      if (dateFrom != null) 'dateFrom': dateFrom,
      if (dateTo != null) 'dateTo': dateTo,
      if (opponentId != null) 'opponentId': opponentId,
      if (ratingFrom != null) 'ratingFrom': ratingFrom,
      if (ratingTo != null) 'ratingTo': ratingTo,
      if (isOnline != null) 'isOnline': isOnline,
    };

    if (kDebugMode) {
      debugPrint(
        '[GamebaseRepository] getPlayerGames: playerId=$playerId filters=$queryParams',
      );
    }

    final response = await _dio.get(
      '$_baseUrl/api/player/$playerId/games',
      queryParameters: queryParams,
      options: Options(headers: _headers),
    );

    return Map<String, dynamic>.from(response.data);
  }

  Future<Map<String, dynamic>> getMemorialPlayerGames({
    required String sourceIdentity,
    String? q,
    String color = 'all',
    String? timeControl,
    String? outcome,
    String? eco,
    String? opening,
    String? variation,
    String? event,
    String? site,
    String? dateFrom,
    String? dateTo,
    String? opponentId,
    int? ratingFrom,
    int? ratingTo,
    bool? isOnline,
    int pageNumber = 0,
    int pageSize = 100,
    bool includeData = false,
  }) async {
    final queryParams = <String, dynamic>{
      'color': color,
      if (q != null && q.isNotEmpty) 'q': q,
      'pageNumber': pageNumber,
      'pageSize': pageSize,
      if (includeData) 'includeData': true,
      if (timeControl != null) 'timeControl': timeControl,
      if (outcome != null) 'outcome': outcome,
      if (eco != null) 'eco': eco,
      if (opening != null) 'opening': opening,
      if (variation != null) 'variation': variation,
      if (event != null) 'event': event,
      if (site != null) 'site': site,
      if (dateFrom != null) 'dateFrom': dateFrom,
      if (dateTo != null) 'dateTo': dateTo,
      if (opponentId != null) 'opponentId': opponentId,
      if (ratingFrom != null) 'ratingFrom': ratingFrom,
      if (ratingTo != null) 'ratingTo': ratingTo,
      if (isOnline != null) 'isOnline': isOnline,
    };
    final response = await _dio.get(
      '$_baseUrl/api/player/memorial/${Uri.encodeComponent(sourceIdentity)}'
      '/games',
      queryParameters: queryParams,
      options: Options(headers: _headers),
    );
    return Map<String, dynamic>.from(response.data);
  }

  /// Fetch exact aggregated stats for a specific player with server-side filters.
  /// Maps to GET /api/player/{playerId}/stats.
  Future<Map<String, dynamic>> getPlayerStats({
    required String playerId,
    String? q,
    String color = 'all',
    String? timeControl,
    String? outcome,
    String? eco,
    String? opening,
    String? variation,
    String? event,
    String? site,
    String? dateFrom,
    String? dateTo,
    String? opponentId,
    int? ratingFrom,
    int? ratingTo,
    bool? isOnline,
  }) async {
    final queryParams = <String, dynamic>{
      'color': color,
      if (q != null && q.isNotEmpty) 'q': q,
      if (timeControl != null) 'timeControl': timeControl,
      if (outcome != null) 'outcome': outcome,
      if (eco != null) 'eco': eco,
      if (opening != null) 'opening': opening,
      if (variation != null) 'variation': variation,
      if (event != null) 'event': event,
      if (site != null) 'site': site,
      if (dateFrom != null) 'dateFrom': dateFrom,
      if (dateTo != null) 'dateTo': dateTo,
      if (opponentId != null) 'opponentId': opponentId,
      if (ratingFrom != null) 'ratingFrom': ratingFrom,
      if (ratingTo != null) 'ratingTo': ratingTo,
      if (isOnline != null) 'isOnline': isOnline,
    };

    final response = await _dio.get(
      '$_baseUrl/api/player/$playerId/stats',
      queryParameters: queryParams,
      options: Options(headers: _headers),
    );

    return Map<String, dynamic>.from(response.data);
  }

  /// Fetch exact reviewed-source statistics for a Memorial player. This path
  /// never falls back to a name or mutates the ordinary player stats cache.
  Future<Map<String, dynamic>> getMemorialPlayerStats({
    required String sourceIdentity,
    String? q,
    String color = 'all',
    String? timeControl,
    String? outcome,
    String? eco,
    String? opening,
    String? variation,
    String? event,
    String? site,
    String? dateFrom,
    String? dateTo,
    String? opponentId,
    int? ratingFrom,
    int? ratingTo,
    bool? isOnline,
  }) async {
    final queryParams = <String, dynamic>{
      'color': color,
      if (q != null && q.isNotEmpty) 'q': q,
      if (timeControl != null) 'timeControl': timeControl,
      if (outcome != null) 'outcome': outcome,
      if (eco != null) 'eco': eco,
      if (opening != null) 'opening': opening,
      if (variation != null) 'variation': variation,
      if (event != null) 'event': event,
      if (site != null) 'site': site,
      if (dateFrom != null) 'dateFrom': dateFrom,
      if (dateTo != null) 'dateTo': dateTo,
      if (opponentId != null) 'opponentId': opponentId,
      if (ratingFrom != null) 'ratingFrom': ratingFrom,
      if (ratingTo != null) 'ratingTo': ratingTo,
      if (isOnline != null) 'isOnline': isOnline,
    };
    final response = await _dio.get(
      '$_baseUrl/api/player/memorial/${Uri.encodeComponent(sourceIdentity)}'
      '/stats',
      queryParameters: queryParams,
      options: Options(headers: _headers),
    );
    return Map<String, dynamic>.from(response.data);
  }

  /// Start or reuse a backend-built player opening tree.
  Future<Map<String, dynamic>> startPlayerOpeningTreeBuild({
    required String playerId,
    int maxPly = 24,
    bool forceRebuild = false,
  }) async {
    final response = await _dio.post(
      '$_baseUrl/api/player/$playerId/opening-tree/build',
      data: <String, dynamic>{'maxPly': maxPly, 'forceRebuild': forceRebuild},
      options: Options(headers: _headers),
    );
    return Map<String, dynamic>.from(response.data);
  }

  Future<Map<String, dynamic>> startMemorialOpeningTreeBuild({
    required String sourceIdentity,
    int maxPly = 24,
    bool forceRebuild = false,
  }) async {
    final response = await _dio.post(
      '$_baseUrl/api/player/memorial/${Uri.encodeComponent(sourceIdentity)}'
      '/opening-tree/build',
      data: <String, dynamic>{'maxPly': maxPly, 'forceRebuild': forceRebuild},
      options: Options(headers: _headers),
    );
    return Map<String, dynamic>.from(response.data);
  }

  /// Poll the backend player opening tree build status.
  Future<Map<String, dynamic>> getPlayerOpeningTreeStatus({
    required String playerId,
    required String treeId,
  }) async {
    final response = await _dio.get(
      '$_baseUrl/api/player/$playerId/opening-tree/status',
      queryParameters: <String, dynamic>{'treeId': treeId},
      options: Options(headers: _headers),
    );
    return Map<String, dynamic>.from(response.data);
  }

  Future<Map<String, dynamic>> getMemorialOpeningTreeStatus({
    required String sourceIdentity,
    required String treeId,
  }) async {
    final response = await _dio.get(
      '$_baseUrl/api/player/memorial/${Uri.encodeComponent(sourceIdentity)}'
      '/opening-tree/status',
      queryParameters: <String, dynamic>{'treeId': treeId},
      options: Options(headers: _headers),
    );
    return Map<String, dynamic>.from(response.data);
  }

  /// Download a ready backend player opening tree.
  ///
  /// Returns `null` when the backend responds with HTTP 202, meaning the tree is
  /// still being prepared.
  Future<Map<String, dynamic>?> getPlayerOpeningTree({
    required String playerId,
    required String treeId,
  }) async {
    try {
      final response = await _dio.get(
        '$_baseUrl/api/player/$playerId/opening-tree',
        queryParameters: <String, dynamic>{'treeId': treeId},
        options: Options(headers: _headers),
      );
      if (response.statusCode == 202) return null;
      return Map<String, dynamic>.from(response.data);
    } on DioException catch (e) {
      if (e.response?.statusCode == 202) return null;
      rethrow;
    }
  }

  Future<Map<String, dynamic>?> getMemorialOpeningTree({
    required String sourceIdentity,
    required String treeId,
  }) async {
    try {
      final response = await _dio.get(
        '$_baseUrl/api/player/memorial/${Uri.encodeComponent(sourceIdentity)}'
        '/opening-tree',
        queryParameters: <String, dynamic>{'treeId': treeId},
        options: Options(headers: _headers),
      );
      if (response.statusCode == 202) return null;
      return Map<String, dynamic>.from(response.data);
    } on DioException catch (e) {
      if (e.response?.statusCode == 202) return null;
      rethrow;
    }
  }

  /// The request [getPositionGames] puts on the wire for these arguments:
  /// a POST of the body to `/games/query` when the move line survives
  /// sanitization, otherwise a GET of the same map to `/games`.
  ///
  /// Anything that caches position-games pages keys them by this, so a page
  /// is only ever reused for a request that is byte-for-byte the same.
  GamebaseWireRequest positionGamesRequest({
    required String fen,
    List<String> moves = const [],
    String? uci,
    TimeControl? timeControl,
    String? playerId,
    String? color,
    String? result,
    int? minRating,
    int? maxRating,
    int? yearFrom,
    int? yearTo,
    GamebaseSortField? sortBy,
    GamebaseSortDirection? sortDirection,
    bool? isOnline,
    int notationPlies = 0,
    int pageNumber = 0,
    int pageSize = 20,
  }) {
    final body = buildPositionGamesQueryBody(
      fen: fen,
      moves: moves,
      uci: uci,
      timeControl: timeControl,
      playerId: playerId,
      color: color,
      result: result,
      minRating: minRating,
      maxRating: maxRating,
      yearFrom: yearFrom,
      yearTo: yearTo,
      sortBy: sortBy,
      sortDirection: sortDirection,
      isOnline: isOnline,
      notationPlies: notationPlies,
      pageNumber: pageNumber,
      pageSize: pageSize,
    );
    final normalizedMoves = (body['moves'] as List?) ?? const [];
    return normalizedMoves.isNotEmpty
        ? GamebaseWireRequest(
            method: 'POST',
            url: '$_baseUrl/api/game-position/games/query',
            payload: body,
          )
        : GamebaseWireRequest(
            method: 'GET',
            url: '$_baseUrl/api/game-position/games',
            payload: body,
          );
  }

  /// The request [getFenPositionGames] puts on the wire for these arguments.
  GamebaseWireRequest fenPositionGamesRequest({
    required String fen,
    String? uci,
    TimeControl? timeControl,
    String? playerId,
    String? color,
    String? result,
    int? minRating,
    int? maxRating,
    int? yearFrom,
    int? yearTo,
    String? onDate,
    GamebaseSortField? sortBy,
    GamebaseSortDirection? sortDirection,
    bool? isOnline,
    int notationPlies = 0,
    int pageNumber = 0,
    int pageSize = 20,
  }) {
    return GamebaseWireRequest(
      method: 'GET',
      url: '$_baseUrl/api/game-position/fen/games',
      payload: buildFenPositionGamesQueryParameters(
        fen: fen,
        uci: uci,
        timeControl: timeControl,
        playerId: playerId,
        color: color,
        result: result,
        minRating: minRating,
        maxRating: maxRating,
        yearFrom: yearFrom,
        yearTo: yearTo,
        onDate: onDate,
        sortBy: sortBy,
        sortDirection: sortDirection,
        isOnline: isOnline,
        notationPlies: notationPlies,
        pageNumber: pageNumber,
        pageSize: pageSize,
      ),
    );
  }

  /// List example games for a given position (and optionally a specific move from that position).
  ///
  /// Pagination is 0-indexed per the API spec for this endpoint.
  ///
  /// [notationPlies] (1–20) asks the backend to include a `continuation`
  /// UCI-move slice per row, starting from the queried position. `0` (default)
  /// omits it.
  Future<GamebaseSearchQueryResponse> getPositionGames({
    required String fen,
    List<String> moves = const [],
    String? uci,
    TimeControl? timeControl,
    String? playerId,
    String? color,
    String? result,
    int? minRating,
    int? maxRating,
    int? yearFrom,
    int? yearTo,
    GamebaseSortField? sortBy,
    GamebaseSortDirection? sortDirection,
    bool? isOnline,
    int notationPlies = 0,
    int pageNumber = 0,
    int pageSize = 20,
  }) async {
    try {
      final request = positionGamesRequest(
        fen: fen,
        moves: moves,
        uci: uci,
        timeControl: timeControl,
        playerId: playerId,
        color: color,
        result: result,
        minRating: minRating,
        maxRating: maxRating,
        yearFrom: yearFrom,
        yearTo: yearTo,
        sortBy: sortBy,
        sortDirection: sortDirection,
        isOnline: isOnline,
        notationPlies: notationPlies,
        pageNumber: pageNumber,
        pageSize: pageSize,
      );
      final normalizedMoves = (request.payload['moves'] as List?) ?? const [];

      if (kDebugMode &&
          moves.isNotEmpty &&
          normalizedMoves.length != moves.length) {
        debugPrint(
          '[GamebaseRepository] Dropping mismatched move path for games query',
        );
      }

      final response = request.method == 'POST'
          ? await _dio.post(
              request.url,
              data: request.payload,
              options: Options(headers: _headers),
            )
          : await _dio.get(
              request.url,
              queryParameters: request.payload,
              options: Options(headers: _headers),
            );

      final data = response.data;
      if (data is! Map) {
        throw Exception('Unexpected response format');
      }
      return GamebaseSearchQueryResponse.fromJson(
        Map<String, dynamic>.from(data),
      );
    } catch (e) {
      throw Exception('Failed to load position games: $e');
    }
  }

  /// List games containing the exact FEN position, independent of move order.
  ///
  /// Uses the FEN-specific endpoint so pasted/custom positions can be searched
  /// directly without requiring a move aggregate or next-move selection. Filter
  /// and sort surface mirrors `getPositionGames` — see the OpenAPI spec for
  /// `/api/game-position/fen/games` (and the POST `/query` variant for
  /// multi-key sort via `orderBy`).
  Future<GamebaseSearchQueryResponse> getFenPositionGames({
    required String fen,
    String? uci,
    TimeControl? timeControl,
    String? playerId,
    String? color,
    String? result,
    int? minRating,
    int? maxRating,
    int? yearFrom,
    int? yearTo,
    GamebaseSortField? sortBy,
    GamebaseSortDirection? sortDirection,
    bool? isOnline,
    int notationPlies = 0,
    int pageNumber = 0,
    int pageSize = 20,
  }) async {
    try {
      final request = fenPositionGamesRequest(
        fen: fen,
        uci: uci,
        timeControl: timeControl,
        playerId: playerId,
        color: color,
        result: result,
        minRating: minRating,
        maxRating: maxRating,
        yearFrom: yearFrom,
        yearTo: yearTo,
        sortBy: sortBy,
        sortDirection: sortDirection,
        isOnline: isOnline,
        notationPlies: notationPlies,
        pageNumber: pageNumber,
        pageSize: pageSize,
      );
      return await _fetchFenPositionGames(request);
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        return GamebaseSearchQueryResponse(
          status: 'success',
          data: const [],
          metadata: GamebasePaginationMetadata(
            pageNumber: pageNumber,
            pageSize: pageSize,
            hasMoreValue: false,
          ),
        );
      }
      throw Exception('Failed to load FEN position games: $e');
    } catch (e) {
      throw Exception('Failed to load FEN position games: $e');
    }
  }

  /// Finished games that reached the FEN on the given UTC game date.
  Future<GamebaseSearchQueryResponse> getFinishedFenPositionGamesOnDate({
    required String fen,
    required String onDate,
    required int pageNumber,
  }) => _fetchFenPositionGames(
    fenPositionGamesRequest(fen: fen, onDate: onDate, pageNumber: pageNumber),
  );

  Future<GamebaseSearchQueryResponse> _fetchFenPositionGames(
    GamebaseWireRequest request,
  ) async {
    final response = await _dio.get(
      request.url,
      queryParameters: request.payload,
      options: Options(headers: _headers),
    );
    final data = response.data;
    if (data is! Map) throw Exception('Unexpected response format');
    return GamebaseSearchQueryResponse.fromJson(
      Map<String, dynamic>.from(data),
    );
  }

  /// The same ChessEver player export used by desktop Prepare. An unavailable
  /// export stays an error rather than falling back to costly paged game JSON.
  /// [dateFrom] is an inclusive lower bound on Gamebase's stored game date.
  Future<GamebasePlayerPgnExport?> getPlayerGamesPgn({
    required String playerId,
    String? fideId,
    DateTime? dateFrom,
    CancelToken? cancelToken,
  }) async {
    final fide = fideId?.trim();
    final path = fide != null && fide.isNotEmpty
        ? '/api/player/fide/${Uri.encodeComponent(fide)}/games.pgn'
        : '/api/player/${Uri.encodeComponent(playerId)}/games.pgn';
    try {
      final response = await _dio.get<String>(
        '$_baseUrl$path',
        queryParameters: {
          if (dateFrom != null) 'dateFrom': dateFrom.toUtc().toIso8601String(),
        },
        cancelToken: cancelToken,
        options: Options(
          headers: {
            ..._headers,
            'Accept': 'application/x-chess-pgn, text/plain, */*',
          },
          receiveTimeout: const Duration(minutes: 5),
          responseType: ResponseType.plain,
        ),
      );
      return GamebasePlayerPgnExport(
        pgn: response.data ?? '',
        gameCount:
            int.tryParse(response.headers.value('x-game-count') ?? '') ?? 0,
        cacheStatus: response.headers.value('x-pgn-cache'),
      );
    } on DioException catch (error) {
      if (const [403, 404, 405, 501].contains(error.response?.statusCode)) {
        return null;
      }
      rethrow;
    }
  }

  /// Fetch a Lichess or Chess.com account as one server-cached PGN snapshot,
  /// the same endpoint desktop Prep uses.
  ///
  /// The server keeps a shared snapshot per account and selection, refreshes
  /// it on a schedule, and revalidates a stale one on request. A cold account
  /// answers 202 while it is prepared; that surfaces as
  /// [GamebaseExternalPlayerPgnPreparingException] so the caller can poll.
  /// [cadence] `frequent` asks the server to keep this snapshot fresher than
  /// the daily default (the user's own accounts). Older servers ignore it.
  /// [getExternalPlayerGamesPgn], with the 200's body as a byte stream:
  /// its headers (`X-Game-Count`, `ETag`, `X-PGN-Snapshot`) are read before
  /// the first game, and the games are written batch by batch as they
  /// arrive (import contract 4.2). A 202 is read whole and thrown as
  /// [GamebaseExternalPlayerPgnPreparingException], as before.
  Future<GamebasePlayerPgnStream?> openExternalPlayerGamesPgn({
    required GamebaseExternalPlayerSource source,
    required String username,
    bool refresh = false,
    int? sinceMs,
    int? dateFromMs,
    int? untilMs,
    Set<String> timeControls = const {},
    String? cadence,
    CancelToken? cancelToken,
  }) async {
    final cleanUsername = username.trim();
    if (cleanUsername.isEmpty) return null;
    try {
      final response = await _dio.get<ResponseBody>(
        '$_baseUrl/api/player/${source.apiPathSegment}/'
        '${Uri.encodeComponent(cleanUsername)}/games.pgn',
        cancelToken: cancelToken,
        queryParameters: <String, dynamic>{
          if (refresh) 'refresh': 'true',
          'prepare': 'true',
          if (sinceMs != null && sinceMs >= 0) 'since': sinceMs,
          if (dateFromMs != null) 'dateFrom': dateFromMs,
          if (untilMs != null) 'until': untilMs,
          if (timeControls.isNotEmpty)
            'timeControls': (timeControls.toList()..sort()).join(','),
          if (cadence != null && cadence.isNotEmpty) 'cadence': cadence,
        },
        options: Options(
          headers: <String, String>{
            ..._headers,
            'Accept': 'application/x-chess-pgn, text/plain, */*',
          },
          receiveTimeout: const Duration(minutes: 5),
          responseType: ResponseType.stream,
        ),
      );
      final body = response.data;
      if (response.statusCode == 202 ||
          response.headers.value('x-pgn-cache')?.toLowerCase() == 'warming') {
        final text = body == null
            ? ''
            : await utf8.decodeStream(body.stream.cast<List<int>>());
        final retryAfterSeconds =
            int.tryParse(response.headers.value('retry-after') ?? '') ?? 15;
        final progress = _parseExternalPlayerPgnWarmProgress(text);
        throw GamebaseExternalPlayerPgnPreparingException(
          retryAfter: Duration(seconds: retryAfterSeconds.clamp(1, 60)),
          preparedGameCount: progress.preparedGameCount,
          expectedGameCount: progress.expectedGameCount,
          expectedIsEstimate: progress.expectedIsEstimate,
          monthsDone: progress.monthsDone,
          monthsTotal: progress.monthsTotal,
          queueAhead: progress.queueAhead,
          queued: progress.queued,
        );
      }
      return GamebasePlayerPgnStream(
        body: body?.stream.cast<List<int>>() ?? const Stream.empty(),
        gameCount: int.tryParse(response.headers.value('x-game-count') ?? ''),
        etag: response.headers.value('etag'),
        cacheStatus: response.headers.value('x-pgn-cache'),
        snapshotStatus: response.headers.value('x-pgn-snapshot'),
        filterVersion: response.headers.value('x-pgn-filter-version'),
      );
    } on DioException catch (e) {
      final statusCode = e.response?.statusCode;
      if (statusCode == 403 || statusCode == 405 || statusCode == 501) {
        return null;
      }
      rethrow;
    }
  }

  Future<GamebasePlayerPgnExport?> getExternalPlayerGamesPgn({
    required GamebaseExternalPlayerSource source,
    required String username,
    bool refresh = false,
    bool prepare = true,
    int? sinceMs,
    int? dateFromMs,
    int? untilMs,
    Set<String> timeControls = const {},
    String? cadence,
    Duration? receiveTimeout,
    CancelToken? cancelToken,
  }) async {
    final cleanUsername = username.trim();
    if (cleanUsername.isEmpty) return null;

    try {
      final path =
          '$_baseUrl/api/player/${source.apiPathSegment}/'
          '${Uri.encodeComponent(cleanUsername)}/games.pgn';
      final response = await _dio.get<String>(
        path,
        cancelToken: cancelToken,
        queryParameters: <String, dynamic>{
          if (refresh) 'refresh': 'true',
          if (prepare) 'prepare': 'true',
          if (sinceMs != null && sinceMs >= 0) 'since': sinceMs,
          if (dateFromMs != null) 'dateFrom': dateFromMs,
          if (untilMs != null) 'until': untilMs,
          if (timeControls.isNotEmpty)
            'timeControls': (timeControls.toList()..sort()).join(','),
          if (cadence != null && cadence.isNotEmpty) 'cadence': cadence,
        },
        options: Options(
          headers: <String, String>{
            ..._headers,
            'Accept': 'application/x-chess-pgn, text/plain, */*',
          },
          receiveTimeout: receiveTimeout ?? const Duration(minutes: 5),
          responseType: ResponseType.plain,
        ),
      );

      if (response.statusCode == 202 ||
          response.headers.value('x-pgn-cache')?.toLowerCase() == 'warming') {
        final retryAfterSeconds =
            int.tryParse(response.headers.value('retry-after') ?? '') ?? 15;
        final progress = _parseExternalPlayerPgnWarmProgress(response.data);
        throw GamebaseExternalPlayerPgnPreparingException(
          retryAfter: Duration(seconds: retryAfterSeconds.clamp(1, 60)),
          preparedGameCount: progress.preparedGameCount,
          expectedGameCount: progress.expectedGameCount,
          expectedIsEstimate: progress.expectedIsEstimate,
          monthsDone: progress.monthsDone,
          monthsTotal: progress.monthsTotal,
          queueAhead: progress.queueAhead,
          queued: progress.queued,
        );
      }

      return GamebasePlayerPgnExport(
        pgn: response.data ?? '',
        gameCount:
            int.tryParse(response.headers.value('x-game-count') ?? '') ?? 0,
        cacheStatus: response.headers.value('x-pgn-cache'),
        snapshotStatus: response.headers.value('x-pgn-snapshot'),
        filterVersion: response.headers.value('x-pgn-filter-version'),
      );
    } on DioException catch (e) {
      final statusCode = e.response?.statusCode;
      if (statusCode == 403 || statusCode == 405 || statusCode == 501) {
        return null;
      }
      rethrow;
    }
  }
}

/// A server PGN export whose games are still arriving.
class GamebasePlayerPgnStream {
  const GamebasePlayerPgnStream({
    required this.body,
    this.gameCount,
    this.etag,
    this.cacheStatus,
    this.snapshotStatus,
    this.filterVersion,
  });

  final Stream<List<int>> body;

  /// `X-Game-Count`, sent before the body: the games the body holds.
  final int? gameCount;

  /// The snapshot's identity: a resume with the same one skips the games
  /// it already read.
  final String? etag;
  final String? cacheStatus;
  final String? snapshotStatus;
  final String? filterVersion;
}

/// One server PGN export of a player's games.
class GamebasePlayerPgnExport {
  const GamebasePlayerPgnExport({
    required this.pgn,
    required this.gameCount,
    this.cacheStatus,
    this.snapshotStatus,
    this.filterVersion,
  });

  final String pgn;
  final int gameCount;

  /// `hit` when the server's snapshot was already current.
  final String? cacheStatus;

  /// `delta` when [pgn] only holds games newer than the request's `since`.
  final String? snapshotStatus;

  /// `1` once the server honours time-control and date selections.
  final String? filterVersion;
}

typedef ExternalPlayerPgnWarmProgress = ({
  int? preparedGameCount,
  int? expectedGameCount,
  bool expectedIsEstimate,
  int? monthsDone,
  int? monthsTotal,
  int? queueAhead,
  bool queued,
});

const ExternalPlayerPgnWarmProgress _noWarmProgress = (
  preparedGameCount: null,
  expectedGameCount: null,
  expectedIsEstimate: false,
  monthsDone: null,
  monthsTotal: null,
  queueAhead: null,
  queued: false,
);

/// A 202's counts. Gamebase 1.x adds, all optional: `progress.monthsDone`
/// and `monthsTotal`, `progress.expectedGameCountKind: "about"`, and a
/// top-level `queueAhead` (0 running, null unknown). `progress: null` is a
/// job still waiting in the server's queue.
@visibleForTesting
ExternalPlayerPgnWarmProgress parseExternalPlayerPgnWarmProgress(
  String? body,
) => _parseExternalPlayerPgnWarmProgress(body);

ExternalPlayerPgnWarmProgress _parseExternalPlayerPgnWarmProgress(
  String? body,
) {
  try {
    final decoded = jsonDecode(body ?? '');
    if (decoded is! Map) return _noWarmProgress;
    int? count(Object? value) => value is int && value >= 0 ? value : null;
    final progress = decoded['progress'];
    final queueAhead = count(decoded['queueAhead']);
    if (progress is! Map) {
      return (
        preparedGameCount: null,
        expectedGameCount: null,
        expectedIsEstimate: false,
        monthsDone: null,
        monthsTotal: null,
        queueAhead: queueAhead,
        queued: decoded.containsKey('progress'),
      );
    }
    final done = count(progress['monthsDone']);
    final total = count(progress['monthsTotal']);
    final months = done != null && total != null && total > 0 && done <= total;
    return (
      preparedGameCount: count(progress['preparedGameCount']),
      expectedGameCount: count(progress['expectedGameCount']),
      expectedIsEstimate: progress['expectedGameCountKind'] == 'about',
      monthsDone: months ? done : null,
      monthsTotal: months ? total : null,
      queueAhead: queueAhead,
      queued: false,
    );
  } on FormatException {
    return _noWarmProgress;
  }
}

/// The server is still preparing an account's snapshot; ask again after
/// [retryAfter].
class GamebaseExternalPlayerPgnPreparingException implements Exception {
  const GamebaseExternalPlayerPgnPreparingException({
    required this.retryAfter,
    this.preparedGameCount,
    this.expectedGameCount,
    this.expectedIsEstimate = false,
    this.monthsDone,
    this.monthsTotal,
    this.queueAhead,
    this.queued = false,
  });

  final Duration retryAfter;
  final int? preparedGameCount;
  final int? expectedGameCount;

  /// The server marked [expectedGameCount] as an estimate.
  final bool expectedIsEstimate;
  final int? monthsDone;
  final int? monthsTotal;

  /// Downloads ahead of this one on the server; 0 while it runs.
  final int? queueAhead;

  /// Still waiting in the server's queue (`progress: null`).
  final bool queued;

  @override
  String toString() => 'External player PGN cache is being prepared.';
}

enum GamebaseExternalPlayerSource {
  lichess,
  chesscom;

  String get apiPathSegment => name;

  String get label => switch (this) {
    GamebaseExternalPlayerSource.lichess => 'Lichess',
    GamebaseExternalPlayerSource.chesscom => 'Chess.com',
  };
}

/// Games that live on the device rather than the server (My Prep's
/// downloaded Lichess and Chess.com games, and trees built from a Library
/// database or a collection) and are reached through the same explorer and
/// board paths as server games. Their ids carry a `prep:` prefix the server
/// never issues, so a lookup that matches nothing here still goes to the
/// server.
abstract final class GamebaseLocalGames {
  static const String idPrefix = 'prep:';

  static GamebaseGameWithPgn? Function(String id)? gameResolver;

  /// Answers a position's games page off the UI isolate, or null when the
  /// id is not a device-local one this app knows.
  static Future<GamebaseSearchQueryResponse>? Function(
    GamebaseLocalPositionQuery query,
  )?
  positionResolver;

  static bool isLocalId(String? id) => id?.startsWith(idPrefix) ?? false;
}

/// The parts of an explorer games request a device-local source answers.
@immutable
class GamebaseLocalPositionQuery {
  const GamebaseLocalPositionQuery({
    required this.playerId,
    required this.fen,
    this.uci,
    this.color,
    this.timeControl,
    this.pageNumber = 0,
    this.pageSize = 20,
    this.sortBy = GamebaseSortField.date,
    this.sortDirection = GamebaseSortDirection.desc,
  });

  final String playerId;
  final String fen;
  final String? uci;
  final String? color;
  final TimeControl? timeControl;
  final int pageNumber;
  final int pageSize;
  final GamebaseSortField sortBy;
  final GamebaseSortDirection sortDirection;
}

final gamebaseRepositoryProvider = Provider<GamebaseRepository>((ref) {
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );
  // Dio's own adapter drops an idle connection after 3 s, so a reader who
  // pauses between taps pays a fresh TCP + TLS handshake (100-300 ms on a
  // phone) on the next explorer request. A minute of idle keep-alive covers
  // ordinary reading pauses; the socket still closes the moment the server
  // closes its end.
  dio.httpClientAdapter = IOHttpClientAdapter(
    createHttpClient: () =>
        HttpClient()..idleTimeout = const Duration(seconds: 60),
  );
  dio.interceptors.add(RewardedSafeLogInterceptor(logarte));
  return GamebaseRepository(dio);
});

typedef GameVideoRights = ({
  bool superadmin,
  bool ownsCollections,
  bool canAttach,
  bool canSubmit,
  bool verifiedEmail,
});

const GameVideoRights noGameVideoRights = (
  superadmin: false,
  ownsCollections: false,
  canAttach: false,
  canSubmit: false,
  verifiedEmail: false,
);
