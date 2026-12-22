import 'package:chessever2/repository/favorites/models/favorite_player.dart';
import 'package:chessever2/screens/my_space/models/space_shortcut.dart';
import 'package:chessever2/screens/my_space/providers/space_auto_provider.dart';
import 'package:chessever2/screens/my_space/providers/space_players_provider.dart';
import 'package:chessever2/widgets/space_shortcut_drafts.dart';
import 'package:flutter_test/flutter_test.dart';

FavoritePlayer _follow(String name, int? fide, {String? id}) => FavoritePlayer(
  id: id ?? 'fav-${fide ?? name}',
  userId: 'u1',
  fideId: fide == null ? null : '$fide',
  playerName: name,
  metadata: const {'title': 'GM'},
  createdAt: DateTime(2026, 7, 1),
  updatedAt: DateTime(2026, 7, 1),
);

SpaceShortcut _pin(SpaceShortcut draft, String id, {DateTime? openedAt}) =>
    SpaceShortcut(
      id: id,
      kind: draft.kind,
      targetId: draft.targetId,
      title: draft.title,
      subtitle: draft.subtitle,
      params: draft.params,
      sortIndex: 1,
      createdAt: DateTime(2026, 9, 1),
      lastOpenedAt: openedAt,
    );

SpaceShortcut _playerPin(String name, int fide, String id, {DateTime? at}) =>
    _pin(
      spacePlayerDraft(playerName: name, fideId: fide),
      id,
      openedAt: at,
    );

List<String> _names(List<SpacePlayerEntry> entries) => [
  for (final e in entries) e.shortcut.title,
];

void main() {
  final carlsen = _follow('Carlsen, Magnus', 1503014);
  final gukesh = _follow('Gukesh D', 46616543);
  final pragg = _follow('Praggnanandhaa R', 25059530);

  test('with nothing pinned, the followed players are the group, in '
      'Favorites\' order', () {
    final players = spaceComposePlayers(
      pins: const [],
      favorites: [carlsen, gukesh, pragg],
      hidden: const {},
      visits: const {},
    );
    expect(_names(players), [
      'Carlsen, Magnus',
      'Gukesh D',
      'Praggnanandhaa R',
    ]);
    expect(players.every((e) => e.favorite != null && e.pins.isEmpty), isTrue);
  });

  test('a player both followed and pinned is one face, by FIDE id', () {
    final pin = _playerPin('Magnus Carlsen', 1503014, 'p1');
    final players = spaceComposePlayers(
      pins: [pin],
      favorites: [carlsen],
      hidden: const {},
      visits: const {},
    );
    expect(players, hasLength(1));
    expect(players.single.favorite, carlsen);
    expect(players.single.pins, [pin]);
    // The face draws the pin the player was saved with.
    expect(players.single.shortcut.id, 'p1');
  });

  test('hiding a followed player takes it off My Space only; following it '
      'again (a new follow) shows it again; a pin always shows', () {
    final hidden = {spaceHiddenFavoriteKey(gukesh)};
    expect(
      _names(
        spaceComposePlayers(
          pins: const [],
          favorites: [carlsen, gukesh],
          hidden: hidden,
          visits: const {},
        ),
      ),
      ['Carlsen, Magnus'],
    );
    // Unfollowed and followed again: a new follow row, not the hidden one.
    final again = _follow('Gukesh D', 46616543, id: 'fav-new');
    expect(
      _names(
        spaceComposePlayers(
          pins: const [],
          favorites: [carlsen, again],
          hidden: hidden,
          visits: const {},
        ),
      ),
      ['Carlsen, Magnus', 'Gukesh D'],
    );
    // Pinned from elsewhere: shown, whatever was hidden.
    expect(
      spaceComposePlayers(
        pins: [_playerPin('Gukesh D', 46616543, 'p2')],
        favorites: [carlsen, gukesh],
        hidden: hidden,
        visits: const {},
      ),
      hasLength(2),
    );
  });

  test('the most recently visited lead (a follow\'s visit or a pin\'s own '
      'last open, whichever is later); the rest keep Favorites\' order, '
      'pinned-only players after them, Countrymen last', () {
    final pinnedOnly = _playerPin('Firouzja, Alireza', 12573981, 'p3');
    final opened = _playerPin(
      'Praggnanandhaa R',
      25059530,
      'p4',
      at: DateTime(2026, 9, 25, 12),
    );
    final india = _pin(spaceCountrymenDraft('IN')!, 'c1');
    final players = spaceComposePlayers(
      pins: [india, pinnedOnly, opened],
      favorites: [carlsen, gukesh, pragg],
      hidden: const {},
      visits: {
        spacePlayerIdentity(fideId: 46616543, name: 'Gukesh D'): DateTime(
          2026,
          9,
          25,
          9,
        ).millisecondsSinceEpoch,
      },
    );
    expect(_names(players), [
      'Praggnanandhaa R',
      'Gukesh D',
      'Carlsen, Magnus',
      'Firouzja, Alireza',
      india.title,
    ]);
    expect(players.last.isPerson, isFalse);
  });

  test('a player without a FIDE id is known by name, any case', () {
    expect(
      spacePlayerIdentity(fideId: null, name: ' Hikaru  '),
      spacePlayerIdentity(fideId: 0, name: 'hikaru'),
    );
    final players = spaceComposePlayers(
      pins: [_pin(spacePlayerDraft(playerName: 'Local Hero'), 'p5')],
      favorites: [_follow('local hero', null)],
      hidden: const {},
      visits: const {},
    );
    expect(players, hasLength(1));
  });

  test('a player with a game database id and no FIDE id is known by that '
      'id, however their name is spelled, and one face', () {
    final tal = FavoritePlayer(
      id: 'fav-tal',
      userId: 'u1',
      playerName: 'Tal, Mikhail',
      metadata: const {'gamebasePlayerId': 'gb-tal-1'},
      createdAt: DateTime(2026, 7, 1),
      updatedAt: DateTime(2026, 7, 1),
    );
    final pin = _pin(
      spacePlayerDraft(playerName: 'Mikhail Tal', gamebasePlayerId: 'gb-tal-1'),
      'p-tal',
    );
    expect(spaceFavoriteIdentity(tal), spacePlayerIdentityOf(pin));
    expect(spaceFavoriteIdentity(tal), 'gamebase:gb-tal-1');
    final players = spaceComposePlayers(
      pins: [pin],
      favorites: [tal],
      hidden: const {},
      visits: const {},
    );
    expect(players, hasLength(1));
    expect(players.single.favorite, tal);
    expect(players.single.pins, [pin]);
    // The follow's own Add to My Space saves the key its face answers to.
    expect(spaceFollowOfPinKey([tal], spaceFavoriteDraft(tal).key), tal);
    // A numeric game database id is not a FIDE id.
    final numeric = spacePlayerDraft(
      playerName: 'Botvinnik, Mikhail',
      gamebasePlayerId: '12345',
    );
    expect(spacePlayerIdentityOf(numeric), 'gamebase:12345');
  });
}
