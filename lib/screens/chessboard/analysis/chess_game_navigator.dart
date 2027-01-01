import 'package:collection/collection.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'chess_game.dart';

typedef ChessMovePointer = List<Number>;

enum NotationDeleteScope {
  variation,
  remaining,
  previous;

  bool isAvailable(ChessGameNavigatorState target) {
    final pointer = target.movePointer;
    if (pointer.length.isEven || pointer.any((index) => index < 0)) {
      return false;
    }
    if (target.currentMove == null) return false;
    return switch (this) {
      variation => pointer.length > 1,
      remaining => pointer.last + 1 < target.currentLine!.length,
      previous => target.fullMovePath.length > 1,
    };
  }
}

class ChessGameNavigatorState {
  final ChessGame game;
  final ChessMovePointer movePointer;

  ChessGameNavigatorState({required this.game, required this.movePointer});

  ChessMove? get currentMove {
    if (movePointer.isEmpty) {
      return null;
    }

    List<ChessMove>? currentList = game.mainline;
    ChessMove? currentMove;

    for (var i = 0; i < movePointer.length; i++) {
      final index = movePointer[i];

      if (i.isEven) {
        if (currentList == null || index >= currentList.length) {
          return null;
        }
        currentMove = currentList[index];
      } else {
        if (currentMove == null ||
            currentMove.variations == null ||
            index >= currentMove.variations!.length) {
          return null;
        }
        currentList = currentMove.variations![index];
      }
    }

    return currentMove;
  }

  String get currentFen => currentMove?.fen ?? game.startingFen;

  ChessLine? get currentLine {
    if (movePointer.isEmpty) {
      return game.mainline;
    }

    List<ChessMove>? currentLine = game.mainline;
    ChessMove? currentMove;

    for (var i = 0; i < movePointer.length; i++) {
      final index = movePointer[i];

      if (i.isEven) {
        if (currentLine == null || index >= currentLine.length) {
          return null;
        }
        currentMove = currentLine[index];
      } else {
        if (currentMove == null ||
            currentMove.variations == null ||
            index >= currentMove.variations!.length) {
          return null;
        }
        currentLine = currentMove.variations![index];
      }
    }

    return currentLine;
  }

  /// Returns the complete sequence of moves from the start of the game
  /// to the current position, correctly following variations.
  List<ChessMove> get fullMovePath {
    final path = <ChessMove>[];
    if (movePointer.isEmpty) return path;

    List<ChessMove>? currentList = game.mainline;
    ChessMove? currentMove;

    for (var i = 0; i < movePointer.length; i++) {
      final index = movePointer[i];

      if (i.isEven) {
        if (currentList == null || index >= currentList.length) {
          break;
        }
        // All moves in the current list up to and including the index
        // are part of the path (either leading to a variation or the current move).
        path.addAll(currentList.take(index + 1));
        currentMove = currentList[index];
        // If this is the last element, we are done.
        if (i == movePointer.length - 1) {
          break;
        }
      } else {
        // Switching to a variation at currentMove.
        if (currentMove == null ||
            currentMove.variations == null ||
            index >= currentMove.variations!.length) {
          break;
        }
        final variation = currentMove.variations![index];
        if (variation.isNotEmpty) {
          // If the variation move is played by the same color as the current move,
          // it's an alternative TO the current move (e.g. playing d4 instead of e4 at ply 0).
          // Otherwise, it's an alternative to the continuation AFTER the current move.
          // Classify by FEN side-to-move, NOT `ChessMove.turn`: that field is
          // inconsistent (PGN-parsed moves store the mover, navigator-created
          // moves store who is next), so a continuation like 11.Be3 after
          // 10...h6 wrongly compared equal and dropped h6 from the path.
          if (_fenSideToMove(variation.first.fen) ==
              _fenSideToMove(currentMove.fen)) {
            path.removeLast();
          }
        }
        currentList = variation;
      }
    }
    return path;
  }

  ChessColor? get currentTurn {
    if (movePointer.isEmpty) {
      return ChessColor.white;
    }

    return currentMove?.turn;
  }

  String? get currentBlackTime {
    if (movePointer.isEmpty || currentLine == null) {
      return game.timeControl;
    }

    final moveIndex = movePointer.last;

    final lastBlackMove = currentLine!.lastWhereIndexedOrNull(
      (index, move) =>
          index <= moveIndex &&
          move.turn == ChessColor.white &&
          move.clockTime != null,
    );

    return lastBlackMove?.clockTime;
  }

  String? get currentWhiteTime {
    if (movePointer.isEmpty) {
      return game.timeControl;
    }

    final moveIndex = movePointer.last;

    final lastWhiteMove = currentLine!.lastWhereIndexedOrNull(
      (index, move) =>
          index <= moveIndex &&
          move.turn == ChessColor.black &&
          move.clockTime != null,
    );

    return lastWhiteMove?.clockTime;
  }

  bool get canGoForward => _nextPointerInGame(game, movePointer) != null;

  bool get canGoBackward => movePointer.isNotEmpty;
}

class ChessGameNavigator extends StateNotifier<ChessGameNavigatorState> {
  ChessGameNavigator(ChessGame game)
    : super(ChessGameNavigatorState(game: game, movePointer: []));

  bool _pointerStartsWith(ChessMovePointer pointer, List<Number> prefix) {
    if (prefix.length > pointer.length) return false;
    for (var i = 0; i < prefix.length; i++) {
      if (prefix[i] != pointer[i]) return false;
    }
    return true;
  }

  ChessLine _rebuildLine(
    ChessLine source,
    ChessMovePointer pointer,
    int pointerIndex,
    ChessLine Function(ChessLine line, int moveIndex) handler,
  ) {
    if (pointer.isEmpty) {
      return source;
    }

    final moveIndex = pointer[pointerIndex];
    if (pointerIndex == pointer.length - 1) {
      return handler(source, moveIndex);
    }

    if (pointerIndex + 1 >= pointer.length) {
      return source;
    }

    final variationIndex = pointer[pointerIndex + 1];
    final move = source[moveIndex];
    final variations = move.variations;
    if (variations == null || variationIndex >= variations.length) {
      return source;
    }

    final updatedVariation = _rebuildLine(
      variations[variationIndex],
      pointer,
      pointerIndex + 2,
      handler,
    );

    final newVariations = List<ChessLine>.of(variations);
    newVariations[variationIndex] = updatedVariation;
    final updatedMove = move.copyWith(
      variations: newVariations,
      overrideVariations: true,
    );

    final newLine = List<ChessMove>.of(source);
    newLine[moveIndex] = updatedMove;
    return newLine;
  }

