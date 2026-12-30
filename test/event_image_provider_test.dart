import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/repository/supabase/tour/tour_repository.dart';
import 'package:chessever2/widgets/event_card/event_image_provider.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeTourRepository extends TourRepository {
  _FakeTourRepository(this.tours);

  final List<Tour> tours;
  int calls = 0;

  /// How many lookups are lost before one is answered.
  int lost = 0;

  @override
  Future<List<Tour>> getTourByGroupId(String groupId) async {
    calls++;
    if (calls <= lost) throw Exception('connection lost');
    return tours;
  }
}

Tour _tour({required String id, String? image}) {
  return Tour.fromJson({
    'id': id,
    'name': 'Tour $id',
    'slug': id,
    'info': {
      'format': 'Swiss',
      'tc': '3+1',
      'players': '',
      'location': 'Online',
    },
    'created_at': DateTime.utc(2026, 7, 7).toIso8601String(),
    'url': 'https://example.com/$id',
    'tier': 1,
    'dates': [DateTime.utc(2026, 7, 7).toIso8601String()],
    'players': const <Map<String, dynamic>>[],
    'search': const <String>[],
    'group_broadcast_id': 'event-1',
    'avg_elo': 2700,
    'image': image,
  });
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    try {
      Supabase.instance.client;
    } catch (_) {
      await Supabase.initialize(
        url: 'http://localhost:54321',
        anonKey: 'test-anon-key',
      );
    }
  });

  test('event image provider keeps resolved broadcast images alive', () async {
    final repository = _FakeTourRepository([
      _tour(id: 'tour-1', image: 'https://example.com/titled-tuesday.png'),
    ]);
    final container = ProviderContainer(
      overrides: [tourRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);

    final provider = eventImageProvider('event-1');
    final subscription = container.listen(provider, (_, __) {});
    final first = await container.read(provider.future);
    subscription.close();

    await Future<void>.delayed(Duration.zero);

    final second = await container.read(provider.future);

    expect(first.imageUrl, 'https://example.com/titled-tuesday.png');
    expect(second.imageUrl, first.imageUrl);
    expect(repository.calls, 1);
  });

  test('a lost lookup is asked again while a card shows the event', () {
    fakeAsync((async) {
      final repository = _FakeTourRepository([
        _tour(id: 'tour-1', image: 'https://example.com/thursday.png'),
      ])..lost = 1;
      final container = ProviderContainer(
        overrides: [tourRepositoryProvider.overrideWithValue(repository)],
      );
      final provider = eventImageProvider('event-1');
      container.listen(provider, (_, _) {});
      async.flushMicrotasks();
      expect(container.read(provider).valueOrNull?.imageUrl, isNull);

      async.elapse(kEventImageRetryDelay + const Duration(seconds: 1));

      expect(
        container.read(provider).valueOrNull?.imageUrl,
        'https://example.com/thursday.png',
      );
      async.elapse(const Duration(minutes: 5));
      expect(repository.calls, 2);
      container.dispose();
    });
  });

  // Real venues. A wrong flag is worse than none.
  test('an event without a picture gets the flag of where it is played', () {
    String? flag(String? place, [List<String> feds = const []]) =>
        eventFallbackCountryCode(
          locations: [place],
          players: [
            for (final fed in feds)
              TournamentPlayer(name: 'x', federation: fed, played: 0),
          ],
        );
    for (final (place, code) in const [
      ('Yerevan, Armenia', 'AM'),
      ('Budapest, HUN', 'HU'),
      ('Riga (LAT)', 'LV'),
      ('Bahrain, BRN', 'BH'),
      ('Gorgonzola (MI), ITA', 'IT'),
      ('Capolago (TI), SUI', 'CH'),
      ('Akron, OH USA', 'US'),
      ('Dulles, VA', 'US'),
      ('Hong Kong, China', 'HK'),
      ('Kayseri, Türkiye', 'TR'),
      ('Haryana', 'IN'),
      ('Wrocław', 'PL'),
      ('San Vicente del Raspeig, Alicante (Spain)., ESP', 'ES'),
      ('Germany · final weekend in Neuwied', 'DE'),
      ('TBD', null),
      ('Norwegian Bliss, ALL', null),
      ('Perth', null),
      ('Online; live finals at 180 Studios, London, England', null),
      ('https://www.chess.com/events/2026-3-0-thursday/04/x', null),
    ]) {
      expect(flag(place), code, reason: place);
    }
    expect(flag('Sports View Hotel', ['KEN', 'KEN', 'UGA']), 'KE');
    expect(flag(null, ['FID', 'FID']), isNull);
    // Mostly Americans playing online are not in America.
    expect(flag('Chess.com', ['USA', 'USA']), isNull);
  });
}
