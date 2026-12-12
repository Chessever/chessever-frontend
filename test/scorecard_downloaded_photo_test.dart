import 'dart:io';

import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/providers/prep_downloaded_photo.dart';
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/screens/standings/widgets/player_event_share_image_card.dart';
import 'package:chessever2/screens/standings/widgets/scorecard_player_avatar.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/player_initials_avatar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// A downloaded player's Chess.com photo on the score card: the profile
/// owner (or another downloaded player) only, from the device's copy only,
/// on screen only.
const _owner = 'NorthKnight';
const _opponent = 'quietrook';
const _photo = 'https://images.chesscomfiles.com/uploads/v1/user/1.png';
const _opponentPhoto = 'https://images.chesscomfiles.com/uploads/v1/user/2.png';

String _pgn({String link = 'https://www.chess.com/game/live/123456'}) =>
    '[Event "Live Chess"]\n[Site "Chess.com"]\n[White "$_owner"]\n'
    '[Black "$_opponent"]\n[Result "1-0"]\n[Link "$link"]\n\n1. e4 e5 1-0';

PlayerCard _side(String name) => PlayerCard(
  name: name,
  federation: '',
  title: '',
  rating: 0,
  countryCode: '',
  team: null,
);

GamesTourModel _game({
  String id = 'prep:mine-1:7',
  String? pgn,
  String white = _owner,
  String black = _opponent,
}) => GamesTourModel(
  gameId: id,
  source: GameSource.boardEditor,
  whitePlayer: _side(white),
  blackPlayer: _side(black),
  whiteTimeDisplay: '--:--',
  blackTimeDisplay: '--:--',
  whiteClockCentiseconds: 0,
  blackClockCentiseconds: 0,
  gameStatus: GameStatus.whiteWins,
  roundId: 'r',
  tourId: 'Live Chess',
  pgn: pgn ?? _pgn(),
);

PrepAccount _chessCom(
  String username,
  String? avatar, {
  bool downloaded = true,
  bool deleted = false,
}) => PrepAccount(
  source: PrepSource.chesscom,
  username: username,
  avatarUrl: avatar,
  lastSyncAtMs: downloaded ? 1 : null,
  downloadDeleted: deleted,
);

PrepProfile _profile(String id, List<PrepAccount> accounts) => PrepProfile(
  id: id,
  kind: PrepKind.mine,
  name: accounts.first.username,
  createdAtMs: 0,
  accounts: accounts,
);

