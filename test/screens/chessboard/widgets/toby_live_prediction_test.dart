import 'package:chessever2/screens/chessboard/utils/engine_pv_palette.dart';
import 'package:chessever2/screens/chessboard/utils/pgn_comment_annotations.dart';
import 'package:chessever2/screens/chessboard/utils/toby_palette.dart';
import 'package:chessever2/screens/chessboard/widgets/toby_live_prediction.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/services/toby/toby_prediction.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';

TobyReading _reading(
  List<TobyCandidate> candidates, {
  bool isFinal = true,
  Side sideToMove = Side.white,
}) => TobyReading(
  isFinal: isFinal,
  sideToMove: sideToMove,
  candidates: candidates,
  otherProbability: 0,
  otherMoveCount: 0,
  positionWdl: const TobyWdl(white: .28, draw: .57, black: .15),
);

const _whiteToMove24 =
    'r1bq1rk1/pp2bppp/2n1pn2/3p4/2PP4/2N1PN2/PP3PPP/R2QKB1R w KQ - 0 24';
const _blackToMove24 =
    'r1bq1rk1/pp2bppp/2n1pn2/3p4/2PP4/2N1PN2/PP3PPP/R2QKB1R b KQ - 0 24';

void main() {
  group('tobyNumberedMove', () {
    test('numbers a White move with a dot', () {
      expect(tobyNumberedMove(_whiteToMove24, 'Nf6'), '24.Nf6');
    });
    test('numbers a Black move with an ellipsis (U+2026)', () {
      expect(tobyNumberedMove(_blackToMove24, 'Nf6'), '24…Nf6');
    });
    test('falls back to move 1 for a short or broken FEN', () {
      expect(tobyNumberedMove('8/8/8/8/8/8/8/8 w', 'Kd2'), '1.Kd2');
      expect(tobyNumberedMove('8/8/8/8/8/8/8/8 b - - 0 x', 'Kd2'), '1…Kd2');
    });
  });

  group('tobyPredictionTokens', () {
    test('keeps the three likeliest, most likely first, with chances', () {
      final reading = _reading(const [
        TobyCandidate(uci: 'c2c4', san: 'c4', probability: .07),
        TobyCandidate(uci: 'g1f3', san: 'Nf3', probability: .34),
        TobyCandidate(uci: 'e1g1', san: 'O-O', probability: .59),
        TobyCandidate(uci: 'a2a3', san: 'a3', probability: .004),
      ]);
      final tokens = tobyPredictionTokens(reading, _whiteToMove24);
      expect(tokens.map((t) => t.text), [
        '59% 24.O-O',
        '34% 24.Nf3',
        '7% 24.c4',
      ]);
      expect(tokens.map((t) => t.uci), ['e1g1', 'g1f3', 'c2c4']);
      expect(tokens.map((t) => t.san), ['O-O', 'Nf3', 'c4']);
      expect(tokens.map((t) => t.rank), [0, 1, 2]);
    });

    test('colours by rank: teal, coral, gold', () {
      final reading = _reading(const [
        TobyCandidate(uci: 'g1f3', san: 'Nf3', probability: .5),
        TobyCandidate(uci: 'c2c4', san: 'c4', probability: .3),
        TobyCandidate(uci: 'a2a3', san: 'a3', probability: .2),
      ]);
      final tokens = tobyPredictionTokens(reading, _whiteToMove24);
      expect(tokens.map((t) => t.hue), [kTobyTeal, kTobyCoral, kTobyGold]);
    });

    test('keeps payload order on equal chances and shows slivers as <1%', () {
      final reading = _reading(const [
        TobyCandidate(uci: 'g1f3', san: 'Nf3', probability: .004),
        TobyCandidate(uci: 'c2c4', san: '', probability: .004),
      ]);
      final tokens = tobyPredictionTokens(reading, _blackToMove24);
      expect(tokens.map((t) => t.text), ['<1% 24…Nf3', '<1% 24…c2c4']);
    });

    test('an empty reading has no tokens', () {
      expect(tobyPredictionTokens(_reading(const []), _whiteToMove24), isEmpty);
    });
  });

  test('the palette never reuses an engine, cyan or %cal colour', () {
    final taken = <int>{
      for (final color in enginePvVariantPalette)
        color.withValues(alpha: 1).toARGB32(),
      kPrimaryColor.toARGB32(),
      for (final code in ['G', 'Y', 'B', 'R', 'O'])
        pgnShapeColor(code).withValues(alpha: 1).toARGB32(),
    };
    expect(kTobyCandidatePalette.toSet(), hasLength(3));
    for (final hue in kTobyCandidatePalette) {
      expect(taken.contains(hue.toARGB32()), isFalse);
    }
  });

  group('tobyLivePredictionOpen', () {
    bool open({
      GameSource source = GameSource.supabase,
      bool preview = false,
      bool threats = false,
    }) => tobyLivePredictionOpen(
      source: source,
      isPvPreviewActive: preview,
      isThreatsMode: threats,
    );

    test('opens on any position of a broadcast game, live or finished', () {
      expect(open(), isTrue);
    });
    test('stays shut off broadcasts, under a preview and in threats', () {
      expect(open(source: GameSource.savedAnalysis), isFalse);
      expect(open(source: GameSource.gamebase), isFalse);
      expect(open(preview: true), isFalse);
      expect(open(threats: true), isFalse);
    });
  });

  group('tobyOverWdl', () {
    test('checkmate: the side that mated wins', () {
      // Fool's mate, White to move and mated.
      expect(
        tobyOverWdl(
          'rnb1kbnr/pppp1ppp/8/4p3/6Pq/5P2/PPPPP2P/RNBQKBNR w KQkq - 1 3',
        )?.percentages,
        (white: 0, draw: 0, black: 100),
      );
    });
    test('stalemate is a draw', () {
      expect(tobyOverWdl('7k/5Q2/6K1/8/8/8/8/8 b - - 0 1')?.percentages, (
        white: 0,
        draw: 100,
        black: 0,
      ));
    });
    test('a playable position is not over', () {
      expect(tobyOverWdl(Chess.initial.fen), isNull);
    });
  });

  group('tobyArrowShape', () {
    final start = Chess.initial.fen;
    test('draws the tapped move on its own position', () {
      final arrow = tobyArrowShape((
        fen: start,
        uci: 'g1f3',
        color: kTobyCoral,
      ), start);
      expect(arrow, isNotNull);
      expect(arrow!.orig, Square.g1);
      expect(arrow.dest, Square.f3);
      expect(arrow.color, kTobyCoral.withValues(alpha: 0.85));
      expect(arrow.scale, 0.9);
    });
    test('draws nothing on another position or for an illegal move', () {
      const other =
          'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1';
      expect(
        tobyArrowShape((fen: start, uci: 'g1f3', color: kTobyTeal), other),
        isNull,
      );
      expect(
        tobyArrowShape((fen: start, uci: 'e2e5', color: kTobyTeal), start),
        isNull,
      );
      expect(tobyArrowShape(null, start), isNull);
    });
  });

  test('the explanation names every outcome and the credit', () {
    final text = tobyChanceExplanation((white: 17, draw: 76, black: 7));
    expect(text, contains('White wins 17%'));
    expect(text, contains('draw 76%'));
    expect(text, contains('Black wins 7%'));
    expect(text, contains(kTobyAttribution));
    expect(tobyChanceExplanation(null), kTobyAttribution);
  });
}
