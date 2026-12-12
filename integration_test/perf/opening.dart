import 'package:dartchess/dartchess.dart';

// Keep both the board input and the broadcast script deterministic and legal.
final opening =
    'e2e4 e7e5 g1f3 b8c6 f1b5 a7a6 b5a4 g8f6 d2d3 b7b5 '
            'a4b3 f8e7 c2c3 d7d6 h2h3 c6a5 b3c2 c7c5 b1d2 a5c6 d2f1 d6d5 '
            'f1g3 d5e4 d3e4'
        .split(' ')
        .map((uci) => Move.parse(uci)! as NormalMove)
        .toList();
