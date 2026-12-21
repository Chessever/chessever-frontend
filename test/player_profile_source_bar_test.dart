import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/player_profile/player_online_profile_stats.dart';
import 'package:chessever2/screens/player_profile/player_profile_screen.dart';
import 'package:chessever2/screens/player_profile/widgets/player_profile_sources.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/adaptive_window.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/scroll_chrome.dart' show CollapsingChrome;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _short = PrepAccount(source: PrepSource.chesscom, username: 'kai');
const _long = PrepAccount(
  source: PrepSource.chesscom,
  username: 'RoiPalmaTheVeryLongHandle',
);

const _lichess = PrepAccount(source: PrepSource.lichess, username: 'roi_l');

/// My Games with three accounts, so All stays after one goes.
const _mineThree = PrepProfile(
  id: 'mine',
  kind: PrepKind.mine,
  name: 'Me',
  createdAtMs: 1,
  accounts: [_short, _long, _lichess],
);

const _mine = PrepProfile(
  id: 'mine',
  kind: PrepKind.mine,
  name: 'Me',
  createdAtMs: 1,
  accounts: [_short, _long],
);

List<PlayerPrepPool> _pools(PrepProfile profile) => [
  PlayerPrepPool(id: profileCombinedSource, profile: profile),
  for (final a in profile.accounts)
    PlayerPrepPool(id: a.key, account: a, profile: profile),
];

const _kaiLabel = 'Chess.com · kai';
final _longLabel = 'Chess.com · ${_long.username}';

/// The bar over a long list, as the Games tab has it.
class _Harness extends StatefulWidget {
  const _Harness({this.onRemoveSource, this.onSelected});

  final ValueChanged<PlayerPrepPool>? onRemoveSource;
  final ValueChanged<PlayerPrepPool?>? onSelected;

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  late PlayerPrepPool? selected = _pools(_mine).first;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: PlayerProfileSourcePicker(
            pools: _pools(_mine),
            selected: selected,
            includeDatabase: false,
            onSelect: (pool) {
              setState(() => selected = pool);
              widget.onSelected?.call(pool);
            },
            onAdd: () {},
            addLabel: 'Manage sources',
            onRemoveSource: widget.onRemoveSource,
          ),
        ),
        Expanded(
          child: ListView.builder(
            key: const ValueKey('games'),
            itemCount: 80,
            itemBuilder: (context, i) => SizedBox(
              key: ValueKey('row-$i'),
              height: 60,
              child: Text('Game $i'),
            ),
          ),
        ),
      ],
    ),
  );
}

Future<void> _pumpHarness(
  WidgetTester tester, {
  ValueChanged<PlayerPrepPool>? onRemoveSource,
  ValueChanged<PlayerPrepPool?>? onSelected,
}) async {
  await tester.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  ResponsiveHelper.initFromSize(const Size(390, 844));
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.darkTheme,
      home: _Harness(onRemoveSource: onRemoveSource, onSelected: onSelected),
    ),
  );
  await tester.pump();
}

/// One account per site except Chess.com's two, beside the database.
Widget _mixedTabs({int current = 2}) => MaterialApp(
  theme: AppTheme.darkTheme,
  home: Scaffold(
    body: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: PrepSourceTabs(
        tabs: const [
          (source: null, label: 'All sources'),
          (source: PrepSource.chessever, label: 'ChessEver database'),
          (source: PrepSource.chesscom, label: _kaiLabel),
          (source: PrepSource.chesscom, label: 'Chess.com · roi'),
          (source: PrepSource.lichess, label: 'Lichess · roi_l'),
        ],
        names: const [null, null, 'kai', 'roi', 'roi_l'],
        current: current,
        onSelect: (_) {},
        onAdd: () {},
      ),
    ),
  ),
);