  ChessLine _appendMoveAfterPointer(
    ChessLine source,
    ChessMovePointer pointer,
    int pointerIndex,
    ChessMove newMove,
  ) {
    if (pointer.isEmpty) {
      final newLine = List<ChessMove>.of(source);
      newLine.add(newMove);
      return newLine;
    }

    final moveIndex = pointer[pointerIndex];
    if (pointerIndex == pointer.length - 1) {
      final newLine = List<ChessMove>.of(source);
      if (moveIndex + 1 >= newLine.length) {
        newLine.add(newMove);
      } else {
        newLine.insert(moveIndex + 1, newMove);
      }
      return newLine;
    }

    if (pointerIndex + 1 >= pointer.length) {
      return source;
    }

    final variationIndex = pointer[pointerIndex + 1];
    final move = source[moveIndex];
    final variations = move.variations;
    if (variations == null || variationIndex >= variations.length) {
      return source;
    }

    final updatedVariation = _appendMoveAfterPointer(
      variations[variationIndex],
      pointer,
      pointerIndex + 2,
      newMove,
    );

    final newVariations = List<ChessLine>.of(variations);
    newVariations[variationIndex] = updatedVariation;
    final updatedMove = move.copyWith(
      variations: newVariations,
      overrideVariations: true,
    );

    final newLine = List<ChessMove>.of(source);
    newLine[moveIndex] = updatedMove;
    return newLine;
  }

  ChessLine _addVariationToPointer(
    ChessLine source,
    ChessMovePointer pointer,
    int pointerIndex,
    ChessMove newMove,
    void Function(int variationIndex) onAdded,
  ) {
    if (pointer.isEmpty) {
      return source;
    }

    final moveIndex = pointer[pointerIndex];
    if (pointerIndex == pointer.length - 1) {
      final move = source[moveIndex];
      final variations = List<ChessLine>.of(
        move.variations ?? const <ChessLine>[],
      );
      variations.add([newMove]);
      onAdded(variations.length - 1);
      final newLine = List<ChessMove>.of(source);
      newLine[moveIndex] = move.copyWith(
        variations: variations,
        overrideVariations: true,
      );
      return newLine;
    }

    if (pointerIndex + 1 >= pointer.length) {
      return source;
    }

    final variationIndex = pointer[pointerIndex + 1];
    final move = source[moveIndex];
    final variations = move.variations;
    if (variations == null || variationIndex >= variations.length) {
      return source;
    }

    final updatedVariation = _addVariationToPointer(
      variations[variationIndex],
      pointer,
      pointerIndex + 2,
      newMove,
      onAdded,
    );

    final newVariations = List<ChessLine>.of(variations);
    newVariations[variationIndex] = updatedVariation;
    final newLine = List<ChessMove>.of(source);
    newLine[moveIndex] = move.copyWith(
      variations: newVariations,
      overrideVariations: true,
    );
    return newLine;
  }

  String _fenAfterNullMove(String fen) {
    final parts = fen.split(' ');
    if (parts.length < 6) {
      return fen;
    }
    final board = parts[0];
    final turn = parts[1];
    final castling = parts[2].isEmpty ? '-' : parts[2];
    final halfmoveClock = (int.tryParse(parts[4]) ?? 0) + 1;
    var fullmove = int.tryParse(parts[5]) ?? 1;
    if (turn == 'b') {
      fullmove += 1;
    }
    final nextTurn = turn == 'w' ? 'b' : 'w';
    return [
      board,
      nextTurn,
      castling,
      '-',
      halfmoveClock.toString(),
      fullmove.toString(),
    ].join(' ');
  }

  void goToNextMove() {
    final nextPointer = _nextPointerFrom(state.movePointer);
    if (nextPointer == null) return;
    replaceState(
      ChessGameNavigatorState(game: state.game, movePointer: nextPointer),
    );
  }

  void goToPreviousMove() {
    final previousPointer = _previousPointerFrom(state.movePointer);
    if (previousPointer == null) return;
    replaceState(
      ChessGameNavigatorState(game: state.game, movePointer: previousPointer),
    );
  }

  void goToHead() {
    // Go to the starting position (before any moves)
    replaceState(
      ChessGameNavigatorState(game: state.game, movePointer: const []),
    );
  }

  void goToTail() {
    final pointer = List.of(state.movePointer);
    final currentLine = state.currentLine;
    if (currentLine == null || currentLine.isEmpty) return;

    if (pointer.isEmpty) {
      pointer.add(currentLine.length - 1);
    } else {
      pointer.last = currentLine.length - 1;
    }

    replaceState(
      ChessGameNavigatorState(game: state.game, movePointer: pointer),
    );
  }

  void goToMovePointerUnchecked(ChessMovePointer movePointer) {
    replaceState(
      ChessGameNavigatorState(game: state.game, movePointer: movePointer),
    );
  }

