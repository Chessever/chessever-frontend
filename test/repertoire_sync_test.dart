import 'package:chessever2/repository/authentication/guest_carrier.dart';
import 'package:chessever2/repository/authentication/guest_join.dart';
import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/screens/my_space/providers/my_repertoire_provider.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_match.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_positions_provider.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_sync.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_sync_ledger.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:chessever2/widgets/search/opening_search_suggestion.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

// Repertoire account sync: the ledger's rules (last write wins, tombstones,
// ordering, adoption) and two devices of one account through a server that
// applies the same rules as migration 20261211120000_repertoire_sync.sql.

DateTime at(int minute) => DateTime.utc(2026, 12, 11, 10, minute);

RepertoireEntryDraft draft(String key, {RepertoireEntryKind? kind}) =>
    RepertoireEntryDraft(
      kind: kind ?? RepertoireEntryKind.opening,
      key: key,
      data: {'eco': key, 'label': key, 'moves': const [], 'aggregate': true},
      matchEcoCodes: [key],
    );

RepertoireSyncEntry row(
  String key, {
  required int minute,
  double order = 1,
  bool deleted = false,
  bool dirty = false,
}) => RepertoireSyncEntry.fromDraft(
  draft(key),
  sortOrder: order,
  now: at(minute),
).copyWith(deletedAt: deleted ? at(minute) : null, dirty: dirty);

RepertoireSyncFilters filters({String pace = 'all'}) =>
    RepertoireSyncFilters(pace: pace);

OpeningSearchSelection opening(String code) =>
    OpeningSearchSelection.forFilter(GameEcoFilter.forCode(code));

RepertoirePosition position(String fen, String title) =>
    RepertoirePosition.fromJson({'fen': fen, 'title': title, 'moves': []})!;

const afterE4 = 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
const afterD4 = 'rnbqkbnr/pppppppp/8/8/3P4/8/PPP1PPPP/RNBQKBNR b KQkq - 0 1';

/// A server applying the migration's rules: LWW by updated_at (a tie keeps
/// the stored row), settings in two LWW groups, and the alert row derived
/// from the live rows once settings exist.
class FakeRepertoireServer {
  final entries = <String, RepertoireSyncEntry>{};
  RepertoireSyncSettings? settings;
  Map<String, Object?>? alerts;
  bool offline = false;

  void _derive() {
    final s = settings;
    if (s == null) return;
    final live = entries.values.where((entry) => entry.live);
    final codes = {for (final e in live) ...e.matchEcoCodes}.toList()..sort();
    final keys = {for (final e in live) ...e.matchPositionKeys}.toList()
      ..sort();
    final unindexed = {
      for (final e in live) ...e.matchUnindexedEcoCodes,
    }.where((code) => !codes.contains(code)).toList()..sort();
    alerts = {
      'enabled':
          s.star == 'notify' &&
          codes.length + keys.length + unindexed.length > 0,
      'eco_codes': codes,
      'position_keys': keys,
      'unindexed_eco_codes': unindexed,
      'pace': s.filters.pace,
    };
  }

  RepertoireSyncEntry _stored(RepertoireSyncEntry entry) =>
      entry.copyWith(dirty: false);
}

class FakeRemote implements RepertoireSyncRemote {
  FakeRemote(this.server);

  final FakeRepertoireServer server;
  int listens = 0;

  @override
  Future<RepertoireRemoteSnapshot?> fetch() async {
    if (server.offline) return null;
    return RepertoireRemoteSnapshot(
      entries: server.entries.values.toList(),
      settings: server.settings?.copyWith(
        starDirty: false,
        filtersDirty: false,
      ),
    );
  }

  @override
  Future<Set<String>?> pushEntries(List<RepertoireSyncEntry> entries) async {
    if (server.offline) return null;
    for (final entry in entries) {
      final stored = server.entries[entry.id];
      if (stored != null && !entry.updatedAt.isAfter(stored.updatedAt)) {
        continue;
      }
      server.entries[entry.id] = server._stored(entry);
    }
    server._derive();
    return {for (final entry in entries) entry.id};
  }

