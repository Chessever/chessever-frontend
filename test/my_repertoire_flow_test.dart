import 'dart:io';

import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/screens/my_space/widgets/repertoire_opening_tree.dart';
import 'package:chessever2/widgets/game_filter/eco_filter_dropdown.dart'
    show ecoFilterBrowseTree;
import 'package:chessever2/widgets/search/opening_search_suggestion.dart';
import 'package:chessground/chessground.dart' show ChessgroundImages;
import 'package:dartchess/dartchess.dart' show Chess, Position;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _captureDir = String.fromEnvironment('MY_REPERTOIRE_CAPTURE_DIR');

OpeningLineMatches _matches(List<String> moves) {
  Position position = Chess.initial;
  for (final san in moves) {
    position = position.play(position.parseSan(san)!);
  }
  return OpeningLineMatches.atPosition(position);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('both move orders recognize the B25 Botvinnik line', () {
    const line = 'e4 c5 Nc3 Nc6 g3 g6 Bg2 Bg7 d3 d6 Nge2 e5';
    const transposed = 'e4 c5 g3 Nc6 Nc3 g6 Bg2 Bg7 d3 d6 Nge2 e5';
    final matchLists = [
      for (final moves in [line, transposed]) _matches(moves.split(' ')),
    ];
    List<String> ids(OpeningLineMatches matches) => [
      for (var i = 0; i < matches.length; i++) matches[i].id,
    ];
    for (final matches in matchLists) {
      final names = [
        for (var i = 0; i < matches.length; i++)
          if (matches[i].filter.code == 'B25') matches[i].hierarchyLabel,
      ];
      expect(names, contains(contains('Botvinnik')));
    }
    expect(ids(matchLists.last), ids(matchLists.first));
  });

  test('played moves narrow catalog branches in parent-first order', () {
    final before = _matches(['e4']);
    final sicilian = _matches(['e4', 'c5']);
    final alapin = _matches(['e4', 'c5', 'c3']);
    expect(before.length, greaterThan(sicilian.length));
    expect(sicilian.length, greaterThan(alapin.length));
    expect(sicilian[0].filter.code, 'B20-B99');
    expect(alapin[0].hierarchyLabel.toLowerCase(), contains('alapin'));
    expect(_matches(['a3']).length, 1);
    expect(_matches(const []).length, 0);
  });
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await SharedPreferencesService.instance.initialize();
    if (_captureDir.isNotEmpty) {
      final fonts = FontLoader('InterDisplay');
      for (final file in ['Inter-Regular', 'Inter-Medium', 'Inter-Bold']) {
        fonts.addFont(
          File(
            'assets/fonts/$file.otf',
          ).readAsBytes().then(ByteData.sublistView),
        );
      }
      await fonts.load();
      await (FontLoader(
        'MaterialIcons',
      )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      await ChessgroundImages.instance.loadAll(
        const BoardSettingsNew().pieceAssets,
        devicePixelRatio: 2,
      );
    }
  });

  // The Games | Saved switch is the app's standard page switch: the height
  // Events, a player's profile, Favorites and Library use, never taller. The
  // short landscape window is a foldable opened sideways, where the old 44dp
  // floor made it a third taller than every other page's tabs.

  test('the catalog tree opens folded; a search opens down to its answers', () {
    final tree = ecoFilterBrowseTree();
    final rows = openingTreeRows(tree: tree, query: '');
    expect(rows.whereType<OpeningTreeVolume>().map((volume) => volume.letter), [
      'A',
      'B',
      'C',
      'D',
      'E',
    ]);
    final entries = rows.whereType<OpeningTreeEntry>().toList();
    // Every family shows, folded: nothing below the top of any volume.
    expect(entries.every((row) => row.depth == 0 && !row.expanded), isTrue);
    final sicilian = entries.singleWhere(
      (row) => row.suggestion.id == 'B20-B99',
    );
    expect(sicilian.hasChildren, isTrue);
    final opened = openingTreeRows(
      tree: tree,
      query: '',
      expanded: {'B20-B99'},
    );
    expect(
      opened.whereType<OpeningTreeEntry>().where((row) => row.depth == 1),
      isNotEmpty,
    );
    expect(
      openingTreeRows(tree: tree, query: '', collapsedVolumes: {'A'}).length,
      lessThan(rows.length),
    );

    final najdorf = openingTreeRows(tree: tree, query: 'najdorf');
    expect(
      najdorf.whereType<OpeningTreeVolume>().map((volume) => volume.letter),
      ['B'],
    );
    final hits = najdorf.whereType<OpeningTreeEntry>().toList();
    final branch = hits.singleWhere((row) => row.suggestion.id == 'B20-B99');
    expect(branch.expanded, isTrue, reason: 'the branch opens to its answer');
    expect(branch.matched, isFalse);
    expect(
      hits.singleWhere((row) => row.suggestion.id == 'B9').matched,
      isTrue,
    );
    // Today's search results stay: the named lines hang under their code.
    expect(
      hits.where(
        (row) =>
            row.matched &&
            !row.suggestion.isAggregate &&
            row.suggestion.hierarchyLabel.contains('Adams attack'),
      ),
      hasLength(1),
    );
    final code = openingTreeRows(tree: tree, query: 'B90');
    expect(
      code
          .whereType<OpeningTreeEntry>()
          .singleWhere((row) => row.suggestion.id == 'B90')
          .matched,
      isTrue,
    );
    expect(openingTreeRows(tree: tree, query: 'zzzzqq'), isEmpty);
    expect(openingTreeHighlight('Sicilian defence', 'DEF'), (9, 12));
  });
}
