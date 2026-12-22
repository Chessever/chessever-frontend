import 'package:chessever2/repository/gamebase/collections/collection_copy_settings.dart';
import 'package:chessever2/repository/gamebase/collections/collections_models.dart';
import 'package:chessever2/screens/library/library_copy_rules.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