void main() {
  testWidgets('the strip is one line: no caption under it, no name in it, '
      'and its height is the strip\'s alone', (tester) async {
    await _pumpHarness(tester);
    expect(find.byKey(const ValueKey('source-caption')), findsNothing);
    expect(find.text('All sources'), findsNothing);
    expect(find.text('kai'), findsNothing);
    expect(find.text(_long.username), findsNothing);
    expect(
      tester.getSize(find.byType(PrepSourceTabs)).height,
      PrepSourceTabs.compactHeight(tester.element(find.byType(PrepSourceTabs))),
    );
    // Scrolling the list never changes it.
    await tester.drag(
      find.byKey(const ValueKey('games')),
      const Offset(0, -400),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byType(PrepSourceTabs)).height,
      PrepSourceTabs.compactHeight(tester.element(find.byType(PrepSourceTabs))),
    );
  });

  testWidgets('a badge only on the marks two segments share, and it never '
      'changes a segment\'s size', (tester) async {
    ResponsiveHelper.initFromSize(const Size(390, 844));
    await tester.pumpWidget(_mixedTabs());
    // Chess.com's two accounts by their initials; the lone Lichess account,
    // the database and All wear none.
    expect(find.byKey(const ValueKey('source-badge-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('source-badge-3')), findsOneWidget);
    for (final i in [0, 1, 4]) {
      expect(find.byKey(ValueKey('source-badge-$i')), findsNothing);
    }
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('source-badge-2')),
        matching: find.text('K'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('source-badge-3')),
        matching: find.text('R'),
      ),
      findsOneWidget,
    );
    final strip = tester.getRect(find.byKey(const ValueKey('source-strip')));
    final marks = [
      for (final label in [
        'ChessEver database',
        _kaiLabel,
        'Chess.com · roi',
        'Lichess · roi_l',
      ])
        tester.getRect(find.bySemanticsLabel(label)),
    ];
    for (final mark in marks) {
      expect(mark.width, moreOrLessEquals(marks.first.width, epsilon: .01));
      expect(mark.height, moreOrLessEquals(strip.height, epsilon: .5));
    }
    // A small coin, inside the strip.
    final badge = tester.getRect(find.byKey(const ValueKey('source-badge-2')));
    expect(badge.width, lessThan(marks[1].height / 2));
    expect(badge.top, greaterThanOrEqualTo(strip.top));
  });

  testWidgets('a tap selects the source and flashes its name, then the name '
      'goes; nothing in the layout moves', (tester) async {
    PlayerPrepPool? picked;
    await _pumpHarness(tester, onSelected: (pool) => picked = pool);
    final before = tester.getRect(find.byType(PrepSourceTabs));
    await tester.tap(find.byTooltip(_kaiLabel));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(picked?.account?.key, _short.key);
    expect(find.text(_kaiLabel), findsOneWidget);
    expect(tester.getRect(find.byType(PrepSourceTabs)), before);
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pumpAndSettle();
    expect(find.text(_kaiLabel), findsNothing);
    // The chosen one says its name again when tapped.
    await tester.tap(find.byTooltip(_kaiLabel));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text(_kaiLabel), findsOneWidget);
    // Another tab takes over: the first name goes, the second shows.
    await tester.tap(find.byTooltip(_longLabel));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(picked?.account?.key, _long.key);
    expect(find.text(_kaiLabel), findsNothing);
    expect(find.text(_longLabel), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pumpAndSettle();
    expect(find.text(_longLabel), findsNothing);
  });

  testWidgets('a hold shows the name, All and Add say theirs', (tester) async {
    await _pumpHarness(tester);
    final hold = await tester.startGesture(
      tester.getCenter(find.byTooltip(_longLabel)),
    );
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text(_longLabel), findsOneWidget);
    await hold.up();
    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pumpAndSettle();
    expect(find.text(_longLabel), findsNothing);
    await tester.longPress(find.byTooltip('Manage sources'));
    await tester.pump();
    expect(find.text('Manage sources'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 2));
    await tester.longPress(find.byTooltip('All sources'));
    await tester.pump();
    expect(find.text('All sources'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 2));
  });

  testWidgets('every segment says its platform and account to a screen '
      'reader, and which one is chosen', (tester) async {
    final handle = tester.ensureSemantics();
    await _pumpHarness(tester);
    expect(
      tester.getSemantics(find.bySemanticsLabel('All sources')),
      matchesSemantics(
        label: 'All sources',
        isButton: true,
        hasSelectedState: true,
        isSelected: true,
        hasTapAction: true,
      ),
    );
    for (final label in [_kaiLabel, _longLabel]) {
      // The badge adds nothing to the label.
      expect(
        tester.getSemantics(find.bySemanticsLabel(label)),
        matchesSemantics(
          label: label,
          isButton: true,
          hasSelectedState: true,
          hasTapAction: true,
        ),
      );
    }
    expect(
      tester.getSemantics(find.bySemanticsLabel('Manage sources')),
      matchesSemantics(
        label: 'Manage sources',
        isButton: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('a player profile bar removes nothing on a hold', (tester) async {
    await _pumpHarness(tester);
    await tester.longPress(find.byTooltip(_kaiLabel));
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(find.textContaining('Detach'), findsNothing);
    expect(
      tester.widget<PrepSourceTabs>(find.byType(PrepSourceTabs)).onRemove,
      isNull,
    );
  });

  testWidgets('My Games: a hold on an account asks to remove it, never on '
      'All or Add', (tester) async {
    final removed = <String>[];
    await _pumpHarness(tester, onRemoveSource: (pool) => removed.add(pool.id));
    await tester.longPress(find.byTooltip('All sources'));
    await tester.longPress(find.byTooltip('Manage sources'));
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(removed, isEmpty);
    await tester.longPress(find.byTooltip(_kaiLabel));
    await tester.pumpAndSettle();
    expect(removed, [_short.key]);
  });

  group('My Games screen', () {
    late StateProvider<PrepProfile> profile;

    Future<_FakeProfiles> pumpScreen(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      ResponsiveHelper.initFromSize(const Size(390, 844));
      profile = StateProvider<PrepProfile>((ref) => _mineThree);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            prepProfileProvider.overrideWith((ref, id) => ref.watch(profile)),
            prepProfilesProvider.overrideWith(
              (ref) => _FakeProfiles(ref, (account) {
                final notifier = ref.read(profile.notifier);
                notifier.state = notifier.state.copyWith(
                  accounts: [
                    for (final a in notifier.state.accounts)
                      if (a.key != account.key) a,
                  ],
                );
              }),
            ),
            premiumAccessProvider.overrideWithValue(true),
            playerChessComStatsProvider.overrideWith(
              (ref, username) async => const {},
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            builder: (context, child) => AdaptiveWindowScope(child: child!),
            home: const PlayerProfileScreen(
              playerName: 'Me',
              onlinePrepProfileId: 'mine',
              initialTab: PlayerProfileTab.games,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));
      return ProviderScope.containerOf(
            tester.element(find.byType(PlayerProfileScreen)),
          ).read(prepProfilesProvider.notifier)
          as _FakeProfiles;
    }

    // The pinned Games bar comes before the pages' own copies.
    PrepSourceTabs gamesBar(WidgetTester tester) =>
        tester.widget(find.byType(PrepSourceTabs).first);

    testWidgets('cancel keeps the account', (tester) async {
      final fake = await pumpScreen(tester);
      // The Games bar is pinned: it never folds away with the header.
      expect(
        find.ancestor(
          of: find.byType(PrepSourceTabs).first,
          matching: find.byType(CollapsingChrome),
        ),
        findsNothing,
      );
      await tester.longPress(find.byTooltip(_kaiLabel).first);
      await tester.pumpAndSettle();
      expect(find.text('Detach Chess.com (kai)?'), findsOneWidget);
      expect(
        find.textContaining('and its downloaded games will be removed'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(fake.removed, isEmpty);
      expect(find.byTooltip(_kaiLabel), findsWidgets);
    });

    testWidgets('confirm removes it through Manage sources\' path, and the '
        'selected account falls back to All', (tester) async {
      final fake = await pumpScreen(tester);
      await tester.tap(find.byTooltip(_kaiLabel).first);
      await tester.pumpAndSettle();
      var bar = gamesBar(tester);
      expect(bar.tabs[bar.current].label, contains('kai'));
      await tester.longPress(find.byTooltip(_kaiLabel).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Detach'));
      await tester.pumpAndSettle();
      expect(fake.removed, [_short.key]);
      // The bar drops the segment at once, and the list reads All.
      bar = gamesBar(tester);
      expect(find.byTooltip(_kaiLabel), findsNothing);
      expect(bar.names, isNot(contains('kai')));
      expect(bar.names, containsAll([_long.username, _lichess.username]));
      expect(bar.tabs[bar.current].source, isNull);
    });
  });
}

/// Removing goes through [PrepProfilesNotifier.removeAccount], the call
/// Manage sources makes; this one only takes the account off the profile.
class _FakeProfiles extends PrepProfilesNotifier {
  _FakeProfiles(super.ref, this._take);

  final void Function(PrepAccount account) _take;
  final removed = <String>[];

  @override
  Future<void> removeAccount(String profileId, PrepAccount account) async {
    removed.add(account.key);
    _take(account);
  }
}
