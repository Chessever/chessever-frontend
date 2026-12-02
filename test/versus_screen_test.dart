import 'dart:async';

import 'package:chessever2/repository/supabase/chess_player/chess_player_repository.dart';
import 'package:chessever2/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever2/screens/for_you/discovery/versus/versus_pickers.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_screen.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  testWidgets('the first player sheet has choices while rankings load', (
    tester,
  ) async {
    final rankings = Completer<List<ChessPlayer>>();
    var requests = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          versusPickerPlayersProvider.overrideWith((ref) {
            requests++;
            return rankings.future;
          }),
          playerPhotoProvider.overrideWith((ref, fideId) async => null),
        ],
        child: MaterialApp(
          theme: AppTheme.darkTheme,
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              return const VersusScreen();
            },
          ),
        ),
      ),
    );
    expect(requests, 1);

    await tester.tap(find.byKey(const ValueKey('versus_slot_a')));
    await tester.pump();
    final field = find.byKey(const ValueKey('versus_picker_search_players'));
    final carlsen = find.byKey(const ValueKey('versus_pick_player_1503014'));
    expect(field, findsOneWidget);
    expect(carlsen, findsOneWidget);

    rankings.complete(const [
      ChessPlayer(fideid: 1503014, name: 'Carlsen, Magnus', rating: 2800),
      ChessPlayer(fideid: 2020009, name: 'Caruana, Fabiano', rating: 2790),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('2800'), findsOneWidget);

    await tester.tap(carlsen);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('versus_slot_b')));
    await tester.pumpAndSettle();
    expect(requests, 1);
    expect(carlsen, findsNothing);
    expect(
      find.byKey(const ValueKey('versus_pick_player_2020009')),
      findsOneWidget,
    );
  });
}
