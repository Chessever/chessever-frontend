import 'package:chessever2/screens/chessboard/provider/stockfish_fen_guard.dart';
import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _startingFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

/// One of the four castling rights.
typedef CastlingRight = (Side side, CastlingSide wing);

const List<CastlingRight> _castlingRights = [
  (Side.white, CastlingSide.king),
  (Side.white, CastlingSide.queen),
  (Side.black, CastlingSide.king),
  (Side.black, CastlingSide.queen),
];

bool _kingIsHome(Pieces pieces, Side side) =>
    pieces[side == Side.white ? Square.e1 : Square.e8] ==
    Piece(color: side, role: Role.king);

bool _rookIsHome(Pieces pieces, CastlingRight right) {
  final (side, wing) = right;
  final corner = Square.fromCoords(
    wing == CastlingSide.king ? File.h : File.a,
    side == Side.white ? Rank.first : Rank.eighth,
  );
  return pieces[corner] == Piece(color: side, role: Role.rook);
}

/// The king and rook a castling letter means on [pieces]: the back-rank king
/// and its outermost rook on that wing. Null when either is missing.
(Square king, Square rook)? _castlingPieces(
  Pieces pieces,
  CastlingRight right,
) {
  final (side, wing) = right;
  final rank = side == Side.white ? Rank.first : Rank.eighth;
  final files = wing == CastlingSide.king ? File.values.reversed : File.values;
  Square? rook;
  for (final file in files) {
    final square = Square.fromCoords(file, rank);
    final piece = pieces[square];
    if (piece?.color != side) continue;
    if (piece!.role == Role.rook) rook ??= square;
    if (piece.role == Role.king) return rook == null ? null : (square, rook);
  }
  return null;
}

class BoardEditorState {
  const BoardEditorState({
    this.pieces = const {},
    this.orientation = Side.white,
    this.sideToMove = Side.white,
    this.whiteKingsideCastle = true,
    this.whiteQueensideCastle = true,
    this.blackKingsideCastle = true,
    this.blackQueensideCastle = true,
    this.chess960Rights = const {},
    this.epSquare,
    this.halfmoves = 0,
    this.fullmoves = 1,
    this.selectedPiece,
    this.pointerMode = EditorPointerMode.drag,
    this.isDeleteMode = false,
    this.selectedDragSquare,
  });

  final Pieces pieces;
  final Side orientation;
  final Side sideToMove;
  final bool whiteKingsideCastle;
  final bool whiteQueensideCastle;
  final bool blackKingsideCastle;
  final bool blackQueensideCastle;

  /// Rights a loaded position holds with its king or rook off the standard
  /// squares (Chess960). Only a loaded FEN adds one; it goes when that king or
  /// rook moves.
  final Set<CastlingRight> chess960Rights;
  final Square? epSquare;
  final int halfmoves;
  final int fullmoves;
  final Piece? selectedPiece;
  final EditorPointerMode pointerMode;
  final bool isDeleteMode;
  final Square? selectedDragSquare;

  /// Whether the position is a legal chess position that can be evaluated.
  ///
  /// Uses the same gate as the engine ([stockfishEngineFen]): both kings, no
  /// pawns on back ranks, the side not to move not in check, and Stockfish
  /// 19's material limits.
  bool get isEvaluatable {
    // Quick pre-check: need both kings
    bool hasWhiteKing = false;
    bool hasBlackKing = false;
    for (final piece in pieces.values) {
      if (piece.role == Role.king) {
        if (piece.color == Side.white) hasWhiteKing = true;
        if (piece.color == Side.black) hasBlackKing = true;
      }
    }
    if (!hasWhiteKing || !hasBlackKing) return false;

    // The engine's own gate: a setup Stockfish refuses (19 ends the process
    // on one) gets no eval bar, not a level empty one.
    return stockfishEngineFen(fullFen) != null;
  }

  /// Whether [right] can be on at all: king on e1/e8 with its own rook in that
  /// corner, or a Chess960 right the loaded position came with.
  bool canCastle(CastlingRight right) =>
      (_kingIsHome(pieces, right.$1) && _rookIsHome(pieces, right)) ||
      chess960Rights.contains(right);