  @override
  Future<bool> pushSettings(RepertoireSyncSettings settings) async {
    if (server.offline) return false;
    final stored = server.settings;
    if (stored == null) {
      server.settings = settings.copyWith(
        starDirty: false,
        filtersDirty: false,
      );
    } else {
      final star = settings.starUpdatedAt.isAfter(stored.starUpdatedAt);
      final filters = settings.filtersUpdatedAt.isAfter(
        stored.filtersUpdatedAt,
      );
      server.settings = RepertoireSyncSettings(
        star: star ? settings.star : stored.star,
        starUpdatedAt: star ? settings.starUpdatedAt : stored.starUpdatedAt,
        filters: filters ? settings.filters : stored.filters,
        filtersUpdatedAt: filters
            ? settings.filtersUpdatedAt
            : stored.filtersUpdatedAt,
      );
    }
    server._derive();
    return true;
  }

  @override
  void Function() listen(void Function() onChange) {
    listens++;
    return () {};
  }
}

const account = 'sync-account';

/// One device of [account]: its own container over the shared prefs.
class Device {
  Device(FakeRepertoireServer server, this.clock, {List<Object>? alertWrites})
    : container = ProviderContainer(
        overrides: [
          repertoireSyncAccountProvider.overrideWithValue(account),
          repertoireSyncRemoteProvider.overrideWith(
            (ref, _) => FakeRemote(server),
          ),
          repertoireSyncClockProvider.overrideWithValue(() => clock.now()),
          repertoireAlertWriterProvider.overrideWithValue((_, match, _) async {
            alertWrites?.add(match ?? 'off');
          }),
        ],
      );

  final ProviderContainer container;
  final TestClock clock;

  MyRepertoireNotifier get openings =>
      container.read(myRepertoireProvider(account).notifier);
  RepertoirePositionsNotifier get positions =>
      container.read(repertoirePositionsProvider(account).notifier);
  RepertoireState get state => container.read(myRepertoireProvider(account));
  List<String> get openingCodes => [
    for (final item in state.openings) item.selection.filter.code!,
  ];
  List<String> get positionTitles => [
    for (final item in container.read(repertoirePositionsProvider(account)))
      item.title,
  ];
  Future<void> sync() => container.read(repertoireSyncProvider(account)).sync();
  void dispose() => container.dispose();
}

class TestClock {
  var _minute = 0;
  DateTime now() => at(++_minute);
}

SharedPreferences get prefs => SharedPreferencesService.instance.prefsOrNull!;

/// What one device keeps: its Repertoire keys.
Map<String, String> deviceSnapshot() => {
  for (final key in prefs.getKeys())
    if (key.startsWith('my_repertoire')) key: prefs.getString(key)!,
};

