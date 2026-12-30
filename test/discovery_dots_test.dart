import 'dart:async';
import 'dart:convert';

import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/screens/home/widget/bottom_nav_bar.dart';
import 'package:chessever2/screens/inbox/inbox_provider.dart';
import 'package:chessever2/services/attention_policy.dart';
import 'package:chessever2/services/discovery_dots/discovery_dot.dart';
import 'package:chessever2/services/discovery_dots/discovery_dots_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _FakeSource implements DiscoveryDotsSource {
  _FakeSource(this.cached);

  String cached;
  final controller = StreamController<String>.broadcast();

  @override
  Future<String> initialize() async => cached;

  @override
  Future<String> fetch() async => cached;

  @override
  Stream<String> get updates => controller.stream;
}

class _MemoryStore implements DiscoveryDotsSeenStore {
  _MemoryStore([Map<String, int>? initial]) : seen = {...?initial};

  Map<String, int> seen;

  @override
  Map<String, int> read() => seen;

  @override
  Future<void> write(Map<String, int> value) async => seen = value;
}

class _Subscription extends StateNotifier<SubscriptionState>
    implements SubscriptionNotifier {
  _Subscription(bool subscribed)
    : super(SubscriptionState(isSubscribed: subscribed));

  void setSubscribed(bool value) =>
      state = SubscriptionState(isSubscribed: value);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

String _config(
  List<Map<String, Object?>> dots, [
  List<Map<String, Object?>> targeted = const [],
]) => jsonEncode({'dots': dots, if (targeted.isNotEmpty) 'targeted': targeted});

class _FakeMatcher implements DiscoveryAudienceMatcher {
  _FakeMatcher(this.answer);

  Set<String> Function(Map<String, String> audiences) answer;
  final asked = <Map<String, String>>[];

  @override
  Future<Set<String>> match(Map<String, String> audiences) async {
    asked.add(audiences);
    return answer(audiences);
  }
}

/// An account long past its quiet first week, with a fresh delivery memory.
List<Override> _settledAccount() => [
  accountCreatedAtProvider.overrideWithValue(DateTime.utc(2020)),
  discoveryDotsDeliveryStoreProvider.overrideWithValue(_MemoryStore()),
];

const _feed = {
  'id': 'feed',
  'rev': 1,
  'target': 'home.tab.discovery',
  'trail': ['home.nav.home'],
  'message': 'Swipe through the best games here.',
};

void main() {
  group('parseDiscoveryDots', () {
    test('a published Search dock campaign follows Search to Home', () {
      final search = currentDiscoveryPath('home.nav.search', []);
      expect(search?.target, 'home.search');
      expect(search?.trail, ['home.nav.home']);
      expect(currentDiscoveryPath('versus.tab.about', []), isNull);
    });
    test('published Prep placements follow the renamed tabs', () {
      for (final entry in {
        'my_games': 'games',
        'opponents': 'profiles',
        'favorites': 'players',
      }.entries) {
        final id = 'prep.tab.${entry.key}';
        expect(currentDiscoveryPath(id, [])?.target, 'prep.tab.${entry.value}');
        expect(currentDiscoveryPath('board.bar.engine', [id])?.trail, [
          'prep.tab.${entry.value}',
        ]);
      }
    });
    test('reads a published dot', () {
      final dots = parseDiscoveryDots(_config([_feed]));
      expect(dots, hasLength(1));
      expect(dots.single.target, 'home.tab.discovery');
      expect(dots.single.trail, ['home.nav.home']);
      expect(dots.single.message, 'Swipe through the best games here.');
    });

    test('drops bad rows without losing good ones', () {
      final dots = parseDiscoveryDots(
        _config([
          {'id': 'no-target', 'rev': 1},
          {'id': 'zero-rev', 'rev': 0, 'target': 'a'},
          {'id': 'has@sign', 'rev': 1, 'target': 'a'},
          {'id': 'paused', 'rev': 1, 'target': 'a', 'enabled': false},
          _feed,
          {..._feed, 'message': 'duplicate id'},
        ]),
      );
      expect(dots.map((d) => d.id), ['feed']);
    });

    test('a Nudge on a surface that moved points at it where it is now; '
        'one on a surface that is gone is dropped', () {
      final dots = {
        for (final dot in parseDiscoveryDots(
          _config([
            // Collections left the dock for Discovery's first tile.
            {'id': 'slot', 'rev': 1, 'target': 'home.nav.collections'},
            {
              'id': 'authors',
              'rev': 1,
              'target': 'collections.tab.authors',
              'trail': ['home.nav.collections'],
            },
            // Events is on the dock again: Profile is no hop to it.
            {
              'id': 'upcoming',
              'rev': 1,
              'target': 'events.tab.upcoming',
              'trail': ['home.menu', 'home.nav.events'],
            },
            {
              'id': 'events',
              'rev': 1,
              'target': 'home.nav.events',
              'trail': ['home.menu'],
            },
            // Discovery's Miniatures, Events and Feed tiles left it.
            {
              'id': 'short',
              'rev': 1,
              'target': 'discovery.tile.miniatures',
              'trail': ['home.nav.home', 'home.tab.discovery'],
            },
            {
              'id': 'tile',
              'rev': 1,
              'target': 'discovery.tile.events',
              'trail': ['home.nav.home', 'home.tab.discovery'],
            },
            {
              'id': 'watch',
              'rev': 1,
              'target': 'discovery.tile.feed',
              'trail': ['home.nav.home', 'home.tab.discovery'],
            },
            // Profile's own rows still go through Profile.
            {
              'id': 'inbox',
              'rev': 1,
              'target': 'drawer.inbox',
              'trail': ['home.menu'],
            },
            // The side menu's Desktop row left with the side menu.
            {
              'id': 'desktop',
              'rev': 1,
              'target': 'drawer.desktop',
              'trail': ['home.menu'],
            },
          ]),
        ))
          dot.id: dot,
      };
      expect(dots.keys, [
        'slot',
        'authors',
        'upcoming',
        'events',
        'short',
        'tile',
        'watch',
        'inbox',
      ]);
      expect(dots['slot']!.target, 'discovery.tile.collections');
      expect(dots['slot']!.trail, ['home.nav.home', 'home.tab.discovery']);
      expect(dots['authors']!.target, 'collections.tab.authors');
      expect(dots['authors']!.trail, [
        'home.nav.home',
        'home.tab.discovery',
        'discovery.tile.collections',
      ]);
      expect(dots['upcoming']!.trail, ['home.nav.events']);
      expect(dots['events']!.trail, isEmpty);
      expect(dots['short']!.target, 'discovery.tile.reports');
      expect(dots['short']!.trail, ['home.nav.home', 'home.tab.discovery']);
      expect(dots['tile']!.target, 'home.nav.events');
      expect(dots['tile']!.trail, isEmpty);
      expect(dots['watch']!.target, 'home.nav.feed');
      expect(dots['watch']!.trail, isEmpty);
      expect(dots['inbox']!.trail, ['home.menu']);
      expect(litDiscoveryAnchors([dots['upcoming']!], const {}), {
        'home.nav.events',
        'events.tab.upcoming',
      });
    });

    test('treats garbage as no dots', () {
      expect(parseDiscoveryDots(''), isEmpty);
      expect(parseDiscoveryDots('not json'), isEmpty);
      expect(parseDiscoveryDots('[]'), isEmpty);
      expect(parseDiscoveryDots('{"dots":"nope"}'), isEmpty);
    });

    test('a blank message means a silent dot', () {
      final dots = parseDiscoveryDots(
        _config([
          {..._feed, 'message': '   '},
        ]),
      );
      expect(dots.single.message, isNull);
    });
    test(
      'reads marker words and tooltip links; bad links do not become actions',
      () {
        final dot = parseDiscoveryDots(
          _config([
            {
              ..._feed,
              'label': 'NEW',
              'messages': [
                {
                  'body': 'See your game reports.',
                  'action_url': 'https://chessever.com/reports',
                },
                {'body': 'Unsafe link.', 'action_url': 'javascript:alert(1)'},
                {'body': 'Go to Feed.', 'action_url': '/app/feed'},
              ],
            },
          ]),
        ).single;
        expect(dot.label, 'NEW');
        expect(
          dot.tooltipMessages[0].actionUrl.toString(),
          'https://chessever.com/reports',
        );
        expect(dot.tooltipMessages[1].actionUrl, isNull);
        expect(
          dot.tooltipMessages[2].actionUrl.toString(),
          'https://chessever.com/app/feed',
        );
        expect(discoveryNudgeLabel('TOO-LONG-WORD'), isNull);
        expect(discoveryNudgeLabel('Two words'), isNull);
        expect(discoveryNudgeLabel('New'), 'New');
      },
    );
  });

  group('visibility', () {
    final dot = parseDiscoveryDots(_config([_feed])).single;

    test('lights the target and its trail, nothing else', () {
      expect(litDiscoveryAnchors([dot], const {}), {
        'home.tab.discovery',
        'home.nav.home',
      });
    });

    test('passing a hop retires only that hop', () {
      final result = acknowledgeDiscoveryAnchor([dot], 'home.nav.home', {});
      expect(result.message, isNull);
      expect(litDiscoveryAnchors([dot], result.seen), {'home.tab.discovery'});
    });

    test('standing on a hop retires every hop before it', () {
      // The published Prep nudge: Home (bottom bar) → My Space → My Prep → tab.
      final prep = parseDiscoveryDots(
        _config([
          {
            'id': 'prep',
            'rev': 1,
            'target': 'prep.tab.games',
            'trail': [
              'home.nav.home',
              'home.tab.my_space',
              'my_space.tile.my_prep',
            ],
          },
        ]),
      ).single;
      final result = acknowledgeDiscoveryAnchor(
        [prep],
        'my_space.tile.my_prep',
        {},
      );
      expect(litDiscoveryAnchors([prep], result.seen), {'prep.tab.games'});
    });

    test('the live Prep nudge clears the bottom bar once Prep is tapped', () {
      // Remote Config discovery_dots v12, verbatim.
      const live =
          '{"dots":[{"id":"prep","rev":1792285788580,'
          '"target":"my_space.tile.my_prep",'
          '"trail":["home.nav.home","home.tab.my_space"],'
          '"message":"","label":"","messages":[],"enabled":true,'
          '"name":"Prep"}]}';
      final dots = parseDiscoveryDots(live);
      expect(litDiscoveryAnchors(dots, const {}), {
        'home.nav.home',
        'home.tab.my_space',
        'my_space.tile.my_prep',
      });
      final result = acknowledgeDiscoveryAnchor(
        dots,
        'my_space.tile.my_prep',
        const {},
      );
      expect(litDiscoveryAnchors(dots, result.seen), isEmpty);
    });

    test('reaching the target retires the trail and returns the message', () {
      final result = acknowledgeDiscoveryAnchor(
        [dot],
        'home.tab.discovery',
        {},
      );
      expect(result.message, 'Swipe through the best games here.');
      expect(litDiscoveryAnchors([dot], result.seen), isEmpty);
    });

    test('a higher revision shows a dismissed dot again', () {
      final seen = acknowledgeDiscoveryAnchor(
        [dot],
        'home.tab.discovery',
        {},
      ).seen;
      final again = parseDiscoveryDots(
        _config([
          {..._feed, 'rev': 2},
        ]),
      ).single;
      expect(litDiscoveryAnchors([again], seen), {
        'home.tab.discovery',
        'home.nav.home',
      });
    });
    test('all messages at one target stack, while trail hops show none', () {
      final dots = parseDiscoveryDots(
        _config([
          {
            ..._feed,
            'messages': [
              {'body': 'First'},
              {'body': 'Second'},
            ],
          },
          {..._feed, 'id': 'another', 'message': 'Third'},
        ]),
      );
      expect(
        acknowledgeDiscoveryAnchor(dots, 'home.nav.home', {}).messages,
        isEmpty,
      );
      final result = acknowledgeDiscoveryAnchor(dots, 'home.tab.discovery', {});
      expect(result.messages.map((m) => m.body), ['First', 'Second', 'Third']);
      expect(litDiscoveryAnchors(dots, result.seen), isEmpty);
    });
  });

  test('discoveryDotId slugs a label inside its scope', () {
    expect(discoveryDotId('home.tab', 'My Space'), 'home.tab.my_space');
    expect(discoveryDotId('drawer', ' Rate us! '), 'drawer.rate_us');
  });

  group('audiences', () {
    final premiumAudience = 'a' * 64;
    final androidAudience = 'b' * 64;
    final premium = {
      'id': 'premium-reports',
      'rev': 1,
      'target': 'discovery.tile.reports',
      'audience_id': premiumAudience,
    };
    final android = {
      'id': 'android-prep',
      'rev': 1,
      'target': 'my_space.tile.my_prep',
      'audience_id': androidAudience,
    };

    test('targeted rows carry their audience id; damaged ones are dropped', () {
      final dots = parseDiscoveryDots(
        _config(
          [_feed],
          [
            premium,
            {...android, 'audience_id': ''},
            {...android, 'id': 'no-audience', 'audience_id': null},
            {...android, 'id': 'short-id', 'audience_id': 'premium'},
            {
              ...android,
              'id': 'inline-filters',
              'audience_id': null,
              'audience': {'platform': 'android'},
            },
            {...premium, 'target': 'duplicate.id'},
          ],
        ),
      );
      expect(dots.map((d) => d.id), ['feed', 'premium-reports']);
      expect(dots.first.targeted, isFalse);
      expect(dots.last.audienceId, premiumAudience);
    });

    test('a targeted dot shows only once the server matched it', () {
      final dots = parseDiscoveryDots(_config([_feed], [premium, android]));
      ids(Set<String>? matched) =>
          visibleDiscoveryDots(dots, matched).map((d) => d.id);
      expect(ids(null), ['feed']);
      expect(ids({}), ['feed']);
      expect(ids({'premium-reports'}), ['feed', 'premium-reports']);
    });

    Future<(ProviderContainer, _FakeSource, _FakeMatcher)> load({
      required String? viewer,
      required Set<String> Function(Map<String, String>) answer,
      List<Map<String, Object?>>? targeted,
      List<Map<String, Object?>> everyone = const [_feed],
    }) async {
      targeted ??= [premium, android];
      final source = _FakeSource(_config(everyone, targeted));
      final matcher = _FakeMatcher(answer);
      final container = ProviderContainer(
        overrides: [
          discoveryDotsSourceProvider.overrideWithValue(source),
          discoveryDotsSeenStoreProvider.overrideWithValue(_MemoryStore()),
          discoveryAudienceMatcherProvider.overrideWithValue(matcher),
          discoveryAudienceViewerProvider.overrideWith((ref) => viewer),
          ..._settledAccount(),
        ],
      );
      addTearDown(container.dispose);
      container.listen(discoveryDotsProvider, (_, _) {});
      await pumpEventQueue();
      return (container, source, matcher);
    }

    test(
      'lights the targeted dots the server matched for this person',
      () async {
        final (container, _, matcher) = await load(
          viewer: 'user-1',
          answer: (_) => {'premium-reports'},
          everyone: const [],
        );
        final lit = container.read(discoveryDotsProvider).lit;
        expect(lit, contains('discovery.tile.reports'));
        expect(lit, isNot(contains('my_space.tile.my_prep')));
        expect(matcher.asked.last, {
          'premium-reports': premiumAudience,
          'android-prep': androidAudience,
        });
        // The cached and fetched config are the same: one question, not two.
        expect(matcher.asked, hasLength(1));
      },
    );

    test('hides targeted dots with no account or a failed check', () async {
      final signedOut = await load(
        viewer: null,
        answer: (_) => {'premium-reports'},
      );
      expect(signedOut.$3.asked, isEmpty);
      expect(
        signedOut.$1.read(discoveryDotsProvider).lit,
        isNot(contains('discovery.tile.reports')),
      );
      final failing = await load(
        viewer: 'user-1',
        answer: (_) => throw StateError('offline'),
      );
      expect(failing.$1.read(discoveryDotsProvider).lit, {
        'home.tab.discovery',
        'home.nav.home',
      });
    });

    test('asks again when the published audiences change', () async {
      final (container, source, matcher) = await load(
        viewer: 'user-1',
        answer: (audiences) => audiences.keys.toSet(),
        everyone: const [],
      );
      // Both match; one campaign lights at a time, in publication order.
      expect(container.read(discoveryDotsProvider).lit, {
        'discovery.tile.reports',
      });
      matcher.answer = (_) => {};
      source.controller.add(
        _config(
          [_feed],
          [
            {...premium, 'audience_id': 'c' * 64},
          ],
        ),
      );
      await pumpEventQueue();
      expect(matcher.asked, hasLength(2));
      expect(
        container.read(discoveryDotsProvider).lit,
        isNot(contains('discovery.tile.reports')),
      );
    });
  });

  group('attention rules', () {
    const today = {'id': 'today', 'rev': 1, 'target': 'home.tab.today'};
    const prep = {'id': 'prep', 'rev': 1, 'target': 'my_space.tile.my_prep'};
    final now = DateTime.utc(2026, 10, 28, 12);
    final nowMs = now.millisecondsSinceEpoch;
    final day = const Duration(days: 1).inMilliseconds;

    /// One app launch: a fresh notifier over the device's [seen] and
    /// [delivered] memory.
    Future<(ProviderContainer, StateProvider<DateTime?>)> launch(
      List<Map<String, Object?>> dots, {
      required DateTime? createdAt,
      _MemoryStore? seen,
      _MemoryStore? delivered,
      List<Override> overrides = const [],
    }) async {
      final account = StateProvider<DateTime?>((ref) => createdAt);
      final container = ProviderContainer(
        overrides: [
          discoveryDotsSourceProvider.overrideWithValue(
            _FakeSource(_config(dots)),
          ),
          discoveryDotsSeenStoreProvider.overrideWithValue(
            seen ?? _MemoryStore(),
          ),
          discoveryDotsDeliveryStoreProvider.overrideWithValue(
            delivered ?? _MemoryStore(),
          ),
          attentionClockProvider.overrideWithValue(() => now),
          accountCreatedAtProvider.overrideWith((ref) => ref.watch(account)),
          ...overrides,
        ],
      );
      addTearDown(container.dispose);
      container.listen(discoveryDotsProvider, (_, _) {});
      await pumpEventQueue();
      return (container, account);
    }

    test(
      'only campaigns with a reachable placement take the Feed slot',
      () async {
        const bot = {'id': 'bot', 'rev': 1, 'target': 'home.nav.botvinnik'};
        const plan = {
          'id': 'plan',
          'rev': 1,
          'target': 'profile.free_plan',
          'trail': ['home.menu'],
        };
        const inbox = {'id': 'inbox', 'rev': 1, 'target': 'drawer.inbox'};
        const feed = {'id': 'feed', 'rev': 1, 'target': 'home.nav.feed'};
        final botEnabled = StateProvider((ref) => false);
        final inboxReady = StateProvider((ref) => false);
        final subscription = _Subscription(true);
        final deliveries = _MemoryStore({'1:bot': nowMs - 2 * day});
        final (container, _) = await launch(
          [bot, plan, inbox, feed],
          createdAt: DateTime.utc(2020),
          delivered: deliveries,
          overrides: [
            botvinnikTabAvailableProvider.overrideWith(
              (ref) => ref.watch(botEnabled),
            ),
            inboxAvailableProvider.overrideWith((ref) => ref.watch(inboxReady)),
            subscriptionProvider.overrideWith((ref) => subscription),
          ],
        );
        Set<String> lit() => container.read(discoveryDotsProvider).lit;
        expect(lit(), {'home.nav.feed'});
        expect(deliveries.seen, {
          '1:bot': nowMs - 2 * day,
          '1:plan': nowMs,
          '1:inbox': nowMs,
          '1:feed': nowMs,
        });

        container.read(inboxReady.notifier).state = true;
        await pumpEventQueue();
        expect(lit(), {'drawer.inbox'});
        subscription.setSubscribed(false);
        await pumpEventQueue();
        expect(lit(), {'home.menu', 'profile.free_plan'});
        container.read(botEnabled.notifier).state = true;
        await pumpEventQueue();
        expect(lit(), {'home.nav.botvinnik'});
        container
            .read(discoveryDotsProvider.notifier)
            .acknowledge('home.nav.botvinnik');
        subscription.setSubscribed(true);
        await pumpEventQueue();
        expect(lit(), isEmpty);
      },
    );

    test(
      'an unrelated campaign reads no conditional placement providers',
      () async {
        var reads = 0;
        final (container, _) = await launch(
          [today],
          createdAt: DateTime.utc(2020),
          overrides: [
            botvinnikTabAvailableProvider.overrideWith((_) {
              reads++;
              return true;
            }),
            inboxAvailableProvider.overrideWith((_) {
              reads++;
              return true;
            }),
            subscriptionProvider.overrideWith((_) {
              reads++;
              return _Subscription(false);
            }),
          ],
        );
        expect(container.read(discoveryDotsProvider).lit, {'home.tab.today'});
        expect(reads, 0);
      },
    );

    test(
      'a new account absorbs its first week; only later dots light',
      () async {
        final seen = _MemoryStore();
        final (first, _) = await launch(
          [_feed, today],
          createdAt: now.subtract(const Duration(days: 2)),
          seen: seen,
        );
        expect(first.read(discoveryDotsProvider).lit, isEmpty);
        expect(seen.seen, {'feed': 1, 'today': 1});

        final (later, _) = await launch(
          [_feed, today, prep],
          createdAt: now.subtract(const Duration(days: 8)),
          seen: seen,
        );
        expect(later.read(discoveryDotsProvider).lit, {
          'my_space.tile.my_prep',
        });
      },
    );

    test('dots wait for an account instead of guessing its age', () async {
      final seen = _MemoryStore();
      final (container, account) = await launch(
        [_feed],
        createdAt: null,
        seen: seen,
      );
      expect(container.read(discoveryDotsProvider).lit, isEmpty);
      expect(seen.seen, isEmpty);

      container.read(account.notifier).state = DateTime.utc(2020);
      await pumpEventQueue();
      expect(container.read(discoveryDotsProvider).lit, {
        'home.tab.discovery',
        'home.nav.home',
      });
    });

    test(
      'one campaign at a time; the next waits for the next launch',
      () async {
        final seen = _MemoryStore();
        final delivered = _MemoryStore();
        final (first, _) = await launch(
          [today, prep],
          createdAt: DateTime.utc(2020),
          seen: seen,
          delivered: delivered,
        );
        expect(first.read(discoveryDotsProvider).lit, {'home.tab.today'});
        first
            .read(discoveryDotsProvider.notifier)
            .acknowledge('home.tab.today');
        expect(first.read(discoveryDotsProvider).lit, isEmpty);

        final (next, _) = await launch(
          [today, prep],
          createdAt: DateTime.utc(2020),
          seen: seen,
          delivered: delivered,
        );
        expect(next.read(discoveryDotsProvider).lit, {'my_space.tile.my_prep'});
      },
    );

    test(
      'the first received campaign leads; a month unseen retires it',
      () async {
        final delivered = _MemoryStore({
          '1:today': nowMs - 2 * day,
          '1:prep': nowMs - 5 * day,
          '1:unpublished': nowMs - day,
        });
        final (container, _) = await launch(
          [today, prep],
          createdAt: DateTime.utc(2020),
          delivered: delivered,
        );
        expect(container.read(discoveryDotsProvider).lit, {
          'my_space.tile.my_prep',
        });
        expect(delivered.seen.keys, unorderedEquals(['1:today', '1:prep']));

        delivered.seen = {
          '1:today': nowMs - 2 * day,
          '1:prep': nowMs - 31 * day,
        };
        final (later, _) = await launch(
          [today, prep],
          createdAt: DateTime.utc(2020),
          delivered: delivered,
        );
        expect(later.read(discoveryDotsProvider).lit, {'home.tab.today'});
      },
    );

    test('a raised revision is received anew', () {
      final dots = parseDiscoveryDots(
        _config([
          {...today, 'rev': 2},
        ]),
      );
      expect(
        nextDiscoveryDot(
          dots,
          seen: const {'today': 1},
          delivered: {'1:today': nowMs - 40 * day},
          now: now,
          shelfLife: announcementShelfLife,
        )?.id,
        'today',
      );
    });
  });
}