  bool hasCastlingRight(CastlingRight right) => switch (right) {
    (Side.white, CastlingSide.king) => whiteKingsideCastle,
    (Side.white, CastlingSide.queen) => whiteQueensideCastle,
    (Side.black, CastlingSide.king) => blackKingsideCastle,
    (Side.black, CastlingSide.queen) => blackQueensideCastle,
  };

  String get boardFen => writeFen(pieces);

  String get fullFen {
    final board = boardFen;
    final turn = sideToMove == Side.white ? 'w' : 'b';
    final castling = _castlingString;
    final ep = epSquare?.name ?? '-';
    return '$board $turn $castling $ep $halfmoves $fullmoves';
  }

  String get _castlingString {
    final buf = StringBuffer();
    if (whiteKingsideCastle) buf.write('K');
    if (whiteQueensideCastle) buf.write('Q');
    if (blackKingsideCastle) buf.write('k');
    if (blackQueensideCastle) buf.write('q');
    final result = buf.toString();
    return result.isEmpty ? '-' : result;
  }

  BoardEditorState copyWith({
    Pieces? pieces,
    Side? orientation,
    Side? sideToMove,
    bool? whiteKingsideCastle,
    bool? whiteQueensideCastle,
    bool? blackKingsideCastle,
    bool? blackQueensideCastle,
    Set<CastlingRight>? chess960Rights,
    Square? Function()? epSquare,
    int? halfmoves,
    int? fullmoves,
    Piece? Function()? selectedPiece,
    EditorPointerMode? pointerMode,
    bool? isDeleteMode,
    Square? Function()? selectedDragSquare,
  }) {
    return BoardEditorState(
      pieces: pieces ?? this.pieces,
      orientation: orientation ?? this.orientation,
      sideToMove: sideToMove ?? this.sideToMove,
      whiteKingsideCastle: whiteKingsideCastle ?? this.whiteKingsideCastle,
      whiteQueensideCastle: whiteQueensideCastle ?? this.whiteQueensideCastle,
      blackKingsideCastle: blackKingsideCastle ?? this.blackKingsideCastle,
      blackQueensideCastle: blackQueensideCastle ?? this.blackQueensideCastle,
      chess960Rights: chess960Rights ?? this.chess960Rights,
      epSquare: epSquare != null ? epSquare() : this.epSquare,
      halfmoves: halfmoves ?? this.halfmoves,
      fullmoves: fullmoves ?? this.fullmoves,
      selectedPiece:
          selectedPiece != null ? selectedPiece() : this.selectedPiece,
      pointerMode: pointerMode ?? this.pointerMode,
      isDeleteMode: isDeleteMode ?? this.isDeleteMode,
      selectedDragSquare:
          selectedDragSquare != null
              ? selectedDragSquare()
              : this.selectedDragSquare,
    );
  }
}

class BoardEditorNotifier extends StateNotifier<BoardEditorState> {
  /// Opens on [initialFen] when it parses, else the starting position.
  BoardEditorNotifier([String? initialFen])
    : super(BoardEditorState(pieces: readFen(_startingFen))) {
    final fen = initialFen?.trim();
    if (fen != null && fen.isNotEmpty) loadFen(fen);
  }

  void reset() {
    state = BoardEditorState(pieces: readFen(_startingFen));
  }

  void clear() {
    state = const BoardEditorState(
      pieces: {},
      whiteKingsideCastle: false,
      whiteQueensideCastle: false,
      blackKingsideCastle: false,
      blackQueensideCastle: false,
    );
  }

  void flipBoard() {
    state = state.copyWith(
      orientation: state.orientation == Side.white ? Side.black : Side.white,
    );
  }

  void selectPiece(Piece? piece) {
    if (piece == null) {
      // Deselect
      state = state.copyWith(
        selectedPiece: () => null,
        pointerMode: EditorPointerMode.drag,
        isDeleteMode: false,
      );
    } else if (state.selectedPiece == piece && !state.isDeleteMode) {
      // Tap same piece again → deselect
      state = state.copyWith(
        selectedPiece: () => null,
        pointerMode: EditorPointerMode.drag,
        isDeleteMode: false,
      );
    } else {
      state = state.copyWith(
        selectedPiece: () => piece,
        pointerMode: EditorPointerMode.edit,
        isDeleteMode: false,
      );
    }
  }