  void makeOrGoToMove(String uci) {
    debugPrint('🎯 NAVIGATOR makeOrGoToMove: uci=$uci');
    final playedMove = Move.parse(uci);
    final currentLine = state.currentLine;
    final currentMove = state.currentMove;
    final currentIndex =
        state.movePointer.isEmpty ? -1 : state.movePointer.last;

    debugPrint(
      '🎯 NAVIGATOR makeOrGoToMove: playedMove=${playedMove?.uci}, currentIndex=$currentIndex',
    );
    debugPrint(
      '🎯 NAVIGATOR makeOrGoToMove: currentLine length=${currentLine?.length}',
    );
    debugPrint('🎯 NAVIGATOR makeOrGoToMove: currentFen=${state.currentFen}');

    if (playedMove == null || currentLine == null) {
      debugPrint(
        '🎯 NAVIGATOR makeOrGoToMove: FAILED - playedMove or currentLine is null',
      );
      return;
    }

    // Check if next move in current line matches
    if (currentIndex < currentLine.length - 1) {
      final nextMove = currentLine[currentIndex + 1];
      if (nextMove.uci == uci) {
        debugPrint('🎯 NAVIGATOR makeOrGoToMove: Moving to next move in line');
        final pointer = List.of(state.movePointer);
        // At the starting position the pointer is empty — assigning `.last`
        // on an empty list throws StateError (CHESSEVER-S7).
        if (pointer.isEmpty) {
          pointer.add(currentIndex + 1);
        } else {
          pointer.last = currentIndex + 1;
        }
        replaceState(
          ChessGameNavigatorState(game: state.game, movePointer: pointer),
        );
        return;
      }
    }

    // At the start position an alternative to the first move hangs on that
    // move (a PGN's `92... Rb2 (92... Kf6)`): enter it rather than make a
    // second, empty copy of the annotated line.
    if (currentMove == null && state.game.mainline.isNotEmpty) {
      final first = state.game.mainline.first;
      final alternatives = first.variations ?? const <ChessLine>[];
      for (var i = 0; i < alternatives.length; i++) {
        final variation = alternatives[i];
        if (isAlternativeToMove(first, variation) &&
            variation.first.uci == uci) {
          replaceState(
            ChessGameNavigatorState(
              game: state.game,
              movePointer: [0, i, 0],
            ),
          );
          return;
        }
      }
    }

    // Check if move exists in variations
    if (currentMove?.variations != null) {
      debugPrint(
        '🎯 NAVIGATOR makeOrGoToMove: Checking ${currentMove!.variations!.length} variations',
      );
      for (var i = 0; i < currentMove.variations!.length; i++) {
        final variation = currentMove.variations![i];
        if (variation.isNotEmpty && variation[0].uci == uci) {
          debugPrint('🎯 NAVIGATOR makeOrGoToMove: Found move in variation $i');
          replaceState(
            ChessGameNavigatorState(
              game: state.game,
              movePointer:
                  state.movePointer.isEmpty
                      ? [0]
                      : [...state.movePointer, i, 0],
            ),
          );
          return;
        }
      }
    }

    // Create new move/variation
    debugPrint('🎯 NAVIGATOR makeOrGoToMove: Creating new move/variation');
    final position = Position.setupPosition(
      Rule.chess,
      Setup.parseFen(state.currentFen),
    );

    // Add error handling for illegal moves
    try {
      if (!position.isLegal(playedMove)) {
        debugPrint(
          '🎯 NAVIGATOR makeOrGoToMove: ERROR - Move $uci is ILLEGAL in position ${state.currentFen}',
        );
        debugPrint(
          '🎯 NAVIGATOR makeOrGoToMove: Turn to move: ${position.turn}',
        );
        return;
      }
    } catch (e) {
      debugPrint(
        '🎯 NAVIGATOR makeOrGoToMove: ERROR - Failed to check move legality: $e',
      );
      return;
    }

    final (newPosition, san) = position.makeSan(playedMove);

    // Preserve move number context when creating variations
    // position.turn = who is about to move (before the move)
    // newPosition.turn = who will move next (after the move)
    final movingColor =
        position.turn == Side.white ? ChessColor.white : ChessColor.black;
    final nextToMove =
        newPosition.turn == Side.white ? ChessColor.white : ChessColor.black;

    // Calculate move number based on previous move
    final moveNumber =
        currentMove != null
            ? (currentMove.turn == ChessColor.black
                ? currentMove.num +
                    1 // Black just played, white is moving -> increment
                : currentMove
                    .num) // White just played, black is moving -> same number
            : (movingColor == ChessColor.white ? 1 : 1); // First move

    final newMove = ChessMove(
      num: moveNumber,
      fen: newPosition.fen,
      san: san,
      uci: uci,
      turn: nextToMove, // Store who is to move after this move
    );

    if (currentIndex == -1) {
      debugPrint('🎯 NAVIGATOR makeOrGoToMove: At starting position');
      if (state.game.mainline.isEmpty) {
        debugPrint(
          '🎯 NAVIGATOR makeOrGoToMove: Creating first move in mainline',
        );
        replaceState(
          ChessGameNavigatorState(
            game: state.game.copyWith(mainline: [newMove]),
            movePointer: [0],
          ),
        );
        return;
      }

      debugPrint('🎯 NAVIGATOR makeOrGoToMove: Adding variation to first move');
      final firstMove = state.game.mainline.first;
      final updatedVariations = List.of(firstMove.variations ?? <ChessLine>[]);
      updatedVariations.add([newMove]);

      replaceState(
        ChessGameNavigatorState(
          game: state.game.copyWith(
            mainline: [
              firstMove.copyWith(
                variations: updatedVariations,
                overrideVariations: true,
              ),
              ...state.game.mainline.sublist(1),
            ],
          ),
          movePointer: [0, updatedVariations.length - 1, 0],
        ),
      );
      return;
    }

    debugPrint('🎯 NAVIGATOR makeOrGoToMove: Adding move at current position');

    final isAtLineEnd = currentIndex == currentLine.length - 1;
    final isOnMainlinePath =
        state.movePointer.isEmpty ||
        state.movePointer.asMap().entries.every((entry) => !entry.key.isOdd);

    if (isAtLineEnd &&
        isOnMainlinePath &&
        state.movePointer.isNotEmpty &&
        !state.game.allowMainlineExtension) {
      debugPrint(
        '🎯 NAVIGATOR makeOrGoToMove: Mainline tail -> force new variation',
      );
      int? newVariationIndex;
      final updatedMainline = _addVariationToPointer(
        state.game.mainline,
        state.movePointer,
        0,
        newMove,
        (index) => newVariationIndex = index,
      );
      if (newVariationIndex == null) {
        debugPrint(
          '🎯 NAVIGATOR makeOrGoToMove: Failed to attach forced mainline variation',
        );
        return;
      }

      final newPointer = <Number>[...state.movePointer, newVariationIndex!, 0];
      replaceState(
        ChessGameNavigatorState(
          game: state.game.copyWith(mainline: updatedMainline),
          movePointer: newPointer,
        ),
      );
      return;
    }

    if (isAtLineEnd) {
      debugPrint(
        '🎯 NAVIGATOR makeOrGoToMove: Appending to end of current line (pointer=${state.movePointer})',
      );
      final updatedMainline = _appendMoveAfterPointer(
        state.game.mainline,
        state.movePointer,
        0,
        newMove,
      );
      final newPointer = List<Number>.of(state.movePointer);
      if (newPointer.isEmpty) {
        newPointer.add(0);
      } else {
        newPointer.last = currentIndex + 1;
      }
      replaceState(
        ChessGameNavigatorState(
          game: state.game.copyWith(mainline: updatedMainline),
          movePointer: newPointer,
        ),
      );
      return;
    }

    debugPrint(
      '🎯 NAVIGATOR makeOrGoToMove: Creating variation branch (mid-line or mainline tail)',
    );
    debugPrint(
      '🎯 NAVIGATOR makeOrGoToMove: Current pointer=${state.movePointer}, will attach variation to move at pointer.last=${state.movePointer.isEmpty ? "EMPTY" : state.movePointer.last}',
    );
    if (state.currentMove != null) {
      debugPrint(
        '🎯 NAVIGATOR makeOrGoToMove: Variation will be attached AFTER move: ${state.currentMove!.san} (move #${state.currentMove!.num})',
      );
    }
    int? newVariationIndex;
    final updatedMainline = _addVariationToPointer(
      state.game.mainline,
      state.movePointer,
      0,
      newMove,
      (index) => newVariationIndex = index,
    );
    if (newVariationIndex == null) {
      debugPrint('🎯 NAVIGATOR makeOrGoToMove: Failed to attach variation');
      return;
    }

    final newPointer = <Number>[...state.movePointer, newVariationIndex!, 0];
    replaceState(
      ChessGameNavigatorState(
        game: state.game.copyWith(mainline: updatedMainline),
        movePointer: newPointer,
      ),
    );
  }

