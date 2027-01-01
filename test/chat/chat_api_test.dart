import 'dart:convert';

import 'package:chessever2/chat/botvinnik_provider.dart';
import 'package:chessever2/chat/chat_api.dart';
import 'package:chessever2/chat/chat_screen.dart';
import 'package:chessever2/providers/auth_state_provider.dart';
import 'package:chessever2/repository/authentication/model/app_user.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Quota extends BotvinnikQuotaNotifier {
  @override
  Future<ChatQuotaStatus?> build() async => null;

  @override
  Future<void> refresh() async {}
}

void main() {
  test('chat reference retains player navigation metadata', () {
    final reference = ChatReference.fromJson({
      'type': 'player',
      'id': '1503014',
      'label': 'Carlsen, Magnus',
      'title': 'GM',
      'federation': 'NOR',
      'rating': 2839,
    });

    expect(reference.type, 'player');
    expect(reference.id, '1503014');
    expect(reference.title, 'GM');
    expect(reference.federation, 'NOR');
    expect(reference.rating, 2839);
  });

  test('selects the chat deployment that matches the Supabase environment', () {
    expect(
      resolveChatApiBaseUrl(
        configuredUrl: '',
        supabaseUrl: 'https://odmekzlfunfocvedqusl.supabase.co',
      ),
      'https://chessever-chat-test.young-sun-69a8.workers.dev',
    );
    expect(
      resolveChatApiBaseUrl(
        configuredUrl: '',
        supabaseUrl: 'https://oelbsuggrzyqwzmvidju.supabase.co',
      ),
      'https://chessever-chat.young-sun-69a8.workers.dev',
    );
  });

  test('allows an explicit chat API endpoint override', () {
    expect(
      resolveChatApiBaseUrl(
        configuredUrl: 'https://preview.example.workers.dev',
        supabaseUrl: 'https://oelbsuggrzyqwzmvidju.supabase.co',
      ),
      'https://preview.example.workers.dev',
    );
  });

  test('builds versioned client metadata for tailored app help', () {
    const context = ChatClientContext(
      platform: 'android',
      surface: 'mobile',
      formFactor: 'phone',
      appVersion: '34.7.28',
      buildNumber: '3369',
    );

    expect(context.toJson(), {
      'schemaVersion': 1,
      'platform': 'android',
      'surface': 'mobile',
      'formFactor': 'phone',
      'appVersion': '34.7.28',
      'buildNumber': '3369',
      'capabilities': ['app-help-v1', 'event-navigation-v1'],
    });
    expect(chatSurfaceForPlatform('web'), 'web');
    expect(chatSurfaceForPlatform('macos'), 'desktop');
    expect(
      chatFormFactor(surface: 'web', viewportWidth: 390, shortestSide: 390),
      'phone',
    );
    expect(
      chatFormFactor(surface: 'web', viewportWidth: 1440, shortestSide: 900),
      'desktop',
    );
  });

  test('builds current tournament screen metadata', () {
    const context = ChatScreenContext(
      screen: 'tournament',
      eventId: 'event-1',
      eventName: 'World Championship',
      tournamentId: 'tour-rapid',
      tournamentName: 'Rapid',
    );

    expect(context.toJson(), {
      'schemaVersion': 1,
      'screen': 'tournament',
      'eventId': 'event-1',
      'eventName': 'World Championship',
      'tournamentId': 'tour-rapid',
      'tournamentName': 'Rapid',
    });
  });

  test('builds current player screen metadata', () {
    const context = ChatScreenContext(
      screen: 'player',
      playerId: '1503014',
      playerName: 'Viswanathan Anand',
    );

    expect(context.toJson(), {
      'schemaVersion': 1,
      'screen': 'player',
      'playerId': '1503014',
      'playerName': 'Viswanathan Anand',
    });
  });

  test('opens only the active conversation when it is available', () {
    final conversations = [
      ChatConversation(
        id: 'latest',
        title: 'Latest chat',
        locale: 'en',
        updatedAt: DateTime.utc(2026, 8, 24),
      ),
      ChatConversation(
        id: 'tournament-chat',
        title: 'Tournament chat',
        locale: 'en',
        updatedAt: DateTime.utc(2026, 8, 23),
      ),
    ];

    expect(
      chatConversationForOpen(conversations, 'tournament-chat'),
      conversations.last,
    );
    expect(chatConversationForOpen(conversations, null), isNull);
    expect(chatConversationForOpen(conversations, 'missing'), isNull);
  });

  test(
    'normalizes unsupported HTML breaks without breaking markdown tables',
    () {
      expect(
        normalizeChatMarkdown('| Round 1 | Game A<br>Game B<br/>Game C |'),
        '| Round 1 | Game A; Game B; Game C |',
      );
      expect(normalizeChatMarkdown('First<br />Second'), 'First\nSecond');
    },
  );

  test('only permits secure external chat source links', () {
    expect(
      safeChatSourceUri('https://handbook.fide.com/chapter/D0201')?.host,
      'handbook.fide.com',
    );
    expect(safeChatSourceUri('http://example.com'), isNull);
    expect(safeChatSourceUri('javascript:alert(1)'), isNull);
    expect(safeChatSourceUri('not a url'), isNull);
  });

  test('uses tournament-specific empty chat suggestions', () {
    final suggestions = chatSuggestionsForScreen('tournament');

    expect(suggestions.map((suggestion) => suggestion.label), [
      'Tournament overview',
      'Schedule and rounds',
      'Current standings',
    ]);
    expect(suggestions.first.prompt, contains('this tournament'));
    expect(chatSuggestionsForScreen('home').first.label, 'Live games');
  });

  test('groups tournament links with their games and keeps pending links', () {
    const references = [
      ChatReference(type: 'tournament', id: 'tour-1', label: 'Tournament 1'),
      ChatReference(type: 'tournament', id: 'tour-2', label: 'Tournament 2'),
      ChatReference(
        type: 'game',
        id: 'game-2',
        label: 'Game 2',
        tourId: 'tour-2',
      ),
      ChatReference(type: 'round', id: 'round-1', label: 'Round 1'),
      ChatReference(
        type: 'game',
        id: 'game-1',
        label: 'Game 1',
        tourId: 'tour-1',
      ),
      ChatReference(type: 'event', id: 'event-1', label: 'Pending event'),
    ];

    final groups = structureChatReferences(references);
    expect(
      groups.map((group) => group.map((reference) => reference.id).toList()),
      [
        ['tour-1', 'game-1'],
        ['tour-2', 'game-2'],
        ['round-1', 'event-1'],
      ],
    );
  });

  test('integrates verified tournament and game references into prose', () {
    const references = [
      ChatReference(
        type: 'tournament',
        id: 'tour-7',
        label: 'Norway Chess 2026',
      ),
      ChatReference(
        type: 'round',
        id: 'round-4',
        label: 'Round 4',
        tourId: 'tour-7',
      ),
      ChatReference(type: 'game', id: 'game/9', label: 'White vs Black'),
      ChatReference(type: 'event', id: 'unused', label: 'Unused Event'),
    ];

    final result = integrateChatReferences(
      'Norway Chess 2026 was won in Round 4. White – Black decided it.',
      references,
    );

    expect(
      result.markdown,
      '[Norway Chess 2026](chessever://reference?type=tournament&id=tour-7) '
      'was won in '
      '[Round 4](chessever://reference?type=round&id=round-4). '
      '[White – Black](chessever://reference?type=game&id=game%2F9) '
      'decided it.',
    );
    expect(
      result.linkedReferences.map((reference) => reference.id),
      unorderedEquals(['tour-7', 'round-4', 'game/9']),
    );
    expect(
      chatReferenceForHref(
        'chessever://reference?type=game&id=game%2F9',
        references,
      )?.id,
      'game/9',
    );
  });

  test('does not replace labels already inside markdown links or code', () {
    const references = [
      ChatReference(
        type: 'tournament',
        id: 'tour-7',
        label: 'Norway Chess 2026',
      ),
    ];
    final result = integrateChatReferences(
      '[Norway Chess 2026](https://example.com) and `Norway Chess 2026`',
      references,
    );

    expect(
      result.markdown,
      '[Norway Chess 2026](https://example.com) and `Norway Chess 2026`',
    );
    expect(result.linkedReferences, isEmpty);
  });

  test('links player aliases across name order and apostrophe variants', () {
    const references = [
      ChatReference(
        type: 'player',
        id: '36083534',
        label: 'Maurizzi, MarcAndria',
      ),
    ];
    for (final modelName in ["Marc'Andria Maurizzi", 'Marc’Andria Maurizzi']) {
      final result = integrateChatReferences(
        '$modelName leads with 2/2 points.',
        references,
      );

      expect(
        result.markdown,
        '[$modelName](chessever://reference?type=player&id=36083534) '
        'leads with 2/2 points.',
      );
    }
  });

  test(
    'links conservative player punctuation, accent, and initial aliases',
    () {
      const references = [
        ChatReference(
          type: 'player',
          id: '1',
          label: 'Vachier-Lagrave, Maxime',
        ),
        ChatReference(type: 'player', id: '2', label: 'Rapport, Richárd'),
        ChatReference(
          type: 'player',
          id: '3',
          label: 'Chithambaram, Aravindh VR.',
        ),
      ];
      final result = integrateChatReferences(
        'Maxime\u00a0Vachier Lagrave, Richard Rapport, and '
        'Aravindh V.R. Chithambaram.',
        references,
      );

      expect(
        result.markdown,
        '[Maxime\u00a0Vachier Lagrave]'
        '(chessever://reference?type=player&id=1), '
        '[Richard Rapport](chessever://reference?type=player&id=2), and '
        '[Aravindh V.R. Chithambaram]'
        '(chessever://reference?type=player&id=3).',
      );
    },
  );

  test('links repeated aliases but not substrings of longer names', () {
    const references = [ChatReference(type: 'player', id: '4', label: 'Ann')];
    final result = integrateChatReferences(
      'Anna played Ann. Ann won.',
      references,
    );

    expect(
      result.markdown,
      'Anna played [Ann](chessever://reference?type=player&id=4). '
      '[Ann](chessever://reference?type=player&id=4) won.',
    );
    expect(result.linkedReferences.single.id, '4');
  });

  test('parses a conversation returned by the chat API', () {
    final conversation = ChatConversation.fromJson({
      'id': 'conversation-1',
      'title': 'Hindi tournament chat',
      'locale': 'hi-IN',
      'updated_at': '2026-08-23T12:00:00Z',
    });

    expect(conversation.id, 'conversation-1');
    expect(conversation.locale, 'hi-IN');
    expect(conversation.updatedAt.toUtc(), DateTime.utc(2026, 8, 23, 12));
  });

  test('keeps an empty conversation as a local draft', () {
    final draft = ChatConversation.draft(locale: 'hi-IN');

    expect(draft.isDraft, isTrue);
    expect(draft.id, startsWith('local-draft-'));
    expect(draft.title, 'New chat');
    expect(draft.locale, 'hi-IN');
  });

  test('parses verified action references on an assistant message', () {
    final message = ChatMessage.fromJson({
      'id': 'message-1',
      'role': 'assistant',
      'content': 'यह खेल अभी चल रहा है।',
      'feedback': 'like',
      'citations': [
        {
          'type': 'game',
          'id': 'game-1',
          'label': 'Player A - Player B',
          'tourId': 'tour-1',
        },
      ],
    });

    expect(message.references, hasLength(1));
    expect(message.references.single.type, 'game');
    expect(message.references.single.id, 'game-1');
    expect(message.references.single.tourId, 'tour-1');
    expect(message.feedback, 'like');
    expect(message.withFeedback(null).feedback, isNull);
  });

  test('parses the authenticated daily quota', () {
    final quota = ChatQuotaStatus.fromJson({
      'limit': 50,
      'used': 3,
      'remaining': 47,
      'isPremium': true,
      'resetsAt': '2026-08-24T00:00:00.000Z',
    });

    expect(quota.limit, 50);
    expect(quota.used, 3);
    expect(quota.remaining, 47);
    expect(quota.isPremium, isTrue);
  });

  test('gates exhausted accounts without offering paid users an upgrade', () {
    const exhaustedFreeQuota = ChatQuotaStatus(
      limit: 2,
      used: 2,
      remaining: 0,
      isPremium: false,
      resetsAt: null,
    );
    const exhaustedPremiumQuota = ChatQuotaStatus(
      limit: 25,
      used: 25,
      remaining: 0,
      isPremium: true,
      resetsAt: null,
    );

    expect(
      chatComposerAccess(isSignedIn: false, quota: null),
      ChatComposerAccess.signedOut,
    );
    expect(
      chatComposerAccess(isSignedIn: true, quota: exhaustedFreeQuota),
      ChatComposerAccess.exhausted,
    );
    expect(
      chatComposerAccess(isSignedIn: true, quota: exhaustedPremiumQuota),
      ChatComposerAccess.exhausted,
    );
    expect(
      chatComposerAccess(isSignedIn: true, quota: null),
      ChatComposerAccess.enabled,
    );
  });

  test('distinguishes upgrade access from an exhausted daily allowance', () {
    expect(
      chatComposerAccess(
        isSignedIn: true,
        quota: const ChatQuotaStatus(
          limit: 0,
          used: 0,
          remaining: 0,
          isPremium: false,
          resetsAt: null,
        ),
      ),
      ChatComposerAccess.upgradeRequired,
    );
    expect(
      chatComposerAccess(
        isSignedIn: true,
        quota: const ChatQuotaStatus(
          limit: 25,
          used: 24,
          remaining: 1,
          isPremium: true,
          resetsAt: null,
        ),
      ),
      ChatComposerAccess.enabled,
    );
    expect(chatDailyLimitMessage, isNot(matches(RegExp(r'\d'))));
  });

  test('creates a compact conversation title from the first question', () {
    expect(
      chatTitleFromQuestion('  Which   events were played last month?  '),
      'Which events were played last month?',
    );

    final longTitle = chatTitleFromQuestion(List.filled(80, 'ख').join());
    expect(longTitle.runes.length, 60);
    expect(longTitle, endsWith('…'));
  });

  testWidgets('a chat opened without internet says so, and works once it is '
      'back', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://placeholder.supabase.co',
      publishableKey: 'placeholder',
      authOptions: const FlutterAuthClientOptions(
        detectSessionInUri: false,
        autoRefreshToken: false,
      ),
    );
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
