import 'package:chessever2/screens/tour_detail/games_tour/utils/match_time_controls.dart';
import 'package:chessever2/utils/match_time_control_segments.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    // The fake repository's base class reads the client; nothing is sent.
    await Supabase.initialize(
      url: 'https://placeholder.supabase.co',
      publishableKey: 'placeholder-anon-key',
    );
  });

  setUp(resetMatchTimeControlCacheForTesting);

  // Type scale, colours, live fill, wrapping and the header height are
  // proven with real fonts in match_time_control_segments_preview_test.dart.

  test('runs split rows in render order; shells stay with the run before', () {
    final segments = matchTimeControlSegments([
      const MatchSegmentGame(
        id: 'g1',
        timeControl: '300+1',
        played: true,
        aPoints: 1,
        bPoints: 0,
      ),
      const MatchSegmentGame(
        id: 'g2',
        timeControl: '60+1',
        played: true,
        aPoints: 0,
        bPoints: 1,
      ),
      const MatchSegmentGame(id: 'g3', timeControl: '60+1', played: true),
      const MatchSegmentGame(id: 'shell', timeControl: null, played: false),
    ]);
    // The game in play, finished newest first, then the shell.
    const order = ['g3', 'g2', 'g1', 'shell'];
    final runs = matchTimeControlRuns(order, segments);
    expect([for (final run in runs) (run.start, run.end)], [(0, 2), (2, 4)]);
    expect([for (final run in runs) run.segment?.label], ['1+1', '5+1']);
    expect(matchTimeControlDividerBefore('g3', order, segments)?.label, '1+1');
    expect(matchTimeControlDividerBefore('g2', order, segments), isNull);
    expect(matchTimeControlDividerBefore('g1', order, segments)?.label, '5+1');
    expect(matchTimeControlDividerBefore('shell', order, segments), isNull);
    expect(matchTimeControlRuns(order, const []), [
      (start: 0, end: 4, segment: null),
    ]);
  });
}
