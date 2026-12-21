import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'package:chessever2/widgets/paywall/pgn_import_access.dart';
import 'package:chessever2/e2e/e2e_ids.dart';
import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/repository/lichess/cloud_eval/cloud_eval.dart';
import 'package:chessever2/screens/board_editor/board_editor_space_draft.dart';
import 'package:chessever2/screens/board_editor/board_editor_state.dart';
import 'package:chessever2/screens/chessboard/chess_board_screen_new.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/chessboard/provider/current_eval_provider.dart';
import 'package:chessever2/screens/chessboard/widgets/evaluation_bar_widget.dart';
import 'package:chessever2/screens/feed/widgets/feed_glyphs.dart';
import 'package:chessever2/screens/library/pgn_import_preview_screen.dart';
import 'package:chessever2/screens/my_space/actions/space_menu_action.dart';
import 'package:chessever2/screens/my_space/providers/space_shortcuts_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/pgn_multi_parser.dart';
import 'package:chessever2/utils/adaptive_window.dart';
import 'package:chessever2/screens/chessboard/utils/board_workspace_layout.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart' hide Board;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:motor/motor.dart';

/// A board editor that opens with [fen] already set up, on its first frame
/// (no flash of the starting position). Everything else is
/// [BoardEditorScreen]'s; the position is handed to this editor alone.
Widget boardEditorAt(String fen, {bool returnFenOnDone = false}) =>
    ProviderScope(
      overrides: [boardEditorInitialFenProvider.overrideWithValue(fen)],
      child: BoardEditorScreen(
        initialFen: fen,
        returnFenOnDone: returnFenOnDone,
      ),
    );

class BoardEditorScreen extends ConsumerStatefulWidget {
  const BoardEditorScreen({
    super.key,
    this.initialFen,
    this.returnFenOnDone = false,
  });

  /// Optional position supplied by a parent Board workspace.
  final String? initialFen;

  /// When true, Analyze returns the edited FEN instead of opening another
  /// analysis-board route. This keeps Explorer and Notation on one board.
  final bool returnFenOnDone;

  @override
  ConsumerState<BoardEditorScreen> createState() => _BoardEditorScreenState();
}

class _BoardEditorScreenState extends ConsumerState<BoardEditorScreen> {
  String? _analysisPgnOverride;
  String? _analysisPgnStartFen;
  String _analysisWhiteName = 'White';
  String _analysisBlackName = 'Black';