  void toggleDeleteMode() {
    if (state.isDeleteMode) {
      state = state.copyWith(
        isDeleteMode: false,
        selectedPiece: () => null,
        pointerMode: EditorPointerMode.drag,
      );
    } else {
      state = state.copyWith(
        isDeleteMode: true,
        selectedPiece: () => null,
        pointerMode: EditorPointerMode.edit,
      );
    }
  }

  void onTapSquare(Square square) {
    if (state.pointerMode == EditorPointerMode.edit) return;

    final selected = state.selectedDragSquare;

    if (selected == null) {
      // No square selected yet — select if there's a piece
      if (state.pieces.containsKey(square)) {
        state = state.copyWith(selectedDragSquare: () => square);
      }
    } else if (selected == square) {
      // Same square tapped again — deselect
      state = state.copyWith(selectedDragSquare: () => null);
    } else {
      // Different square tapped — move the piece
      final piece = state.pieces[selected];
      if (piece != null) {
        final newPieces = Map<Square, Piece>.of(state.pieces);
        newPieces.remove(selected);
        newPieces[square] = piece;
        state = _withBoardMutation(
          pieces: newPieces,
          clearDragSquare: true,
        );
      } else {
        state = state.copyWith(selectedDragSquare: () => null);
      }
    }
  }

  void onEditedSquare(Square square) {
    final newPieces = Map<Square, Piece>.of(state.pieces);
    if (state.isDeleteMode) {
      newPieces.remove(square);
    } else if (state.selectedPiece != null) {
      newPieces[square] = state.selectedPiece!;
    }
    state = _withBoardMutation(pieces: newPieces, clearDragSquare: true);
  }

  void onDroppedPiece(Square? origin, Square destination, Piece piece) {
    final newPieces = Map<Square, Piece>.of(state.pieces);
    if (origin != null) {
      newPieces.remove(origin);
    }
    newPieces[destination] = piece;
    state = _withBoardMutation(pieces: newPieces, clearDragSquare: true);
  }

  void onDiscardedPiece(Square square) {
    final newPieces = Map<Square, Piece>.of(state.pieces);
    newPieces.remove(square);
    state = _withBoardMutation(pieces: newPieces, clearDragSquare: true);
  }

  void setSideToMove(Side side) {
    state = state.copyWith(sideToMove: side);
  }

  /// Switches rights off, or back on. A right the board does not allow
  /// ([BoardEditorState.canCastle]) stays off.
  void toggleCastling({
    bool? whiteKingside,
    bool? whiteQueenside,
    bool? blackKingside,
    bool? blackQueenside,
  }) {
    bool resolve(bool? wanted, CastlingRight right) => wanted == null
        ? state.hasCastlingRight(right)
        : wanted && state.canCastle(right);
    state = state.copyWith(
      whiteKingsideCastle: resolve(whiteKingside, _castlingRights[0]),
      whiteQueensideCastle: resolve(whiteQueenside, _castlingRights[1]),
      blackKingsideCastle: resolve(blackKingside, _castlingRights[2]),
      blackQueensideCastle: resolve(blackQueenside, _castlingRights[3]),
    );
  }

  void loadFen(String fen) {
    final Setup setup;
    try {
      setup = Setup.parseFen(fen);
    } catch (_) {
      return;
    }

    final pieces = <Square, Piece>{};
    for (final (square, piece) in setup.board.pieces) {
      pieces[square] = piece;
    }

    // The position's own rights, not the automatic ones: a king that moved and
    // came back must not regain them.
    final rights = {
      for (final right in _castlingRights)
        if (_hasCastling(setup, right)) right,
    };

    state = state.copyWith(
      pieces: pieces,
      sideToMove: setup.turn,
      whiteKingsideCastle: rights.contains(_castlingRights[0]),
      whiteQueensideCastle: rights.contains(_castlingRights[1]),
      blackKingsideCastle: rights.contains(_castlingRights[2]),
      blackQueensideCastle: rights.contains(_castlingRights[3]),
      chess960Rights: {
        for (final right in rights)
          if (!_kingIsHome(pieces, right.$1) || !_rookIsHome(pieces, right))
            right,
      },
      epSquare: () => setup.epSquare,
      halfmoves: setup.halfmoves,
      fullmoves: setup.fullmoves,
      selectedPiece: () => null,
      pointerMode: EditorPointerMode.drag,
      isDeleteMode: false,
    );
  }

