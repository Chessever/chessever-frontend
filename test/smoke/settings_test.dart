import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chessever2/chat/botvinnik_provider.dart';
import 'package:chessever2/chat/chat_api.dart';
import 'package:chessever2/chat/chat_screen.dart';
import 'package:chessever2/providers/auth_state_provider.dart';
import 'package:chessever2/providers/auto_pin_preferences_provider.dart';
import 'package:chessever2/providers/board_engine_lines_visibility_provider.dart';
import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/providers/email_choice_provider.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/providers/favorite_players_provider.dart';
import 'package:chessever2/providers/notification_permission_provider.dart';
import 'package:chessever2/providers/notification_preferences_provider.dart';
import 'package:chessever2/repository/authentication/model/app_user.dart';
import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/repository/local_storage/auto_pin_preferences/auto_pin_preferences_repository.dart';
import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/screens/settings/settings_page.dart';
import 'package:chessever2/screens/settings/widgets/board_settings_body.dart';
import 'package:chessever2/screens/settings/widgets/botvinnik_settings_body.dart';
import 'package:chessever2/screens/stories/story_row_prefs.dart';
import 'package:chessever2/services/review_prompt_service.dart';
import 'package:chessever2/services/telegram_notification_service.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/adaptive_window.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../fixtures/screen_sizes.dart';

class _Board extends BoardSettingsNotifierNew {
  @override
  Future<BoardSettingsNew> build() async => const BoardSettingsNew();
}

class _Engine extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async => const EngineSettings();
}

class _BoardLinesVisibility extends BoardEngineLinesVisibleNotifier {
  @override
  Future<bool> build() async => true;
}

class _Notifications extends NotificationPreferencesNotifier {
  @override
  Future<NotificationPreferences> build() async =>
      NotificationPreferences.defaults;
}

class _Permission extends StateNotifier<AsyncValue<bool>>
    implements NotificationPermissionNotifier {
  _Permission() : super(const AsyncData(false));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Subscription extends StateNotifier<SubscriptionState>
    implements SubscriptionNotifier {
  _Subscription(bool subscribed)
    : super(SubscriptionState(isSubscribed: subscribed));

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _AutoPin extends AutoPinPreferencesNotifier {
  final calls = <String>[];
  Completer<void>? pending;

  @override
  Future<AutoPinPreferences> build() async => AutoPinPreferences.defaults;

  @override
  Future<void> setFavoritePlayersAutoPin(bool enabled) async {
    calls.add('favorite:$enabled');
    state = AsyncData(
      state.requireValue.copyWith(favoritePlayersAutoPinEnabled: enabled),
    );
    await pending?.future;
  }

  @override
  Future<void> setCountrymenAutoPin(bool enabled) async {
    calls.add('countrymen:$enabled');
    state = AsyncData(
      state.requireValue.copyWith(countrymenAutoPinEnabled: enabled),
    );
  }
}

class _Botvinnik extends BotvinnikEnabledNotifier {
  _Botvinnik();

  final bool initial = true;
  final calls = <bool>[];

  @override
  Future<bool> build() async => initial;

  @override
  Future<void> setEnabled(bool enabled) async {
    calls.add(enabled);
    state = AsyncData(enabled);
  }
}

class _Players extends FavoritePlayersNotifierNew {
  @override
  Future<List<FavoritePlayer>> build() async => [
    for (final name in ['Nepomniachtchi, Ian', 'Keymer, Vincent'])
      FavoritePlayer(
        id: name,
        userId: 'reader',
        playerName: name,
        metadata: const {},
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
  ];

  @override
  Future<void> fetchChanges() async {}
}

class _Stars extends FavoriteEventsNotifier {
  @override
  Future<List<FavoriteEvent>> build() async => const [];

  @override
  Future<void> fetchChanges() async {}
}

class _Emails extends EmailTopicsNotifier {
  @override
  Future<EmailTopics?> build() async => (weekly: true, news: false);
}

Future<ProviderContainer> _pumpSettings(
  WidgetTester tester, {
  SettingsSection? initiallyExpanded,
  bool light = false,
  _AutoPin? autoPin,
  _Botvinnik? botvinnik,
  bool viaRoute = false,
  bool subscribed = true,
  Size size = const Size(393, 852),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      boardSettingsProviderNew.overrideWith(_Board.new),
      engineSettingsProviderNew.overrideWith(_Engine.new),
      boardEngineLinesVisibleProvider.overrideWith(_BoardLinesVisibility.new),
      notificationPreferencesProvider.overrideWith(_Notifications.new),
      notificationPermissionProvider.overrideWith((_) => _Permission()),
      favoritePlayersProviderNew.overrideWith(_Players.new),
      favoriteEventsProvider.overrideWith(_Stars.new),
      emailTopicsProvider.overrideWith(_Emails.new),
      subscriptionProvider.overrideWith((_) => _Subscription(subscribed)),
      autoPinPreferencesProvider.overrideWith(() => autoPin ?? _AutoPin()),
      botvinnikEnabledProvider.overrideWith(() => botvinnik ?? _Botvinnik()),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
        builder: (_, child) => AdaptiveWindowScope(child: child!),
        home: Builder(
          builder: (context) {
            if (!viaRoute) {
              return SettingsPage(initiallyExpanded: initiallyExpanded);
            }
            return Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  SettingsPage.route(initiallyExpanded: initiallyExpanded),
                ),
                child: const Text('Open settings'),
              ),
            );
          },
        ),
      ),
    ),
  );
  if (viaRoute) {
    await tester.tap(find.text('Open settings'));
  }
  await tester.pumpAndSettle();
  return container;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Finder _switchIn(Type body, int index) => find
    .descendant(of: find.byType(body), matching: find.byType(Switch))
    .at(index);

