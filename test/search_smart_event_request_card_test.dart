import 'package:chessever2/screens/for_you/discovery/providers/discovery_providers.dart';
import 'package:chessever2/screens/group_event/smart_event/smart_aggregate_event_provider.dart';
import 'package:chessever2/widgets/event_card/smart_event_request_card.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:flutter_test/flutter_test.dart';

/// A smart event drawn from its request alone, as My Space draws a saved
/// one: the shared card, its star, its long-press with My Space, and a tap
/// that opens the smart event.
void main() {
  final gm = kGmSmartPreset;

  test('the presets are Super GM, GM and IM, strongest first', () {
    expect(
      [for (final p in kDiscoverySmartPresets) p.displayName],
      ['Super GM Games', 'GM Games', 'IM Games'],
    );
    expect(kSuperGmSmartPreset.minElo, 2700);
    expect(kSuperGmSmartPreset.caption, 'Every game averaging 2700+');
    expect(gm.minElo, 2500);
  });

  test('an opening\'s last line: other criteria first, else its moves, '
      'else what it gathers', () {
    final withMoves = SmartEventRequest.forOpening(
      GameEcoFilter.forFamily('B9'),
      openingContext: SmartEventOpeningContext(
        hierarchyLabel: 'Sicilian Defense: Najdorf Variation',
        movePath: const ['e4', 'c5', 'Nf3', 'd6'],
        isAggregate: true,
      ),
    );
    expect(smartEventOpeningCaption(withMoves), '1. e4 c5 2. Nf3 d6');
    final bare = SmartEventRequest.forOpening(GameEcoFilter.forCode('B90'));
    expect(smartEventOpeningCaption(bare), 'Current games in this opening');
  });
}