  void deleteVariationAtPointer(ChessMovePointer variationHeadPointer) {
    debugPrint('🎯 NAVIGATOR deleteVariationAtPointer: $variationHeadPointer');
    if (variationHeadPointer.length < 3) {
      debugPrint('🎯 NAVIGATOR deleteVariationAtPointer: invalid pointer');
      return;
    }

    final variationIndexPosition = variationHeadPointer.length - 2;
    final variationIndex = variationHeadPointer[variationIndexPosition];
    final parentPointer = variationHeadPointer.sublist(
      0,
      variationIndexPosition,
    );
    final variationPrefix = variationHeadPointer.sublist(
      0,
      variationIndexPosition + 1,
    );

    final updatedMainline = _rebuildLine(
      state.game.mainline,
      parentPointer,
      0,
      (line, moveIndex) {
        if (line.isEmpty || moveIndex >= line.length) {
          return line;
        }
        final move = line[moveIndex];
        final variations = move.variations?.toList();
        if (variations == null || variationIndex >= variations.length) {
          return line;
        }
        variations.removeAt(variationIndex);
        final updatedMove = move.copyWith(
          variations: variations.isEmpty ? null : variations,
          overrideVariations: true,
        );
        final newLine = List<ChessMove>.of(line);
        newLine[moveIndex] = updatedMove;
        return newLine;
      },
    );

    ChessMovePointer newPointer = state.movePointer;
    if (_pointerStartsWith(newPointer, variationPrefix)) {
      newPointer = parentPointer;
    }

    replaceState(
      ChessGameNavigatorState(
        game: state.game.copyWith(mainline: updatedMainline),
        movePointer: newPointer,
      ),
    );
  }

  void deleteContinuationAfterPointer(ChessMovePointer pointer) {
    if (pointer.isEmpty) {
      replaceState(
        ChessGameNavigatorState(
          game: state.game.copyWith(mainline: const []),
          movePointer: const [],
        ),
      );
      return;
    }

    final game = state.game;
    final target = ChessGameNavigatorState(game: game, movePointer: pointer);
    if (!NotationDeleteScope.remaining.isAvailable(target)) return;
    final updated = _rebuildLine(
      game.mainline,
      pointer,
      0,
      (line, index) => line.sublist(0, index + 1),
    );
    replaceState(
      ChessGameNavigatorState(
        game: game.copyWith(
          mainline: updated,
          metadata: pointer.length == 1
              ? _notationCutMetadata(game, retainsResult: false)
              : null,
          overrideAnalysisBackup: pointer.length == 1,
        ),
        movePointer: List<Number>.of(pointer),
      ),
    );
  }

  /// Move the root to the position before the selected move, retaining only
  /// that move and the continuation of its own line.
  void deletePreviousMovesAtPointer(ChessMovePointer pointer) {
    final game = state.game;
    final target = ChessGameNavigatorState(game: game, movePointer: pointer);
    if (!NotationDeleteScope.previous.isAvailable(target)) return;
    final path = target.fullMovePath;
    final rootFen = path[path.length - 2].fen;
    final removed = pointer.last;
    final result = game.metadata['Result'];
    final retainsResult = pointer.length == 1 && !game.isLiveGame &&
        const ['1-0', '0-1', '1/2-1/2'].contains(result);
    final metadata = _notationCutMetadata(game, retainsResult: retainsResult)
      ..addAll({'FEN': rootFen, 'SetUp': '1'});
    replaceState(
      ChessGameNavigatorState(
        game: game.copyWith(
          startingFen: rootFen,
          metadata: metadata,
          mainline: target.currentLine!.sublist(removed),
          rootComments: const [],
          overrideAnalysisBackup: true,
        ),
        movePointer: const [0],
      ),
    );
  }

  Map<String, dynamic> _notationCutMetadata(
    ChessGame game, {
    required bool retainsResult,
  }) => <String, dynamic>{...game.metadata}
    ..[ChessGame.metadataNotationCutKey] = true
    ..[ChessGame.metadataIsLiveKey] = false
    ..[ChessGame.metadataAllowMainlineExtensionKey] =
        !retainsResult || game.allowMainlineExtension
    ..['Result'] = retainsResult ? game.metadata['Result'] : '*';

  void promoteVariationToMainline(ChessMovePointer variationHeadPointer) {
    debugPrint('🎯 NAVIGATOR promoteVariation: $variationHeadPointer');
    if (variationHeadPointer.length < 3) {
      debugPrint('🎯 NAVIGATOR promoteVariation: invalid pointer');
      return;
    }

    final variationIndexPosition = variationHeadPointer.length - 2;
    if (!variationIndexPosition.isOdd) {
      debugPrint(
        '🎯 NAVIGATOR promoteVariation: pointer missing variation info',
      );
      return;
    }

    final variationIndex = variationHeadPointer[variationIndexPosition];
    final parentPointer = variationHeadPointer.sublist(
      0,
      variationIndexPosition,
    );

    ChessMovePointer? promotedPointer;

    final updatedMainline = _rebuildLine(state.game.mainline, parentPointer, 0, (
      line,
      moveIndex,
    ) {
      if (line.isEmpty || moveIndex >= line.length) {
        return line;
      }
      final move = line[moveIndex];
      final variations = move.variations;
      if (variations == null || variationIndex >= variations.length) {
        return line;
      }

      final promotedVariationLine = variations[variationIndex];

      // A branch that replaces the junction move itself (an alternative to
      // a line's first move) swaps places with it: the promoted line starts
      // where the junction stood, and the junction with its continuation
      // becomes the alternative. Appending it after the junction would have
      // the same side move twice.
      if (isAlternativeToMove(move, promotedVariationLine)) {
        final alternativesToJunction = <ChessLine>[];
        final continuationsOfJunction = <ChessLine>[];
        for (var i = 0; i < variations.length; i++) {
          if (i == variationIndex) continue;
          (isAlternativeToMove(move, variations[i])
                  ? alternativesToJunction
                  : continuationsOfJunction)
              .add(variations[i]);
        }
        final oldLine = <ChessMove>[
          move.copyWith(
            variations: continuationsOfJunction.isEmpty
                ? null
                : continuationsOfJunction,
            overrideVariations: true,
          ),
          ...line.sublist(moveIndex + 1),
        ];
        final head = promotedVariationLine.first;
        final newHead = head.copyWith(
          variations: [
            ...?head.variations,
            oldLine,
            ...alternativesToJunction,
          ],
          overrideVariations: true,
        );
        final pointer = List<Number>.of(parentPointer);
        pointer[pointer.length - 1] = moveIndex;
        promotedPointer = pointer;
        return [
          ...line.take(moveIndex),
          newHead,
          ...promotedVariationLine.skip(1),
        ];
      }

      // 1. The part of the current line that comes after the junction move
      // will now become a sub-variation.
      final oldMainlineContinuation = line.sublist(moveIndex + 1);

      // 2. Build the new variations list for the junction move.
      // It will contain the old mainline continuation (if not empty),
      // followed by all other existing variations.
      final newVariations = <ChessLine>[];
      if (oldMainlineContinuation.isNotEmpty) {
        newVariations.add(oldMainlineContinuation);
      }

      for (int i = 0; i < variations.length; i++) {
        if (i != variationIndex) {
          newVariations.add(variations[i]);
        }
      }

      // 3. Update the junction move with the new variations list.
      final updatedMove = move.copyWith(
        variations: newVariations.isNotEmpty ? newVariations : null,
        overrideVariations: true,
      );

      // 4. Construct the new line: prefix + updated junction move + promoted variation.
      final newLine = List<ChessMove>.of(line.take(moveIndex));
      newLine.add(updatedMove);
      if (promotedVariationLine.isNotEmpty) {
        newLine.addAll(promotedVariationLine);
      }

      // 5. Update the pointer to point to the first move of the newly promoted line.
      if (promotedVariationLine.isNotEmpty) {
        final pointer = List<Number>.of(parentPointer);
        if (pointer.isEmpty) {
          // Should not happen given the length check, but for safety:
          pointer.add(moveIndex + 1);
        } else {
          pointer[pointer.length - 1] = moveIndex + 1;
        }
        promotedPointer = pointer;
      } else {
        promotedPointer = List<Number>.of(parentPointer);
      }

      return newLine;
    });

    if (promotedPointer == null) {
      debugPrint('🎯 NAVIGATOR promoteVariation: nothing to promote');
      return;
    }

    replaceState(
      ChessGameNavigatorState(
        game: state.game.copyWith(mainline: updatedMainline),
        movePointer: promotedPointer!,
      ),
    );
  }