final _mine = _profile('mine-1', [_chessCom(_owner, _photo)]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => ResponsiveHelper.initFromSize(const Size(400, 800)));

  late Directory dir;
  late File cached;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('scorecard_photo');
    cached = File('${dir.path}/photo.png')
      ..writeAsBytesSync(
        File('assets/pngs/chesscom_pawn.png').readAsBytesSync(),
      );
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> pumpAvatar(
    WidgetTester tester, {
    required String player,
    List<PrepProfile>? profiles,
    Map<String, File?> cache = const {},
    List<GamesTourModel>? games,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          prepDownloadedPhotoProfilesProvider.overrideWithValue(
            profiles ?? [_mine],
          ),
          prepCachedPhotoFileProvider.overrideWith(
            (ref, url) async => cache[url],
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: ScorecardPlayerAvatar(
              playerName: player,
              games: games ?? [_game()],
              photoFuture: Future<String?>.value(null),
              initials: player.substring(0, 2).toUpperCase(),
              title: null,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  File? shownFile(WidgetTester tester) => tester
      .widget<PlayerInitialsAvatar>(find.byType(PlayerInitialsAvatar))
      .photoFile;

  final chessComMark = find.byWidgetPredicate(
    (w) => w is Semantics && w.properties.label == 'Photo via Chess.com',
  );

  testWidgets('the profile owner gets the downloaded photo, marked', (
    tester,
  ) async {
    await pumpAvatar(tester, player: _owner, cache: {_photo: cached});
    expect(shownFile(tester)?.path, cached.path);
    expect(chessComMark, findsOneWidget);
  });

  testWidgets('the opponent keeps the initials', (tester) async {
    await pumpAvatar(tester, player: _opponent, cache: {_photo: cached});
    expect(shownFile(tester), isNull);
    expect(chessComMark, findsNothing);
    expect(find.text('QU'), findsOneWidget);
  });

  testWidgets('an opponent who is also a downloaded player gets their photo', (
    tester,
  ) async {
    await pumpAvatar(
      tester,
      player: _opponent,
      profiles: [
        _mine,
        _profile('opp-1', [_chessCom(_opponent, _opponentPhoto)]),
      ],
      cache: {_photo: cached, _opponentPhoto: cached},
    );
    expect(shownFile(tester), isNotNull);
    expect(chessComMark, findsOneWidget);
  });

  testWidgets('a photo missing from the cache falls back to the initials', (
    tester,
  ) async {
    await pumpAvatar(tester, player: _owner);
    expect(shownFile(tester), isNull);
    expect(chessComMark, findsNothing);
    expect(find.text('NO'), findsOneWidget);
  });

  testWidgets('a cached file deleted from disk shows the initials, '
      'not a broken image', (tester) async {
    final gone = File('${dir.path}/gone.png');
    await pumpAvatar(tester, player: _owner, cache: {_photo: gone});
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    expect(find.text('NO'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the share image uses the initials, even with a cached photo', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 1400);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    // The test font's wide glyphs overflow the card's footer row; that is
    // layout under Ahem, not what this test reads.
    final report = FlutterError.onError;
    FlutterError.onError = (details) {
      if (details.exceptionAsString().contains('overflowed')) return;
      report?.call(details);
    };
    addTearDown(() => FlutterError.onError = report);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          prepDownloadedPhotoProfilesProvider.overrideWithValue([_mine]),
          prepCachedPhotoFileProvider.overrideWith((ref, url) async => cached),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: SingleChildScrollView(
            child: PlayerEventShareImageCard(
              width: 430,
              player: PlayerStandingModel(
                countryCode: '',
                name: _owner,
                score: 0,
                scoreChange: 0,
                matchScore: null,
              ),
              // What the score card hands its share flow: the FIDE photo,
              // which a Chess.com account does not have.
              photoFuture: Future<String?>.value(null),
              initials: 'NO',
              eventName: 'Live Chess',
              performanceRating: null,
              eventScore: null,
              eventTotalGames: null,
              ratingDiff: null,
              standardRating: null,
              rapidRating: null,
              blitzRating: null,
              rows: const [],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final avatars = tester.widgetList<PlayerInitialsAvatar>(
      find.byType(PlayerInitialsAvatar),
    );
    expect(avatars, isNotEmpty);
    for (final avatar in avatars) {
      expect(avatar.photoFile, isNull);
      expect(avatar.photoUrl ?? '', isEmpty);
    }
    expect(
      find.byWidgetPredicate((w) => w is Image && w.image is FileImage),
      findsNothing,
    );
  });

  group('prepDownloadedPhotoUrl', () {
    String? resolve(
      String player, {
      List<GamesTourModel>? games,
      List<PrepProfile>? profiles,
    }) => prepDownloadedPhotoUrl(
      playerName: player,
      games: games ?? [_game()],
      profiles: profiles ?? [_mine],
    );

    test('matches the owner by the exact account name, any case', () {
      expect(resolve('northknight'), _photo);
      expect(resolve('North_Knight'), isNull);
    });

    test('needs a downloaded Chess.com game', () {
      expect(
        resolve(_owner, games: [_game(id: 'broadcast-1')]),
        isNull,
        reason: 'not from a downloaded profile',
      );
      expect(
        resolve(
          _owner,
          games: [_game(pgn: _pgn(link: 'https://lichess.org/abcd1234'))],
        ),
        isNull,
        reason: 'a Lichess game with the same name is someone else',
      );
      expect(
        resolve(
          _owner,
          games: [_game(white: 'other', black: _opponent)],
        ),
        isNull,
        reason: 'the player must sit in the game',
      );
    });

    test('deleted games or no photo mean no photo', () {
      expect(
        resolve(
          _owner,
          profiles: [
            _profile('mine-1', [_chessCom(_owner, _photo, deleted: true)]),
          ],
        ),
        isNull,
      );
      expect(
        resolve(
          _owner,
          profiles: [
            _profile('mine-1', [_chessCom(_owner, null)]),
          ],
        ),
        isNull,
      );
    });

    test('two different photos for one name elsewhere are not certain', () {
      expect(
        resolve(
          _opponent,
          profiles: [
            _mine,
            _profile('a', [_chessCom(_opponent, _opponentPhoto)]),
            _profile('b', [_chessCom(_opponent, '$_opponentPhoto?v=2')]),
          ],
        ),
        isNull,
      );
    });
  });

  group('prepReleaseDownloadedPhotos', () {
    test('evicts the deleted download\'s photo', () async {
      final evicted = <String>[];
      await prepReleaseDownloadedPhotos(
        [_chessCom(_owner, _photo)],
        kept: const [],
        evict: (url) async => evicted.add(url),
      );
      expect(evicted, [_photo]);
    });

    test('keeps a photo another download still shows', () async {
      final evicted = <String>[];
      await prepReleaseDownloadedPhotos(
        [_chessCom(_owner, _photo)],
        kept: [
          _profile('other', [_chessCom(_owner, _photo)]),
        ],
        evict: (url) async => evicted.add(url),
      );
      expect(evicted, isEmpty);
    });

    test('a kept account whose games were deleted does not keep it', () async {
      final evicted = <String>[];
      await prepReleaseDownloadedPhotos(
        [_chessCom(_owner, _photo)],
        kept: [
          _profile('mine-1', [_chessCom(_owner, _photo, deleted: true)]),
        ],
        evict: (url) async => evicted.add(url),
      );
      expect(evicted, [_photo]);
    });
  });
}
