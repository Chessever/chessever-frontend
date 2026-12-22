import 'dart:io';

import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/providers/prep_downloaded_photo.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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

  setUp(() {
    dir = Directory.systemTemp.createTempSync('scorecard_photo');
  });
  tearDown(() => dir.deleteSync(recursive: true));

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
