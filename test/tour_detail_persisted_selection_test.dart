import 'dart:async';

import 'package:chessever2/screens/tour_detail/provider/event_section_visits.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_repo_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _MemoryTourSelectionStore implements ListableTourSelectionStore {
  final values = <String, String>{};

  @override
  Future<String?> getString(String key) async => values[key];

  @override
  Future<void> remove(String key) async {
    values.remove(key);
  }

  @override
  Future<void> setString(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<List<String>> getAllKeys() async => values.keys.toList();
}

class _BlockedTourSelectionStore extends _MemoryTourSelectionStore {
  final writeGate = Completer<void>();

  @override
  Future<void> setString(String key, String value) async {
    await writeGate.future;
    await super.setString(key, value);
  }
}

class _FailingTourSelectionStore implements TourSelectionStore {
  @override
  Future<String?> getString(String key) => Future<String?>.error('read failed');

  @override
  Future<void> remove(String key) => Future<void>.error('remove failed');

  @override
  Future<void> setString(String key, String value) =>
      Future<void>.error('write failed');
}

void main() {
  group('parseSectionPick', () {
    test('reads the JSON payload the repo writes', () {
      const raw = '{"tourId":"gVby6S8V","savedAt":"2026-08-19T12:00:00.000Z"}';
      final parsed = parseSectionPick(raw);
      expect(parsed?.id, 'gVby6S8V');
      expect(parsed?.at.toUtc(), DateTime.utc(2026, 8, 19, 12));
    });

    test('rejects legacy plain-string values, their age is unknown', () {
      expect(parseSectionPick('gVby6S8V'), isNull);
    });
  });

  test('picks are kept for a season, older ones are cleared out', () async {
    String row(String savedAt) => '{"tourId":"women","savedAt":"$savedAt"}';
    final store = _MemoryTourSelectionStore()
      ..values.addAll({
        'selected_tour_league': row('2026-10-01T12:00:00.000Z'),
        'selected_tour_old': row('2025-10-01T12:00:00.000Z'),
        'selected_tour_older': row('2025-09-01T12:00:00.000Z'),
        'combined_category_old': '1',
      });
    final repo = TourDetailRepo(
      storage: store,
      now: () => DateTime.utc(2026, 12, 29),
    );
    final pick = await repo.getPick('league');
    expect(pick, (id: 'women', at: DateTime.utc(2026, 10, 1, 12)));
    expect(await repo.getPick('old'), isNull);
    expect(store.values, isNot(contains('selected_tour_old')));

    await repo.saveSelectedTourId(groupEventId: 'event-1', tourId: 'open');
    await pumpEventQueue();
    expect(store.values.keys, {
      'selected_tour_league',
      'selected_tour_event-1',
      'combined_category_old',
    });
  });

  group('the section of the last visit', () {
    var now = DateTime.utc(2026, 12, 28, 14);
    late EventSectionVisits visits;
    setUp(() {
      now = DateTime.utc(2026, 12, 28, 14);
      visits = EventSectionVisits(now: () => now);
    });
    void show(Object page, String tourId) => visits
      ..opened(page, 'world')
      ..shown('world', tourId);

    test('stays while the page is open and for 30 minutes after', () {
      show('page', 'rapid');
      now = now.add(const Duration(days: 1));
      expect(visits.mayKeep('world', 'rapid'), isTrue);
      visits.left('page');
      now = now.add(const Duration(minutes: 29));
      expect(visits.mayKeep('world', 'rapid'), isTrue);
      now = now.add(const Duration(minutes: 2));
      expect(visits.mayKeep('world', 'rapid'), isFalse);
    });

    test('is not one a link chose, unless the reader then picks', () {
      show('home', 'blitz-women');
      visits.left('home');
      final close = visits.openFromLink('world', 'rapid');
      show('linked', 'rapid');
      expect(visits.linkedSection('world'), 'rapid');
      close();
      visits.left('linked');
      expect(visits.linkedSection('world'), isNull);
      expect(visits.lastVisit('world')?.id, 'blitz-women');

      visits.openFromLink('world', 'rapid');
      show('linked', 'rapid');
      visits
        ..picked('world', 'blitz')
        ..left('linked');
      expect(visits.linkedSection('world'), isNull);
      expect(visits.lastVisit('world')?.id, 'blitz');
    });

    test('a link above an open page leaves that page its section', () {
      show('page', 'blitz-women');
      final close = visits.openFromLink('world', 'rapid');
      visits.shown('world', 'rapid');
      close();
      expect(visits.sectionOf('page'), (
        eventId: 'world',
        tourId: 'blitz-women',
      ));
    });

    test('closing an older page leaves a newer link alone', () {
      final closeFirst = visits.openFromLink('world', 'rapid');
      visits.openFromLink('world', 'rapid');
      closeFirst();
      expect(visits.linkedSection('world'), 'rapid');
    });
  });

  test(
    'repository remembers an explicit group choice on immediate re-entry',
    () async {
      final store = _MemoryTourSelectionStore();
      final repo = TourDetailRepo(storage: store);

      await repo.saveSelectedTourId(groupEventId: 'event-1', tourId: 'group-b');

      expect((await repo.getPick('event-1'))?.id, 'group-b');
    },
  );

  test(
    'immediate re-entry restores selection while Android write is pending',
    () async {
      final store = _BlockedTourSelectionStore();
      store.values['selected_tour_event-1'] =
          '{"tourId":"group-a","savedAt":"2026-08-21T08:00:00.000Z"}';
      final container = ProviderContainer(
        overrides: [tourSelectionStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      final repo = container.read(tourDetailRepoProvider);

      final pendingWrite = repo.saveSelectedTourId(
        groupEventId: 'event-1',
        tourId: 'group-b',
      );

      expect(container.read(tourDetailRepoProvider), same(repo));
      expect((await repo.getPick('event-1'))?.id, 'group-b');

      store.writeGate.complete();
      await pendingWrite;
    },
  );

  test(
    'same-session choice survives a transient Android storage failure',
    () async {
      final repo = TourDetailRepo(storage: _FailingTourSelectionStore());

      await expectLater(
        repo.saveSelectedTourId(groupEventId: 'event-1', tourId: 'group-b'),
        throwsA(anything),
      );

      expect((await repo.getPick('event-1'))?.id, 'group-b');
    },
  );
}
