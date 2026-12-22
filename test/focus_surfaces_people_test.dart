import 'package:chessever2/screens/my_space/models/space_shortcut.dart';
import 'package:chessever2/screens/standings/score_card_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a scorecard pins as a link only for its event-scoped share URL', () {
    const url =
        'https://chessever.com/broadcast/olympiad-2026/AbCdEf12/player/1503014';
    final draft = scorecardSpaceDraft(
      shareUrl: url,
      playerName: 'Carlsen, Magnus',
      eventName: 'Olympiad 2026',
    );
    expect(draft, isNotNull);
    expect(draft!.kind, SpaceShortcutKind.link);
    expect(draft.targetId, url);
    expect(draft.subtitle, 'Scorecard · Olympiad 2026');

    // The profile fallback is the player's own pin, not a scorecard.
    expect(
      scorecardSpaceDraft(
        shareUrl: 'https://chessever.com/player/1503014',
        playerName: 'Carlsen, Magnus',
      ),
      isNull,
    );
    expect(scorecardSpaceDraft(shareUrl: null, playerName: 'X'), isNull);
  });
}