class _Quota extends BotvinnikQuotaNotifier {
  @override
  Future<ChatQuotaStatus?> build() async => null;

  @override
  Future<void> refresh() async {}
}

/// Sends nothing until [online].
class _Relay extends Fake implements TelegramNotificationService {
  bool online = false;
  final sent = <String>[];

  @override
  Future<bool> sendDirectFeedbackNotification({
    required String feedback,
    required String source,
    required Object? sender,
    String? appVersion,
    String? platform,
    List<int>? pictureBytes,
    String? pictureFileName,
  }) async {
    if (online) sent.add(feedback);
    return online;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    // Measure the existing board controls in the app font, not square Ahem.
    final fonts = FontLoader('InterDisplay');
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      fonts.addFont(
        File(
          'assets/fonts/Inter-$weight.otf',
        ).readAsBytes().then(ByteData.sublistView),
      );
    }
    await fonts.load();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await SharedPreferencesService.instance.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.llfbandit.app_links/events'),
          (_) async => null,
        );
    await Supabase.initialize(
      url: 'https://fixture.invalid',
      publishableKey: 'fixture-publishable-key',
    );
  });

  setUp(() async {
    final prefs = SharedPreferencesService.instance.prefsOrNull!;
    await prefs.clear();
  });

  for (final light in [false]) {
    for (final section in SettingsSection.values) {
      testWidgets(
        'Duo ${section.name} settings retains its expanded state in every window (${light ? 'light' : 'dark'})',
        (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = 1.0;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          for (final start in duoWindowCases) {
            tester.view.devicePixelRatio = 1;
            applyDuoWindow(tester, start);
            await _pumpSettings(
              tester,
              initiallyExpanded: section,
              light: light,
              size: start.size,
            );
            final state = tester.state(find.byType(SettingsPage));
            final route = ModalRoute.of(
              tester.element(find.byType(SettingsPage)),
            );
            for (final end in duoWindowCases) {
              applyDuoWindow(tester, start);
              await tester.pump();
              applyDuoWindow(tester, end, mirrorInsets: true);
              await tester.pumpAndSettle();
              expect(
                tester.takeException(),
                isNull,
                reason: '${section.name}: ${start.name} to ${end.name}',
              );
              expect(tester.state(find.byType(SettingsPage)), same(state));
              expect(
                ModalRoute.of(tester.element(find.byType(SettingsPage))),
                same(route),
              );
            }
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pump();
          }
        },
      );
    }
  }

  testWidgets('back navigation still awaits moved auto-pin persistence', (
    tester,
  ) async {
    final autoPin = _AutoPin()..pending = Completer<void>();
    await _pumpSettings(
      tester,
      initiallyExpanded: SettingsSection.customization,
      autoPin: autoPin,
      viaRoute: true,
    );
    await _tap(tester, _switchIn(AutoPinSettingsBody, 0));
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsPage), findsOneWidget);
    autoPin.pending!.complete();
    await tester.pumpAndSettle();
    expect(find.byType(SettingsPage), findsNothing);
    expect(find.text('Open settings'), findsOneWidget);
  });

  testWidgets('free readers cannot switch Botvinnik off', (tester) async {
    final botvinnik = _Botvinnik();
    await _pumpSettings(
      tester,
      initiallyExpanded: SettingsSection.botvinnik,
      botvinnik: botvinnik,
      subscribed: false,
    );
    final control = _switchIn(BotvinnikSettingsBody, 0);
    await tester.ensureVisible(control);
    await tester.pumpAndSettle();
    await tester.tap(control);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final upgrade = find.text('Sign in to get Premium');
    expect(upgrade, findsOneWidget);
    Navigator.of(tester.element(upgrade)).pop();
    await tester.pumpAndSettle();
    expect(botvinnik.calls, isEmpty);
  });

  test('a choice saved by 39.1.0 and older reads as On: "When there\'s '
      'something new" and "Always" alike; Off stays Off', () {
    for (final (wire, mode) in [
      ('new', StoryRowMode.on),
      ('always', StoryRowMode.on),
      ('on', StoryRowMode.on),
      ('off', StoryRowMode.off),
    ]) {
      expect(
        StoryRowPrefs.decodeLocal('{"m":"$wire","u":5}').mode,
        mode,
        reason: wire,
      );
      expect(StoryRowPrefs.fromAccountJson({'m': wire}).mode, mode);
    }
    // Written as "on", which builds before the change read as their own
    // default (When new), never as Off.
    expect(
      const StoryRowPrefs(mode: StoryRowMode.on).toAccountJson()['m'],
      'on',
    );
  });

  testWidgets('feedback that could not be sent is still there', (tester) async {
    PackageInfo.setMockInitialValues(
      appName: 'ChessEver',
      packageName: 'com.chessever',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
    final relay = _Relay();
    final service = ReviewPromptService(notifications: relay);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Builder(
          builder: (context) {
            ResponsiveHelper.init(context);
            return Scaffold(
              body: TextButton(
                onPressed: () => service.showDirectFeedback(context: context),
                child: const Text('Feedback'),
              ),
            );
          },
        ),
      ),
    );
    Future<void> open() async {
      await tester.tap(find.text('Feedback'));
      await tester.pumpAndSettle();
    }

    Future<void> send() async {
      await tester.tap(find.text('Send'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle(const Duration(seconds: 1));
    }

    await open();
    await tester.enterText(find.byType(TextField), 'The board is stuck');
    await tester.pump();
    await send();
    expect(relay.sent, isEmpty);

    await open();
    expect(find.text('The board is stuck'), findsOneWidget);
    relay.online = true;
    await send();
    expect(relay.sent, ['The board is stuck']);

    await open();
    expect(find.text('The board is stuck'), findsNothing);
  });

  // Last: it signs somebody in.
  testWidgets('a chat opened without internet says so, and works once it is '
      'back', (tester) async {
    const reader = User(
      id: 'reader',
      appMetadata: {},
      userMetadata: {},
      aud: 'authenticated',
      createdAt: '2026-01-01T00:00:00Z',
    );
    await Supabase.instance.client.auth.recoverSession(
      jsonEncode(
        Session(
          accessToken: 'token',
          tokenType: 'bearer',
          expiresIn: 3600,
          user: reader,
        ).toJson(),
      ),
    );

    var online = false;
    final asked = <String>[];
    Future<http.Response> server(http.Request request) async {
      if (!online) throw http.ClientException('Failed host lookup');
      final path = request.url.path;
      if (request.method == 'POST' && path.endsWith('/messages')) {
        asked.add(
          (jsonDecode(request.body) as Map<String, dynamic>)['content']
              as String,
        );
        return http.Response('{"type":"done"}', 200);
      }
      const chat = {
        'id': 'chat',
        'title': 'Chat',
        'locale': 'en',
        'createdAt': '2026-01-01T00:00:00Z',
        'updatedAt': '2026-01-01T00:00:00Z',
      };
      return http.Response(
        jsonEncode(
          path.endsWith('/messages')
              ? {'messages': <Object>[]}
              : request.method == 'POST'
              ? {'conversation': chat}
              : {'conversations': <Object>[]},
        ),
        200,
      );
    }

    await http.runWithClient(() async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWithValue(
              AppUser(id: 'reader', createdAt: DateTime.utc(2026)),
            ),
            botvinnikQuotaProvider.overrideWith(_Quota.new),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: Builder(
              builder: (context) {
                ResponsiveHelper.init(context);
                return const ChatScreen();
              },
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      expect(find.textContaining('No internet connection'), findsOneWidget);

      Future<void> send() async {
        await tester.tap(find.byTooltip('Send'));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
      }

      await tester.enterText(find.byType(TextField), 'Who won today?');
      await tester.pump();
      await send();
      // Nothing is lost while it cannot be sent.
      expect(find.text('Who won today?'), findsOneWidget);
      expect(find.textContaining('No internet connection'), findsOneWidget);

      online = true;
      await send();
      expect(asked, ['Who won today?']);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(minutes: 1));
    }, () => MockClient(server));
  });
}