  @override
  void initState() {
    super.initState();
    Telemetry.log(TelemetryEvents.boardEditorOpened, {
      'has_initial_position': widget.initialFen?.trim().isNotEmpty == true,
    });
    final initialFen = widget.initialFen?.trim();
    if (initialFen == null || initialFen.isEmpty) return;
    // Opened through [boardEditorAt]: the position is already on the board.
    final current = ref.read(boardEditorProvider).fullFen;
    if (_fenPositionKey(current) == _fenPositionKey(initialFen)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(boardEditorProvider.notifier).loadFen(initialFen);
    });
  }

  String _fenPositionKey(String fen) =>
      fen.trim().split(RegExp(r'\s+')).take(4).join(' ');

  void _clearPgnOverride() {
    _analysisPgnOverride = null;
    _analysisPgnStartFen = null;
    _analysisWhiteName = 'White';
    _analysisBlackName = 'Black';
  }

  String? _analysisValidationError(BoardEditorState editorState) =>
      boardEditorValidationError(editorState);

  void _showSnack(String message, {Color? backgroundColor}) {
    if (!mounted) return;
    showAppSnack(context, message);
  }

  void _onDone() {
    final editorState = ref.read(boardEditorProvider);
    final validationError = _analysisValidationError(editorState);
    if (validationError != null) {
      _showSnack(
        validationError,
        backgroundColor: kRedColor.withValues(alpha: 0.9),
      );
      return;
    }

    final fen = editorState.fullFen;
    if (widget.returnFenOnDone) {
      Navigator.of(context).pop(fen);
      return;
    }

    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final usePgnOverride =
        _analysisPgnOverride != null &&
        _analysisPgnStartFen != null &&
        _fenPositionKey(_analysisPgnStartFen!) == _fenPositionKey(fen);

    final whiteName = usePgnOverride ? _analysisWhiteName : 'White';
    final blackName = usePgnOverride ? _analysisBlackName : 'Black';

    final pgn = usePgnOverride
        ? _analysisPgnOverride!
        : '[Event "Board Editor"]\n'
              '[Site "ChessEver"]\n'
              '[Date "${DateTime.now().toIso8601String().split('T')[0]}"]\n'
              '[White "$whiteName"]\n'
              '[Black "$blackName"]\n'
              '[Result "*"]\n'
              '[FEN "$fen"]\n'
              '[SetUp "1"]\n'
              '\n*';

    final whitePlayer = PlayerCard(
      name: whiteName,
      federation: '',
      title: '',
      rating: 0,
      countryCode: '',
      team: null,
      fideId: null,
    );

    final blackPlayer = PlayerCard(
      name: blackName,
      federation: '',
      title: '',
      rating: 0,
      countryCode: '',
      team: null,
      fideId: null,
    );

    final game = GamesTourModel(
      gameId: 'editor_$timestamp',
      source: GameSource.boardEditor,
      whitePlayer: whitePlayer,
      blackPlayer: blackPlayer,
      whiteTimeDisplay: '--:--',
      blackTimeDisplay: '--:--',
      whiteClockCentiseconds: 0,
      blackClockCentiseconds: 0,
      gameStatus: GameStatus.unknown,
      roundId: 'board_editor',
      tourId: 'board_editor',
      pgn: pgn,
    );

    ref.read(chessboardViewFromProviderNew.notifier).state =
        ChessboardView.tour;

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ChessBoardScreenNew(
          currentIndex: 0,
          games: [game],
          viewSource: ChessboardView.tour,
          showGamebaseButton: false,
          disableGamebaseOverlayByDefault: true,
        ),
      ),
    );
  }

  Future<void> _pasteFen() async {
    final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = clipboard?.text;
    if (raw == null || raw.trim().isEmpty) {
      _showSnack('Clipboard is empty');
      return;
    }

    final extracted = _extractFen(raw);
    if (extracted == null) {
      _showSnack(
        'Invalid FEN',
        backgroundColor: kRedColor.withValues(alpha: 0.9),
      );
      return;
    }

    if (!mounted) return;
    setState(_clearPgnOverride);
    ref.read(boardEditorProvider.notifier).loadFen(extracted);
  }

  Future<void> _pastePgn() async {
    if (!await ensurePgnImportAccess(context) || !context.mounted) return;
    final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
    final pgn = clipboard?.text?.trim();
    if (pgn == null || pgn.isEmpty) {
      _showSnack('Clipboard is empty');
      return;
    }

    // If the blob contains multiple PGNs, route through the import preview
    // screen so the user can review the full list and save them in bulk.
    final split = splitPgnGames(pgn);
    if (split.length > 1) {
      final parsed = parsePgnsToChessGames(pgn);
      if (parsed.isEmpty) {
        _showSnack(
          'Failed to parse PGN',
          backgroundColor: kRedColor.withValues(alpha: 0.9),
        );
        return;
      }
      if (!mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PgnImportPreviewScreen(
            games: parsed.map((e) => e.chessGame).toList(),
            sourceLabel: 'clipboard',
          ),
        ),
      );
      return;
    }

    try {
      final rawPgn = pgn;
      final pgnGame = PgnGame.parsePgn(rawPgn);
      // Determine starting position
      final fenHeader = pgnGame.headers['FEN'];
      final startPos = fenHeader != null
          ? Chess.fromSetup(Setup.parseFen(fenHeader))
          : Chess.initial;

      // Play through mainline to get final position
      Position currentPos = startPos;
      for (final node in pgnGame.moves.mainline()) {
        final move = currentPos.parseSan(node.san);
        if (move == null) break;
        currentPos = currentPos.play(move);
      }

      final finalFen = currentPos.fen;
      final whiteName = (pgnGame.headers['White'] ?? 'White').trim();
      final blackName = (pgnGame.headers['Black'] ?? 'Black').trim();
      final whiteElo =
          int.tryParse(pgnGame.headers['WhiteElo']?.toString() ?? '') ?? 0;
      final blackElo =
          int.tryParse(pgnGame.headers['BlackElo']?.toString() ?? '') ?? 0;
      final whiteFed = pgnGame.headers['WhiteFed']?.toString() ?? '';
      final blackFed = pgnGame.headers['BlackFed']?.toString() ?? '';
      final whiteTitle = pgnGame.headers['WhiteTitle']?.toString() ?? '';
      final blackTitle = pgnGame.headers['BlackTitle']?.toString() ?? '';
      final whiteFideId = int.tryParse(
        pgnGame.headers['WhiteFideId']?.toString() ?? '',
      );
      final blackFideId = int.tryParse(
        pgnGame.headers['BlackFideId']?.toString() ?? '',
      );

      setState(() {
        _analysisPgnOverride = rawPgn;
        _analysisPgnStartFen = finalFen;
        _analysisWhiteName = whiteName.isNotEmpty ? whiteName : 'White';
        _analysisBlackName = blackName.isNotEmpty ? blackName : 'Black';
      });

      // Load FINAL FEN into editor
      ref.read(boardEditorProvider.notifier).loadFen(finalFen);

      if (!mounted) return;

      // If there are moves, we go straight to analysis
      if (pgnGame.moves.children.isNotEmpty) {
        final timestamp = DateTime.now().millisecondsSinceEpoch;
        final whitePlayer = PlayerCard(
          name: _analysisWhiteName,
          federation: whiteFed,
          title: whiteTitle,
          rating: whiteElo,
          countryCode: whiteFed,
          team: null,
          fideId: whiteFideId,
        );

        final blackPlayer = PlayerCard(
          name: _analysisBlackName,
          federation: blackFed,
          title: blackTitle,
          rating: blackElo,
          countryCode: blackFed,
          team: null,
          fideId: blackFideId,
        );

        final game = GamesTourModel(
          gameId: 'editor_$timestamp',
          source: GameSource.boardEditor,
          whitePlayer: whitePlayer,
          blackPlayer: blackPlayer,
          whiteTimeDisplay: '--:--',
          blackTimeDisplay: '--:--',
          whiteClockCentiseconds: 0,
          blackClockCentiseconds: 0,
          gameStatus: GameStatus.fromString(pgnGame.headers['Result']),
          roundId: pgnGame.headers['Round'] ?? 'board_editor',
          tourId: pgnGame.headers['Event'] ?? 'board_editor',
          pgn: rawPgn,
          eco: pgnGame.headers['ECO'],
          openingName: pgnGame.headers['Opening'],
        );

        ref.read(chessboardViewFromProviderNew.notifier).state =
            ChessboardView.tour;

        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ChessBoardScreenNew(
              currentIndex: 0,
              games: [game],
              viewSource: ChessboardView.tour,
              showGamebaseButton: false,
              disableGamebaseOverlayByDefault: true,
            ),
          ),
        );
      } else {
        _showSnack('Loaded position from PGN');
      }
    } catch (e) {
      _showSnack(
        'Failed to parse PGN',
        backgroundColor: kRedColor.withValues(alpha: 0.9),
      );
    }
  }

  void _copyFen() {
    final fen = ref.read(boardEditorProvider).fullFen;
    Clipboard.setData(ClipboardData(text: fen));
    HapticFeedback.lightImpact();
    showAppSnack(context, 'FEN copied');
  }

  Widget _buildTopControls() {
    final editorState = ref.watch(boardEditorProvider);
    return _TopControls(
      editorState: editorState,
      onReset: () {
        HapticFeedback.mediumImpact();
        setState(_clearPgnOverride);
        ref.read(boardEditorProvider.notifier).reset();
      },
      onClear: () {
        HapticFeedback.mediumImpact();
        setState(_clearPgnOverride);
        ref.read(boardEditorProvider.notifier).clear();
      },
      onSideToMove: (side) {
        HapticFeedback.selectionClick();
        setState(_clearPgnOverride);
        ref.read(boardEditorProvider.notifier).setSideToMove(side);
      },
      onToggleCastling:
          ({
            bool? whiteKingside,
            bool? whiteQueenside,
            bool? blackKingside,
            bool? blackQueenside,
          }) {
            HapticFeedback.selectionClick();
            setState(_clearPgnOverride);
            ref
                .read(boardEditorProvider.notifier)
                .toggleCastling(
                  whiteKingside: whiteKingside,
                  whiteQueenside: whiteQueenside,
                  blackKingside: blackKingside,
                  blackQueenside: blackQueenside,
                );
          },
    );
  }

  Widget _buildPieceTray(double squareSize) {
    final editorState = ref.watch(boardEditorProvider);
    final boardSettingsAsync = ref.watch(boardSettingsProviderNew);
    final boardSettings =
        boardSettingsAsync.valueOrNull ?? const BoardSettingsNew();
    return _PieceTray(
      pieceAssets: boardSettings.pieceAssets,
      squareSize: squareSize,
      selectedPiece: editorState.selectedPiece,
      isDeleteMode: editorState.isDeleteMode,
      onSelectPiece: (piece) {
        HapticFeedback.selectionClick();
        setState(_clearPgnOverride);
        ref.read(boardEditorProvider.notifier).selectPiece(piece);
      },
      onToggleDeleteMode: () {
        HapticFeedback.selectionClick();
        setState(_clearPgnOverride);
        ref.read(boardEditorProvider.notifier).toggleDeleteMode();
      },
      onDeleteLongPress: () {
        HapticFeedback.heavyImpact();
        setState(_clearPgnOverride);
        ref.read(boardEditorProvider.notifier).clear();
      },
      onFlipBoard: () {
        HapticFeedback.mediumImpact();
        Telemetry.log(TelemetryEvents.boardFlipped, {'method': 'editor'});
        ref.read(boardEditorProvider.notifier).flipBoard();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: e2eKey(E2eIds.boardEditorRoot),
      backgroundColor: context.colors.background,
      body: SafeArea(
        child: Column(
          children: [
            _buildAppBar(),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isTablet = ResponsiveHelper.isTablet;
                  final sideBySide = BoardWorkspaceLayout.usesSideBySide(
                    constraints.biggest,
                    boardChrome: 20.sp,
                    verticalChrome: 160.sp,
                  );

                  if (sideBySide) {
                    return _buildTabletLandscapeLayout(constraints);
                  } else if (isTablet) {
                    return _buildTabletPortraitLayout(constraints);
                  } else {
                    return _buildPhoneLayout(constraints);
                  }
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Phone layout — unchanged from original.
  Widget _buildPhoneLayout(BoxConstraints constraints) {
    final editorState = ref.watch(boardEditorProvider);
    final boardSettingsAsync = ref.watch(boardSettingsProviderNew);
    final boardSettings =
        boardSettingsAsync.valueOrNull ?? const BoardSettingsNew();
    final boardWidth = constraints.maxWidth;
    final squareSize = boardWidth / 8;
    final evalBarWidth = 20.sp;

    return Column(
      children: [
        _buildTopControls(),
        // The board takes the full width, as it always has; only on a phone
        // too short for it and everything under it does it give way,
        // shrinking (centred) so the tray, the FEN and the paste actions stay
        // on screen instead of being cut off at the bottom.
        Flexible(
          child: LayoutBuilder(
            builder: (context, box) {
              // Bounded by the height alone, not height plus the eval bar:
              // the bar slides in over a few frames, and the board must fit
              // through every one of them.
              final available = box.maxHeight < boardWidth
                  ? box.maxHeight
                  : boardWidth;
              return SizedBox(
                width: available,
                child: _BoardWithEvalBar(
                  editorState: editorState,
                  boardSettings: boardSettings,
                  availableWidth: available,
                  evalBarWidth: evalBarWidth,
                  showEval: editorState.isEvaluatable,
                ),
              );
            },
          ),
        ),
        _buildPieceTray(squareSize),
        _FenBar(fen: editorState.fullFen, onCopy: _copyFen),
        _ActionRow(onPasteFen: _pasteFen, onPastePgn: _pastePgn),
      ],
    );
  }

  /// Tablet landscape — board+tray on the left, controls+fen+actions on the right.
  Widget _buildTabletLandscapeLayout(BoxConstraints constraints) {
    final editorState = ref.watch(boardEditorProvider);
    final boardSettingsAsync = ref.watch(boardSettingsProviderNew);
    final boardSettings =
        boardSettingsAsync.valueOrNull ?? const BoardSettingsNew();
    final evalBarWidth = 20.sp;
    // Tray total vertical overhead: 2 rows × (boardSize/8)*0.9 = boardSize*0.225,
    // plus tray vertical padding (16.h) + tray row gap (4.h). Add a small safety
    // margin so subpixel rounding never overflows.
    final trayOverhead = 20.h + 4.h;

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 12.sp, vertical: 8.sp),
      child: LayoutBuilder(
        builder: (context, inner) {
          // Compute the largest square board that fits both height and width.
          final maxBoardFromHeight = ((inner.maxHeight - trayOverhead) / 1.225)
              .clamp(0.0, double.infinity);
          // Reserve at least 280px on the right for controls + fen + actions.
          final maxBoardFromWidth =
              (inner.maxWidth - 12.sp - 280.0 - evalBarWidth).clamp(
                0.0,
                double.infinity,
              );
          final fold = AdaptiveWindow.verticalFoldOf(context);
          final foldWidth = fold?.leadingExtentFrom(12.sp);
          final widthBudget = foldWidth == null
              ? maxBoardFromWidth
              : (foldWidth - evalBarWidth).clamp(1.0, maxBoardFromWidth);
          final boardSize =
              (maxBoardFromHeight < widthBudget
                      ? maxBoardFromHeight
                      : widthBudget)
                  .clamp(1.0, double.infinity)
                  .toDouble();
          final boardColumnWidth = boardSize + evalBarWidth;
          final columnGap = fold?.trailingStart == null
              ? 12.sp
              : (fold!.trailingStart! - 12.sp - boardColumnWidth).clamp(
                  12.sp,
                  double.infinity,
                );
          final squareSize = boardSize / 8;

          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Left column: board + piece tray
              SizedBox(
                width: boardColumnWidth,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _BoardWithEvalBar(
                      editorState: editorState,
                      boardSettings: boardSettings,
                      availableWidth: boardColumnWidth,
                      evalBarWidth: evalBarWidth,
                      showEval: editorState.isEvaluatable,
                    ),
                    _buildPieceTray(squareSize),
                  ],
                ),
              ),
              SizedBox(width: columnGap),
              // Right column: controls, FEN, actions
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildTopControls(),
                    const Spacer(),
                    _FenBar(fen: editorState.fullFen, onCopy: _copyFen),
                    _ActionRow(onPasteFen: _pasteFen, onPastePgn: _pastePgn),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Tablet portrait — centered column with constrained width.
  Widget _buildTabletPortraitLayout(BoxConstraints constraints) {
    final editorState = ref.watch(boardEditorProvider);
    final boardSettingsAsync = ref.watch(boardSettingsProviderNew);
    final boardSettings =
        boardSettingsAsync.valueOrNull ?? const BoardSettingsNew();
    final contentMaxWidth = (constraints.maxWidth * 0.85).clamp(0.0, 720.0);
    final evalBarWidth = 20.sp;
    // Same tray overhead reasoning as landscape.
    final trayOverhead = 20.h + 4.h;

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: contentMaxWidth),
        child: Column(
          children: [
            _buildTopControls(),
            Expanded(
              child: LayoutBuilder(
                builder: (context, inner) {
                  final maxBoardFromHeight =
                      ((inner.maxHeight - trayOverhead) / 1.225).clamp(
                        0.0,
                        double.infinity,
                      );
                  final maxBoardFromWidth = inner.maxWidth;
                  final boardSize =
                      (maxBoardFromHeight < maxBoardFromWidth
                              ? maxBoardFromHeight
                              : maxBoardFromWidth)
                          .clamp(1.0, double.infinity)
                          .toDouble();
                  final squareSize = boardSize / 8;
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: boardSize,
                          child: _BoardWithEvalBar(
                            editorState: editorState,
                            boardSettings: boardSettings,
                            availableWidth: boardSize,
                            evalBarWidth: evalBarWidth,
                            showEval: editorState.isEvaluatable,
                          ),
                        ),
                        SizedBox(
                          width: boardSize,
                          child: _buildPieceTray(squareSize),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            _FenBar(fen: editorState.fullFen, onCopy: _copyFen),
            _ActionRow(onPasteFen: _pasteFen, onPastePgn: _pastePgn),
          ],
        ),
      ),
    );
  }

  Widget _buildAppBar() {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 4.h),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            icon: Icon(
              Icons.arrow_back_ios_new_rounded,
              color: context.colors.textPrimary,
              size: 20.sp,
            ),
          ),
          // Shrinks rather than cutting a word when a large text size meets
          // a narrow phone: the bar also carries My Space and Analyze.
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                'Board Editor',
                maxLines: 1,
                style: AppTypography.textLgMedium.copyWith(
                  color: context.colors.textPrimary,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ),
          const _AddToSpaceButton(),
          SizedBox(width: 4.w),
          // The pill stays 34.h to sit level with the title, but the tap
          // target is a 44dp band around it, announced as a button (the
          // bare GestureDetector read as plain text to screen readers).
          Semantics(
            button: true,
            label: 'Analyze',
            onTap: _onDone,
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _onDone,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Center(
                  widthFactor: 1,
                  child: Container(
                    key: e2eKey(E2eIds.boardEditorDoneButton),
                    // 6.h + the 22.h line box of textSmBold + 6.h = 34.h,
                    // which is ExplorerViewToggle's compact height — the size
                    // the Board workspace uses for a control living in a
                    // header. At 8.h it came out 38 and stood a full 12 taller
                    // than the title beside it, which is what read as
                    // oversized.
                    padding: EdgeInsets.symmetric(
                      horizontal: 14.w,
                      vertical: 6.h,
                    ),
                    // The one primary action here, so it wears the app's
                    // primary button: brand fill with inkOnAccent, same as
                    // Apply in the game filter dialog. Not an inverted white
                    // slab.
                    decoration: BoxDecoration(
                      color: kPrimaryColor,
                      borderRadius: BorderRadius.circular(10.br),
                    ),
                    child: Text(
                      'Analyze',
                      style: AppTypography.textSmBold.copyWith(
                        color: context.colors.inkOnAccent,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          // 8.w here + the row's own 8.w puts the button's right edge 16.w from
          // the screen, the same gutter _TopControls and _ActionRow use. At
          // 4.w it hung 4 further right than every row beneath it.
          SizedBox(width: 8.w),
        ],
      ),
    );
  }
}

/// Why [editorState] cannot be analyzed or saved, or null when it can: both
/// kings on the board and a legal position.
String? boardEditorValidationError(BoardEditorState editorState) {
  bool hasWhiteKing = false;
  bool hasBlackKing = false;
  for (final piece in editorState.pieces.values) {
    if (piece.role == Role.king) {
      if (piece.color == Side.white) hasWhiteKing = true;
      if (piece.color == Side.black) hasBlackKing = true;
    }
  }
  if (!hasWhiteKing || !hasBlackKing) {
    return 'Position must include both kings before analysis.';
  }

  try {
    final setup = Setup.parseFen(editorState.fullFen);
    Chess.fromSetup(setup);
  } catch (_) {
    return 'Illegal position. Check king safety, side to move, and castling rights.';
  }
  return null;
}

// ---------------------------------------------------------------------------
// Add to My Space
// ---------------------------------------------------------------------------

/// Saves the position on the board to My Space: as the catalogue opening it
/// is (it then sits with the other openings), else as a custom position.
/// An illegal setup answers with the same message Analyze gives.
class _AddToSpaceButton extends ConsumerWidget {
  const _AddToSpaceButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fen = ref.watch(boardEditorProvider.select((s) => s.fullFen));
    final index = ref.watch(ecoPositionIndexProvider).valueOrNull;
    final draft = boardEditorSpaceDraft(fen, index);
    final inSpace =
        draft != null && ref.watch(spaceShortcutExistsProvider(draft.key));
    if (!inSpace) return const SizedBox.shrink();
    final ink = context.colors.textPrimary;
    return Semantics(
      button: true,
      label: inSpace ? 'Remove from My Space' : 'Add position to My Space',
      excludeSemantics: true,
      child: GestureDetector(
        key: const ValueKey('board_editor_space_button'),
        behavior: HitTestBehavior.opaque,
        onTap: () async {
          final error = boardEditorValidationError(
            ref.read(boardEditorProvider),
          );
          if (error != null) {
            showAppSnack(context, error);
            return;
          }
          await toggleSpaceShortcut(context: context, ref: ref, draft: draft);
        },
        child: SizedBox.square(
          dimension: 44,
          child: Center(
            child: FeedGlyph(
              inSpace ? FeedGlyphs.mySpaceAdded : FeedGlyphs.mySpaceAdd,
              width: 22,
              height: 22,
              color: ink,
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Board + Eval Bar
// ---------------------------------------------------------------------------
class _BoardWithEvalBar extends ConsumerWidget {
  final BoardEditorState editorState;
  final BoardSettingsNew boardSettings;
  final double availableWidth;
  final double evalBarWidth;
  final bool showEval;

  const _BoardWithEvalBar({
    required this.editorState,
    required this.boardSettings,
    required this.availableWidth,
    required this.evalBarWidth,
    required this.showEval,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    double? evaluation;
    int? mate;
    bool isEvaluating = false;
    final fen = editorState.fullFen;

    if (showEval) {
      final evalAsync = ref.watch(
        gameCardEvalWithStockfishFallbackProvider(fen),
      );
      evalAsync.when(
        data: (cloud) {
          final pv = cloud.pvs.firstOrNull;
          if (pv != null) {
            final normalized = _normalizePvToWhitePerspective(pv);
            evaluation = normalized.eval;
            if (normalized.isMate && normalized.mate != 0) {
              mate = normalized.mate;
            }
          }
        },
        loading: () => isEvaluating = true,
        error: (_, __) {},
      );
    }

    return SingleMotionBuilder(
      motion: CupertinoMotion.snappy(),
      value: showEval ? 1.0 : 0.0,
      builder: (context, animVal, _) {
        final clamped = animVal.clamp(0.0, 1.0);
        final currentEvalWidth = evalBarWidth * clamped;
        final boardSize = availableWidth - currentEvalWidth;

        return Row(
          children: [
            if (clamped > 0.01)
              SizedBox(
                width: currentEvalWidth,
                height: boardSize,
                child: Opacity(
                  opacity: clamped,
                  child: EvaluationBarWidget(
                    key: e2eKey(E2eIds.boardEvalBar),
                    width: currentEvalWidth,
                    height: boardSize,
                    evaluation: evaluation,
                    mate: mate,
                    isEvaluating: isEvaluating,
                    isFlipped: editorState.orientation == Side.black,
                    isWhiteToMove: editorState.sideToMove == Side.white,
                    positionKey: fen,
                  ),
                ),
              ),
            _EditorTapWrapper(
              boardSize: boardSize,
              orientation: editorState.orientation,
              pointerMode: editorState.pointerMode,
              onTapSquare: (square) {
                ref.read(boardEditorProvider.notifier).onTapSquare(square);
              },
              child: ChessboardEditor(
                size: boardSize,
                orientation: editorState.orientation,
                pieces: editorState.pieces,
                pointerMode: editorState.pointerMode,
                // chessground v10: squareHighlights is a plain Map (was IMap).
                squareHighlights: editorState.selectedDragSquare != null
                    ? {
                        editorState.selectedDragSquare!: SquareHighlight(
                          details: boardSettings.colorScheme.selected,
                        ),
                      }
                    : const {},
                settings: ChessboardSettings(
                  colorScheme: boardSettings.colorScheme,
                  pieceAssets: boardSettings.pieceAssets,
                  enableCoordinates: true,
                  dragFeedbackScale: 2.0,
                  dragFeedbackOffset: const Offset(0.0, -1.0),
                ),
                onEditedSquare: (square) {
                  ref.read(boardEditorProvider.notifier).onEditedSquare(square);
                },
                onDroppedPiece: (origin, dest, piece) {
                  ref
                      .read(boardEditorProvider.notifier)
                      .onDroppedPiece(origin, dest, piece);
                },
                onDiscardedPiece: (square) {
                  ref
                      .read(boardEditorProvider.notifier)
                      .onDiscardedPiece(square);
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Tap-to-move wrapper
// ---------------------------------------------------------------------------
class _EditorTapWrapper extends StatefulWidget {
  final double boardSize;
  final Side orientation;
  final EditorPointerMode pointerMode;
  final void Function(Square square) onTapSquare;
  final Widget child;

  const _EditorTapWrapper({
    required this.boardSize,
    required this.orientation,
    required this.pointerMode,
    required this.onTapSquare,
    required this.child,
  });

  @override
  State<_EditorTapWrapper> createState() => _EditorTapWrapperState();
}

class _EditorTapWrapperState extends State<_EditorTapWrapper> {
  Offset? _pointerDownPos;

  Square? _offsetToSquare(Offset offset) {
    final squareSize = widget.boardSize / 8;
    final x = (offset.dx / squareSize).floor();
    final y = (offset.dy / squareSize).floor();
    final orientX = widget.orientation == Side.black ? 7 - x : x;
    final orientY = widget.orientation == Side.black ? y : 7 - y;
    if (orientX >= 0 && orientX <= 7 && orientY >= 0 && orientY <= 7) {
      return Square.fromCoords(File(orientX), Rank(orientY));
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (event) {
        if (widget.pointerMode == EditorPointerMode.drag) {
          _pointerDownPos = event.localPosition;
        }
      },
      onPointerUp: (event) {
        final downPos = _pointerDownPos;
        _pointerDownPos = null;
        if (downPos == null || widget.pointerMode != EditorPointerMode.drag) {
          return;
        }
        // Only treat as tap if pointer didn't move much (not a drag)
        final delta = (event.localPosition - downPos).distance;
        if (delta > widget.boardSize / 8 * 0.5) return;
        final square = _offsetToSquare(event.localPosition);
        if (square != null) {
          widget.onTapSquare(square);
        }
      },
      onPointerCancel: (_) => _pointerDownPos = null,
      child: widget.child,
    );
  }
}

({double eval, bool isMate, int mate}) _normalizePvToWhitePerspective(Pv pv) {
  // Card sources already speak White's perspective (see the progress bar);
  // per the live-eval contract, never flip on whitePerspective:false.
  final isMate = pv.isMate && pv.mate != null;
  final normalizedMate = pv.mate ?? 0;
  final normalizedEval = pv.cp / 100.0;
  return (eval: normalizedEval, isMate: isMate, mate: normalizedMate);
}

// ---------------------------------------------------------------------------
// Top Controls
// ---------------------------------------------------------------------------
class _TopControls extends StatelessWidget {
  final BoardEditorState editorState;
  final VoidCallback onReset;
  final VoidCallback onClear;
  final void Function(Side) onSideToMove;
  final void Function({
    bool? whiteKingside,
    bool? whiteQueenside,
    bool? blackKingside,
    bool? blackQueenside,
  })
  onToggleCastling;

  const _TopControls({
    required this.editorState,
    required this.onReset,
    required this.onClear,
    required this.onSideToMove,
    required this.onToggleCastling,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 8.h),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Row 1: Reset, Clear, Side-to-move
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8.w,
            runSpacing: 8.h,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _SmallButton(label: 'Reset', onTap: onReset),
              _SmallButton(label: 'Clear', onTap: onClear),
              _SideToMoveToggle(
                sideToMove: editorState.sideToMove,
                onChanged: onSideToMove,
              ),
            ],
          ),
          SizedBox(height: 8.h),
          // Row 2: Castling checkboxes
          _CastlingRow(
            editorState: editorState,
            onToggleCastling: onToggleCastling,
          ),
        ],
      ),
    );
  }
}

/// Secondary action: a recessed trough with a hairline, the same surface the
/// Explorer uses for every non-primary control. It used to be a solid white
/// slab, which outweighed Analyze and belonged to no other screen.
class _SmallButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _SmallButton({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 8.h),
        decoration: BoxDecoration(
          color: context.colors.surfaceRecessed,
          borderRadius: BorderRadius.circular(10.br),
          border: Border.all(color: context.colors.divider),
        ),
        child: Text(
          label,
          style: AppTypography.textSmMedium.copyWith(
            color: context.colors.textPrimary,
          ),
        ),
      ),
    );
  }
}

class _SideToMoveToggle extends StatelessWidget {
  final Side sideToMove;
  final void Function(Side) onChanged;

  const _SideToMoveToggle({required this.sideToMove, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _SideOption(
          label: '\u2659', // White pawn
          isSelected: sideToMove == Side.white,
          onTap: () => onChanged(Side.white),
        ),
        SizedBox(width: 4.w),
        _SideOption(
          // Black pawn. U+265F is the one chess symbol in the emoji set;
          // U+FE0E pins the text glyph so iOS never swaps in the emoji.
          label: '\u265F\uFE0E',
          isSelected: sideToMove == Side.black,
          onTap: () => onChanged(Side.black),
        ),
      ],
    );
  }
}

class _SideOption extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _SideOption({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 36.h,
        height: 36.h,
        decoration: BoxDecoration(
          color: isSelected
              ? context.colors.textPrimary
              : context.colors.surfaceRecessed,
          borderRadius: BorderRadius.circular(8.br),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 20.f,
              color: isSelected
                  ? context.colors.background
                  : context.colors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

class _CastlingRow extends StatelessWidget {
  final BoardEditorState editorState;
  final void Function({
    bool? whiteKingside,
    bool? whiteQueenside,
    bool? blackKingside,
    bool? blackQueenside,
  })
  onToggleCastling;

  const _CastlingRow({
    required this.editorState,
    required this.onToggleCastling,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 4.w,
      runSpacing: 4.h,
      children: [
        _CastlingCheck(
          label: '\u2654 O-O',
          value: editorState.whiteKingsideCastle,
          enabled: editorState.canCastle((Side.white, CastlingSide.king)),
          onChanged: (v) => onToggleCastling(whiteKingside: v),
        ),
        _CastlingCheck(
          label: '\u2654 O-O-O',
          value: editorState.whiteQueensideCastle,
          enabled: editorState.canCastle((Side.white, CastlingSide.queen)),
          onChanged: (v) => onToggleCastling(whiteQueenside: v),
        ),
        _CastlingCheck(
          label: '\u265A O-O',
          value: editorState.blackKingsideCastle,
          enabled: editorState.canCastle((Side.black, CastlingSide.king)),
          onChanged: (v) => onToggleCastling(blackKingside: v),
        ),
        _CastlingCheck(
          label: '\u265A O-O-O',
          value: editorState.blackQueensideCastle,
          enabled: editorState.canCastle((Side.black, CastlingSide.queen)),
          onChanged: (v) => onToggleCastling(blackQueenside: v),
        ),
      ],
    );
  }
}

class _CastlingCheck extends StatelessWidget {
  final String label;
  final bool value;

  /// False when the king or that rook is not in place: the right can't be on.
  final bool enabled;
  final void Function(bool) onChanged;

  const _CastlingCheck({
    required this.label,
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: enabled ? () => onChanged(!value) : null,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 20.sp,
            height: 20.sp,
            child: Checkbox(
              value: value,
              onChanged: enabled ? (v) => onChanged(v ?? false) : null,
              activeColor: context.colors.textPrimary,
              checkColor: context.colors.background,
              // An unchecked box must still read as a box (3:1) on paper.
              side: BorderSide(color: context.textInk(enabled ? 0.5 : 0.2)),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
            ),
          ),
          SizedBox(width: 4.w),
          Text(
            label,
            style: AppTypography.textXsMedium.copyWith(
              color: context.colors.textPrimary.withValues(
                alpha: enabled ? 0.85 : 0.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Piece Tray
// ---------------------------------------------------------------------------
class _PieceTray extends StatelessWidget {
  final PieceAssets pieceAssets;
  final double squareSize;
  final Piece? selectedPiece;
  final bool isDeleteMode;
  final void Function(Piece?) onSelectPiece;
  final VoidCallback onToggleDeleteMode;
  final VoidCallback onDeleteLongPress;
  final VoidCallback onFlipBoard;

  const _PieceTray({
    required this.pieceAssets,
    required this.squareSize,
    required this.selectedPiece,
    required this.isDeleteMode,
    required this.onSelectPiece,
    required this.onToggleDeleteMode,
    required this.onDeleteLongPress,
    required this.onFlipBoard,
  });

  static const _whiteRoles = [
    Role.king,
    Role.queen,
    Role.rook,
    Role.bishop,
    Role.knight,
    Role.pawn,
  ];
  static const _blackRoles = [
    Role.king,
    Role.queen,
    Role.rook,
    Role.bishop,
    Role.knight,
    Role.pawn,
  ];

  @override
  Widget build(BuildContext context) {
    final trayPieceSize = squareSize * 0.9;

    return Container(
      width: double.infinity,
      color: _kTrayGrey,
      padding: EdgeInsets.symmetric(vertical: 8.h, horizontal: 8.w),
      child: Column(
        children: [
          // White pieces row
          Row(
            children: [
              // Delete button
              _TrayActionButton(
                icon: Icons.delete_outline_rounded,
                isActive: isDeleteMode,
                onTap: onToggleDeleteMode,
                onLongPress: onDeleteLongPress,
                size: trayPieceSize,
              ),
              SizedBox(width: 4.w),
              ..._whiteRoles.map((role) {
                final piece = Piece(color: Side.white, role: role);
                return _TrayPiece(
                  piece: piece,
                  pieceAssets: pieceAssets,
                  size: trayPieceSize,
                  isSelected:
                      !isDeleteMode &&
                      selectedPiece?.color == Side.white &&
                      selectedPiece?.role == role,
                  onTap: () => onSelectPiece(piece),
                );
              }),
            ],
          ),
          SizedBox(height: 4.h),
          // Black pieces row
          Row(
            children: [
              // Flip button
              _TrayActionButton(
                icon: Icons.swap_vert_rounded,
                isActive: false,
                onTap: onFlipBoard,
                size: trayPieceSize,
              ),
              SizedBox(width: 4.w),
              ..._blackRoles.map((role) {
                final piece = Piece(color: Side.black, role: role);
                return _TrayPiece(
                  piece: piece,
                  pieceAssets: pieceAssets,
                  size: trayPieceSize,
                  isSelected:
                      !isDeleteMode &&
                      selectedPiece?.color == Side.black &&
                      selectedPiece?.role == role,
                  onTap: () => onSelectPiece(piece),
                );
              }),
            ],
          ),
        ],
      ),
    );
  }
}

/// The piece tray's surface: a mid grey both piece colours stand out on,
/// in either theme. The tray does not follow the app theme, so neither do
/// the marks drawn on it.
const Color _kTrayGrey = Color(0xFFA1ADAE);

/// Ink for the tray's own controls (delete, flip): about 5:1 on the tray.
const Color _kTrayInk = Color(0xFF263032);

/// The tray's light ink, on an active control's [_kTrayInk] fill.
const Color _kTrayInkInverse = Color(0xFFF4FAF9);

class _TrayActionButton extends StatelessWidget {
  final IconData icon;
  final bool isActive;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final double size;

  const _TrayActionButton({
    required this.icon,
    required this.isActive,
    required this.onTap,
    this.onLongPress,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: isActive ? _kTrayInk : Colors.transparent,
          borderRadius: BorderRadius.circular(6.br),
        ),
        child: Center(
          child: Icon(
            icon,
            // The tray is a fixed grey in both themes, so its controls take
            // the tray's own inks rather than theme tokens: idle dark ink
            // (about 5:1), active the same ink as a fill under light ink.
            color: isActive ? _kTrayInkInverse : _kTrayInk,
            size: size * 0.6,
          ),
        ),
      ),
    );
  }
}

class _TrayPiece extends StatelessWidget {
  final Piece piece;
  final PieceAssets pieceAssets;
  final double size;
  final bool isSelected;
  final VoidCallback onTap;

  const _TrayPiece({
    required this.piece,
    required this.pieceAssets,
    required this.size,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Draggable<Piece>(
          data: piece,
          feedback: PieceDragFeedback(
            piece: piece,
            squareSize: size,
            pieceAssets: pieceAssets,
          ),
          childWhenDragging: Opacity(
            opacity: 0.3,
            child: PieceWidget(
              piece: piece,
              size: size,
              pieceAssets: pieceAssets,
            ),
          ),
          child: Container(
            decoration: BoxDecoration(
              color: isSelected
                  ? context.colors.textPrimary.withValues(alpha: 0.3)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(6.br),
              border: isSelected
                  ? Border.all(
                      color: context.colors.textPrimary.withValues(alpha: 0.6),
                      width: 1.5,
                    )
                  : null,
            ),
            child: PieceWidget(
              piece: piece,
              size: size,
              pieceAssets: pieceAssets,
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// FEN Bar
// ---------------------------------------------------------------------------
class _FenBar extends StatelessWidget {
  final String fen;
  final VoidCallback onCopy;

  const _FenBar({required this.fen, required this.onCopy});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: context.colors.surfaceRecessed,
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
      child: Row(
        children: [
          Expanded(
            child: Text(
              fen,
              style: AppTypography.textXsRegular.copyWith(
                color: context.colors.textPrimary.withValues(alpha: 0.85),
                fontFamily: 'monospace',
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          SizedBox(width: 8.w),
          GestureDetector(
            onTap: onCopy,
            child: Icon(
              Icons.copy_rounded,
              color: context.colors.textPrimary.withValues(alpha: 0.7),
              size: 18.sp,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Action Row
// ---------------------------------------------------------------------------
class _ActionRow extends StatelessWidget {
  final VoidCallback onPasteFen;
  final VoidCallback onPastePgn;

  const _ActionRow({required this.onPasteFen, required this.onPastePgn});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 12.h),
      child: Row(
        children: [
          Expanded(
            child: _ActionButton(label: 'Paste FEN', onTap: onPasteFen),
          ),
          SizedBox(width: 12.w),
          Expanded(
            child: _ActionButton(label: 'Paste PGN', onTap: onPastePgn),
          ),
        ],
      ),
    );
  }
}

/// Same secondary treatment as [_SmallButton]. The 24.br pill it used to be
/// was a radius no other control in the app uses.
class _ActionButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _ActionButton({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 12.h),
        decoration: BoxDecoration(
          color: context.colors.surfaceRecessed,
          borderRadius: BorderRadius.circular(10.br),
          border: Border.all(color: context.colors.divider),
        ),
        child: Center(
          child: Text(
            label,
            style: AppTypography.textSmMedium.copyWith(
              color: context.colors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// FEN extraction (clipboard → loadable FEN)
// ---------------------------------------------------------------------------

/// Pull the first valid FEN out of arbitrary clipboard text.
///
/// Order: trimmed verbatim → PGN `[FEN "..."]` tag → quoted/labeled wrapper →
/// scan for any 8-rank board substring with up to 7 trailing fields, trying
/// progressively shorter tail-token windows for each match.
String? _extractFen(String input) {
  final trimmed = input.trim();
  if (_isValidFen(trimmed)) return trimmed;

  final pgnMatch = RegExp(r'\[\s*FEN\s+"([^"]+)"\s*\]').firstMatch(input);
  if (pgnMatch != null) {
    final inside = pgnMatch.group(1)!.trim();
    if (_isValidFen(inside)) return inside;
  }

  final unwrapped = _stripFenWrappers(trimmed);
  if (unwrapped != trimmed && _isValidFen(unwrapped)) return unwrapped;

  // Find any 8-rank board pattern in the input, optionally followed by
  // pockets and up to 7 space-or-underscore-separated tail fields.
  final boardPattern = RegExp(
    r'[rnbqkpRNBQKP1-8]+(?:/[rnbqkpRNBQKP1-8]+){7}'
    r'(?:\[[^\]]*\])?'
    r'(?:[\s_]+[^\s_]+){0,7}',
  );
  for (final match in boardPattern.allMatches(input)) {
    final candidate = match.group(0)!.trim();
    if (_isValidFen(candidate)) return candidate;
    final tokens = candidate.split(RegExp(r'[\s_]+'));
    for (var i = tokens.length - 1; i > 0; i--) {
      final reduced = tokens.take(i).join(' ');
      if (_isValidFen(reduced)) return reduced;
    }
  }

  return null;
}

bool _isValidFen(String text) {
  if (text.isEmpty) return false;
  try {
    Setup.parseFen(text);
    return true;
  } catch (_) {
    return false;
  }
}

String _stripFenWrappers(String s) {
  var current = s.trim();
  // Strip "FEN:" / "Position:" / "fen=" prefixes (case-insensitive).
  current = current.replaceFirst(
    RegExp(r'^\s*(?:FEN|Position|fen)\s*[:=]\s*', caseSensitive: false),
    '',
  );
  // Strip surrounding quotes / backticks layer by layer (handles
  // doubled-up wrappers like ``"..."``).
  while (current.length >= 2) {
    final first = current[0];
    final last = current[current.length - 1];
    final isMatchingPair =
        (first == '"' && last == '"') ||
        (first == "'" && last == "'") ||
        (first == '`' && last == '`');
    if (!isMatchingPair) break;
    current = current.substring(1, current.length - 1).trim();
  }
  return current;
}