  // Any board mutation invalidates the en-passant target and the halfmove
  // clock parsed from a pasted FEN — they describe a specific move history
  // that no longer applies. The fullmove counter survives: the gamebase
  // aggregate endpoints anchor on the ply the FEN claims, so resetting it to
  // 1 turns every edited deep position into an unanswerable "move 1" query.
  // Lichess's editor keeps the move counter through edits for the same
  // reason.
  //
  // Castling rights are automatic: an edit that puts a king or corner rook on
  // its home square, or takes it off, sets the rights resting on that square
  // to what the board now allows. Every other right stays as it was, so one
  // switched off by hand or missing from a loaded position stays off.
  BoardEditorState _withBoardMutation({
    required Pieces pieces,
    bool clearDragSquare = false,
  }) {
    final old = state.pieces;
    final rights = <CastlingRight>{};
    final chess960Rights = <CastlingRight>{};
    for (final right in _castlingRights) {
      final kingHome = _kingIsHome(pieces, right.$1);
      final rookHome = _rookIsHome(pieces, right);
      if (kingHome != _kingIsHome(old, right.$1) ||
          rookHome != _rookIsHome(old, right)) {
        if (kingHome && rookHome) rights.add(right);
        continue;
      }
      if (state.chess960Rights.contains(right)) {
        if (_castlingPieces(pieces, right) != _castlingPieces(old, right)) {
          continue;
        }
        chess960Rights.add(right);
      }
      if (state.hasCastlingRight(right)) rights.add(right);
    }
    return state.copyWith(
      pieces: pieces,
      whiteKingsideCastle: rights.contains(_castlingRights[0]),
      whiteQueensideCastle: rights.contains(_castlingRights[1]),
      blackKingsideCastle: rights.contains(_castlingRights[2]),
      blackQueensideCastle: rights.contains(_castlingRights[3]),
      chess960Rights: chess960Rights,
      epSquare: () => null,
      halfmoves: 0,
      selectedDragSquare: clearDragSquare ? () => null : null,
    );
  }

  // Castling rights in dartchess point at rook squares, which lets us
  // round-trip Shredder-FEN / X-FEN (e.g. "HAha"). Compare each rook
  // square to the king's file rather than only checking a1/h1/a8/h8. A right
  // without its king on the back rank or its rook on the board is unusable
  // (dartchess and the engine drop it too), so it loads as off.
  static bool _hasCastling(Setup setup, CastlingRight right) {
    final (side, wing) = right;
    final backrank = SquareSet.backrankOf(side);
    final king = setup.board.kingOf(side);
    if (king == null || !backrank.has(king)) return false;
    final rooks =
        setup.castlingRights &
        backrank &
        setup.board.piecesOf(side, Role.rook);
    return rooks.squares.any(
      (rook) => wing == CastlingSide.king ? rook > king : rook < king,
    );
  }
}

/// One game pasted into the editor: where its main line ends, and whether it
/// has any move to look at. Null for text that is no game: without a legal
/// move or a start position of its own it would only be the starting position,
/// put over the one being set up.
({PgnGame<PgnNodeData> game, String finalFen, bool hasMoves})? readPastedPgn(
  String text,
) {
  final game = PgnGame.parsePgn(text);
  final fen = game.headers['FEN'];
  Position position = fen == null
      ? Chess.initial
      : Chess.fromSetup(Setup.parseFen(fen));
  var hasMoves = false;
  for (final node in game.moves.mainline()) {
    final move = position.parseSan(node.san);
    if (move == null) break;
    position = position.play(move);
    hasMoves = true;
  }
  if (!hasMoves && fen == null) return null;
  return (game: game, finalFen: position.fen, hasMoves: hasMoves);
}

/// The position a board editor opens on, set for one editor by
/// `boardEditorAt`. Null (the default) is the starting position.
final boardEditorInitialFenProvider = Provider<String?>((ref) => null);

final boardEditorProvider =
    StateNotifierProvider.autoDispose<BoardEditorNotifier, BoardEditorState>(
      (ref) => BoardEditorNotifier(ref.watch(boardEditorInitialFenProvider)),
      dependencies: [boardEditorInitialFenProvider],
    );
