import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/collections/collection_bindings.dart';
import 'package:chessever2/screens/collections/collections_data.dart';
import 'package:chessever2/screens/gamebase/event_view/gamebase_virtual_event_id.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthChangeEvent, AuthState, Session, User;

/// Books behind Premium, and books bound to events: the app side of the
/// superadmin Collections work. The server is the judge of who reads a
/// Premium book (it sees the session and the entitlement); the app shows
/// the preview and the paywall, never an error, when it says no.

// ------------------------------------------------------------------ http

/// Records every request and answers each with [answer]'s body and status.
class _Recorder implements HttpClientAdapter {
  _Recorder(this.answer);

  final (int, Object) Function(RequestOptions options) answer;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final (status, body) = answer(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Map<String, Object?> _ok(Object? data) => {'status': 'success', 'data': data};

Map<String, Object?> _err(String message, String code) => {
  'status': 'error',
  'error': {'message': message, 'code': code},
};

// ------------------------------------------------------------------ fixtures

// ------------------------------------------------------------------ doubles

// ------------------------------------------------------------------ tests

/// Card lines are measured in Inter; the test font's square glyphs are far
/// wider and would cut dates the app never cuts.
Future<void> _loadInter() async {
  final loader = FontLoader('InterDisplay');
  for (final weight in ['Regular', 'Medium', 'Bold']) {
    final bytes = File('assets/fonts/Inter-$weight.otf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

void main() {
  setUpAll(_loadInter);

  group('models', () {
    test('access: every kind defaults to Premium (Trello #1457)', () {
      Collection parse(Map<String, dynamic> extra) =>
          Collection.fromJson({'id': 'x', 'slug': 'x', ...extra});
      expect(parse({'kind': 'book'}).access, CollectionAccess.premium);
      expect(parse({'kind': 'event'}).access, CollectionAccess.premium);
      expect(
        parse({'kind': 'event', 'access': 'free'}).access,
        CollectionAccess.free,
      );
      expect(
        parse({'kind': 'book', 'access': 'free'}).access,
        CollectionAccess.free,
      );
      expect(
        parse({'kind': 'event', 'access': 'premium'}).access,
        CollectionAccess.premium,
      );
      // An unknown value never opens a book.
      expect(
        parse({'kind': 'book', 'access': 'gold'}).access,
        CollectionAccess.premium,
      );
      expect(parse({'kind': 'book'}).contentLocked, isNull);
      expect(
        parse({'kind': 'book', 'contentLocked': true}).contentLocked,
        true,
      );
      expect(
        parse({'kind': 'book', 'contentLocked': false}).contentLocked,
        false,
      );
      final refused = parse({
        'kind': 'book',
        'contentLocked': true,
        'lockReason': 'auth_required',
      });
      expect(refused.lockReason, 'auth_required');
      expect(refused.lockedForSignIn, isTrue);
      expect(
        parse({
          'kind': 'book',
          'contentLocked': true,
          'lockReason': 'premium_required',
        }).lockedForSignIn,
        isFalse,
      );
      expect(parse({'kind': 'book'}).lockReason, isNull);
    });

    test('detail parses the bound events and where each one opens', () {
      final c = Collection.fromJson({
        'id': 'b1',
        'slug': 'wc-matches',
        'kind': 'book',
        'eventCount': 5,
        'events': [
          {
            'linkId': 'l1',
            'title': 'World Championship 2024',
            'location': 'Singapore',
            'dateStart': '2024-11-25',
            'dateEnd': '2024-12-13',
            'note': 'Game 14 decided it.',
            'open': {
              'kind': 'broadcast',
              'groupBroadcastId': 'gb_abcd1234',
              'tourId': 'abcd1234',
            },
          },
          {
            'linkId': 'l2',
            'title': 'Candidates 2024',
            'open': {'kind': 'broadcast_slug', 'slug': 'candidates-2024'},
          },
          {
            'linkId': 'l3',
            'title': 'Linares 1994',
            'open': {
              'kind': 'database',
              'eventName': 'Linares',
              'site': 'Linares ESP',
            },
          },
          {
            'linkId': 'l4',
            'title': 'US Championship 2025',
            'open': {'kind': 'collection', 'slug': 'us-2025'},
          },
          {
            'linkId': 'l5',
            'title': 'Somewhere',
            'open': {'kind': 'hologram'},
          },
          {'linkId': 'l6'},
          'not a map',
        ],
      });
      expect(c.eventCount, 5);
      expect(c.events.map((e) => e.linkId), ['l1', 'l2', 'l3', 'l4', 'l5']);
      final wc = c.events[0];
      expect(wc.note, 'Game 14 decided it.');
      expect(wc.dateStart, DateTime(2024, 11, 25));
      expect(wc.open!.kind, CollectionEventOpenKind.broadcast);
      expect(wc.open!.groupBroadcastId, 'gb_abcd1234');
      expect(wc.open!.tourId, 'abcd1234');
      expect(c.events[1].open!.kind, CollectionEventOpenKind.broadcastSlug);
      expect(c.events[1].open!.slug, 'candidates-2024');
      expect(c.events[2].open!.eventName, 'Linares');
      expect(c.events[2].open!.site, 'Linares ESP');
      expect(c.events[3].open!.kind, CollectionEventOpenKind.collection);
      // Shown, but with nowhere to go.
      expect(c.events[4].open, isNull);
    });

    test('for-event rows carry the note and the link', () {
      final books = collectionsForEventFromJson({
        'books': [
          {
            'id': 'b1',
            'slug': 'kasparov-karpov',
            'kind': 'book',
            'title': 'Kasparov vs Karpov',
            'access': 'premium',
            'note': 'Chapter 3 is this match.',
            'linkId': 'l1',
          },
          {'title': 'no id: dropped'},
        ],
      });
      expect(books, hasLength(1));
      expect(books.single.note, 'Chapter 3 is this match.');
      expect(books.single.linkId, 'l1');
      expect(books.single.isPremium, isTrue);
    });

    test('an error envelope keeps its code', () {
      CollectionsRequestException thrown(String code) {
        try {
          unwrapCollectionsEnvelope(_err('No', code), statusCode: 403);
        } on CollectionsRequestException catch (e) {
          return e;
        }
        fail('did not throw');
      }

      expect(thrown('premium_required').isPremiumGate, isTrue);
      expect(thrown('auth_required').isPremiumGate, isTrue);
      expect(thrown('access_check_unavailable').isPremiumGate, isFalse);
      expect(
        thrown('access_check_unavailable').isAccessCheckUnavailable,
        isTrue,
      );
      expect(thrown('not_found').isPremiumGate, isFalse);
      expect(isCollectionPremiumGate(thrown('premium_required')), isTrue);
      expect(isCollectionPremiumGate(Exception('403')), isFalse);
    });

    test('anchors are trimmed, deduplicated, sorted and capped', () {
      final a = CollectionEventAnchors(
        groups: [' gb_b ', 'gb_a', 'gb_b', '', null],
        tours: ['t2', 't1'],
        slugs: ['Sinquefield-Cup-2026', 'sinquefield-cup-2026'],
        events: ['x' * 300],
        site: '  Saint Louis USA ',
      );
      expect(a.groups, ['gb_a', 'gb_b']);
      expect(a.tours, ['t1', 't2']);
      expect(a.slugs, ['sinquefield-cup-2026']);
      expect(a.events.single.length, CollectionEventAnchors.maxLength);
      expect(a.site, 'Saint Louis USA');
      final many = CollectionEventAnchors(
        tours: [
          for (var i = 0; i < 40; i++) 't${i.toString().padLeft(2, '0')}',
        ],
      );
      expect(many.tours, hasLength(CollectionEventAnchors.maxValues));

      // Two pages naming the same event share one cache entry.
      final b = CollectionEventAnchors(
        groups: ['gb_a', 'gb_b'],
        tours: ['t1', 't2'],
        slugs: ['sinquefield-cup-2026'],
        events: ['x' * 300],
        site: 'Saint Louis USA',
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);

      expect(a.toQuery(), {
        'group': ['gb_a', 'gb_b'],
        'tour': ['t1', 't2'],
        'slug': ['sinquefield-cup-2026'],
        'event': ['x' * CollectionEventAnchors.maxLength],
        'site': ['Saint Louis USA'],
        'kind': ['book'],
      });
      // A Site alone narrows nothing and is not sent.
      expect(CollectionEventAnchors(groups: ['g'], site: 'Moscow').toQuery(), {
        'group': ['g'],
        'kind': ['book'],
      });
      expect(CollectionEventAnchors(site: 'Moscow').isEmpty, isTrue);
    });
  });

  group('repository', () {
    test('sends the session as a bearer on the gated reads only', () async {
      final http = _Recorder((o) {
        if (o.path.endsWith('/games')) {
          return (
            200,
            _ok({'items': [], 'total': 0, 'limit': 200, 'offset': 0}),
          );
        }
        if (o.path.endsWith('/players')) return (200, _ok({'items': []}));
        return (200, _ok({'id': 'b1', 'slug': 'b1', 'kind': 'book'}));
      });
      final repo = CollectionsRepository(
        GamebaseRepository(
          Dio()..httpClientAdapter = http,
          baseUrl: 'https://gamebase.test',
          apiKey: 'test',
        ),
        accessToken: () => 'session-jwt',
      );
      await repo.fetchCollection('b1');
      await repo.fetchGames('b1');
      await repo.fetchPlayers('b1');
      expect(http.requests, hasLength(3));
      for (final r in http.requests) {
        expect(r.headers['Authorization'], 'Bearer session-jwt');
        expect(r.headers['X-API-Key'], 'test');
      }

      final guest = _Recorder(
        (o) => (200, _ok({'id': 'b1', 'slug': 'b1', 'kind': 'book'})),
      );
      await CollectionsRepository(
        GamebaseRepository(
          Dio()..httpClientAdapter = guest,
          baseUrl: 'https://gamebase.test',
          apiKey: 'test',
        ),
        accessToken: () => null,
      ).fetchCollection('b1');
      expect(guest.requests.single.headers.containsKey('Authorization'), false);
    });

    test('a fresh hold asks the server to judge Premium anew, until it is '
        'released', () async {
      final http = _Recorder((o) {
        if (o.path.endsWith('/games')) {
          return (
            200,
            _ok({'items': [], 'total': 0, 'limit': 200, 'offset': 0}),
          );
        }
        if (o.path.endsWith('/players')) return (200, _ok({'items': []}));
        return (200, _ok({'id': 'b1', 'slug': 'b1', 'kind': 'book'}));
      });
      final repo = CollectionsRepository(
        GamebaseRepository(
          Dio()..httpClientAdapter = http,
          baseUrl: 'https://gamebase.test',
          apiKey: 'test',
        ),
        accessToken: () => 'jwt',
      );
      await repo.fetchCollection('b1');
      final release = repo.holdFreshAccess('b1');
      await repo.fetchCollection('b1');
      await repo.fetchGames('b1');
      await repo.fetchPlayers('b1');
      // Another book's reads are not affected.
      await repo.fetchCollection('b2');
      release();
      release(); // a second release does nothing
      await repo.fetchCollection('b1');

      String? cacheControl(RequestOptions r) => r.headers['Cache-Control'];
      expect(http.requests.map(cacheControl), [
        null,
        'no-cache',
        'no-cache',
        'no-cache',
        null,
        null,
      ]);
      expect(http.requests[1].headers['Pragma'], 'no-cache');
      expect(repo.isFreshAccess('b1'), isFalse);
    });

    test('a Premium refusal surfaces as the paywall gate', () async {
      final http = _Recorder(
        (o) => (403, _err('Premium required', 'premium_required')),
      );
      final repo = CollectionsRepository(
        GamebaseRepository(
          Dio()..httpClientAdapter = http,
          baseUrl: 'https://gamebase.test',
          apiKey: 'test',
        ),
        accessToken: () => 'jwt',
      );
      await expectLater(
        repo.fetchGames('b1'),
        throwsA(
          isA<CollectionsRequestException>()
              .having((e) => e.isPremiumGate, 'isPremiumGate', isTrue)
              .having((e) => e.statusCode, 'statusCode', 403),
        ),
      );
    });

    test('books for an event: every anchor repeats its key', () async {
      final http = _Recorder(
        (o) => (
          200,
          _ok({
            'books': [
              {
                'id': 'b1',
                'slug': 'kasparov-karpov',
                'kind': 'book',
                'title': 'Kasparov vs Karpov',
                'note': 'The 1985 match.',
                'linkId': 'l1',
              },
            ],
          }),
        ),
      );
      final repo = CollectionsRepository(
        GamebaseRepository(
          Dio()..httpClientAdapter = http,
          baseUrl: 'https://gamebase.test',
          apiKey: 'test',
        ),
        accessToken: () => null,
      );
      final books = await repo.fetchBooksForEvent(
        CollectionEventAnchors(
          groups: ['gb_abcd1234'],
          tours: ['abcd1234', 'efgh5678'],
          slugs: ['world-championship-1985'],
        ),
      );
      expect(books.single.note, 'The 1985 match.');
      final uri = http.requests.single.uri;
      expect(uri.path, '/api/collections/for-event');
      expect(uri.queryParametersAll['tour'], ['abcd1234', 'efgh5678']);
      expect(uri.queryParametersAll['group'], ['gb_abcd1234']);
      expect(uri.queryParametersAll['slug'], ['world-championship-1985']);
      expect(uri.queryParametersAll['kind'], ['book']);

      // Nothing to look for: no request at all.
      expect(await repo.fetchBooksForEvent(CollectionEventAnchors()), isEmpty);
      expect(http.requests, hasLength(1));
    });

    group('the session token', () {
      final now = DateTime.utc(2026, 9, 26, 12);
      Session session(String token, {required Duration expiresIn}) => Session(
        accessToken: token,
        tokenType: 'bearer',
        user: const User(
          id: 'u1',
          appMetadata: {},
          userMetadata: {},
          aud: 'authenticated',
          createdAt: '2026-01-01T00:00:00Z',
        ),
      )..expiresAt = now.add(expiresIn).millisecondsSinceEpoch ~/ 1000;

      test('a live token goes as it is, at once', () async {
        final live = session('live', expiresIn: const Duration(minutes: 30));
        final changes = StreamController<AuthState>.broadcast();
        addTearDown(changes.close);
        expect(
          await freshSessionToken(
            current: () => live,
            changes: changes.stream,
            now: () => now,
          ),
          'live',
        );
      });

      test('a spent token waits for the SDK to refresh it', () async {
        var current = session('spent', expiresIn: const Duration(seconds: 2));
        final changes = StreamController<AuthState>.broadcast();
        addTearDown(changes.close);
        final token = freshSessionToken(
          current: () => current,
          changes: changes.stream,
          now: () => now,
        );
        await Future<void>.delayed(Duration.zero);
        // A replayed state that is spent too does not end the wait.
        changes.add(AuthState(AuthChangeEvent.initialSession, current));
        await Future<void>.delayed(Duration.zero);
        current = session('fresh', expiresIn: const Duration(hours: 1));
        changes.add(AuthState(AuthChangeEvent.tokenRefreshed, current));
        expect(await token, 'fresh');
      });

      test('no refresh in time: the token it holds goes', () async {
        final spent = session('spent', expiresIn: -const Duration(minutes: 1));
        final changes = StreamController<AuthState>.broadcast();
        addTearDown(changes.close);
        expect(
          await freshSessionToken(
            current: () => spent,
            changes: changes.stream,
            now: () => now,
            wait: const Duration(milliseconds: 20),
          ),
          'spent',
        );
      });

      test('signed out: no token', () async {
        final changes = StreamController<AuthState>.broadcast();
        addTearDown(changes.close);
        expect(
          await freshSessionToken(current: () => null, changes: changes.stream),
          isNull,
        );
      });
    });

    test('an event page names its group, its tours and their slugs', () {
      Tour tour(String id, String slug) =>
          Tour.virtual(id: id, name: slug, slug: slug, dates: [], players: []);
      final broadcast = GroupBroadcast(
        id: 'gb_abcd1234',
        createdAt: DateTime(2026),
        name: 'Sinquefield Cup 2026',
        search: const [],
      );
      final anchors = collectionAnchorsForEvent(
        broadcast: broadcast,
        tours: [
          tour('abcd1234', 'sinquefield-cup-2026'),
          tour('efgh5678', 'sinquefield-cup-2026--rapid'),
        ],
      );
      expect(anchors.groups, ['gb_abcd1234']);
      expect(anchors.tours, ['abcd1234', 'efgh5678']);
      expect(anchors.slugs, [
        'sinquefield-cup-2026',
        'sinquefield-cup-2026--rapid',
      ]);

      // A database event on the same page: its PGN Event name and Site.
      final virtual = GroupBroadcast(
        id: virtualBroadcastId('Linares', site: 'Linares ESP'),
        createdAt: DateTime(2026),
        name: 'Linares',
        search: const [],
      );
      final db = collectionAnchorsForEvent(
        broadcast: virtual,
        tours: [tour(virtual.id, 'Linares')],
      );
      expect(db.events, ['Linares']);
      expect(db.site, 'Linares ESP');
      expect(db.groups, isEmpty);
      expect(db.tours, isEmpty);

      expect(collectionAnchorsForEvent(broadcast: null).isEmpty, isTrue);
    });
  });

  group('cards, tabs and missing fields', () {
    test('foreword and bookCount parse when present, null when not', () {
      Collection parse(Map<String, dynamic> extra) =>
          Collection.fromJson({'id': 'x', 'slug': 'x', ...extra});
      final full = parse({
        'kind': 'book',
        'foreword': '  I wrote this book for you.\n\nRead it slowly.  ',
      });
      expect(full.foreword, 'I wrote this book for you.\n\nRead it slowly.');
      expect(parse({'kind': 'book'}).foreword, isNull);
      expect(parse({'kind': 'book', 'foreword': null}).foreword, isNull);
      expect(parse({'kind': 'book', 'foreword': '   '}).foreword, isNull);

      expect(parse({'kind': 'event', 'bookCount': 3}).bookCount, 3);
      expect(parse({'kind': 'event', 'bookCount': '2'}).bookCount, 2);
      // Not said is unknown, never "no books".
      expect(parse({'kind': 'event'}).bookCount, isNull);
      expect(parse({'kind': 'event', 'bookCount': null}).bookCount, isNull);
      expect(parse({'kind': 'event', 'bookCount': 'many'}).bookCount, isNull);

      // A row with nothing but its identity still reads.
      final bare = Collection.fromJson({'id': 'y'});
      expect(bare.slug, 'y');
      expect(bare.title, 'Untitled');
      expect(bare.author, isNull);
      expect(bare.coverUrl, isNull);
      expect(bare.bookCount, isNull);
      expect(bare.foreword, isNull);
      expect(bare.events, isEmpty);
    });
  });
}
