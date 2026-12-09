import 'package:chessever2/repository/gamebase/collections/collection_copy_settings.dart';
import 'package:chessever2/repository/gamebase/collections/collections_models.dart';
import 'package:chessever2/screens/library/library_copy_rules.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _book = '0b2c5a0e-1111-4a8e-9c3e-1234567890ab';

typedef _Call = ({
  String method,
  String path,
  Map<String, Object?>? body,
  Map<String, Object>? query,
});

/// A console stand-in: records every request and answers from [detail]
/// and [games].
class _Console {
  _Console({Map<String, dynamic>? detail, List<Map<String, dynamic>>? games})
    : detail =
          detail ??
          {
            'status': 'published',
            'mode': 'free',
            'paidEnabled': false,
            'copyRules': {
              'access': 'open',
              'scope': 'collection',
              'copy': {'free': false, 'premium': false, 'buyers': true},
              'save': {'free': false, 'premium': false, 'buyers': true},
              'analysis': 'full',
            },
          },
      games = games ?? const [];

  Map<String, dynamic> detail;
  final List<Map<String, dynamic>> games;
  final calls = <_Call>[];
  DioException? failPatch;

  /// Refuses only a PATCH carrying the offer (`access`).
  DioException? failOffer;

  CollectionCopySettingsClient get client => CollectionCopySettingsClient(
    request:
        ({required method, required bookId, required path, body, query}) async {
          calls.add((method: method, path: path, body: body, query: query));
          if (method == 'PATCH') {
            if (failPatch != null) throw failPatch!;
            if (failOffer != null && (body?.containsKey('access') ?? false)) {
              throw failOffer!;
            }
            if (body?['copyRules'] case final Map rules) {
              detail = {...detail, 'copyRules': rules};
            }
            return {'status': 'success', 'data': detail};
          }
          if (path == '/games') {
            final offset = (query?['offset'] as int?) ?? 0;
            final limit = (query?['limit'] as int?) ?? 100;
            return {
              'status': 'success',
              'data': {
                'items': games.skip(offset).take(limit).toList(),
                'total': games.length,
                'limit': limit,
                'offset': offset,
              },
            };
          }
          return {'status': 'success', 'data': detail};
        },
  );

  List<_Call> get patches => calls.where((c) => c.method == 'PATCH').toList();
}

Map<String, dynamic> _game(
  String id, {
  String? copy = 'full',
  String? override,
  String? access,
  String? accessOverride,
}) => {
  'id': id,
  'white': {'name': 'Carlsen', 'key': 'name:carlsen'},
  'black': {'name': 'Caruana', 'key': 'name:caruana'},
  'result': '1-0',
  'copy': ?copy,
  'copyOverride': override,
  'access': ?access,
  'accessOverride': ?accessOverride,
};