Future<void> switchDevice(Map<String, String> to) async {
  for (final key in prefs.getKeys().toList()) {
    if (key.startsWith('my_repertoire')) await prefs.remove(key);
  }
  for (final entry in to.entries) {
    await prefs.setString(entry.key, entry.value);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await SharedPreferencesService.instance.initialize();
  });

  setUp(() => switchDevice(const {}));

  group('merge', () {
    test('a clean local row takes the server row, whatever its clock', () {
      final ledger = RepertoireSyncLedger(
        adopted: true,
        entries: {'opening:B90': row('B90', minute: 30)},
      );
      final merged = mergeRepertoireRemote(ledger, [
        row('B90', minute: 10, deleted: true),
      ], null);
      expect(merged.entries['opening:B90']!.live, isFalse);
    });

    test('a dirty local row wins only when strictly newer', () {
      final ledger = RepertoireSyncLedger(
        adopted: true,
        entries: {
          'opening:A00': row('A00', minute: 20, dirty: true),
          'opening:B00': row('B00', minute: 10, dirty: true),
          'opening:C00': row('C00', minute: 15, dirty: true),
        },
      );
      final merged = mergeRepertoireRemote(ledger, [
        row('A00', minute: 10, deleted: true),
        row('B00', minute: 20, deleted: true),
        row('C00', minute: 15, deleted: true),
      ], null);
      expect(merged.entries['opening:A00']!.live, isTrue);
      expect(merged.entries['opening:A00']!.dirty, isTrue);
      expect(merged.entries['opening:B00']!.live, isFalse);
      expect(merged.entries['opening:B00']!.dirty, isFalse);
      // A tie is the server's.
      expect(merged.entries['opening:C00']!.live, isFalse);
    });

    test('a row the server lacks stays only while it is unsent', () {
      final ledger = RepertoireSyncLedger(
        adopted: true,
        entries: {
          'opening:A00': row('A00', minute: 1, dirty: true),
          'opening:B00': row('B00', minute: 1),
        },
      );
      final merged = mergeRepertoireRemote(ledger, const [], null);
      expect(merged.entries.keys, ['opening:A00']);
    });

    test('star and filters are separate last-write-wins groups', () {
      final local = RepertoireSyncSettings(
        star: 'notify',
        starUpdatedAt: at(20),
        filters: filters(pace: 'blitz'),
        filtersUpdatedAt: at(5),
        starDirty: true,
        filtersDirty: true,
      );
      final merged = mergeRepertoireRemote(
        RepertoireSyncLedger(adopted: true, settings: local),
        const [],
        RepertoireSyncSettings(
          star: 'off',
          starUpdatedAt: at(10),
          filters: filters(pace: 'rapid'),
          filtersUpdatedAt: at(10),
        ),
      );
      expect(merged.settings!.star, 'notify');
      expect(merged.settings!.starDirty, isTrue);
      expect(merged.settings!.filters.pace, 'rapid');
      expect(merged.settings!.filtersDirty, isFalse);
    });

    test('a push clears dirty only for what did not change since', () {
      final sent = row('A00', minute: 1, dirty: true);
      final ledger = RepertoireSyncLedger(
        adopted: true,
        entries: {'opening:A00': row('A00', minute: 2, dirty: true)},
      );
      expect(
        markRepertoirePushed(
          ledger,
          entries: [sent],
        ).entries['opening:A00']!.dirty,
        isTrue,
      );
    });
  });

  group('tombstones and ordering', () {
    test('removal tombstones, re-adding revives with a newer clock', () {
      var ledger = RepertoireSyncLedger(adopted: true);
      ledger = recordRepertoireList(
        ledger,
        RepertoireEntryKind.opening,
        const [],
        [draft('A00'), draft('B00')],
        now: at(1),
      );
      ledger = recordRepertoireList(
        ledger,
        RepertoireEntryKind.opening,
        const ['A00', 'B00'],
        [draft('B00')],
        now: at(2),
      );
      final tomb = ledger.entries['opening:A00']!;
      expect(tomb.live, isFalse);
      expect(tomb.updatedAt, at(2));
      expect(tomb.data['eco'], 'A00');
      ledger = recordRepertoireList(
        ledger,
        RepertoireEntryKind.opening,
        const ['B00'],
        [draft('B00'), draft('A00')],
        now: at(3),
      );
      expect(ledger.entries['opening:A00']!.live, isTrue);
      expect(ledger.entries['opening:A00']!.updatedAt, at(3));
      expect(
        ledger.live(RepertoireEntryKind.opening).map((entry) => entry.key),
        ['B00', 'A00'],
      );
    });

    test('an opening replaced in place keeps its slot', () {
      var ledger = recordRepertoireList(
        RepertoireSyncLedger(adopted: true),
        RepertoireEntryKind.opening,
        const [],
        [draft('A00'), draft('B00'), draft('C00')],
        now: at(1),
      );
      ledger = recordRepertoireList(
        ledger,
        RepertoireEntryKind.opening,
        const ['A00', 'B00', 'C00'],
        [draft('A00'), draft('X00'), draft('C00')],
        now: at(2),
      );
      expect(
        ledger.live(RepertoireEntryKind.opening).map((entry) => entry.key),
        ['A00', 'X00', 'C00'],
      );
      expect(ledger.entries['opening:B00']!.live, isFalse);
    });

    test('an edit never revives a row another device removed', () {
      final ledger = recordRepertoireList(
        RepertoireSyncLedger(
          adopted: true,
          entries: {'opening:A00': row('A00', minute: 5, deleted: true)},
        ),
        RepertoireEntryKind.opening,
        const ['A00'],
        [draft('A00'), draft('B00')],
        now: at(6),
      );
      expect(ledger.entries['opening:A00']!.live, isFalse);
      expect(ledger.entries['opening:B00']!.live, isTrue);
    });

    test('the ledger survives being saved and read again', () {
      final ledger = RepertoireSyncLedger(
        adopted: true,
        entries: {
          'opening:A00': row('A00', minute: 1, order: 2.5, dirty: true),
        },
        settings: RepertoireSyncSettings(
          star: 'quiet',
          starUpdatedAt: at(1),
          filters: RepertoireSyncFilters(
            sorts: const [
              {'field': 'date', 'direction': 'desc'},
            ],
          ),
          filtersUpdatedAt: at(1),
          filtersDirty: true,
        ),
      );
      final read = RepertoireSyncLedger.decode(ledger.encode());
      expect(read.adopted, isTrue);
      expect(read.entries['opening:A00']!.sortOrder, 2.5);
      expect(read.entries['opening:A00']!.dirty, isTrue);
      expect(read.settings!.star, 'quiet');
      expect(read.settings!.filtersDirty, isTrue);
      expect(read.settings!.filters, ledger.settings!.filters);
      expect(RepertoireSyncLedger.decode('{nope').adopted, isFalse);
    });
  });

  group('first sync of an account (adoption)', () {
    test('keeps every entry of both sides and never tombstones', () {
      final ledger = adoptRepertoire(
        remoteEntries: [
          row('A00', minute: 1, order: 1),
          row('B00', minute: 1, order: 2),
          row('C00', minute: 1, order: 3, deleted: true),
        ],
        remoteSettings: null,
        localOpenings: [draft('B00'), draft('C00'), draft('D00')],
        localPositions: const [],
        localSettings: (star: 'off', filters: filters()),
        now: at(9),
      );
      expect(
        ledger.live(RepertoireEntryKind.opening).map((entry) => entry.key),
        ['A00', 'B00', 'C00', 'D00'],
      );
      expect(ledger.entries['opening:B00']!.dirty, isFalse);
      expect(ledger.entries['opening:C00']!.dirty, isTrue);
      expect(ledger.entries['opening:C00']!.updatedAt, at(9));
      expect(ledger.adopted, isTrue);
      expect(ledger.settings!.dirty, isTrue);
    });

    test('the stronger star stays; the server keeps its filters', () {
      final remote = RepertoireSyncSettings(
        star: 'quiet',
        starUpdatedAt: at(1),
        filters: filters(pace: 'rapid'),
        filtersUpdatedAt: at(1),
      );
      RepertoireSyncSettings adopt(String star) => adoptRepertoire(
        remoteEntries: const [],
        remoteSettings: remote,
        localOpenings: const [],
        localPositions: const [],
        localSettings: (star: star, filters: filters(pace: 'blitz')),
        now: at(9),
      ).settings!;
      expect(adopt('notify').star, 'notify');
      expect(adopt('notify').starDirty, isTrue);
      expect(adopt('off').star, 'quiet');
      expect(adopt('off').starDirty, isFalse);
      expect(adopt('notify').filters.pace, 'rapid');
    });
  });

  test('the derived subscription is the union the phone used to send', () {
    final openings = [
      RepertoireOpening(opening('B90')),
      RepertoireOpening(
        OpeningSearchSelection(
          filter: GameEcoFilter.forCode('C20'),
          hierarchyLabel: "King's Pawn Game",
          movePath: const ['e4', 'e5'],
          isAggregate: false,
        ),
      ),
      RepertoireOpening(
        OpeningSearchSelection(
          filter: GameEcoFilter.forCode('B90'),
          hierarchyLabel: 'Najdorf',
          movePath: const [
            'e4',
            'c5',
            'Nf3',
            'd6',
            'd4',
            'cxd4',
            'Nxd4',
            'Nf6',
            'Nc3',
            'a6', //
          ],
          isAggregate: false,
        ),
      ),
    ];
    final positions = [position(afterD4, '1.d4')];
    final drafts = [
      ...openings.map(repertoireOpeningDraft),
      ...positions.map(repertoirePositionDraft),
    ];
    // The server's union (repertoire_sync_alerts).
    final codes = {for (final d in drafts) ...d.matchEcoCodes}.toList()..sort();
    final keys = {for (final d in drafts) ...d.matchPositionKeys}.toList()
      ..sort();
    final unindexed = {
      for (final d in drafts) ...d.matchUnindexedEcoCodes,
    }.where((code) => !codes.contains(code)).toList()..sort();
    final sent = repertoireAlertParameters(
      repertoireMatchOf(openings: openings, positions: positions),
      null,
    );
    expect(codes, sent['p_eco_codes']);
    expect(keys, sent['p_position_keys']);
    expect(unindexed, sent['p_unindexed_eco_codes']);
    expect(keys, hasLength(3));
    // The Najdorf line's B90 is covered by the B90 code; C20's is not.
    expect(unindexed, ['C20']);
  });

  group('two devices of one account', () {
    test('first sign-in merges local, guest and server entries', () async {
      final server = FakeRepertoireServer();
      server.entries['opening:["A40"]'] = RepertoireSyncEntry.fromDraft(
        repertoireOpeningDraft(RepertoireOpening(opening('A40'))),
        sortOrder: 1,
        now: at(0),
      ).copyWith(dirty: false);
      // Saved on this device before sync existed, and signed out.
      await prefs.setString(
        repertoireOpeningsKey(account),
        RepertoireState(
          openings: [RepertoireOpening(opening('B90'))],
          star: RepertoireStarChoice.notify,
        ).encode(),
      );
      await prefs.setString(
        repertoireOpeningsKey(null),
        RepertoireState(openings: [RepertoireOpening(opening('C42'))]).encode(),
      );
      await prefs.setString(
        repertoirePositionsKey(null),
        '[{"fen":"$afterE4","title":"1.e4","moves":["e4"]}]',
      );
      await rememberRepertoireGuestScope(null);

      final writes = <Object>[];
      final phone = Device(server, TestClock(), alertWrites: writes);
      addTearDown(phone.dispose);
      await phone.sync();

      expect(phone.openingCodes, ['A40', 'B90', 'C42']);
      expect(phone.positionTitles, ['1.e4']);
      expect(phone.state.star, RepertoireStarChoice.notify);
      expect(server.entries.values.where((e) => e.live), hasLength(4));
      expect(server.settings!.star, 'notify');
      expect(server.alerts!['enabled'], isTrue);
      expect(server.alerts!['eco_codes'], ['A40', 'B90', 'C42']);
      expect(server.alerts!['position_keys'], [repertoirePositionKey(afterE4)]);
      // The guest entries now belong to the account.
      expect(prefs.getString(repertoireOpeningsKey(null)), isNull);
      expect(prefs.getString(repertoireGuestScopesKey), isNull);
      expect(writes, isEmpty);
    });

    test('a guest\'s entries go to the account the guest became, and to no '
        'one else', () async {
      final server = FakeRepertoireServer();
      final phone = Device(server, TestClock());
      addTearDown(phone.dispose);
      // Synced here before, so there is no first sync left to adopt them.
      await phone.sync();
      Future<void> guest(String id, String eco, String became) async {
        await prefs.setString(
          repertoireOpeningsKey(id),
          RepertoireState(openings: [RepertoireOpening(opening(eco))]).encode(),
        );
        await rememberRepertoireGuestScope(id);
        await const GuestOwners().note(
          id,
          GuestSignIn(provider: 'google', subject: id, account: became),
        );
      }

      await guest('guest-a', 'B90', account);
      await guest('guest-b', 'C42', 'someone-else');
      await phone.sync();

      expect(phone.openingCodes, ['B90']);
      expect(prefs.getString(repertoireOpeningsKey('guest-a')), isNull);
      expect(prefs.getString(repertoireOpeningsKey('guest-b')), isNotNull);
      expect(prefs.getString(repertoireGuestScopesKey), '["guest-b"]');
    });

    test('edits, removals and the star travel between devices', () async {
      final server = FakeRepertoireServer();
      final clock = TestClock();
      final writes = <Object>[];

      var phone = Device(server, clock, alertWrites: writes);
      await phone.sync();
      expect(
        await phone.openings.save(opening('B90'), premium: true),
        RepertoireSave.saved,
      );
      expect(
        await phone.positions.save(position(afterE4, '1.e4'), premium: true),
        PositionSave.saved,
      );
      expect(await phone.openings.setStar(RepertoireStarChoice.notify), isTrue);
      await phone.sync();
      final phonePrefs = deviceSnapshot();
      phone.dispose();
      expect(server.alerts!['enabled'], isTrue);

      // A second device signs in for the first time.
      await switchDevice(const {});
      final desktop = Device(server, clock, alertWrites: writes);
      await desktop.sync();
      expect(desktop.openingCodes, ['B90']);
      expect(desktop.positionTitles, ['1.e4']);
      expect(desktop.state.star, RepertoireStarChoice.notify);
      expect(
        await desktop.openings.remove(desktop.state.openings.single.id),
        isTrue,
      );
      await desktop.openings.save(opening('C42'), premium: true);
      await desktop.sync();
      desktop.dispose();
      expect(server.alerts!['eco_codes'], ['C42']);

      // Back on the phone, which kept its own copy.
      await switchDevice(phonePrefs);
      phone = Device(server, clock, alertWrites: writes);
      addTearDown(phone.dispose);
      expect(phone.openingCodes, ['B90']);
      await phone.sync();
      expect(phone.openingCodes, ['C42']);
      expect(phone.positionTitles, ['1.e4']);

      // Removing the last entries takes the star off everywhere.
      await phone.openings.remove(phone.state.openings.single.id);
      await phone.positions.remove(repertoirePositionKey(afterE4));
      await phone.sync();
      expect(phone.state.star, RepertoireStarChoice.off);
      expect(server.settings!.star, 'off');
      expect(server.alerts!['enabled'], isFalse);
      // No device wrote the subscription itself.
      expect(writes, isEmpty);
    });

    test('offline edits wait, then merge by the later clock', () async {
      final server = FakeRepertoireServer();
      final clock = TestClock();
      var phone = Device(server, clock);
      await phone.sync();
      await phone.openings.save(opening('B90'), premium: true);
      await phone.sync();
      final phonePrefs = deviceSnapshot();
      phone.dispose();

      // The phone goes offline and removes B90...
      await switchDevice(phonePrefs);
      server.offline = true;
      phone = Device(server, clock);
      await phone.openings.remove(phone.state.openings.single.id);
      await phone.sync();
      final offlinePrefs = deviceSnapshot();
      phone.dispose();

      // ...after which the desktop adds A40 while online.
      server.offline = false;
      await switchDevice(const {});
      final desktop = Device(server, clock);
      await desktop.sync();
      await desktop.openings.save(opening('A40'), premium: true);
      await desktop.sync();
      desktop.dispose();

      await switchDevice(offlinePrefs);
      phone = Device(server, clock);
      addTearDown(phone.dispose);
      expect(phone.openingCodes, isEmpty);
      await phone.sync();
      expect(phone.openingCodes, ['A40']);
      expect(
        server.entries.values.where((e) => e.live).map((e) => e.data['eco']),
        ['A40'],
      );
    });
  });

  test(
    'signed out or as a guest, nothing syncs and the scope is noted',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final store = container.read(myRepertoireProvider(null).notifier);
      expect(
        await store.save(opening('B90'), premium: true),
        RepertoireSave.saved,
      );
      await Future<void>.delayed(Duration.zero);
      expect(prefs.getString(repertoireGuestScopesKey), '[""]');
      expect(prefs.getString(repertoireSyncKey('')), isNull);
    },
  );
}
