import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/player_profile/player_online_profile_stats.dart';
import 'package:chessever2/screens/player_profile/player_profile_screen.dart';
import 'package:chessever2/screens/player_profile/widgets/player_profile_sources.dart';
import 'package:chessever2/screens/player_profile/widgets/source_bar_collapse.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/adaptive_window.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/scroll_chrome.dart' show CollapsingChrome;
import 'package:chessever2/widgets/segmented_switcher.dart';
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

/// The bar pinned over a long list, as the Games tab has it.
class _Harness extends StatefulWidget {
  const _Harness({this.onRemoveSource, this.onSelected});

  final ValueChanged<PlayerPrepPool>? onRemoveSource;
  final ValueChanged<PlayerPrepPool?>? onSelected;

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> with TickerProviderStateMixin {
  late final collapse = SourceBarCollapse(vsync: this);
  late PlayerPrepPool? selected = _pools(_mine).first;

  @override
  void dispose() {
    collapse.dispose();
    super.dispose();
  }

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
            collapse: collapse,
            onRemoveSource: widget.onRemoveSource,
          ),
        ),
        Expanded(
          child: SourceBarScrollRegion(
            controller: collapse,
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

double _barHeight(WidgetTester tester) =>
    tester.getSize(find.byType(SegmentedSwitcher)).height;

double _nameWidth(WidgetTester tester, String name) => tester
    .getSize(
      find
          .ancestor(
            of: find.byKey(ValueKey('source-name-$name')),
            matching: find.byType(SizedBox),
          )
          .first,
    )
    .width;

SourceBarCollapse _collapse(WidgetTester tester) =>
    tester.widget<PrepSourceTabs>(find.byType(PrepSourceTabs)).collapse!;

void main() {
  testWidgets('open at the top: every account shows its whole username, '
      'a long one fades out at its end', (tester) async {
    await _pumpHarness(tester);
    expect(_collapse(tester).value, 1);
    expect(find.text('kai'), findsOneWidget);
    expect(find.text(_long.username), findsOneWidget);
    // The short name fits whole, unfaded; the long one is cut by a fade,
    // never an ellipsis or a second line.
    expect(find.byKey(const ValueKey('source-name-fade-kai')), findsNothing);
    expect(
      find.byKey(ValueKey('source-name-fade-${_long.username}')),
      findsOneWidget,
    );
    final long = tester.widget<Text>(
      find.byKey(ValueKey('source-name-${_long.username}')),
    );
    expect(long.maxLines, 1);
    expect(long.softWrap, isFalse);
    expect(long.overflow, TextOverflow.clip);
    expect(
      _barHeight(tester),
      PrepSourceTabs.openHeight(tester.element(find.byType(PrepSourceTabs))),
    );
  });

  testWidgets('every segment is one width: All, each account and Add', (
    tester,
  ) async {
    await _pumpHarness(tester);
    final switcher = find.byType(SegmentedSwitcher);
    final segments = find.descendant(
      of: switcher,
      matching: find.byType(Expanded),
    );
    // The background row and the label row each hold one per segment.
    final widths = [
      for (final e in segments.evaluate())
        (e.renderObject! as RenderBox).size.width,
    ];
    expect(widths, hasLength(8));
    for (final w in widths) {
      expect(w, moreOrLessEquals(widths.first, epsilon: .01));
    }
    // Mark and name sit centred as one in their segment.
    final segment = tester.getRect(
      find
          .ancestor(
            of: find.byKey(const ValueKey('source-name-kai')),
            matching: find.byType(Expanded),
          )
          .first,
    );
    final group = tester.getRect(
      find
          .ancestor(
            of: find.byKey(const ValueKey('source-name-kai')),
            matching: find.byType(Row),
          )
          .first,
    );
    expect(group.center.dx, moreOrLessEquals(segment.center.dx, epsilon: .5));
    expect(group.center.dy, moreOrLessEquals(segment.center.dy, epsilon: .5));
  });

  testWidgets('scrolled, the bar folds to the compact height and stays: '
      'each account keeps a glimpse of its name and still filters', (
    tester,
  ) async {
    PlayerPrepPool? picked;
    await _pumpHarness(tester, onSelected: (pool) => picked = pool);
    final openShort = _nameWidth(tester, 'kai');
    await tester.drag(
      find.byKey(const ValueKey('games')),
      const Offset(0, -400),
    );
    await tester.pumpAndSettle();
    expect(_collapse(tester).value, 0);
    expect(
      _barHeight(tester),
      PrepSourceTabs.compactHeight(tester.element(find.byType(PrepSourceTabs))),
    );
    // Still on screen, each name a faded glimpse of its first letters.
    expect(find.byType(PrepSourceTabs).hitTestable(), findsOneWidget);
    expect(find.text('kai'), findsOneWidget);
    expect(find.text(_long.username), findsOneWidget);
    expect(_nameWidth(tester, 'kai'), lessThan(openShort));
    expect(_nameWidth(tester, 'kai'), greaterThan(8));
    expect(find.byKey(const ValueKey('source-name-fade-kai')), findsOneWidget);
    expect(
      find.byKey(ValueKey('source-name-fade-${_long.username}')),
      findsOneWidget,
    );
    await tester.tap(find.text(_long.username));
    await tester.pumpAndSettle();
    expect(picked?.account?.key, _long.key);
  });

  testWidgets('the bar follows the finger: the games move with the drag, '
      'never faster, while the bar folds', (tester) async {
    await _pumpHarness(tester);
    final row = find.byKey(const ValueKey('row-3'));
    final gesture = await tester.startGesture(tester.getCenter(row));
    // Past the touch slop, so the drag is under way.
    await gesture.moveBy(const Offset(0, -20));
    await tester.pump();
    final before = tester.getTopLeft(row).dy;
    final openBefore = _collapse(tester).value;
    await gesture.moveBy(const Offset(0, -10));
    await tester.pump();
    expect(_collapse(tester).value, lessThan(openBefore));
    expect(_collapse(tester).value, greaterThan(0));
    expect(
      tester.getTopLeft(row).dy,
      moreOrLessEquals(before - 10, epsilon: .5),
    );
    // Back down: the bar opens again by the same path.
    await gesture.moveBy(const Offset(0, 10));
    await tester.pump();
    expect(_collapse(tester).value, moreOrLessEquals(openBefore, epsilon: .01));
    expect(tester.getTopLeft(row).dy, moreOrLessEquals(before, epsilon: .5));
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a player profile bar ignores a hold: nothing is removable', (
    tester,
  ) async {
    await _pumpHarness(tester);
    await tester.longPress(find.text('kai'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Detach'), findsNothing);
    final switcher = tester.widget<SegmentedSwitcher>(
      find.byType(SegmentedSwitcher),
    );
    expect(switcher.longPressFor, isNull);
  });

  testWidgets('My Games: a hold on an account asks to remove it, never on '
      'All or Add', (tester) async {
    final removed = <String>[];
    await _pumpHarness(tester, onRemoveSource: (pool) => removed.add(pool.id));
    await tester.longPress(find.text('All'));
    await tester.longPress(find.byTooltip('Manage sources'));
    await tester.pumpAndSettle();
    expect(removed, isEmpty);
    await tester.longPress(find.text('kai'));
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

    PrepSourceTabs gamesBar(WidgetTester tester) => tester.widget(
      find.byWidgetPredicate((w) => w is PrepSourceTabs && w.collapse != null),
    );

    testWidgets('cancel keeps the account', (tester) async {
      final fake = await pumpScreen(tester);
      // The Games bar is pinned: it never folds away with the header.
      expect(
        find.ancestor(
          of: find.byWidgetPredicate(
            (w) => w is PrepSourceTabs && w.collapse != null,
          ),
          matching: find.byType(CollapsingChrome),
        ),
        findsNothing,
      );
      await tester.longPress(find.text('kai').first);
      await tester.pumpAndSettle();
      expect(find.text('Detach Chess.com (kai)?'), findsOneWidget);
      expect(
        find.textContaining('and its downloaded games will be removed'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(fake.removed, isEmpty);
      expect(find.text('kai'), findsWidgets);
    });

    testWidgets('confirm removes it through Manage sources\' path, and the '
        'selected account falls back to All', (tester) async {
      final fake = await pumpScreen(tester);
      await tester.tap(find.text('kai').first);
      await tester.pumpAndSettle();
      var bar = gamesBar(tester);
      expect(bar.tabs[bar.current].label, contains('kai'));
      await tester.longPress(find.text('kai').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Detach'));
      await tester.pumpAndSettle();
      expect(fake.removed, [_short.key]);
      // The bar drops the segment at once, and the list reads All.
      bar = gamesBar(tester);
      expect(find.text('kai'), findsNothing);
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
