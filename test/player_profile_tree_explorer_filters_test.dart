import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/screens/gamebase/gamebase_explorer_screen.dart';
import 'package:chessever2/screens/gamebase/models/models.dart';
import 'package:chessever2/screens/gamebase/providers/explorer_games_cache.dart';
import 'package:chessever2/screens/gamebase/providers/gamebase_explorer_state.dart';
import 'package:chessever2/screens/gamebase/providers/gamebase_providers.dart';
import 'package:chessever2/services/game_tree/game_tree_builder.dart';
import 'package:chessever2/services/game_tree/game_tree_registry.dart';
import 'package:chessever2/services/game_tree/game_tree_service.dart';
import 'package:chessever2/services/game_tree/game_tree_store.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:dartchess/dartchess.dart' hide File;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _player = GamebasePlayer(
  id: '00000000-0000-4000-8000-000000000001',
  fideId: '',
  name: 'Club Player',
  gender: PlayerGender.male,
  fed: '',
);

class _TreeApi implements HttpClientAdapter {
  final positionRequests = <Map<String, dynamic>>[];
  final otherRequests = <String>[];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path;
    final Map<String, Object?> data;
    if (path.endsWith('/opening-tree/build')) {
      data = {
        'data': {'treeId': 'tree-1'},
      };
    } else if (path.endsWith('/opening-tree/status')) {
      data = {
        'data': {'status': 'complete'},
      };
    } else if (path.endsWith('/opening-tree')) {
      data = {
        'data': {
          'tid': 'tree-1',
          'pid': _player.id,
          'mp': 24,
          'fk': [Chess.initial.fen.split(' ').take(4).join(' ')],
          'n': [
            {
              'id': 0,
              'f': 0,
              'p': 0,
              'm': [
                {
                  'u': 'e2e4',
                  'c': 1,
                  'w': 1,
                  'b': 1,
                  'd': 0,
                  't': 2,
                  'fb': [
                    ['b', 'r', 0, 1, 0, 1, 0],
                    ['w', 'r', 0, 1, 1, 0, 0],
                  ],
                },
                {
                  'u': 'd2d4',
                  'c': 2,
                  'w': 1,
                  'b': 0,
                  'd': 0,
                  't': 1,
                  'fb': [
                    ['b', 'c', 0, 1, 1, 0, 0],
                  ],
                },
              ],
            },
          ],
        },
      };
    } else if (path.endsWith('/api/eval')) {
      data = {
        'status': 'success',
        'data': {
          'fen': Chess.initial.fen,
          'knodes': 100,
          'depth': 25,
          'pvs': [
            {'moves': 'e2e4 e7e5', 'cp': 22},
          ],
        },
      };
    } else {
      final payload = options.data;
      if (path.contains('/game-position/') && path.contains('/games')) {
        positionRequests.add({
          ...options.queryParameters,
          if (payload is Map<String, dynamic>) ...payload,
        });
      } else {
        otherRequests.add(path);
      }
      data = {
        'status': 'success',
        'data': <Object>[],
        'metadata': {'pageNumber': 0, 'pageSize': 20, 'hasMore': false},
      };
    }
    return ResponseBody.fromString(
      jsonEncode(data),
      200,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }
}

class _Subscribed extends SubscriptionNotifier {
  _Subscribed() : super(currentUserId: () => null) {
    state = SubscriptionState(isSubscribed: true);
  }
}

class _EngineOff extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async =>
      const EngineSettings(showEngineAnalysis: false);
}

class _BoardSettings extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async => const BoardSettingsNew();
}

Future<void> _pump(
  WidgetTester tester,
  _TreeApi api,
  WidgetBuilder home,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(430, 932);
  addTearDown(tester.view.reset);
  final dio = Dio()..httpClientAdapter = api;
  addTearDown(dio.close);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        gamebaseRepositoryProvider.overrideWithValue(
          GamebaseRepository(
            dio,
            baseUrl: 'https://example.test',
            apiKey: 'test',
          ),
        ),
        explorerGamesDiskStoreProvider.overrideWithValue(
          const NoopExplorerGamesDiskStore(),
        ),
        subscriptionProvider.overrideWith((_) => _Subscribed()),
        engineSettingsProviderNew.overrideWith(_EngineOff.new),
        boardSettingsProviderNew.overrideWith(_BoardSettings.new),
      ],
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return home(context);
          },
        ),
      ),
    ),
  );
}