void main() {
  group('request bodies', () {
    test('a copy-rules save holds copyRules and nothing else', () {
      final body = collectionCopyRulesBody(
        const CollectionCopyRules(
          copy: CollectionGroupRule(free: true, premium: true, buyers: false),
          save: CollectionGroupRule(free: false, premium: true, buyers: true),
          analysis: CollectionCopyLevel.moves,
        ),
      );
      expect(body.keys, ['copyRules']);
      expect(body['copyRules'], {
        // Always sent (§12): the default book is restricted, whole
        // collection scope.
        'access': 'restricted',
        'scope': 'collection',
        'copy': {'free': true, 'premium': true, 'buyers': false},
        'save': {'free': false, 'premium': true, 'buyers': true},
        'analysis': 'moves',
      });
    });

    test('an open per-game book sends access and camelCase scope', () {
      final body = collectionCopyRulesJson(
        const CollectionCopyRules(
          access: CollectionPgnAccess.open,
          scope: CollectionCopyScope.perGame,
        ),
      );
      expect(body['access'], 'open');
      expect(body['scope'], 'perGame');
    });

    test('none is never sent as a collection level', () {
      final body = collectionCopyRulesJson(
        const CollectionCopyRules(analysis: CollectionCopyLevel.none),
      );
      expect(body['analysis'], 'full');
    });

    test('gameCopy is chunked at 500 entries, deduplicated', () {
      final ids = [for (var i = 0; i < 1201; i++) 'g$i', 'g0', ''];
      final bodies = collectionGameCopyBodies(ids, CollectionCopyLevel.none);
      expect(bodies.map((b) => (b['gameCopy'] as Map).length), [500, 500, 201]);
      for (final body in bodies) {
        expect(body.keys, ['gameCopy']);
        expect((body['gameCopy'] as Map).values.toSet(), {'none'});
      }
      final all = {for (final b in bodies) ...(b['gameCopy'] as Map).keys};
      expect(all.length, 1201);
    });

    test('gameAccess is chunked at 500 entries, like gameCopy', () {
      final ids = [for (var i = 0; i < 1000; i++) 'g$i', 'g0', ''];
      final bodies = collectionGameAccessBodies(
        ids,
        CollectionGameAccess.everyone,
      );
      expect(bodies.map((b) => (b['gameAccess'] as Map).length), [500, 500]);
      for (final body in bodies) {
        expect(body.keys, ['gameAccess']);
        expect((body['gameAccess'] as Map).values.toSet(), {'everyone'});
      }
      expect(collectionGameAccessBodies(['a'], null), [
        {
          'gameAccess': {'a': null},
        },
      ]);
      expect(collectionGameAccessBodies(const [], null), isEmpty);
    });

    test('Book default sends null, which removes the entry', () {
      final bodies = collectionGameCopyBodies(['a', 'b'], null);
      expect(bodies, [
        {
          'gameCopy': {'a': null, 'b': null},
        },
      ]);
      expect(collectionGameCopyBodies(const [], null), isEmpty);
    });

    test('the offer body is the triple only, prices cleared off sale', () {
      const premium = CollectionOfferSettings(
        mode: CollectionMode.premium,
        priceTier: 3,
        premiumPriceTier: 2,
      );
      expect(collectionOfferBody(premium), {
        'access': 'premium',
        'priceTier': null,
        'premiumPriceTier': null,
      });
      const sold = CollectionOfferSettings(
        mode: CollectionMode.paidDiscount,
        priceTier: 3,
        premiumPriceTier: 2,
        paidEnabled: true,
      );
      expect(collectionOfferBody(sold), {
        'access': 'paid_discount',
        'priceTier': 3,
        'premiumPriceTier': 2,
      });
    });
  });

  group('client', () {
    test('saveCopyRules is one copy-only PATCH on the book', () async {
      final console = _Console();
      await console.client.saveCopyRules(
        _book,
        const CollectionCopyRules(analysis: CollectionCopyLevel.moves),
      );
      expect(console.patches, hasLength(1));
      expect(console.patches.single.path, '');
      expect(console.patches.single.body!.keys, ['copyRules']);
    });

    test('setGameAccess sends one PATCH per 500 games', () async {
      final console = _Console();
      await console.client.setGameAccess(_book, [
        for (var i = 0; i < 501; i++) 'g$i',
      ], CollectionGameAccess.buyers);
      expect(console.patches, hasLength(2));
      for (final call in console.patches) {
        expect(call.body!.keys, ['gameAccess']);
        expect((call.body!['gameAccess'] as Map).values.toSet(), {'buyers'});
      }
    });

    test('setGameCopy sends one PATCH per 500 games', () async {
      final console = _Console();
      await console.client.setGameCopy(_book, [
        for (var i = 0; i < 1001; i++) 'g$i',
      ], CollectionCopyLevel.moves);
      expect(console.patches, hasLength(3));
      for (final call in console.patches) {
        expect(call.body!.keys, ['gameCopy']);
      }
    });

    test('loadGames reads every page and skips rows it cannot use', () async {
      final console = _Console(
        games: [
          for (var i = 0; i < 249; i++) _game('g$i'),
          _game('old', copy: null),
        ],
      );
      final games = await console.client.loadGames(_book);
      expect(games, hasLength(249));
      expect(console.calls.map((c) => c.query?['offset']), [0, 200]);
    });

    test('a non-uuid book is refused before any request', () async {
      final console = _Console();
      await expectLater(
        console.client.load('book-1'),
        throwsA(isA<CollectionCopySettingsException>()),
      );
      expect(console.calls, isEmpty);
    });

    test('a proxy without the route reads as unavailable', () async {
      final console = _Console()
        ..failPatch = DioException(
          requestOptions: RequestOptions(),
          response: Response(
            requestOptions: RequestOptions(),
            statusCode: 403,
            data: {'error': 'route_not_allowed'},
          ),
        );
      await expectLater(
        console.client.saveCopyRules(_book, const CollectionCopyRules()),
        throwsA(
          isA<CollectionCopySettingsException>().having(
            (e) => e.unavailable,
            'unavailable',
            true,
          ),
        ),
      );
    });
  });

  group('parsing', () {
    test('the console detail', () {
      final settings = CollectionOfferSettings.fromConsoleJson({
        'status': 'published',
        'mode': 'paid_discount',
        'priceTier': 5,
        'premiumPriceTier': 2,
        'paidEnabled': true,
        'copyRules': {
          'access': 'open',
          'scope': 'perGame',
          'copy': {'free': true, 'premium': true, 'buyers': true},
          'save': {'free': false, 'premium': false, 'buyers': false},
          'analysis': 'moves',
        },
      });
      expect(settings.mode, CollectionMode.paidDiscount);
      expect(settings.priceTier, 5);
      expect(settings.premiumPriceTier, 2);
      expect(settings.isPublished, isTrue);
      expect(settings.copyRules.copy.free, isTrue);
      expect(settings.copyRules.save.buyers, isFalse);
      expect(settings.copyRules.analysis, CollectionCopyLevel.moves);
      expect(settings.copyRules.access, CollectionPgnAccess.open);
      expect(settings.copyRules.scope, CollectionCopyScope.perGame);
      expect(settings.copyRules.isPerGame, isTrue);
      expect(settings.problem, isNull);
    });

    test('an older server: access only, default rules', () {
      final settings = CollectionOfferSettings.fromConsoleJson({
        'access': 'free',
        'priceTier': 4,
      });
      expect(settings.mode, CollectionMode.free);
      expect(settings.priceTier, isNull);
      expect(settings.copyRules, const CollectionCopyRules());
      // A book with no rules starts restricted (§12).
      expect(settings.copyRules.access, CollectionPgnAccess.restricted);
      // And its groups are all off: a copy-rules save from this draft
      // sends nobody, never buyers-only permissive defaults.
      expect(settings.copyRules.copy, CollectionGroupRule.none);
      expect(settings.copyRules.save, CollectionGroupRule.none);
      expect(settings.copyRules.scope, CollectionCopyScope.collection);
    });

    test('offer problems mirror invalid_offer', () {
      expect(
        const CollectionOfferSettings(
          mode: CollectionMode.paid,
          paidEnabled: true,
        ).problem,
        'Choose a price.',
      );
      expect(
        const CollectionOfferSettings(
          mode: CollectionMode.paidDiscount,
          priceTier: 2,
          premiumPriceTier: 2,
          paidEnabled: true,
        ).problem,
        'The Premium price must be lower than the price.',
      );
      expect(
        const CollectionOfferSettings(
          mode: CollectionMode.premiumOrPaid,
          priceTier: 1,
        ).problem,
        contains('not open yet'),
      );
    });

    test('a game row: effective level and own override', () {
      final follows = CollectionCopyGame.fromJson(
        _game('a', copy: 'moves', override: null),
      )!;
      expect(follows.copy, CollectionCopyLevel.moves);
      expect(follows.override, isNull);
      expect(follows.label, 'Carlsen – Caruana, 1-0');
      final own = CollectionCopyGame.fromJson(
        _game('b', copy: 'none', override: 'none'),
      )!;
      expect(own.override, CollectionCopyLevel.none);
      expect(CollectionCopyGame.fromJson(_game('c', copy: null)), isNull);
    });

    test('a game row: per-game access, missing entry is restricted', () {
      final own = CollectionCopyGame.fromJson(
        _game('a', access: 'everyone', accessOverride: 'everyone'),
      )!;
      expect(own.access, CollectionGameAccess.everyone);
      expect(own.accessOverride, CollectionGameAccess.everyone);
      final open = CollectionCopyGame.fromJson(_game('b', access: 'buyers'))!;
      expect(open.access, CollectionGameAccess.buyers);
      expect(open.accessOverride, isNull);
      final none = CollectionCopyGame.fromJson(_game('c'))!;
      expect(none.access, CollectionGameAccess.restricted);
      expect(none.accessOverride, isNull);
      // Writing access keeps the copy level, and vice versa.
      final leveled = none.withOverride(
        CollectionCopyLevel.none,
        CollectionCopyLevel.full,
      );
      expect(leveled.access, CollectionGameAccess.restricted);
      final accessed = leveled.withAccessOverride(CollectionGameAccess.buyers);
      expect(accessed.access, CollectionGameAccess.buyers);
      expect(accessed.override, CollectionCopyLevel.none);
      expect(accessed.copy, CollectionCopyLevel.none);
      // A row with only access fields still shows; its copy level is
      // none until the server sends one — never a permissive default.
      final only = CollectionCopyGame.fromJson(
        _game('d', copy: null, access: 'buyers'),
      )!;
      expect(only.access, CollectionGameAccess.buyers);
      expect(only.copy, CollectionCopyLevel.none);
    });

    test('the ladder labels', () {
      expect(collectionTierLabel(1), r'$9.99');
      expect(collectionTierLabel(40), r'$399.99');
      expect(isCollectionLadderTier(41), isFalse);
    });

    test('per-game choices name the book default', () {
      expect(
        LibraryGameCopyChoice.bookDefault.label(CollectionCopyLevel.moves),
        'Book default (Moves only)',
      );
      expect(
        LibraryGameCopyChoice.none.label(CollectionCopyLevel.full),
        'Not copyable',
      );
    });
  });

  group('screen', () {
    Future<void> pump(
      WidgetTester tester,
      _Console console, {
      bool enabled = true,
      bool? published,
    }) async {
      tester.view.physicalSize = const Size(390, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            collectionCopySettingsClientProvider.overrideWithValue(
              console.client,
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Builder(
              builder: (context) {
                ResponsiveHelper.init(context);
                return Scaffold(
                  body: SingleChildScrollView(
                    child: LibraryCopyRules(
                      bookId: _book,
                      enabled: enabled,
                      published: published,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('every group can be set in every mode; Buyers stays enabled', (
      tester,
    ) async {
      final console = _Console();
      await pump(tester, console);
      for (final mode in ['free', 'premium']) {
        expect(find.byKey(ValueKey('book_offer_mode_$mode')), findsOneWidget);
      }
      expect(find.text('Only for sold collections'), findsNWidgets(2));
      for (final prefix in ['book_copy_games', 'book_save_games']) {
        for (final group in ['free', 'premium', 'buyers']) {
          final tile = tester.widget<CheckboxListTile>(
            find.byKey(ValueKey('${prefix}_$group')),
          );
          expect(tile.enabled, isNot(false), reason: '${prefix}_$group');
        }
      }
    });

    testWidgets('a copy change saves copyRules alone', (tester) async {
      final console = _Console();
      await pump(tester, console);
      await tester.tap(find.byKey(const ValueKey('book_copy_games_free')));
      await tester.tap(find.byKey(const ValueKey('book_save_games_buyers')));
      await tester.tap(find.text('Moves only'));
      await tester.pump();
      expect(find.text('Save'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('book_copy_rules_save')));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Saved. The copy rules apply now.'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(console.patches, hasLength(1));
      expect(console.patches.single.body, {
        'copyRules': {
          'access': 'open',
          'scope': 'collection',
          'copy': {'free': true, 'premium': false, 'buyers': true},
          'save': {'free': false, 'premium': false, 'buyers': false},
          'analysis': 'moves',
        },
      });
    });

    testWidgets('a game takes its own level, and back to the default', (
      tester,
    ) async {
      final console = _Console(games: [_game('g1'), _game('g2')]);
      await pump(tester, console);
      await tester.tap(find.byKey(const ValueKey('book_copy_games_open')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('book_copy_game_choice_g1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Not copyable').last);
      await tester.pumpAndSettle();
      expect(console.patches.last.body, {
        'gameCopy': {'g1': 'none'},
      });

      await tester.tap(find.byKey(const ValueKey('book_copy_game_choice_g1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Book default (Moves and analysis)').last);
      await tester.pumpAndSettle();
      expect(console.patches.last.body, {
        'gameCopy': {'g1': null},
      });
    });

    testWidgets('bulk apply writes every selected game', (tester) async {
      final console = _Console(games: [_game('g1'), _game('g2')]);
      await pump(tester, console);
      await tester.tap(find.byKey(const ValueKey('book_copy_games_open')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select all'));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('book_copy_bulk_choice')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Moves only').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('book_copy_bulk_apply')));
      await tester.pumpAndSettle();
      expect(console.patches.single.body, {
        'gameCopy': {'g1': 'moves', 'g2': 'moves'},
      });
    });

    testWidgets('a book with no access is restricted until opened; the '
        'stored groups ride along unchanged', (tester) async {
      final console = _Console(
        detail: {
          'status': 'published',
          'mode': 'free',
          'paidEnabled': false,
          // No access, no scope: an older server's rules.
          'copyRules': {
            'copy': {'free': true, 'premium': false, 'buyers': true},
            'save': {'free': false, 'premium': true, 'buyers': false},
            'analysis': 'moves',
          },
        },
        games: [_game('g1')],
      );
      await pump(tester, console);
      expect(
        find.byKey(const ValueKey('book_pgn_access_restricted')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('book_pgn_access_open')),
        findsOneWidget,
      );
      // Restricted: no scope, no groups, no per-game controls.
      expect(
        find.byKey(const ValueKey('book_copy_scope_collection')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('book_copy_games_free')), findsNothing);
      expect(find.byKey(const ValueKey('book_copy_games_open')), findsNothing);
      expect(find.byKey(const ValueKey('book_copy_analysis')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('book_pgn_access_open')));
      await tester.pump();
      expect(
        find.byKey(const ValueKey('book_copy_scope_collection')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('book_copy_scope_per_game')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('book_copy_games_free')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('book_copy_scope_per_game')));
      await tester.pump();
      // Each-game scope hides the groups and the analysis switcher.
      expect(find.byKey(const ValueKey('book_copy_games_free')), findsNothing);
      expect(find.byKey(const ValueKey('book_copy_analysis')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('book_copy_rules_save')));
      await tester.pumpAndSettle();
      expect(console.patches.single.body, {
        'copyRules': {
          'access': 'open',
          'scope': 'perGame',
          'copy': {'free': true, 'premium': false, 'buyers': true},
          'save': {'free': false, 'premium': true, 'buyers': false},
          'analysis': 'moves',
        },
      });
    });

    testWidgets('closing PGN access sends the stored choices back '
        'unchanged apart from access', (tester) async {
      final console = _Console(
        detail: {
          'status': 'published',
          'mode': 'free',
          'paidEnabled': false,
          'copyRules': {
            'access': 'open',
            'scope': 'collection',
            'copy': {'free': true, 'premium': true, 'buyers': false},
            'save': {'free': false, 'premium': false, 'buyers': true},
            'analysis': 'moves',
          },
        },
      );
      await pump(tester, console);
      await tester.tap(
        find.byKey(const ValueKey('book_pgn_access_restricted')),
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('book_copy_rules_save')));
      await tester.pumpAndSettle();
      expect(console.patches.single.body, {
        'copyRules': {
          'access': 'restricted',
          'scope': 'collection',
          'copy': {'free': true, 'premium': true, 'buyers': false},
          'save': {'free': false, 'premium': false, 'buyers': true},
          'analysis': 'moves',
        },
      });
    });

    testWidgets('each-game scope: a game takes its own access, and bulk '
        'applies to the selection', (tester) async {
      final console = _Console(
        detail: {
          'status': 'published',
          'mode': 'free',
          'paidEnabled': false,
          'copyRules': {
            'access': 'open',
            'scope': 'perGame',
            'copy': {'free': false, 'premium': false, 'buyers': true},
            'save': {'free': false, 'premium': false, 'buyers': true},
            'analysis': 'full',
          },
        },
        games: [
          _game('g1'),
          _game('g2', accessOverride: 'buyers'),
        ],
      );
      await pump(tester, console);
      expect(find.byKey(const ValueKey('book_copy_games_free')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('book_copy_games_open')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('book_game_access_choice_g1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('book_game_access_choice_g2')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey('book_game_access_choice_g1')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Everyone').last);
      await tester.pumpAndSettle();
      expect(console.patches.last.body, {
        'gameAccess': {'g1': 'everyone'},
      });

      await tester.tap(find.text('Select all'));
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey('book_game_access_bulk_choice')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Buyers').last);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('book_game_access_bulk_apply')),
      );
      await tester.pumpAndSettle();
      expect(console.patches.last.body, {
        'gameAccess': {'g1': 'buyers', 'g2': 'buyers'},
      });
    });

    Map<String, dynamic> detailIn(String mode) => {
      'status': 'draft',
      'mode': mode,
      'priceTier': 3,
      'premiumPriceTier': 1,
      'paidEnabled': true,
      'copyRules': {
        'access': 'open',
        'scope': 'collection',
        'copy': {'free': false, 'premium': false, 'buyers': true},
        'save': {'free': false, 'premium': false, 'buyers': true},
        'analysis': 'full',
      },
    };

    for (final mode in [
      'free',
      'premium',
      'premium_or_paid',
      'paid',
      'paid_discount',
    ]) {
      testWidgets('in $mode, Buyers can be turned off and saved alone', (
        tester,
      ) async {
        final console = _Console(detail: detailIn(mode));
        await pump(tester, console);
        final buyers = tester.widget<CheckboxListTile>(
          find.byKey(const ValueKey('book_copy_games_buyers')),
        );
        expect(buyers.enabled, isNot(false));
        await tester.tap(find.byKey(const ValueKey('book_copy_games_buyers')));
        await tester.tap(find.byKey(const ValueKey('book_save_games_premium')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('book_copy_rules_save')));
        await tester.pumpAndSettle();
        expect(console.patches.single.body, {
          'copyRules': {
            'access': 'open',
            'scope': 'collection',
            'copy': {'free': false, 'premium': false, 'buyers': false},
            'save': {'free': false, 'premium': true, 'buyers': true},
            'analysis': 'full',
          },
        });
      });
    }

    testWidgets('an unfinished offer never holds back the copy rules', (
      tester,
    ) async {
      final console = _Console(detail: detailIn('free'));
      await pump(tester, console);
      // Sold, but no price chosen yet.
      await tester.tap(find.byKey(const ValueKey('book_offer_mode_paid')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('book_copy_games_free')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('book_copy_rules_save')));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Copy rules saved. Choose a price.'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(console.patches.single.body!.keys, ['copyRules']);
      // The offer is still the author's draft: sold, price still to choose.
      expect(
        find.byKey(const ValueKey('book_offer_price-null-40')),
        findsOneWidget,
      );
      expect(find.text('Save'), findsOneWidget);
    });

    testWidgets('a refused offer keeps the saved copy rules saved', (
      tester,
    ) async {
      final console = _Console(detail: detailIn('free'))
        ..failOffer = DioException(
          requestOptions: RequestOptions(),
          response: Response(
            requestOptions: RequestOptions(),
            statusCode: 403,
            data: {
              'status': 'error',
              'error': {
                'code': 'forbidden_field',
                'message': 'Only a superadmin can set access',
              },
            },
          ),
        );
      await pump(tester, console);
      await tester.tap(find.byKey(const ValueKey('book_offer_mode_premium')));
      await tester.tap(find.byKey(const ValueKey('book_copy_games_free')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('book_copy_rules_save')));
      await tester.pumpAndSettle();
      expect(console.patches.map((p) => p.body!.keys.toList()), [
        ['copyRules'],
        ['access', 'priceTier', 'premiumPriceTier'],
      ]);
      // Saving again resends only the offer, never the copy rules.
      await tester.tap(find.byKey(const ValueKey('book_copy_rules_save')));
      await tester.pumpAndSettle();
      expect(console.patches, hasLength(3));
      expect(console.patches.last.body!.containsKey('copyRules'), isFalse);
    });

    testWidgets('the screen says whether the book is live now', (tester) async {
      // The console read said published; the author has since unpublished.
      final console = _Console(
        detail: {...detailIn('free'), 'status': 'published'},
      );
      await pump(tester, console, published: false);
      await tester.tap(find.byKey(const ValueKey('book_offer_mode_premium')));
      await tester.pump();
      expect(find.text('Save and send for review'), findsNothing);
      expect(
        find.byKey(const ValueKey('book_offer_review_note')),
        findsNothing,
      );
    });

    testWidgets('an archived book takes no copy change', (tester) async {
      final console = _Console();
      await pump(tester, console, enabled: false);
      await tester.tap(find.text('Moves only'), warnIfMissed: false);
      await tester.pump();
      expect(
        find.text('Comments, variations and marks, as published.'),
        findsOneWidget,
      );
      final save = tester.widget<FilledButton>(
        find.byKey(const ValueKey('book_copy_rules_save')),
      );
      expect(save.onPressed, isNull);
      expect(console.patches, isEmpty);
    });
  });
}