  /// Appends multiple moves as a variation or to the end of the current line.
  /// If at the end of the current line, appends moves to that line.
  /// Otherwise, creates a new variation containing all the moves.
  void appendMovesFromPv({
    required List<Move> moves,
    required List<String> sanMoves,
  }) {
    if (moves.isEmpty || sanMoves.isEmpty) {
      debugPrint('🎯 NAVIGATOR appendMovesFromPv: Empty moves list');
      return;
    }

    final currentLine = state.currentLine;
    if (currentLine == null) {
      debugPrint('🎯 NAVIGATOR appendMovesFromPv: No current line');
      return;
    }

    final currentIndex =
        state.movePointer.isEmpty ? -1 : state.movePointer.last;
    final isAtLineEnd = currentIndex == currentLine.length - 1;

    debugPrint(
      '🎯 NAVIGATOR appendMovesFromPv: ${moves.length} moves, isAtLineEnd=$isAtLineEnd, currentIndex=$currentIndex, lineLength=${currentLine.length}',
    );

    // Build ChessMove objects from the PV moves
    var position = Position.setupPosition(
      Rule.chess,
      Setup.parseFen(state.currentFen),
    );

    final currentMove = state.currentMove;
    var moveNumber =
        currentMove != null
            ? (currentMove.turn == ChessColor.black
                ? currentMove.num + 1
                : currentMove.num)
            : 1;

    final chessMoves = <ChessMove>[];
    for (var i = 0; i < moves.length; i++) {
      final move = moves[i];
      final san = sanMoves[i];

      if (!position.isLegal(move)) {
        debugPrint(
          '🎯 NAVIGATOR appendMovesFromPv: Illegal move ${move.uci} at index $i',
        );
        break;
      }

      final newPosition = position.play(move);
      final movingColor =
          position.turn == Side.white ? ChessColor.white : ChessColor.black;
      final nextToMove =
          newPosition.turn == Side.white ? ChessColor.white : ChessColor.black;

      chessMoves.add(
        ChessMove(
          num: moveNumber,
          fen: newPosition.fen,
          san: san,
          uci: move.uci,
          turn: nextToMove,
        ),
      );

      position = newPosition;
      if (movingColor == ChessColor.white) {
        moveNumber++;
      }
    }

    if (chessMoves.isEmpty) {
      debugPrint('🎯 NAVIGATOR appendMovesFromPv: No valid moves to add');
      return;
    }

    final isOnMainline = state.movePointer.length <= 1;
    final isLiveMainline = isOnMainline && state.game.isLiveGame;

    if (isAtLineEnd && !isLiveMainline) {
      // Append moves to the end of the current line
      debugPrint(
        '🎯 NAVIGATOR appendMovesFromPv: Appending ${chessMoves.length} moves to end of line',
      );

      var updatedMainline = state.game.mainline;
      for (final chessMove in chessMoves) {
        updatedMainline = _appendMoveAfterPointer(
          updatedMainline,
          state.movePointer,
          0,
          chessMove,
        );

        // Update pointer to the new move
        final newPointer = List<Number>.of(state.movePointer);
        if (newPointer.isEmpty) {
          newPointer.add(0);
        } else {
          newPointer.last++;
        }
        state = ChessGameNavigatorState(
          game: state.game.copyWith(mainline: updatedMainline),
          movePointer: newPointer,
        );
      }
    } else {
      // Create a variation with all the moves
      debugPrint(
        '🎯 NAVIGATOR appendMovesFromPv: Creating variation with ${chessMoves.length} moves',
      );

      int? newVariationIndex;
      final updatedMainline = _addVariationToPointer(
        state.game.mainline,
        state.movePointer,
        0,
        chessMoves.first,
        (index) => newVariationIndex = index,
      );

      if (newVariationIndex == null) {
        debugPrint(
          '🎯 NAVIGATOR appendMovesFromPv: Failed to create variation',
        );
        return;
      }

      // Now append remaining moves to the new variation
      final newPointer = <Number>[...state.movePointer, newVariationIndex!, 0];
      var currentMainline = updatedMainline;

      for (var i = 1; i < chessMoves.length; i++) {
        currentMainline = _appendMoveAfterPointer(
          currentMainline,
          newPointer,
          0,
          chessMoves[i],
        );
        newPointer.last++;
      }

      replaceState(
        ChessGameNavigatorState(
          game: state.game.copyWith(mainline: currentMainline),
          movePointer: newPointer,
        ),
      );
    }

    debugPrint(
      '🎯 NAVIGATOR appendMovesFromPv: Completed, new pointer=${state.movePointer}',
    );
  }

