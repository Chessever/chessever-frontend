import 'package:chessever2/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/screens/my_space/providers/my_repertoire_provider.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game_navigator.dart'
    show NotationDeleteScope;
import 'package:chessever2/screens/my_space/providers/repertoire_positions_provider.dart';
import 'package:chessever2/screens/my_space/widgets/repertoire_notation.dart';
import 'package:chessever2/widgets/game_filter/game_filter_model.dart';
import 'package:chessever2/widgets/search/opening_search_suggestion.dart';
import 'package:dartchess/dartchess.dart' show Chess;
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

OpeningSearchSelection opening(String code, {String? label}) {
  final filter = GameEcoFilter.forCode(code);
  return label == null
      ? OpeningSearchSelection.forFilter(filter)
      : OpeningSearchSelection(
          filter: filter,
          hierarchyLabel: label,
          movePath: const ['e4', 'c5'],
          isAggregate: false,
        );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await SharedPreferencesService.instance.initialize();
  });

  test(
    'deduplicates overlapping ECO ranges and retains shared filters',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final provider = myRepertoireProvider('filter-account');
      final store = container.read(provider.notifier);
      final filter = GameFilter(
        live: GameLiveFilter.live,
        timeControl: GameTimeControlFilter.classical,
        minRating: 2300,
        maxRating: 2700,
      );
      expect(
        await store.save(opening('B9'), premium: false, firstFilters: filter),
        RepertoireSave.saved,
      );
      await store.save(opening('B97'), premium: false);
      await store.save(opening('C42'), premium: false);
      final state = container.read(provider);
      final query = state.gamesFilter!;
      expect(query.eco.exactEcoCodes, [
        ...List.generate(10, (n) => 'B9$n'),
        'C42',
      ]);
      expect(query.eco.matches('B97'), isTrue);
      expect(query.eco.matches('C42'), isTrue);
      expect(query.eco.matches('C43'), isFalse);
      final expected = filter.copyWith(live: GameLiveFilter.all);
      expect(query.copyWith(eco: GameEcoFilter.all), expected);
      expect(state.filters, expected);
    },
  );

  test('a fifth free entry gates, openings and positions counted together, but '
      'replace and remove still work', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final provider = myRepertoireProvider('quota-account');
    final store = container.read(provider.notifier);
    final positions = container.read(
      repertoirePositionsProvider('quota-account').notifier,
    );
    RepertoirePosition position(String board, String title) =>
        RepertoirePosition(
          fen: '$board b KQkq - 0 1',
          title: title,
          moves: const [],
        );
    for (final code in ['B97', 'C42']) {
      expect(
        await store.save(opening(code), premium: false),
        RepertoireSave.saved,
      );
    }
    for (final (board, title) in [
      ('rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR', 'King pawn'),
      ('rnbqkbnr/pppppppp/8/8/3P4/8/PPP1PPPP/RNBQKBNR', 'Queen pawn'),
    ]) {
      expect(
        await positions.save(position(board, title), premium: false),
        PositionSave.saved,
      );
    }
    expect(
      await store.save(opening('B97'), premium: false),
      RepertoireSave.duplicate,
    );
    expect(
      await store.save(opening('A15'), premium: false),
      RepertoireSave.limit,
    );
    final english = position(
      'rnbqkbnr/pppppppp/8/8/2P5/8/PP1PPPPP/RNBQKBNR',
      'English',
    );
    expect(await positions.save(english, premium: false), PositionSave.limit);
    final key = container.read(provider).openings.first.id;
    expect(
      await store.save(
        opening('B97', label: 'Different variation'),
        replaceId: key,
        premium: false,
      ),
      RepertoireSave.saved,
    );
    expect(container.read(provider).openings, hasLength(2));
    // A subscriber saves past the free four; nothing is removed when the
    // subscription ends.
    expect(await positions.save(english, premium: true), PositionSave.saved);
    expect(
      await store.save(opening('A15'), premium: true),
      RepertoireSave.saved,
    );
    expect(
      container.read(provider).openings.length +
          container.read(repertoirePositionsProvider('quota-account')).length,
      6,
    );
    expect(
      await store.save(opening('D02'), premium: false),
      RepertoireSave.limit,
    );
    await store.remove(container.read(provider).openings.last.id);
    await positions.remove(english.id);
    expect(container.read(provider).openings, hasLength(2));
  });

  test(
    'private state survives reopen and is not shared with another account',
    () async {
      final provider = myRepertoireProvider('owner');
      final initial = ProviderContainer();
      final filters = GameFilter(timeControl: GameTimeControlFilter.rapid);
      await initial
          .read(provider.notifier)
          .save(opening('D02'), premium: false);
      await initial.read(provider.notifier).setFilters(filters);
      initial.dispose();
      final reopened = ProviderContainer();
      addTearDown(reopened.dispose);
      expect(reopened.read(myRepertoireProvider('another')).openings, isEmpty);
      expect(reopened.read(myRepertoireProvider(null)).openings, isEmpty);
      expect(
        reopened.read(provider).openings.single.selection.filter.code,
        'D02',
      );
      expect(reopened.read(provider).filters, filters);
    },
  );

  test(
    'star sends exactly the feed scope and updates only for membership edits',
    () async {
      final writes = <Map<String, dynamic>>[];
      final container = ProviderContainer(
        overrides: [
          repertoireAlertWriterProvider.overrideWithValue((
            id,
            match,
            filter,
          ) async {
            expect(id, 'alerts-owner');
            writes.add(repertoireAlertParameters(match, filter));
          }),
        ],
      );
      addTearDown(container.dispose);
      final provider = myRepertoireProvider('alerts-owner');
      final store = container.read(provider.notifier);
      expect(await store.setStar(RepertoireStarChoice.notify), false);
      await store.save(opening('B97'), premium: false);
      await store.save(opening('C42'), premium: false);
      expect(await store.setStar(RepertoireStarChoice.quiet), true);
      expect(writes, isEmpty);
      expect(await store.setStar(RepertoireStarChoice.notify), true);
      expect(writes.single['p_eco_codes'], ['B97', 'C42']);
      final rated = GameFilter(
        timeControl: GameTimeControlFilter.rapid,
        minRating: 2500,
      );
      expect(await store.setFilters(rated), true);
      expect(writes.last['p_pace'], 'rapid');
      expect(writes.last['p_min_rating'], 2500);
      final sorted = rated.copyWith(
        sorts: [const GameSortCriterion(field: GamebaseSortField.whiteElo)],
      );
      expect(await store.setFilters(sorted), true);
      expect(writes, hasLength(2));
      expect(
        RepertoireState.decode(container.read(provider).encode()).filters,
        sorted,
      );
      for (final item in container.read(provider).openings.toList()) {
        expect(await store.remove(item.id), true);
      }
      expect(writes[2]['p_eco_codes'], ['C42']);
      expect(writes.last['p_on'], false);
      expect(container.read(provider).star, RepertoireStarChoice.off);
    },
  );

  test(
    'a rejected alert update leaves the saved opening and star intact',
    () async {
      var available = false;
      final container = ProviderContainer(
        overrides: [
          repertoireAlertWriterProvider.overrideWithValue((_, _, _) async {
            if (!available) throw StateError('Unavailable');
          }),
        ],
      );
      addTearDown(container.dispose);
      final provider = myRepertoireProvider('alerts-rollback');
      final store = container.read(provider.notifier);
      await store.save(opening('B97'), premium: false);
      expect(await store.setStar(RepertoireStarChoice.notify), false);
      expect(container.read(provider).star, RepertoireStarChoice.off);
      available = true;
      expect(await store.setStar(RepertoireStarChoice.notify), true);
      available = false;
      final id = container.read(provider).openings.single.id;
      expect(await store.remove(id), false);
      expect(container.read(provider).openings.single.id, id);
      expect(await store.setStar(RepertoireStarChoice.off), false);
      final reopened = ProviderContainer();
      addTearDown(reopened.dispose);
      expect(reopened.read(provider).star, RepertoireStarChoice.notify);
      expect(reopened.read(provider).openings.single.id, id);
    },
  );

  test(
    'the subscription carries saved positions and follows their edits',
    () async {
      final writes = <Map<String, dynamic>>[];
      final container = ProviderContainer(
        overrides: [
          repertoireAlertWriterProvider.overrideWithValue((
            id,
            match,
            filter,
          ) async {
            writes.add(repertoireAlertParameters(match, filter));
          }),
        ],
      );
      addTearDown(container.dispose);
      final account = 'alerts-positions';
      final provider = myRepertoireProvider(account);
      final store = container.read(provider.notifier);
      final positions = container.read(
        repertoirePositionsProvider(account).notifier,
      );
      await store.save(opening('C50'), premium: false);
      expect(await store.setStar(RepertoireStarChoice.notify), true);
      expect(writes.single['p_eco_codes'], ['C50']);
      expect(writes.single['p_position_keys'], isEmpty);

      final position = RepertoirePosition(
        fen: 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1',
        title: 'King pawn',
        moves: const [],
      );
      expect(
        await positions.save(position, premium: false),
        PositionSave.saved,
      );
      expect(writes.last['p_eco_codes'], ['C50']);
      expect(writes.last['p_position_keys'], [
        'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq -',
      ]);

      expect(await positions.remove(position.id), true);
      expect(writes.last['p_position_keys'], isEmpty);
      expect(writes.last['p_on'], isTrue);
    },
  );

  test(
    'a named line subscribes by its end position, its code unindexed',
    () async {
      final writes = <Map<String, dynamic>>[];
      final container = ProviderContainer(
        overrides: [
          repertoireAlertWriterProvider.overrideWithValue((
            id,
            match,
            filter,
          ) async {
            writes.add(repertoireAlertParameters(match, filter));
          }),
        ],
      );
      addTearDown(container.dispose);
      final provider = myRepertoireProvider('alerts-named-line');
      final store = container.read(provider.notifier);
      await store.save(
        opening('B97', label: 'Najdorf, classical'),
        premium: false,
      );
      expect(await store.setStar(RepertoireStarChoice.notify), true);
      // e4 c5 ends on the Sicilian position the line names.
      expect(writes.single['p_position_keys'], [
        'rnbqkbnr/pp1ppppp/8/2p5/4P3/8/PPPP1PPP/RNBQKBNR w KQkq -',
      ]);
      expect(writes.single['p_eco_codes'], isEmpty);
      expect(writes.single['p_unindexed_eco_codes'], ['B97']);
      expect(writes.single['p_on'], isTrue);
    },
  );

  test('a repertoire of positions alone can star for notifications', () async {
    final writes = <Map<String, dynamic>>[];
    final container = ProviderContainer(
      overrides: [
        repertoireAlertWriterProvider.overrideWithValue((
          id,
          match,
          filter,
        ) async {
          writes.add(repertoireAlertParameters(match, filter));
        }),
      ],
    );
    addTearDown(container.dispose);
    final account = 'alerts-positions-only';
    final provider = myRepertoireProvider(account);
    final store = container.read(provider.notifier);
    final positions = container.read(
      repertoirePositionsProvider(account).notifier,
    );
    expect(await store.setStar(RepertoireStarChoice.notify), false);
    final position = RepertoirePosition(
      fen: 'rnbqkbnr/pppppppp/8/8/3P4/8/PPP1PPPP/RNBQKBNR b KQkq - 0 1',
      title: 'Queen pawn',
      moves: const [],
    );
    expect(await positions.save(position, premium: false), PositionSave.saved);
    expect(writes, isEmpty);
    expect(await store.setStar(RepertoireStarChoice.notify), true);
    expect(writes.single['p_on'], isTrue);
    expect(writes.single['p_position_keys'], [
      'rnbqkbnr/pppppppp/8/8/3P4/8/PPP1PPPP/RNBQKBNR b KQkq -',
    ]);
    // Removing the last entry takes the star off with it.
    expect(await positions.remove(position.id), true);
    expect(writes.last['p_on'], isFalse);
    expect(container.read(provider).star, RepertoireStarChoice.off);
  });

  group('positions added while playing on', () {
    void play(RepertoireNotation line, String sans) {
      for (final san in sans.split(' ')) {
        line.play(line.current.position.parseSan(san)!, sublines: true);
      }
    }

    List<String> moves(RepertoirePly ply) => [
      for (final move in RepertoireNotation.lineTo(ply)) move.san,
    ];

    RepertoirePosition entry(RepertoirePly ply) => RepertoirePosition(
      fen: ply.position.fen,
      title: 'Line',
      moves: moves(ply),
    );

    test('many are saved, one twice is not, and a mark follows the position '
        'whatever the move order', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final provider = repertoirePositionsProvider('notation-account');
      final store = container.read(provider.notifier);
      bool marked(RepertoirePly ply) =>
          container.read(provider).any((item) => item.id == ply.positionKey);

      final line = RepertoireNotation();
      play(line, 'd4 Nf6 c4 e6');
      final first = line.current;
      line.current = line.root;
      play(line, 'c4 e6 d4 Nf6');
      final transposed = line.current;
      expect(
        await store.save(entry(first), premium: false),
        PositionSave.saved,
      );
      expect(marked(first), isTrue);
      expect(marked(transposed), isTrue);
      expect(marked(transposed.parent!), isFalse);
      expect(
        await store.save(entry(transposed), premium: false),
        PositionSave.duplicate,
      );
      expect(
        await store.save(entry(transposed.parent!), premium: false),
        PositionSave.saved,
      );

      // Deleting the moves leaves what was saved; removing it takes the mark.
      line.delete(NotationDeleteScope.variation, transposed);
      expect(container.read(provider), hasLength(2));
      await store.remove(first.positionKey);
      expect(marked(first), isFalse);
    });

    test('sublines promote and delete as on the board, and Undo puts the '
        'moves back', () {
      final line = RepertoireNotation();
      play(line, 'e4 e5 Nf3 Nc6');
      final main = line.current;
      line.current = main.parent!;
      play(line, 'Nf6 Nxe5');
      final sub = line.current;
      expect(line.sublineHead(main), isNull);
      expect(line.sublineHead(sub), same(sub.parent));

      line.promote(sub);
      expect(line.sublineHead(sub), isNull);
      expect(line.sublineHead(main), same(main));

      final undo = line.delete(NotationDeleteScope.variation, main)!;
      expect(line.current, same(main.parent));
      expect(main.parent!.children, [sub.parent]);
      expect(undo(), isTrue);
      expect(main.parent!.children, [sub.parent, main]);

      // A saved line keeps every move from the start after a cut.
      line.delete(NotationDeleteScope.previous, sub);
      expect(line.root, same(sub.parent));
      expect(moves(sub), ['e4', 'e5', 'Nf3', 'Nf6', 'Nxe5']);

      // An old Undo never undoes a newer change.
      final stale = line.delete(NotationDeleteScope.previous, sub);
      expect(stale, isNull);
      play(line, 'd6 Nf3');
      final cut = line.delete(NotationDeleteScope.remaining, sub)!;
      play(line, 'Nc6');
      expect(cut(), isFalse);
      expect(line.current.san, 'Nc6');

      // Reset board: one tap never loses the notation, not even once a new
      // move was played.
      final shown = line.current;
      final root = line.root;
      final restore = line.clear();
      expect(line.current.position.fen, Chess.initial.fen);
      expect(line.root.children, isEmpty);
      play(line, 'd4');
      restore();
      expect(line.root, same(root));
      expect(line.current, same(shown));
    });
  });
}