ProviderContainer _scoped(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(GamebaseExplorerScreen)),
  listen: false,
);

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

String _pgn(String white, String black, String clock, String moves) =>
    '''
[Event "Club event"]
[White "$white"]
[Black "$black"]
[Result "1-0"]
[TimeControl "$clock"]

1. $moves 1-0
''';

void main() {
  setUpAll(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'database tree filters snapshot moves and matching-game HTTP requests',
    (tester) async {
      final api = _TreeApi();
      await _pump(
        tester,
        api,
        (_) => GamebaseExplorerScreen.scoped(
          initialPlayer: _player,
          initialFilters: const GamebaseFilters(
            playerColor: GamebasePlayerColor.black,
            timeControls: [TimeControl.rapid],
          ),
          enableWorkspaceCoachmarks: false,
        ),
      );
      await _frames(tester);
      final scoped = _scoped(tester);
      final state = scoped.read(gamebaseExplorerProvider);
      expect(state.moveAggregates.map((m) => (m.uci, m.total)), [('e2e4', 1)]);
      expect(state.filters.playerIds, [_player.id]);
      final query = GamebasePositionGamesQuery.sheetPage(
        fen: state.currentFen,
        filters: state.filters,
        uci: 'e2e4',
      );
      await scoped.read(positionGamesProvider(query).future);
      expect(api.positionRequests, isNotEmpty);
      for (final request in api.positionRequests) {
        expect(request['playerId'], _player.id);
        expect(request['timeControl'], 'RAPID');
        expect(request['color'], 'black');
      }
      expect(api.positionRequests.any((r) => r['uci'] == 'e2e4'), isTrue);
      expect(api.otherRequests.where((p) => p.contains('aggregates')), isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('downloaded tree filters SQLite moves and matching games alike', (
    tester,
  ) async {
    const scope = 'build-tree-filters';
    final scratch = Platform.environment['TMPDIR'];
    final parent = scratch != null ? Directory(scratch) : Directory.systemTemp;
    final dir = parent.createTempSync('tree-filters-');
    addTearDown(() {
      GameTreeRegistry.unregister(scope);
      dir.deleteSync(recursive: true);
    });
    final path = '${dir.path}/tree.sqlite';
    final pgn = File('${dir.path}/games.pgn')
      ..writeAsStringSync(
        [
          _pgn('RapidWhite', 'Club Player', '900+10', 'e4 c5'),
          _pgn('Club Player', 'RapidBlack', '900+10', 'e4 e5'),
          _pgn('ClassicalWhite', 'Club Player', '5400+30', 'd4 d5'),
        ].join('\n'),
      );
    final build = runGameTreeBuild(
      GameTreeBuildRequest(
        dbPath: path,
        sources: [GameTreeSourceFile(path: pgn.path, kind: 'pgn')],
        aliases: const ['Club Player'],
      ),
    );
    expect(build.games, 3);
    GameTreeRegistry.register(
      GameTreeStore.open(scope, path, playerScope: true)!,
    );
    final api = _TreeApi();
    await _pump(
      tester,
      api,
      (context) => Scaffold(
        body: TextButton(
          onPressed: () => openGameTreeExplorer(
            context,
            scopeId: scope,
            title: 'Club Player',
            color: GamebasePlayerColor.black,
            timeControl: TimeControl.rapid,
          ),
          child: const Text('Open fixture tree'),
        ),
      ),
    );
    await tester.tap(find.text('Open fixture tree'));
    await _frames(tester);
    final scoped = _scoped(tester);
    final state = scoped.read(gamebaseExplorerProvider);
    expect(state.moveAggregates.map((m) => (m.uci, m.total)), [('e2e4', 1)]);
    for (final uci in [null, 'e2e4']) {
      final query = GamebasePositionGamesQuery.sheetPage(
        fen: state.currentFen,
        filters: state.filters,
        uci: uci,
      );
      final response = await tester.runAsync(
        () => scoped.read(positionGamesProvider(query).future),
      );
      expect(response!.metadata.totalCount, 1);
      expect(response.data.single['white'], 'RapidWhite');
      expect(response.data.single['timeControl'], 'RAPID');
    }
    expect(api.positionRequests, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
