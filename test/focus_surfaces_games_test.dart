import 'package:chessever2/screens/chessboard/analysis/chess_game.dart';
import 'package:chessever2/screens/chessboard/widgets/board_focus_menus.dart';
import 'package:chessever2/screens/gamebase/utils/space_position_draft.dart';
import 'package:chessever2/screens/library/providers/library_folders_provider.dart';
import 'package:chessever2/screens/my_space/models/space_shortcut.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/widgets/space_shortcut_drafts.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

PlayerCard _player(String name, {int? fideId}) => PlayerCard(
  name: name,
  federation: '',
  title: 'GM',
  rating: 2750,
  countryCode: '',
  team: null,
  fideId: fideId,
);

GamesTourModel _game({
  GameSource source = GameSource.gamebase,
  String tourId = 'Paris Opera',
  String roundId = 'gamebase-miniatures',
  String? roundSlug,
}) {
  return GamesTourModel(
    gameId: 'game-1',
    source: source,
    whitePlayer: _player('Morphy'),
    blackPlayer: _player('Isouard'),
    whiteTimeDisplay: '--:--',
    blackTimeDisplay: '--:--',
    whiteClockCentiseconds: 0,
    blackClockCentiseconds: 0,
    gameStatus: GameStatus.whiteWins,
    roundId: roundId,
    roundSlug: roundSlug,
    tourId: tourId,
    eco: 'C41',
  );
}

const _finishedPgn = '''
[Event "Paris Opera"]
[Site "Paris"]
[Date "1858.11.02"]
[Round "1"]
[White "Morphy, Paul"]
[Black "Isouard, Count"]
[Result "1-0"]

1. e4 e5 2. Nf3 d6 1-0
''';

void main() {
  group('board pins', () {
    test('a notation move pins the same position the explorer does', () {
      final game = ChessGame.fromPgn('g', _finishedPgn);
      // Pointer [2] is 2. Nf3 on the mainline.
      final draft = boardNotationPositionDraft(game: game, pointer: [2])!;

      var position = Chess.initial as Position;
      for (final san in ['e4', 'e5', 'Nf3']) {
        position = position.play(position.parseSan(san)!);
      }
      expect(draft.kind, SpaceShortcutKind.position);
      expect(draft.targetId, position.fen);
      expect(draft.params['moves'], ['e2e4', 'e7e5', 'g1f3']);

      final explorer = spacePositionDraft(
        fen: position.fen,
        ucis: const ['e2e4', 'e7e5', 'g1f3'],
      )!;
      expect(draft.key, explorer.key);
      expect(draft.title, explorer.title);
    });

    test('a round pin is offered for live broadcast games only', () {
      final live = boardRoundSpaceDraft(
        game: _game(
          source: GameSource.supabase,
          tourId: 'tour-1',
          roundId: 'round-5',
          roundSlug: 'round-5',
        ),
        groupBroadcastId: 'group-1',
        eventName: 'Sinquefield Cup 2026',
      )!;
      expect(live.kind, SpaceShortcutKind.round);
      expect(live.targetId, 'round-5');
      expect(live.params['tourId'], 'tour-1');
      expect(live.params['groupBroadcastId'], 'group-1');
      expect(live.params['eventName'], 'Sinquefield Cup 2026');

      // Archive rows carry a sentinel round, and virtual events cannot open.
      expect(boardRoundSpaceDraft(game: _game()), isNull);
      expect(
        boardRoundSpaceDraft(
          game: _game(
            source: GameSource.supabase,
            tourId: 'gamebase::Paris Opera',
            roundId: 'round-1',
          ),
        ),
        isNull,
      );
    });

    test('event and opening pins skip what cannot reopen', () {
      final event = boardEventSpaceDraft(
        eventName: 'Sinquefield Cup 2026',
        groupBroadcastId: 'group-1',
        tourId: 'tour-1',
      )!;
      expect(
        event.key,
        SpaceShortcut.keyFor(SpaceShortcutKind.event, 'group-1'),
      );
      expect(event.params['tourId'], 'tour-1');
      expect(
        boardEventSpaceDraft(eventName: 'Opera', tourId: 'gamebase::Opera'),
        isNull,
      );

      final opening = boardOpeningSpaceDraft(
        eco: 'c41',
        openingName: 'Philidor',
      )!;
      expect(opening.kind, SpaceShortcutKind.opening);
      expect(opening.targetId, 'C41');
      expect(opening.params['ecoCode'], 'C41');
      expect(boardOpeningSpaceDraft(eco: '?'), isNull);
      expect(boardOpeningSpaceDraft(eco: 'Unknown'), isNull);
    });

    test('a ChessEver Database event pins as a filtered folder', () {
      final draft = spaceTwicEventDraft(
        eventName: '  Tata Steel Masters 2026 ',
      );
      expect(draft.kind, SpaceShortcutKind.folder);
      expect(draft.targetId, '$kTwicBookId:Tata Steel Masters 2026');
      expect(draft.params['event'], 'Tata Steel Masters 2026');
    });
  });
}
