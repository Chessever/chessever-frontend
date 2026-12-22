import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/services/prep_analysis.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_accounts_menu.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_filters.dart';
import 'package:flutter_test/flutter_test.dart';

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

void main() {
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
