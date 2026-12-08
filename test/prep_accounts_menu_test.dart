import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/my_prep/services/prep_analysis.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_accounts_menu.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_filters.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/adaptive_window.dart';
import 'package:chessever2/utils/number_format_utils.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _lichess = PrepAccount(
  source: PrepSource.lichess,
  username: 'clubber',
  gameCount: 1200,
  lastSyncAtMs: 1,
);
const _chesscom = PrepAccount(
  source: PrepSource.chesscom,
  username: 'clubber_cc',
  gameCount: 30,
  lastSyncAtMs: 1,
);
const _second = PrepAccount(
  source: PrepSource.lichess,
  username: 'clubber_alt',
);

PrepProfile _mine([
  List<PrepAccount> accounts = const [_lichess, _chesscom, _second],
]) => PrepProfile(
  id: 'mine',
  kind: PrepKind.mine,
  name: 'clubber',
  createdAtMs: 1,
  accounts: accounts,
);

/// The title as My Games' top bar holds it, keeping what the menu picks.
class _Host extends StatefulWidget {
  const _Host({this.onAdd});
  final VoidCallback? onAdd;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  Set<String>? picked;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Align(
      alignment: Alignment.topCenter,
      child: PrepAccountsTitle(
        profileId: 'mine',
        picked: picked,
        onPicked: (p) => setState(() => picked = p),
        onAdd: widget.onAdd ?? () {},
      ),
    ),
  );
}

Future<_HostState> _pump(
  WidgetTester tester, {
  PrepProfile? profile,
  VoidCallback? onAdd,
}) async {
  final shown = profile ?? _mine();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        prepProfileProvider.overrideWith(
          (ref, id) => id == shown.id ? shown : null,
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: AdaptiveWindowScope(child: child!),
        ),
        home: _Host(onAdd: onAdd),
      ),
    ),
  );
  await tester.pump();
  return tester.state<_HostState>(find.byType(_Host));
}

Future<void> _openMenu(WidgetTester tester) async {
  await tester.tap(find.byType(PrepAccountsTitle));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('My Games is named as itself, with the accounts read under it', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('My Games'), findsOneWidget);
    expect(find.text('All 3 accounts'), findsOneWidget);
    // Never after the first account.
    expect(find.text('clubber'), findsNothing);
  });

  testWidgets('every account is ticked; ticks narrow, All brings them back', (
    tester,
  ) async {
    final host = await _pump(tester);
    await _openMenu(tester);
    expect(find.text('All accounts'), findsOneWidget);
    for (final a in [_lichess, _chesscom, _second]) {
      expect(find.byKey(ValueKey('prep_accounts_${a.key}')), findsOneWidget);
    }
    expect(
      find.text('Lichess · ${formatCompactCount(1200)} games'),
      findsOneWidget,
    );
    expect(find.text('Lichess · Not downloaded yet'), findsOneWidget);

    await tester.tap(find.byKey(ValueKey('prep_accounts_${_chesscom.key}')));
    await tester.pump();
    expect(host.picked, {_lichess.key, _second.key});
    expect(find.text('2 of 3 accounts'), findsWidgets);

    await tester.tap(find.byKey(ValueKey('prep_accounts_${_second.key}')));
    await tester.pump();
    expect(host.picked, {_lichess.key});
    expect(find.text('clubber · Lichess'), findsOneWidget);

    // The last ticked account stays: something is always read.
    await tester.tap(find.byKey(ValueKey('prep_accounts_${_lichess.key}')));
    await tester.pump();
    expect(host.picked, {_lichess.key});

    // Ticking every account again is all of them.
    await tester.tap(find.byKey(ValueKey('prep_accounts_${_chesscom.key}')));
    await tester.tap(find.byKey(ValueKey('prep_accounts_${_second.key}')));
    await tester.pump();
    expect(host.picked, isNull);

    await tester.tap(find.byKey(ValueKey('prep_accounts_${_second.key}')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('prep_accounts_all')));
    await tester.pump();
    expect(host.picked, isNull);
    expect(find.text('All 3 accounts'), findsOneWidget);
  });

  testWidgets('the rows say ticked to a screen reader', (tester) async {
    final semantics = tester.ensureSemantics();
    final host = await _pump(tester);
    await _openMenu(tester);
    await tester.tap(find.byKey(ValueKey('prep_accounts_${_chesscom.key}')));
    await tester.pump();
    expect(host.picked, isNotNull);
    expect(
      tester.getSemantics(
        find.byKey(ValueKey('prep_accounts_${_chesscom.key}')),
      ),
      isSemantics(
        label: 'clubber_cc on Chess.com',
        hasCheckedState: true,
        isChecked: false,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    semantics.dispose();
  });

  testWidgets('Add account closes the menu and adds', (tester) async {
    var added = 0;
    await _pump(tester, onAdd: () => added++);
    await _openMenu(tester);
    await tester.tap(find.byKey(const ValueKey('prep_accounts_add')));
    await tester.pumpAndSettle();
    expect(added, 1);
    expect(find.text('All accounts'), findsNothing);
  });

  testWidgets('one account is named, and can only be added to', (tester) async {
    await _pump(tester, profile: _mine(const [_lichess]));
    expect(find.text('clubber · Lichess'), findsOneWidget);
    await _openMenu(tester);
    expect(find.text('All accounts'), findsNothing);
    expect(find.byKey(const ValueKey('prep_accounts_add')), findsOneWidget);
  });

  test('a pick of every account, or of none it holds, is every account', () {
    final profile = _mine();
    expect(
      prepNormalizePicked(profile, {_lichess.key, _chesscom.key, _second.key}),
      isNull,
    );
    expect(prepNormalizePicked(profile, {'gone'}), isNull);
    expect(prepNormalizePicked(profile, {_lichess.key, 'gone'}), {
      _lichess.key,
    });
  });

  test('several accounts narrow games to their files', () {
    PrepGame game(int i, String path) => PrepGame(
      index: i,
      rowId: i + 1,
      source: PrepSource.lichess,
      white: 'a',
      black: 'b',
      result: '1-0',
      plies: 2,
      sourcePath: path,
    );
    final games = [
      game(0, '/p/a.pgn'),
      game(1, '/p/b.pgn'),
      game(2, '/p/c.pgn'),
    ];
    const filter = PrepFilter(accountFiles: {'a.pgn', 'c.pgn'});
    expect(filter.isActive, isTrue);
    expect(filter.narrows, isFalse);
    expect(filter.apply(games).map((g) => g.index), [0, 2]);
    expect(filter.copyWith(accountFiles: null).apply(games), hasLength(3));
  });
}
