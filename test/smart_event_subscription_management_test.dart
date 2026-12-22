import 'package:chessever2/screens/group_event/smart_event/smart_aggregate_event_provider.dart';
import 'package:chessever2/screens/group_event/smart_event/starred_smart_events_screen.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/saved_smart_event_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(installSavedEventFixtureCache);
  
  
  
  

  test(
    'subscription criteria describes pace/opening without inventing a rapid restriction',
    () {
      final opening = SmartEventRequest.forOpening(
        GameEcoFilter.forCode('B90'),
      );
      expect(
        smartEventSubscriptionCriteriaLabel(opening),
        contains('All time controls'),
      );
      final rapid = opening.withGameFilterOverrides(
        opening.seedGameFilter().copyWith(
          timeControl: GameTimeControlFilter.rapid,
        ),
      );
      expect(smartEventSubscriptionCriteriaLabel(rapid), contains('rapid'));
    },
  );
}