  void insertNullMoveAtPointer([ChessMovePointer? pointerOverride]) {
    final pointer = List<Number>.of(pointerOverride ?? state.movePointer);
    final currentLine = state.currentLine;
    if (currentLine == null) {
      return;
    }

    final position = Position.setupPosition(
      Rule.chess,
      Setup.parseFen(state.currentFen),
    );
    final fenAfter = _fenAfterNullMove(state.currentFen);
    final nextToMove =
        fenAfter.split(' ')[1] == 'w' ? ChessColor.white : ChessColor.black;

    final currentMove = state.currentMove;
    final movingColor =
        position.turn == Side.white ? ChessColor.white : ChessColor.black;
    final moveNumber =
        currentMove != null
            ? (currentMove.turn == ChessColor.black
                ? currentMove.num + 1
                : currentMove.num)
            : (movingColor == ChessColor.white ? 1 : 1);

    final newMove = ChessMove(
      num: moveNumber,
      fen: fenAfter,
      san: '--',
      uci: '0000',
      turn: nextToMove,
    );

    final currentIndex = pointer.isEmpty ? -1 : pointer.last;

    if (currentIndex == -1) {
      if (state.game.mainline.isEmpty) {
        replaceState(
          ChessGameNavigatorState(
            game: state.game.copyWith(mainline: [newMove]),
            movePointer: [0],
          ),
        );
        return;
      }

      final firstMove = state.game.mainline.first;
      final updatedVariations = List<ChessLine>.of(
        firstMove.variations ?? const <ChessLine>[],
      );
      updatedVariations.add([newMove]);

      replaceState(
        ChessGameNavigatorState(
          game: state.game.copyWith(
            mainline: [
              firstMove.copyWith(
                variations: updatedVariations,
                overrideVariations: true,
              ),
              ...state.game.mainline.sublist(1),
            ],
          ),
          movePointer: [0, updatedVariations.length - 1, 0],
        ),
      );
      return;
    }

    final newMainline = List<ChessMove>.of(state.game.mainline);
    ChessLine line = newMainline;
    if (line.isEmpty) {
      return;
    }
    ChessMove move = line.first;

    for (var i = 0; i < pointer.length; i++) {
      final index = pointer[i];
      if (i.isEven) {
        if (index >= line.length) {
          return;
        }
        move = line[index];
      } else {
        final variations = move.variations;
        if (variations == null || index >= variations.length) {
          return;
        }
        line = variations[index];
      }
    }

    ChessMovePointer newPointer = List<Number>.of(pointer);

    if (currentIndex == currentLine.length - 1) {
      line.add(newMove);
      newPointer[newPointer.length - 1] = currentIndex + 1;
      replaceState(
        ChessGameNavigatorState(
          game: state.game.copyWith(mainline: newMainline),
          movePointer: newPointer,
        ),
      );
      return;
    }

    final updatedVariations = List<ChessLine>.of(
      move.variations ?? const <ChessLine>[],
    );
    updatedVariations.add([newMove]);
    line[pointer.last] = move.copyWith(
      variations: updatedVariations,
      overrideVariations: true,
    );

    newPointer = <Number>[...pointer, updatedVariations.length - 1, 0];

    replaceState(
      ChessGameNavigatorState(
        game: state.game.copyWith(mainline: newMainline),
        movePointer: newPointer,
      ),
    );
  }

  /// The mainline the broadcast itself last published. A live merge reads it
  /// to tell a move the broadcast retracted (dropped) from a line the reader
  /// built or promoted (kept). Null until a broadcast game has been seen, and
  /// then every divergent line is kept: losing the reader's work is worse than
  /// showing a corrected move as a variation.
  ChessLine? _broadcastMainline;

  /// Records [mainline] as the broadcast's own moves. Call it only with a game
  /// parsed from the broadcast PGN, never with saved or edited analysis.
  void noteBroadcastMainline(ChessLine mainline) {
    _broadcastMainline = List<ChessMove>.unmodifiable(mainline);
  }

  /// Appends the broadcast's next [move] played from [fromFen], when the stream
  /// moves ahead of its PGN column. It extends the broadcast's mainline, not
  /// the reader's: after a Promote the local mainline is the reader's line,
  /// and appending there would hang the game's real move off a move nobody
  /// played. Returns false when [move] does not follow the known broadcast
  /// position; the next full PGN then merges it.
  bool appendLiveMove(
    ChessMove move, {
    required String fromFen,
    bool goToTail = false,
  }) {
    final base = _broadcastMainline ?? state.game.mainline;
    final baseFen = base.isEmpty ? state.game.startingFen : base.last.fen;
    if (_positionKey(baseFen) != _positionKey(fromFen)) return false;
    updateWithLatestGame(
      state.game.copyWith(mainline: <ChessMove>[...base, move]),
      goToTail: goToTail,
    );
    return true;
  }

  /// What the reader filled in about the game: names, event, result.
  Map<String, dynamic> _details = const {};

  /// Puts [details] in the game's metadata. The broadcast's next update keeps
  /// them.
  void setDetails(Map<String, dynamic> details) {
    _details = {..._details, ...details};
    replaceState(
      ChessGameNavigatorState(
        game: state.game.copyWith(
          metadata: {...state.game.metadata, ...details},
        ),
        movePointer: state.movePointer,
      ),
    );
  }

  /// Merges the broadcast's [latestGame] into the tree. The broadcast owns the
  /// mainline; the reader's branches and position survive it.
  void updateWithLatestGame(ChessGame latestGame, {bool goToTail = false}) {
    // Re-rooted or shortened mainlines are private working analyses.
    if (state.game.hasLocalNotationCut) return;
    // Realtime broadcast rows can briefly replay a header-only or otherwise
    // truncated PGN. A live mainline is monotonic: accepting a shorter replay
    // would leave the existing pointer out of range, making currentFen fall
    // back to the starting position and emptying the visible notation path.
    if ((state.game.isLiveGame || latestGame.isLiveGame) &&
        state.game.mainline.isNotEmpty &&
        latestGame.mainline.length < state.game.mainline.length) {
      return;
    }

    final previousBroadcast = _broadcastMainline;
    _broadcastMainline = List<ChessMove>.unmodifiable(latestGame.mainline);

    // The local mainline stops matching the broadcast when the broadcast
    // corrects a move (a DGT misread) or the reader promoted their own line.
    // Either way the old pointer indexes a different tree, so it is re-found
    // by the moves that reach it; reusing the indices pointed into nothing
    // and dropped the board to the starting position.
    var diverged = false;
    final newMainline = _mergeLiveLine(
      state.game.mainline,
      latestGame.mainline,
      ply: 0,
      broadcast: previousBroadcast,
      onDiverged: () => diverged = true,
      keepLocalRemainder: false,
    );
    final newPointer = diverged
        ? _pointerAfterMerge(state, newMainline)
        : List.of(state.movePointer);

    final nextGame = latestGame.copyWith(
      metadata: {...latestGame.metadata, ..._details},
      mainline: newMainline,
      analysisCleared: state.game.analysisCleared,
      analysisBackup: state.game.analysisBackup,
      overrideAnalysisBackup: true,
    );
    final nextState = ChessGameNavigatorState(
      game: nextGame,
      movePointer: newPointer,
    );

    if (!goToTail) {
      replaceState(nextState);
      return;
    }

    final tailPointer = List.of(nextState.movePointer);
    final currentLine = nextState.currentLine;
    if (currentLine != null && currentLine.isNotEmpty) {
      if (tailPointer.isEmpty) {
        tailPointer.add(currentLine.length - 1);
      } else {
        tailPointer.last = currentLine.length - 1;
      }
    }

    replaceState(
      ChessGameNavigatorState(game: nextGame, movePointer: tailPointer),
    );
  }

