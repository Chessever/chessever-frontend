import 'dart:convert';

import 'package:chessever2/repository/supabase/supabase.dart';
import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/providers/prep_known_accounts_provider.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever2/screens/player_profile/provider/player_profile_provider.dart';
import 'package:chessever2/screens/player_profile/widgets/player_profile_sources.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Profiles extends StateNotifier<AsyncValue<List<PrepProfile>>>
    implements PrepProfilesNotifier {
  _Profiles(List<PrepProfile> profiles) : super(AsyncData(profiles));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ProviderContainer _container(
  Future<http.Response> Function(http.Request) respond, {
  List<PrepProfile> saved = const [],
}) {
  final client = SupabaseClient(
    'https://example.test',
    'placeholder',
    httpClient: MockClient(respond),
  );
  final container = ProviderContainer(
    overrides: [
      supabaseProvider.overrideWithValue(client),
      prepProfilesProvider.overrideWith((_) => _Profiles(saved)),
    ],
  );
  addTearDown(client.dispose);
  addTearDown(container.dispose);
  return container;
}

void main() {
  const doug = 2001993;
  test(
    'one profile request supplies both Chess.com handles and Lichess',
    () async {
      final requests = <Uri>[];
      final container = _container((request) async {
        requests.add(request.url);
        return http.Response(
          jsonEncode([
            for (final (id, platform, username) in [
              (doug, 'chesscom', 'dougeckert'),
              (doug, 'chesscom', 'dougie47'),
              (doug, 'lichess', 'dougie47'),
              (doug, 'lichess', ' '),
              (doug, 'unknown', 'other'),
              (42, 'chesscom', 'namesake'),
            ])
              {'fide_id': id, 'platform': platform, 'username': username},
          ]),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      });
      final sources = container.listen(
        playerUnifiedSourcesProvider(doug),
        (_, _) {},
      );
      expect(sources.read().accounts, isEmpty);
      await container.read(prepPlayerAccountsProvider(doug).future);
      expect(requests.single.path, '/rest/v1/player_online_accounts');
      expect(requests.single.queryParameters['fide_id'], 'eq.$doug');
      expect(container.exists(prepKnownAccountsProvider), isFalse);
      expect(playerPrepPools(sources.read()).map((pool) => pool.id), [
        'chesscom:dougeckert',
        'chesscom:dougie47',
        'lichess:dougie47',
      ]);
    },
  );

  test('a failed read keeps saved and bundled accounts until refresh, '
      'a published empty list keeps only saved accounts', () async {
    const id = 1503014;
    const savedAccount = PrepAccount(
      source: PrepSource.lichess,
      username: 'saved',
    );
    var calls = 0;
    final container = _container(
      (request) async {
        if (++calls == 1) {
          return http.Response(
            '{"message":"unavailable"}',
            403,
            request: request,
          );
        }
        return http.Response(
          '[]',
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      },
      saved: const [
        PrepProfile(
          id: 'local',
          fideIdentity: '$id',
          kind: PrepKind.favorite,
          name: 'Magnus Carlsen',
          createdAtMs: 1,
          accounts: [savedAccount],
        ),
      ],
    );
    final sources = container.listen(
      playerUnifiedSourcesProvider(id),
      (_, _) {},
    );
    final accounts = prepPlayerAccountsProvider(id);
    await expectLater(
      container.read(accounts.future),
      throwsA(isA<PostgrestException>()),
    );
    expect(sources.read().accounts, contains(savedAccount));
    expect(sources.read().accounts.length, greaterThan(1));
    container.invalidate(accounts);
    await container.read(accounts.future);
    expect(calls, 2);
    expect(sources.read().accounts, [savedAccount]);
  });

  const uuid = '7d3d90ee-7fb0-4bb8-a416-b719317ca730';
  const profile = PlayerProfileData(
    fideId: doug,
    name: 'Doug Eckert',
    resolvedGamebasePlayerId: uuid,
  );
  PlayerProfileKey key({int? fideId, String? record, String? memorial}) =>
      PlayerProfileKey(
        playerName: 'Doug Eckert',
        fideId: fideId,
        source: PlayerProfileDataSource.twic,
        gamebasePlayerId: record,
        memorialSourceIdentity: memorial,
      );

  test('use an explicit FIDE id immediately or the exact Gamebase record', () {
    expect(key(fideId: doug).sourceFideId(null), doug);
    expect(key(fideId: 42).sourceFideId(profile), 42);
    expect(key(record: uuid).sourceFideId(null), isNull);
    expect(key(record: uuid).sourceFideId(profile), doug);
  });

  test(
    'name matches, different records and memorials cannot supply accounts',
    () {
      expect(key().sourceFideId(profile), isNull);
      expect(
        key(
          record: '7d3d90ee-7fb0-4bb8-a416-b719317ca731',
        ).sourceFideId(profile),
        isNull,
      );
      expect(
        key(
          fideId: doug,
          record: uuid,
          memorial: 'memorial',
        ).sourceFideId(profile),
        isNull,
      );
      expect(
        key(record: uuid).sourceFideId(
          const PlayerProfileData(
            fideId: 0,
            name: 'Doug Eckert',
            resolvedGamebasePlayerId: uuid,
          ),
        ),
        isNull,
      );
    },
  );
}
