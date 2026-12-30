import 'dart:async';
import 'dart:convert';

import 'package:chessever2/providers/auth_state_provider.dart';
import 'package:chessever2/providers/email_choice_provider.dart';
import 'package:chessever2/providers/notification_preferences_provider.dart';
import 'package:chessever2/providers/starred_events_provider.dart';
import 'package:chessever2/repository/authentication/model/app_user.dart';
import 'package:chessever2/repository/favorites/favorite_metadata.dart';
import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/email_consent_prompt.dart';
import 'package:chessever2/utils/favorite_alerts.dart';
import 'package:chessever2/widgets/star_notifications.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _MemoryCache implements AppDatabase {
  final values = <String, String>{};
  @override
  Future<String?> getString(String key) async => values[key];
  @override
  Future<void> setString(String key, String value) async => values[key] = value;
  @override
  Future<void> remove(String key) async => values.remove(key);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Map<String, Map<String, dynamic>> accounts;
  late List<Map<String, dynamic>> writes;
  late SupabaseClient client;
  late bool failWrite;
  late bool failRead;
  Completer<void>? blockedWrite;
  Completer<void>? blockedRead;
  setUp(() {
    accounts = {
      'account-a': {
        'favorite_player_news_alerts': true,
        'favorite_player_alerts': false,
        'favorite_event_alerts': true,
      },
      'account-b': {'favorite_player_news_alerts': true},
    };
    writes = [];
    failWrite = false;
    failRead = false;
    blockedWrite = null;
    blockedRead = null;
    client = SupabaseClient(
      'https://fixture.invalid',
      'synthetic-public-key',
      httpClient: MockClient((request) async {
        expect(request.url.path, '/rest/v1/user_notification_preferences');
        if (request.method == 'GET') {
          if (failRead) {
            return http.Response(
              '{"message":"offline"}',
              400,
              request: request,
            );
          }
          final owner = request.url.queryParameters['user_id']!.substring(3);
          final row = jsonEncode(accounts[owner]);
          await blockedRead?.future;
          return http.Response(
            row,
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        final row = Map<String, dynamic>.from(jsonDecode(request.body) as Map);
        writes.add(row);
        await blockedWrite?.future;
        if (failWrite) {
          return http.Response(
            '{"code":"synthetic","message":"Offline fixture"}',
            503,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        final stored = accounts[row['user_id']]!;
        final onlyIfMissing =
            request.headers['Prefer']?.contains('ignore-duplicates') ?? false;
        if (onlyIfMissing && stored.isNotEmpty) {
          return http.Response('', 201, request: request);
        }
        stored.addAll(row);
        return http.Response('', 201, request: request);
      }),
    );
  });
  tearDown(() async => client.dispose());
  final ownerProvider = StateProvider<String?>((ref) => 'account-a');
  ProviderContainer device([AppDatabase? cache]) => ProviderContainer(
    overrides: [
      if (cache != null)
        notificationPreferencesCacheProvider.overrideWithValue(cache),
      notificationPreferencesClientProvider.overrideWithValue(client),
      currentUserProvider.overrideWith((ref) {
        final id = ref.watch(ownerProvider);
        return id == null
            ? null
            : AppUser(id: id, createdAt: DateTime.utc(2026), isAnonymous: true);
      }),
    ],
  );

  test('Chess World defaults on when there is no saved choice', () async {
    expect(NotificationPreferences.defaults.callToActionAlerts, true);
    final c = device();
    addTearDown(c.dispose);
    final prefs = await c.read(notificationPreferencesProvider.future);
    expect(prefs.callToActionAlerts, true);
  });

  test('Chess World preserves an existing saved opt-out', () async {
    accounts['account-a']!['call_to_action_alerts'] = false;
    final c = device();
    addTearDown(c.dispose);
    final prefs = await c.read(notificationPreferencesProvider.future);
    expect(prefs.callToActionAlerts, false);
    expect(writes, isEmpty);
  });

  test(
    'two devices share account News choice while games/events remain unchanged',
    () async {
      final first = device(), second = device();
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      await first.read(notificationPreferencesProvider.future);
      await second.read(notificationPreferencesProvider.future);
      await first
          .read(notificationPreferencesProvider.notifier)
          .setFavoritePlayerNewsAlerts(false);
      expect(writes.single, {
        'user_id': 'account-a',
        'favorite_player_news_alerts': false,
      });
      second.invalidate(notificationPreferencesProvider);
      final restored = await second.read(
        notificationPreferencesProvider.future,
      );
      expect(restored.favoritePlayerNewsAlerts, false);
      expect(restored.favoritePlayerAlerts, false);
      expect(restored.favoriteEventAlerts, true);
    },
  );
  test(
    'changing accounts reads the new owner instead of restoring device-local News choice',
    () async {
      final c = device();
      addTearDown(c.dispose);
      await c.read(notificationPreferencesProvider.future);
      await c
          .read(notificationPreferencesProvider.notifier)
          .setFavoritePlayerNewsAlerts(false);
      c.read(ownerProvider.notifier).state = 'account-b';
      await c.read(notificationPreferencesProvider.future);
      expect(
        c
            .read(notificationPreferencesProvider)
            .requireValue
            .favoritePlayerNewsAlerts,
        true,
      );
      await c
          .read(notificationPreferencesProvider.notifier)
          .setFavoritePlayerNewsAlerts(false);
      expect(writes.map((r) => r['user_id']), ['account-a', 'account-b']);
    },
  );
  test(
    'failed account save reports an error and restores the previously confirmed toggle',
    () async {
      final c = device();
      addTearDown(c.dispose);
      await c.read(notificationPreferencesProvider.future);
      failWrite = true;
      await expectLater(
        c
            .read(notificationPreferencesProvider.notifier)
            .setFavoritePlayerNewsAlerts(false),
        throwsA(isA<PostgrestException>()),
      );
      expect(
        c
            .read(notificationPreferencesProvider)
            .requireValue
            .favoritePlayerNewsAlerts,
        true,
      );
      expect(accounts['account-a']!['favorite_player_news_alerts'], true);
    },
  );
  test('rapid toggles serialize and persist the last account choice', () async {
    final c = device();
    addTearDown(c.dispose);
    await c.read(notificationPreferencesProvider.future);
    final n = c.read(notificationPreferencesProvider.notifier);
    await Future.wait([
      n.setFavoritePlayerNewsAlerts(false),
      n.setFavoritePlayerNewsAlerts(true),
      n.setFavoritePlayerNewsAlerts(false),
    ]);
    expect(writes.map((r) => r['favorite_player_news_alerts']), [
      false,
      true,
      false,
    ]);
    expect(accounts['account-a']!['favorite_player_news_alerts'], false);
  });
  test(
    'queued toggle from the previous account cannot change the next account',
    () async {
      final c = device();
      addTearDown(c.dispose);
      await c.read(notificationPreferencesProvider.future);
      blockedWrite = Completer<void>();
      final n = c.read(notificationPreferencesProvider.notifier);
      final first = n.setFavoritePlayerNewsAlerts(false);
      await Future<void>.delayed(Duration.zero);
      final queued = n.setFavoritePlayerNewsAlerts(true);
      c.read(ownerProvider.notifier).state = 'account-b';
      await c.read(notificationPreferencesProvider.future);
      blockedWrite!.complete();
      await Future.wait([first, queued]);
      expect(writes, hasLength(1));
      expect(writes.single['user_id'], 'account-a');
      expect(
        c
            .read(notificationPreferencesProvider)
            .requireValue
            .favoritePlayerNewsAlerts,
        true,
      );
    },
  );
  test(
    'resuming another device reloads the account setting without waiting for a silent push',
    () async {
      final c = device();
      addTearDown(c.dispose);
      await c.read(notificationPreferencesProvider.future);
      accounts['account-a']!['favorite_player_news_alerts'] = false;
      c
          .read(notificationPreferencesProvider.notifier)
          .didChangeAppLifecycleState(AppLifecycleState.resumed);
      await pumpEventQueue();
      expect(
        (await c.read(
          notificationPreferencesProvider.future,
        )).favoritePlayerNewsAlerts,
        false,
      );
      expect(writes, isEmpty);
    },
  );
  test('a read that began before a change does not undo it', () async {
    final c = device();
    addTearDown(c.dispose);
    await c.read(notificationPreferencesProvider.future);
    final n = c.read(notificationPreferencesProvider.notifier);
    blockedRead = Completer<void>();
    n.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await pumpEventQueue();
    await n.setFavoritePlayerNewsAlerts(false);
    await n.setHeadsUpAlerts(true);
    accounts['account-a']!['daily_digest'] = true;
    blockedRead!.complete();
    await pumpEventQueue();
    final prefs = c.read(notificationPreferencesProvider).requireValue;
    expect(prefs.favoritePlayerNewsAlerts, isFalse);
    expect(prefs.headsUpAlerts, isTrue);
    // Read once more after the change, so another device's is there too.
    expect(prefs.dailyDigest, isTrue);
  });
  test(
    'an unrelated game preference save cannot restore stale News state from another device',
    () async {
      final c = device();
      addTearDown(c.dispose);
      await c.read(notificationPreferencesProvider.future);
      accounts['account-a']!['favorite_player_news_alerts'] = false;
      await c
          .read(notificationPreferencesProvider.notifier)
          .setHeadsUpAlerts(true);
      expect(writes.single.containsKey('favorite_player_news_alerts'), false);
      expect(accounts['account-a']!['favorite_player_news_alerts'], false);
    },
  );
  test(
    'disable all includes News even when this device has a stale disabled value',
    () async {
      accounts['account-a']!['favorite_player_news_alerts'] = false;
      final c = device();
      addTearDown(c.dispose);
      await c.read(notificationPreferencesProvider.future);
      accounts['account-a']!['favorite_player_news_alerts'] = true;
      await c.read(notificationPreferencesProvider.notifier).disableAll();
      expect(writes.single['favorite_player_news_alerts'], false);
      expect(accounts['account-a']!['favorite_player_news_alerts'], false);
    },
  );

  group('after the choices failed to load and this phone has no copy', () {
    late Map<String, dynamic> saved;

    /// The reader's own choices, none of them a default.
    setUp(() {
      saved = accounts['account-a'] = {
        'user_id': 'account-a',
        'favorite_event_alerts': false,
        'favorite_player_alerts': false,
        'favorite_player_news_alerts': false,
        'heads_up_alerts': true,
        'daily_digest': true,
        'call_to_action_alerts': false,
        'book_update_alerts': false,
        'repertoire_alerts': false,
        'fp_classical': false,
        'fp_rapid': false,
        'fp_blitz': true,
        'se_classical': false,
        'se_rapid': false,
        'se_blitz': true,
        'notify_blitz': true,
        'heads_up_lead_minutes': 10,
      };
      failRead = true;
    });

    Future<Map<String, dynamic>> change(
      Future<void> Function(NotificationPreferencesNotifier) change,
    ) async {
      final before = Map.of(saved);
      final c = device();
      addTearDown(c.dispose);
      await c.read(notificationPreferencesProvider.future);
      await change(c.read(notificationPreferencesProvider.notifier));
      return {
        for (final e in saved.entries)
          if (e.value != before[e.key]) e.key: e.value,
      };
    }

    test('changing one leaves the others', () async {
      expect(await change((n) => n.setDailyDigest(false)), {
        'daily_digest': false,
      });
    });

    test('News, and Disable all, change only what they name', () async {
      expect(await change((n) => n.setFavoritePlayerNewsAlerts(true)), {
        'favorite_player_news_alerts': true,
      });
      expect(await change((n) => n.disableAll()), {
        'favorite_player_news_alerts': false,
        'heads_up_alerts': false,
        'daily_digest': false,
      });
    });

    test('an unknown half cannot switch a legacy shared filter on', () async {
      expect(await change((n) => n.setFpClassical(true)), {
        'fp_classical': true,
      });
      expect(await change((n) => n.setSeBlitz(false)), {
        'se_blitz': false,
        'notify_blitz': false,
      });
    });

    test('an account with no row gets one with the app\'s defaults', () async {
      saved = accounts['account-a'] = {};
      await change((n) => n.setDailyDigest(true));
      expect(saved['daily_digest'], isTrue);
      expect(saved['heads_up_alerts'], isFalse);
      expect(saved['heads_up_lead_minutes'], 30);
    });

    test('with no row, a change not sent yet still shows and goes', () async {
      accounts['account-a'] = {};
      failRead = false;
      failWrite = true;
      final c = device();
      addTearDown(c.dispose);
      await c.read(notificationPreferencesProvider.future);
      await c
          .read(notificationPreferencesProvider.notifier)
          .setCallToActionAlerts(false);
      failWrite = false;
      c.invalidate(notificationPreferencesProvider);
      final prefs = await c.read(notificationPreferencesProvider.future);
      expect(prefs.callToActionAlerts, isFalse);
      await pumpEventQueue();
      expect(accounts['account-a']!['call_to_action_alerts'], isFalse);
    });
  });

  test('a change that could not be saved goes after the next load', () async {
    final c = device();
    addTearDown(c.dispose);
    await c.read(notificationPreferencesProvider.future);
    final n = c.read(notificationPreferencesProvider.notifier);
    failWrite = true;
    await n.setHeadsUpAlerts(true);
    failWrite = false;
    // A reload shows the server's older row; the choice stays on screen.
    c.invalidate(notificationPreferencesProvider);
    expect(
      (await c.read(notificationPreferencesProvider.future)).headsUpAlerts,
      isTrue,
    );
    await pumpEventQueue();
    expect(accounts['account-a']!['heads_up_alerts'], isTrue);
    final sent = writes.length;
    await n.setDailyDigest(true);
    expect(writes.skip(sent), [
      {'user_id': 'account-a', 'daily_digest': true},
    ]);
  });

  group('changed offline, then the app was closed', () {
    final cache = _MemoryCache();

    /// Sees the account, goes offline, asks for 10 minutes, is closed.
    setUp(() async {
      cache.values.clear();
      accounts['account-a']!['heads_up_lead_minutes'] = 30;
      final c = device(cache);
      await c.read(notificationPreferencesProvider.future);
      failRead = failWrite = true;
      final n = c.read(notificationPreferencesProvider.notifier);
      await n.setHeadsUpLeadMinutes(10);
      await n.setDailyDigest(true);
      c.dispose();
      failRead = failWrite = false;
      writes.clear();
    });

    test('it is sent by the next load, once', () async {
      for (var run = 0; run < 2; run++) {
        final c = device(cache);
        final prefs = await c.read(notificationPreferencesProvider.future);
        expect(prefs.headsUpLeadMinutes, 10);
        await pumpEventQueue();
        c.dispose();
      }
      expect(writes, [
        {
          'user_id': 'account-a',
          'heads_up_lead_minutes': 10,
          'daily_digest': true,
        },
      ]);
    });

    test('another account neither shows nor gets it', () async {
      final c = device(cache);
      addTearDown(c.dispose);
      c.read(ownerProvider.notifier).state = 'account-b';
      final prefs = await c.read(notificationPreferencesProvider.future);
      expect(prefs.headsUpLeadMinutes, 30);
      await pumpEventQueue();
      expect(writes, isEmpty);
    });

    test('a later choice on another device wins', () async {
      accounts['account-a']!.addAll({
        'heads_up_lead_minutes': 20,
        'updated_at': DateTime.now()
            .add(const Duration(minutes: 1))
            .toUtc()
            .toIso8601String(),
      });
      final c = device(cache);
      addTearDown(c.dispose);
      final prefs = await c.read(notificationPreferencesProvider.future);
      expect(prefs.headsUpLeadMinutes, 20);
      await pumpEventQueue();
      expect(writes, [
        {'user_id': 'account-a', 'daily_digest': true},
      ]);
    });
  });

  test('a favorite keeps its own alerts and older rows follow the account', () {
    const own = PlayerAlerts(blitz: false, everyGame: true, reminder: 5);
    expect(PlayerAlerts.ownOf({kFavoriteAlertsKey: own.toJson()}), own);
    // Rows without a choice, and one a newer build may write differently.
    expect(PlayerAlerts.ownOf({'title': 'GM'}), isNull);
    expect(PlayerAlerts.ownOf({kFavoriteAlertsKey: null}), isNull);
    expect(
      PlayerAlerts.ownOf({
        kFavoriteAlertsKey: {'blitz': 'maybe', 'reminder': 7},
      }),
      const PlayerAlerts(),
    );
    const event = EventAlerts(start: false, reminder: 30);
    expect(EventAlerts.ownOf({kFavoriteAlertsKey: event.toJson()}), event);
    // The older reminder switch still holds until a player has its own.
    final old = NotificationPreferences.defaults.copyWith(
      headsUpAlerts: true,
      headsUpLeadMinutes: 5,
    );
    expect(old.playerAlerts.reminder, 5);
    expect(old.copyWith(fpReminderMinutes: 0).playerAlerts.reminder, 0);
  });

  test('a change to one favorite keeps what another device chose', () async {
    Map<String, dynamic>? sent;
    final rows = SupabaseClient(
      'https://fixture.invalid',
      'synthetic-public-key',
      httpClient: MockClient((request) async {
        if (request.method == 'PATCH') {
          sent = jsonDecode(request.body) as Map<String, dynamic>;
        }
        return http.Response(
          '{"metadata":{"title":"GM","alerts":{"blitz":false}}}',
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    addTearDown(rows.dispose);
    await patchFavoriteMetadata(
      rows,
      table: 'user_favorite_players',
      userId: 'account-a',
      column: 'id',
      value: 'favorite',
      patch: {'starAlertsOptIn': false},
    );
    expect(sent, {
      'metadata': {
        'title': 'GM',
        'alerts': {'blitz': false},
        'starAlertsOptIn': false,
      },
    });
  });

  test('quick changes land in order and only saved ones stay', () async {
    var shown = <String, dynamic>{'bell': 0};
    final sent = <Object?>[];
    final writes = FavoriteMetadataWrites();
    Future<void> tap(int bell, {bool fails = false}) => writes.write(
      'favorite',
      current: shown,
      patch: {'bell': bell},
      show: (changes) => shown = {...shown, ...changes},
      send: () async {
        sent.add(bell);
        if (fails) throw StateError('offline');
      },
    );
    final lost = [tap(1, fails: true), tap(2, fails: true)];
    expect(shown['bell'], 2);
    await Future.wait([for (final t in lost) expectLater(t, throwsStateError)]);
    expect(shown['bell'], 0);
    await Future.wait([
      tap(3),
      expectLater(tap(4, fails: true), throwsStateError),
    ]);
    expect(shown['bell'], 3);
    expect(sent, [1, 2, 3, 4]);
  });

  test('"Use for all players" that is not saved changes nothing', () async {
    final c = device();
    addTearDown(c.dispose);
    final before = await c.read(notificationPreferencesProvider.future);
    failWrite = true;
    await expectLater(
      c
          .read(notificationPreferencesProvider.notifier)
          .setPlayerAlerts(const PlayerAlerts(blitz: false, reminder: 5)),
      throwsA(isA<PostgrestException>()),
    );
    final after = c.read(notificationPreferencesProvider).requireValue;
    expect(after.playerAlerts, before.playerAlerts);
    expect(after.fpReminderMinutes, isNull);
  });

  group('the email answer given at sign-up', () {
    late EmailAnswerAccount? account;
    EmailAnswerAccount guest() => (id: 'guest', guest: true, isNew: true);
    EmailAnswerAccount real(String id, {bool isNew = true}) =>
        (id: id, guest: false, isNew: isNew);
    late String? known;
    late bool offline;
    late List<(String, bool)> filed;
    late _MemoryCache phone;
    late SignUpEmailAnswers answers;
    setUp(() {
      account = null;
      known = null;
      offline = false;
      filed = [];
      phone = _MemoryCache();
      answers = SignUpEmailAnswers(
        storage: () => phone,
        account: () => account,
        rpc: (name, [params]) async {
          await Future<void>.delayed(Duration.zero);
          if (offline) throw StateError('offline');
          if (name == 'my_email_choice') return known;
          final yes = params!['p_yes'] as bool;
          filed.add((account!.id, yes));
          return known = yes ? 'yes' : 'no';
        },
      );
    });

    test('is filed once, though sign-in asks at the same moment', () async {
      account = real('new');
      await Future.wait([
        answers.retry(),
        answers.finish(true),
        answers.retry(),
      ]);
      expect(filed, [('new', true)]);
      expect(phone.values, isEmpty);
    });

    test('waits for its own account after a failed save', () async {
      account = real('new');
      offline = true;
      await answers.finish(true);
      expect(filed, isEmpty);
      offline = false;
      await answers.retry();
      expect(filed, [('new', true)]);
    });

    /// The guest's sign-in gives them an account with another id.
    Future<void> upgrade(bool yes, {required bool isNew}) async {
      account = guest();
      await answers.finish(yes);
      await answers.retry();
      expect(filed, isEmpty);
      answers.guestUpgrades('guest');
      account = real('made', isNew: isNew);
      // The auth listener asks before the sign-in has returned, and again.
      await Future.wait([answers.retry(), answers.retry()]);
      expect(phone.values, isEmpty);
    }

    test('follows a guest to the account they make', () async {
      await upgrade(true, isNew: true);
      expect(filed, [('made', true)]);
    });

    test(
      'stays with a guest who becomes the account, with the same id',
      () async {
        for (final yes in [true, false]) {
          filed.clear();
          known = null;
          account = guest();
          await answers.finish(yes);
          expect(filed, isEmpty);
          answers.guestUpgrades('guest');
          // Days later: not a new user to the server, but the same person.
          account = real('guest', isNew: false);
          await answers.retry();
          await answers.retry();
          expect(filed, [('guest', yes)]);
        }
      },
    );

    test('a no follows them to an account they had, a yes does not', () async {
      await upgrade(false, isNew: false);
      expect(filed, [('made', false)]);
      filed.clear();
      known = null;
      await upgrade(true, isNew: false);
      expect(filed, isEmpty);
    });

    test('leaves what that account already chose', () async {
      known = 'yes';
      await upgrade(false, isNew: false);
      expect(filed, isEmpty);
    });

    test('a failed upgrade is tried again for the new account', () async {
      account = guest();
      await answers.finish(false);
      answers.guestUpgrades('guest');
      account = real('made');
      offline = true;
      await answers.retry();
      offline = false;
      await answers.retry();
      expect(filed, [('made', false)]);
    });

    test('a cancelled sign-in does not lend it to the next one', () async {
      account = guest();
      await answers.finish(false);
      answers.guestUpgrades('guest');
      answers.guestStays();
      account = real('someone else');
      await answers.retry();
      expect(filed, isEmpty);
      expect(phone.values, isEmpty);
    });

    test('late work removes only its own account\'s answer', () async {
      account = guest();
      await answers.finish(true);
      await answers.forget('someone else');
      expect(phone.values, isNotEmpty);
      await answers.forget('guest');
      expect(phone.values, isEmpty);
    });

    for (final yes in [true, false]) {
      test('never moves to another account (${yes ? 'yes' : 'no'})', () async {
        account = guest();
        await answers.finish(yes);
        account = real('someone else');
        await answers.retry();
        expect(filed, isEmpty);
        expect(phone.values, isEmpty);
      });
    }

    test('gives way to a later answer', () async {
      account = real('new');
      offline = true;
      await answers.finish(true);
      offline = false;
      known = 'no';
      await answers.retry();
      expect(filed, isEmpty);
      expect(phone.values, isEmpty);
    });
  });

  group('the question about emails on Home', () {
    EmailPromptAccount reader(
      String id, {
      bool guest = false,
      String? email = 'reader@example.com',
      bool confirmed = true,
    }) => (id: id, guest: guest, email: email, confirmed: confirmed);

    late EmailPromptAccount? account;
    late Map<String, String> known;
    late bool offline;
    late int sessions;
    late bool onboarded;
    late bool signUpWaits;
    late bool calm;
    late DateTime now;
    late List<String> calls;
    late List<(String, bool)> filed;
    late List<bool> saved;
    late int asked;
    late _MemoryCache phone;
    late EmailConsentPrompt prompt;

    /// The app opened anew on the same phone.
    void relaunch() => prompt = EmailConsentPrompt(
      storage: () => phone,
      account: () => account,
      sessions: () async => sessions,
      seenOnboarding: (_) async => onboarded,
      signUpAnswerWaits: (_) async => signUpWaits,
      now: () => now,
      rpc: (name, [params]) async {
        calls.add(name);
        final owner = account!.id;
        await Future<void>.delayed(Duration.zero);
        if (offline) throw StateError('offline');
        if (name == 'my_email_choice') return known[owner];
        expect(params!['p_source'], 'in-app prompt');
        final yes = params['p_yes'] as bool;
        filed.add((owner, yes));
        return known[owner] = yes ? 'yes' : 'no';
      },
    );

    setUp(() {
      account = reader('a');
      known = {};
      offline = false;
      sessions = 5;
      onboarded = true;
      signUpWaits = false;
      calm = true;
      now = DateTime.utc(2026, 12, 30);
      calls = [];
      filed = [];
      saved = [];
      asked = 0;
      phone = _MemoryCache();
      relaunch();
    });

    Future<void> offer({
      bool? answer,
      void Function()? whileOpen,
      EmailPromptTrigger trigger = EmailPromptTrigger.routeReturn,
    }) => prompt.offer(
      trigger,
      calm: () => calm,
      show: () async {
        asked++;
        whileOpen?.call();
        return answer;
      },
      onSaved: saved.add,
    );

    test('does not reach the server while anything speaks against it', () async {
      final reasons = <void Function()>[
        () => account = null,
        () => account = reader('a', guest: true),
        () => account = reader('a', confirmed: false),
        () => account = reader('a', email: ' '),
        () => sessions = 1,
        () => onboarded = false,
        () => signUpWaits = true,
        () => calm = false,
      ];
      for (final (i, against) in reasons.indexed) {
        account = reader('a');
        sessions = 5;
        onboarded = calm = true;
        signUpWaits = false;
        against();
        await offer();
        expect([calls, asked], [isEmpty, 0], reason: 'reason $i');
      }
      account = reader('a');
      calm = true;
      sessions = 2;
      await offer(trigger: EmailPromptTrigger.tabReturn);
      expect(calls, isEmpty);
      await offer();
      expect(asked, 1);
    });

    test('stays closed when the screen or account changed meanwhile', () async {
      for (final change in <void Function()>[
        () => calm = false,
        () => account = reader('b'),
      ]) {
        account = reader('a');
        calm = true;
        relaunch();
        calls.clear();
        final offered = offer(answer: true);
        while (calls.isEmpty) {
          await Future<void>.microtask(() {});
        }
        change();
        await offered;
        expect([asked, filed], [0, isEmpty]);
      }
    });

    test('two moments at once open one sheet', () async {
      await Future.wait([offer(), offer()]);
      expect([calls, asked], [['my_email_choice'], 1]);
    });

    test('closing it is final here, sent nowhere, and only theirs', () async {
      await offer();
      relaunch();
      await offer();
      expect(asked, 1);
      expect([calls, filed], [['my_email_choice'], isEmpty]);
      account = reader('b');
      await offer();
      expect(asked, 2);
    });

    for (final yes in [true, false]) {
      test('a ${yes ? 'yes' : 'no'} is saved once and never asked', () async {
        await offer(answer: yes);
        expect([filed, saved], [[('a', yes)], [yes]]);
        relaunch();
        await prompt.retry();
        await offer();
        expect([asked, filed.length], [1, 1]);
      });
    }

    test('an answer given offline goes later, to its account only', () async {
      await offer(answer: true, whileOpen: () => offline = true);
      expect([filed, saved], [isEmpty, isEmpty]);
      offline = false;
      relaunch();
      account = reader('b');
      await prompt.retry();
      expect(filed, isEmpty);
      account = reader('a');
      await prompt.retry();
      await prompt.retry();
      expect(filed, [('a', true)]);
    });

    test('a choice made since wins over an answer that waits', () async {
      await offer(answer: true, whileOpen: () => offline = true);
      offline = false;
      known['a'] = 'no';
      await prompt.retry();
      known.clear();
      await prompt.retry();
      expect(filed, isEmpty);
    });

    test('an answer is not given to an account that came since', () async {
      await offer(answer: true, whileOpen: () => account = reader('b'));
      expect(filed, isEmpty);
      relaunch();
      await offer();
      expect(asked, 2, reason: 'nor is b settled by it');
    });

    test('an account that has chosen is looked up once', () async {
      known['a'] = 'no';
      await offer();
      relaunch();
      await offer();
      expect([calls, asked], [['my_email_choice'], 0]);
    });

    test('a failed look-up waits a day', () async {
      offline = true;
      await offer();
      await offer();
      offline = false;
      now = now.add(const Duration(hours: 23));
      relaunch();
      await offer();
      expect([calls, asked], [['my_email_choice'], 0]);
      now = now.add(const Duration(hours: 1));
      await offer();
      expect(asked, 1);
    });

    test('an answer at sign-up settles it', () async {
      final kept = _MemoryCache();
      final answers = SignUpEmailAnswers(
        storage: () => kept,
        account: () => (id: 'a', guest: false, isNew: true),
        rpc: (_, [_]) async => throw StateError('offline'),
        onSettled: prompt.resolve,
      );
      await answers.finish(true);
      expect(await answers.waitsFor('a'), isTrue);
      relaunch();
      await offer();
      expect([calls, asked], [isEmpty, 0]);
    });

    test('a switch moved in Settings settles it', () async {
      SharedPreferences.setMockInitialValues({});
      await Supabase.initialize(
        url: 'https://fixture.invalid',
        publishableKey: 'synthetic-public-key',
        httpClient: MockClient(
          (request) async => http.Response(
            '{"weekly":false,"news":false}',
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          ),
        ),
      );
      addTearDown(Supabase.instance.dispose);
      final c = ProviderContainer(
        overrides: [
          emailConsentPromptProvider.overrideWithValue(prompt),
          currentUserProvider.overrideWithValue(
            AppUser(id: 'a', createdAt: DateTime.utc(2026)),
          ),
        ],
      );
      addTearDown(c.dispose);
      c.listen(emailTopicsProvider, (_, _) {});
      await c.read(emailTopicsProvider.future);
      await c.read(emailTopicsProvider.notifier).set(weekly: true);
      relaunch();
      await offer();
      expect([calls, asked], [isEmpty, 0]);
    });

    test('analytics hear one question and one outcome', () async {
      final events = <TelemetryEvent>[];
      Telemetry.debugReset();
      Telemetry.debugSink = events.add;
      addTearDown(Telemetry.debugReset);
      await offer();
      await offer();
      await pumpEventQueue();
      expect(events.map((e) => e.name), [
        'Email Choice Prompt Shown',
        'Email Choice Resolved',
      ]);
      expect(events.last.properties, containsPair('choice', 'dismissed'));
      expect(events.toString(), isNot(contains('example.com')));
    });
  });

  test('"Use for all players" from a player without "Every game"', () {
    const all = PlayerAlerts(blitz: false);
    const loud = PlayerAlerts(everyGame: true);
    // Not offered there, so it neither differs nor is switched off elsewhere.
    expect(loud.sameAs(const PlayerAlerts(), everyGame: false), isTrue);
    expect(loud.sameAs(const PlayerAlerts(), everyGame: true), isFalse);
    expect(
      all.ownAfterUseForAll(loud, everyGame: false),
      const PlayerAlerts(blitz: false, everyGame: true),
    );
    expect(all.ownAfterUseForAll(loud, everyGame: true), isNull);
    expect(all.ownAfterUseForAll(all, everyGame: false), isNull);
  });

  group('what every starred event sends', () {
    FavoriteEvent star(Map<String, dynamic> metadata, [String id = 'ev']) =>
        FavoriteEvent(
          id: id,
          userId: 'account-a',
          eventId: id,
          eventName: 'Event',
          metadata: metadata,
          createdAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        );

    test('a database without the columns still gives every choice', () async {
      client = SupabaseClient(
        'https://fixture.invalid',
        'synthetic-public-key',
        httpClient: MockClient((request) async {
          final old = !request.url.queryParameters['select']!.contains(
            'se_start',
          );
          return http.Response(
            old
                ? '{"favorite_event_alerts":false,"se_blitz":false}'
                : '{"code":"42703","message":"column does not exist"}',
            old ? 200 : 400,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      final phone = device(_MemoryCache());
      addTearDown(phone.dispose);
      final prefs = await phone.read(notificationPreferencesProvider.future);
      expect(prefs.favoriteEventAlerts, isFalse);
      expect(prefs.seBlitz, isFalse);
      expect(prefs.eventChoices, isFalse);
      expect(prefs.asksEventChoices, isFalse);
    });

    test('quick taps save the last one, and only its columns', () async {
      final phone = device(_MemoryCache());
      addTearDown(phone.dispose);
      final prefs = await phone.read(notificationPreferencesProvider.future);
      expect(prefs.asksEventChoices, isTrue);
      final notifier = phone.read(notificationPreferencesProvider.notifier);
      const last = EventAlerts(start: false, result: false, reminder: 5);
      await Future.wait([
        notifier.setEventAlerts(const EventAlerts(start: false)),
        notifier.setEventAlerts(last),
      ]);
      expect(writes.last, {
        'user_id': 'account-a',
        'se_start': false,
        'se_result': false,
        'se_reminder_minutes': 5,
      });
      final now = phone.read(notificationPreferencesProvider).requireValue;
      expect(now.eventAlerts, last);
      expect(now.asksEventChoices, isFalse);

      failWrite = true;
      await expectLater(
        notifier.setEventAlerts(const EventAlerts()),
        throwsA(anything),
      );
      expect(
        phone.read(notificationPreferencesProvider).requireValue.eventAlerts,
        last,
      );
    });

    test('a yes to one event rings whatever the account chose', () {
      const base = NotificationPreferences.defaults;
      final off = base.copyWith(
        seStart: false,
        seResult: false,
        seReminderMinutes: 0,
      );
      EventAlerts? yes(NotificationPreferences prefs, [String? speed]) =>
          eventAlertsForYes(prefs, eventId: 'ev', timeControl: speed);
      expect(yes(base), isNull);
      expect(yes(off), const EventAlerts());
      expect(yes(base.copyWith(seBlitz: false), 'blitz'), const EventAlerts());

      expect(starRings(star(const {}), base), isTrue);
      expect(starRings(star(const {}), off), isFalse);
      expect(starRings(star(const {'starAlertsOptIn': false}), base), isFalse);
      expect(
        starRings(star({kFavoriteAlertsKey: yes(off)!.toJson()}), off),
        isTrue,
      );
      // One start and one result a day: only its bell counts.
      final world = kBellOnlyEvents.first;
      expect(starRings(star(const {}, world), off), isTrue);
      // All starred events off leaves authors alone.
      expect(starRings(star(const {}, 'collection_author:7'), off), isTrue);
    });
  });
}