  void replaceState(ChessGameNavigatorState newState) {
    state = newState;
  }

  /// Merges [live] into [local], two lines that start on the same ply [ply].
  /// Matching moves keep the local node with everything the reader hung off
  /// it, taking the live node's report annotations when it has them (see
  /// [_withLiveAnnotations]). Where they part, the local continuation becomes
  /// a variation beside the live move, unless it is only moves the broadcast
  /// has since retracted.
  /// If the reader had demoted the live move earlier (a Promote), that branch
  /// is lifted back so its notes carry on with the game.
  ///
  /// [keepLocalRemainder] keeps local moves past the end of [live] as a branch
  /// off the last live move. Off at the root, where a shorter non-live game
  /// truncates as it always has.
  ChessLine _mergeLiveLine(
    ChessLine local,
    ChessLine live, {
    required int ply,
    required ChessLine? broadcast,
    required void Function() onDiverged,
    bool keepLocalRemainder = true,
  }) {
    final merged = <ChessMove>[];
    var i = 0;
    while (i < live.length && i < local.length && local[i].uci == live[i].uci) {
      merged.add(_withLiveAnnotations(local[i], live[i]));
      i++;
    }

    if (i == live.length) {
      if (keepLocalRemainder && i < local.length && merged.isNotEmpty) {
        final last = merged.last;
        merged[merged.length - 1] = last.copyWith(
          variations: <ChessLine>[...?last.variations, local.sublist(i)],
          overrideVariations: true,
        );
      }
      return merged;
    }
    if (i == local.length) {
      merged.addAll(live.sublist(i));
      return merged;
    }

    onDiverged();
    final next = live[i];
    var divergent = local.sublist(i);
    ChessLine base = const <ChessMove>[];

    // Alternatives to a move hang off the move before it; a branch whose
    // first move has the same mover as its host is an alternative TO the host,
    // the only form a first move can take (see [fullMovePath]).
    if (i > 0) {
      final junction = merged.last;
      final variations = List<ChessLine>.of(junction.variations ?? const []);
      final lifted = variations.indexWhere(
        (line) =>
            line.isNotEmpty &&
            line.first.uci == next.uci &&
            !_isAlternativeTo(line.first, junction),
      );
      if (lifted >= 0) base = variations.removeAt(lifted);
      if (_isLocalWork(divergent, ply + i, broadcast)) {
        variations.add(divergent);
      }
      merged[merged.length - 1] = junction.copyWith(
        variations: variations.isEmpty ? null : variations,
        overrideVariations: true,
      );
      merged.addAll(
        _mergeLiveLine(
          base,
          live.sublist(i),
          ply: ply + i,
          broadcast: broadcast,
          onDiverged: onDiverged,
        ),
      );
      return merged;
    }

    final head = divergent.first;
    final headVariations = List<ChessLine>.of(head.variations ?? const []);
    final lifted = headVariations.indexWhere(
      (line) =>
          line.isNotEmpty &&
          line.first.uci == next.uci &&
          _isAlternativeTo(line.first, head),
    );
    if (lifted >= 0) {
      base = headVariations.removeAt(lifted);
      divergent = <ChessMove>[
        head.copyWith(
          variations: headVariations.isEmpty ? null : headVariations,
          overrideVariations: true,
        ),
        ...divergent.skip(1),
      ];
    }
    final rest = _mergeLiveLine(
      base,
      live,
      ply: ply,
      broadcast: broadcast,
      onDiverged: onDiverged,
    );
    if (_isLocalWork(divergent, ply, broadcast)) {
      final first = rest.first;
      rest[0] = first.copyWith(
        variations: <ChessLine>[...?first.variations, divergent],
        overrideVariations: true,
      );
    }
    return rest;
  }

  /// The local node for a move the broadcast also played, carrying the
  /// broadcast's PGN annotations when it has a report for the move.
  ///
  /// Live games alternate two writes of the same row: the ingester's raw PGN
  /// (moves and clocks) and, seconds later, our analysis service's annotated
  /// copy (`$240`–`$247` classification plus `[%eval]` on every move). The
  /// annotated write takes over the move's nags, eval and comments; a raw
  /// write never strips them again, so badges do not flicker off each move.
  /// Everything the reader hung off the node (variations) stays local. A
  /// cleared analysis stays cleared.
  ChessMove _withLiveAnnotations(ChessMove local, ChessMove live) {
    if (state.game.analysisCleared || !_carriesLiveReport(live)) return local;
    return ChessMove(
      num: local.num,
      fen: local.fen,
      san: local.san,
      uci: local.uci,
      turn: local.turn,
      clockTime: live.clockTime ?? local.clockTime,
      eval: live.eval,
      startingComments: live.startingComments,
      comments: live.comments,
      nags: live.nags,
      variations: local.variations,
    );
  }

  static bool _carriesLiveReport(ChessMove move) =>
      move.eval != null ||
      (move.nags?.any((nag) => nag >= 240 && nag <= 247) ?? false);

  /// Whether [line], starting on [ply], holds anything beyond moves the
  /// broadcast published there: a move of the reader's, or a branch they hung
  /// off one. Reader comments and NAGs live outside the tree (keyed by
  /// pointer), so they cannot be weighed here.
  bool _isLocalWork(ChessLine line, int ply, ChessLine? broadcast) {
    if (broadcast == null) return true;
    for (var k = 0; k < line.length; k++) {
      final move = line[k];
      if (move.variations?.isNotEmpty ?? false) return true;
      final at = ply + k;
      if (at >= broadcast.length || broadcast[at].uci != move.uci) return true;
    }
    return false;
  }

  /// Re-finds [previous]'s position in a merged tree by the moves that reach
  /// it. When the broadcast retracted the move the reader stood on, a mainline
  /// reader stays on the same ply of the corrected game.
  ChessMovePointer _pointerAfterMerge(
    ChessGameNavigatorState previous,
    ChessLine mainline,
  ) {
    final path = [for (final move in previous.fullMovePath) move.uci];
    final (pointer, matched) = _pointerAlongPath(mainline, path);
    if (matched == path.length) return pointer;
    final old = previous.movePointer;
    if (old.length == 1 && mainline.isNotEmpty) {
      return <Number>[old.first.clamp(0, mainline.length - 1).toInt()];
    }
    return pointer;
  }

  /// Walks [path] (UCI moves from the start) through [mainline], preferring
  /// the line's own next move, then a branch. Returns the deepest pointer
  /// reached and how many moves of [path] it covers.
  (ChessMovePointer, int) _pointerAlongPath(
    ChessLine mainline,
    List<String> path,
  ) {
    final pointer = <Number>[];
    void setLast(int index) {
      if (pointer.isEmpty) {
        pointer.add(index);
      } else {
        pointer[pointer.length - 1] = index;
      }
    }

    var line = mainline;
    var index = -1;
    var matched = 0;
    for (final uci in path) {
      if (index + 1 < line.length && line[index + 1].uci == uci) {
        index++;
        setLast(index);
        matched++;
        continue;
      }

      var host = -1;
      var branch = -1;
      if (index >= 0) {
        final variations = line[index].variations ?? const <ChessLine>[];
        branch = variations.indexWhere(
          (v) =>
              v.isNotEmpty &&
              v.first.uci == uci &&
              !_isAlternativeTo(v.first, line[index]),
        );
        if (branch >= 0) host = index;
      }
      if (host < 0 && index + 1 < line.length) {
        final variations = line[index + 1].variations ?? const <ChessLine>[];
        branch = variations.indexWhere(
          (v) =>
              v.isNotEmpty &&
              v.first.uci == uci &&
              _isAlternativeTo(v.first, line[index + 1]),
        );
        if (branch >= 0) host = index + 1;
      }
      if (host < 0) break;

      final branchLine = line[host].variations![branch];
      setLast(host);
      pointer
        ..add(branch)
        ..add(0);
      line = branchLine;
      index = 0;
      matched++;
    }
    return (pointer, matched);
  }

  ChessMovePointer? _nextPointerFrom(ChessMovePointer pointer) =>
      _nextPointerInGame(state.game, pointer);

  ChessMovePointer? _previousPointerFrom(ChessMovePointer pointer) =>
      _previousPointer(state.game, pointer);
}

// PERF: Added autoDispose to prevent memory buildup during rapid page swiping
// Navigator state is recreated when needed - ChessGame param ensures proper keying
final chessGameNavigatorProvider = StateNotifierProvider.autoDispose
    .family<ChessGameNavigator, ChessGameNavigatorState, ChessGame>(
      (ref, game) => ChessGameNavigator(game),
    );

/// Side to move in [fen] ('w' or 'b'); '' when malformed. Reliable across both
/// PGN-parsed and navigator-created moves, unlike [ChessMove.turn].
String _fenSideToMove(String fen) {
  final parts = fen.trim().split(RegExp(r'\s+'));
  return parts.length > 1 ? parts[1] : '';
}

/// True when [branchHead] is played by the same side as [host], making its
/// branch an alternative TO [host] rather than to the move after it.
bool _isAlternativeTo(ChessMove branchHead, ChessMove host) =>
    _fenSideToMove(branchHead.fen) == _fenSideToMove(host.fen);

/// Board, side, castling and en passant: the FEN fields that identify a
/// position, without the move clocks.
String _positionKey(String fen) =>
    fen.trim().split(RegExp(r'\s+')).take(4).join(' ');

ChessLine? _lineForPointerInGame(ChessGame game, ChessMovePointer pointer) {
  ChessLine? line = game.mainline;
  ChessMove? move;
  for (var i = 0; i < pointer.length; i++) {
    final index = pointer[i];
    if (i.isEven) {
      if (line == null || index >= line.length) {
        return null;
      }
      move = line[index];
    } else {
      final variations = move?.variations;
      if (variations == null || index >= variations.length) {
        return null;
      }
      line = variations[index];
    }
  }
  return line;
}

ChessMovePointer? _nextPointerInGame(ChessGame game, ChessMovePointer pointer) {
  if (game.mainline.isEmpty) {
    return null;
  }

  if (pointer.isEmpty) {
    return <Number>[0];
  }

  final currentLine = _lineForPointerInGame(game, pointer);
  if (currentLine == null) {
    return null;
  }

  final lastIndex = pointer.last.toInt();
  if (lastIndex + 1 < currentLine.length) {
    final next = List<Number>.of(pointer);
    next.last = lastIndex + 1;
    return next;
  }

  var parentPointer = List<Number>.of(pointer);
  while (parentPointer.length >= 2) {
    parentPointer.removeLast(); // move index
    parentPointer.removeLast(); // variation index
    final parentLine = _lineForPointerInGame(game, parentPointer);
    if (parentLine == null) {
      continue;
    }
    if (parentPointer.isEmpty) {
      continue;
    }
    final parentIndex = parentPointer.last.toInt();
    if (parentIndex + 1 < parentLine.length) {
      final next = List<Number>.of(parentPointer);
      next.last = parentIndex + 1;
      return next;
    }
  }

  return null;
}

/// Resolve the move at [pointer] in [game], or null if invalid/empty.
ChessMove? _moveForPointerInGame(ChessGame game, ChessMovePointer pointer) {
  if (pointer.isEmpty) return null;
  List<ChessMove>? currentList = game.mainline;
  ChessMove? currentMove;
  for (var i = 0; i < pointer.length; i++) {
    final index = pointer[i];
    if (i.isEven) {
      if (currentList == null || index >= currentList.length) {
        return null;
      }
      currentMove = currentList[index];
    } else {
      if (currentMove == null ||
          currentMove.variations == null ||
          index >= currentMove.variations!.length) {
        return null;
      }
      currentList = currentMove.variations![index];
    }
  }
  return currentMove;
}

/// Previous half-move pointer. Game-aware so leaving a variation head steps
/// one ply: continuation → parent; alternative (same side-to-move as parent)
/// → before parent. Mirrors [ChessGameNavigatorState.fullMovePath] classification.
ChessMovePointer? _previousPointer(ChessGame game, ChessMovePointer pointer) {
  if (pointer.isEmpty) {
    return null;
  }

  final previous = List<Number>.of(pointer);
  if (previous.last > 0) {
    previous.last--;
    return previous;
  }

  // At index 0 of a line: either start of mainline, or head of a variation.
  if (previous.length >= 3) {
    // Variation head: pop move index + variation index → parent pointer.
    previous.removeLast(); // move index (0)
    final variationIndex = previous.removeLast(); // variation index
    // [previous] is now the parent move pointer.

    final parentMove = _moveForPointerInGame(game, previous);
    final variations = parentMove?.variations;
    if (parentMove != null &&
        variations != null &&
        variationIndex >= 0 &&
        variationIndex < variations.length &&
        variations[variationIndex].isNotEmpty) {
      final firstVarMove = variations[variationIndex].first;
      // Same side-to-move after first var ply as after parent ⇒ alternative
      // (e.g. 1.d4 vs 1.e4). Different ⇒ continuation after parent (e.g.
      // 11.Be3 after 10...h6). Use FEN side, not ChessMove.turn.
      if (_fenSideToMove(firstVarMove.fen) ==
          _fenSideToMove(parentMove.fen)) {
        return _previousPointer(game, previous);
      }
    }
    // Continuation (or unclassifiable): land on the branch-point parent.
    return previous;
  }

  // Mainline first ply (or empty after pop): starting position.
  return const [];
}
