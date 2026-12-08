import 'dart:math' as math;

import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/screens/chessboard/notation/notation_token_builder.dart';
import 'package:chessever2/screens/chessboard/widgets/notation_move_chip.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_positions_provider.dart';
import 'package:chessever2/screens/collections/opening_event_card.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/discovery_common.dart'
    show DiscoverySectionHeader, DiscoveryType, discoveryType;
import 'package:chessever2/widgets/page_header_row.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/home_top_bar.dart'
    show HomeSearchFieldSurface, HomeTopBarMetrics;
import 'package:chessever2/widgets/search/opening_position_preview.dart'
    show openingAfterLine, openingLineEnd;
import 'package:chessever2/widgets/search/opening_search_suggestion.dart';
import 'package:chessever2/widgets/search/search_motion.dart';
import 'package:chessever2/widgets/search_mode/search_mode.dart'
    show SearchHeaderMetrics;
import 'package:chessever2/widgets/simple_search_bar.dart';
import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:motor/motor.dart';

/// One selection flow: play a line or look up a named opening.
class RepertoireOpeningPicker extends ConsumerStatefulWidget {
  const RepertoireOpeningPicker({super.key, this.initial})
    : followedEcoCodes = null;

  const RepertoireOpeningPicker.position({
    super.key,
    required Set<String> this.followedEcoCodes,
  }) : initial = null;

  final OpeningSearchSelection? initial;
  final Set<String>? followedEcoCodes;
  bool get savingPosition => followedEcoCodes != null;

  @override
  ConsumerState<RepertoireOpeningPicker> createState() =>
      _RepertoireOpeningPickerState();
}

typedef _MatchState = ({
  OpeningLineMatches lines,
  OpeningSearchSelection? selected,
  bool retained,
});

class _Ply {
  _Ply({
    required this.position,
    required this.matches,
    this.parent,
    this.move,
    this.san = '',
  });

  final Position position;
  final _Ply? parent;
  final Move? move;
  final String san;
  _MatchState matches;
  final children = <_Ply>[];
  late final int ply = (parent?.ply ?? -1) + 1;
  late final String path = parent == null
      ? ''
      : parent!.path.isEmpty
      ? move!.uci
      : '${parent!.path}/${move!.uci}';
}

typedef _NotationLine = ({List<_Ply> moves, int depth});

class _RepertoireOpeningPickerState
    extends ConsumerState<RepertoireOpeningPicker>
    with SingleTickerProviderStateMixin {
  static const _edgeOn = .5;
  static const _flipThreshold = .18;
  static const _flingThreshold = 600.0;

  /// How the board finishes a turn or falls back: one spring that keeps the
  /// finger's speed through the edge and lands flat without rocking.
  static const Motion _flipMotion = CupertinoMotion.smooth(
    duration: Duration(milliseconds: 380),
    snapToEnd: true,
  );

  late _Ply _root = _startLine();
  late _Ply _current = _root;
  final _notationScroll = ScrollController();
  final _search = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  Side _orientation = Side.white;

  /// The board's tilt in half turns: 0 lies flat, [_edgeOn] is edge-on and 1
  /// lies flat again with the other side in view. A finger tips it as far as
  /// the edge; letting go springs it over or back.
  late final _tilt = SingleMotionController(motion: _flipMotion, vsync: this)
    ..addListener(_onTilt);

  /// Whether the tilt is past the edge, where the far side is the one shown.
  bool _pastEdge = false;
  bool _returning = false;
  List<OpeningSearchSuggestion> _results = const [];
  late final ChessboardController _board;

  _Ply _startLine() => _Ply(
    position: Chess.initial,
    matches: (
      lines: OpeningLineMatches.empty(),
      selected: null,
      retained: false,
    ),
  );

  GameData get _game {
    final position = _current.position;
    return GameData(
      fen: position.fen,
      playerSide: position.turn == Side.white
          ? PlayerSide.white
          : PlayerSide.black,
      sideToMove: position.turn,
      validMoves: makeLegalMoves(position),
      lastMove: _current.move,
      kingSquareInCheck: position.isCheck
          ? position.board.kingOf(position.turn)
          : null,
    );
  }

  @override
  void initState() {
    super.initState();
    if (widget.initial case final opening?) _load(opening);
    _board = ChessboardController(game: _game);
  }

  @override
  void dispose() {
    _focus.dispose();
    _search.dispose();
    _scroll.dispose();
    _notationScroll.dispose();
    _board.dispose();
    _tilt.dispose();
    super.dispose();
  }

  void _append(Move move) {
    final previous = _current;
    final existing = previous.children
        .where((node) => node.move?.uci == move.uci)
        .firstOrNull;
    if (existing != null) {
      _current = existing;
      return;
    }
    final (position, san) = previous.position.makeSan(move);
    final lines = OpeningLineMatches.atPosition(position);
    final last = previous.matches;
    final next = _Ply(
      parent: previous,
      position: position,
      move: move,
      san: san,
      matches: lines.length > 0
          ? (lines: lines, selected: null, retained: false)
          : (lines: last.lines, selected: last.selected, retained: true),
    );
    if (!widget.savingPosition) previous.children.clear();
    previous.children.add(next);
    _current = next;
  }

  void _selectCurrent(OpeningSearchSelection opening) {
    _current.matches = (
      lines: _current.matches.lines,
      selected: opening,
      retained: _current.matches.retained,
    );
  }

  void _load(OpeningSearchSelection opening) {
    _resetLine();
    for (final san in opening.movePath) {
      final move = _current.position.parseSan(san);
      if (move == null) break;
      _append(move);
    }
    _selectCurrent(opening);
  }

  /// The side at the bottom of the board as it is drawn now.
  Side get _shownSide => _pastEdge ? _orientation.opposite : _orientation;

  void _onTilt() {
    final past = _tilt.value.abs() > _edgeOn;
    if (past == _pastEdge) return;
    setState(() => _pastEdge = past);
    // The moment the other side comes into view.
    if (past) HapticFeedback.lightImpact();
  }

  /// A finger takes the board. Past the edge the far side is already in
  /// view, so that turn counts and the tilt carries on from there.
  void _holdTilt() {
    final at = _tilt.value;
    _tilt.stop(canceled: true);
    if (!_pastEdge) return;
    setState(() {
      _orientation = _orientation.opposite;
      _pastEdge = false;
    });
    _tilt.value = (at - at.sign).clamp(-_edgeOn, _edgeOn);
  }

  /// Turns the board over at once: the screen reader's action, and every
  /// flip for a reader who asked for less motion.
  void _flipNow() {
    final next = _shownSide.opposite;
    _tilt.stop(canceled: true);
    setState(() {
      _orientation = next;
      _pastEdge = false;
    });
    _tilt.value = 0;
    HapticFeedback.lightImpact();
  }

  Future<void> _finishFlip(double velocity, double boardSize) async {
    final direction = velocity.abs() >= _flingThreshold
        ? velocity.sign
        : _tilt.value.abs() >= _flipThreshold
        ? _tilt.value.sign
        : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      if (direction == 0) {
        _tilt.value = 0;
      } else {
        _flipNow();
      }
      return;
    }
    try {
      await _tilt
          .animateTo(
            direction,
            // The finger's speed in half turns a second, held to what a
            // spring with no bounce lands without swinging past flat.
            withVelocity: (velocity / boardSize * _edgeOn).clamp(-4.0, 4.0),
          )
          .orCancel;
      if (!mounted || direction == 0) return;
      // Landed on the far side: it becomes the board's own, lying flat.
      setState(() {
        _orientation = _orientation.opposite;
        _pastEdge = false;
      });
      _tilt.value = 0;
    } on TickerCanceled {
      // A new drag took the board over, or the route closed.
    }
  }

  void _cancelFlip() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _tilt.value = 0;
    } else {
      _tilt.animateTo(0, withVelocity: 0);
    }
  }

  void _save(OpeningSearchSelection opening) {
    if (_returning) return;
    _returning = true;
    Navigator.of(context).pop(opening);
  }

  void _savePosition(OpeningSearchSuggestion? label) {
    if (_returning) return;
    _returning = true;
    final moves = _activeLine()
        .toList()
        .reversed
        .map((node) => node.san)
        .toList();
    Navigator.of(context).pop(
      RepertoirePosition(
        fen: _current.position.fen,
        title: label?.hierarchyLabel ?? 'Saved position',
        moves: moves,
      ),
    );
  }

  void _play(Move move, {bool? viaDragAndDrop}) {
    if (!_current.position.isLegal(move)) return;
    _focus.unfocus();
    setState(() {
      _search.clear();
      _results = const [];
      _append(move);
      _board.updatePosition(_game);
    });
    _revealLastOpeningMove();
  }

  void _revealLastOpeningMove() {
    if (widget.savingPosition) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _notationScroll.hasClients) {
        _notationScroll.jumpTo(_notationScroll.position.maxScrollExtent);
      }
    });
  }

  Iterable<_Ply> _activeLine() sync* {
    for (
      _Ply? move = _current;
      move != null && move.parent != null;
      move = move.parent
    ) {
      yield move;
    }
  }

  void _resetLine() {
    _root = _startLine();
    _current = _root;
  }

  void _jump(_Ply node) {
    _focus.unfocus();
    setState(() {
      _search.clear();
      _results = const [];
      _current = node;
      _board.updatePosition(_game, animate: false);
    });
  }

  // First moves played remain the main line; siblings at each fork are
  // rendered as separate, indented continuations in creation order.
  Iterable<_NotationLine> _notationLines() sync* {
    final pending = <({_Ply head, int depth})>[
      for (var i = _root.children.length - 1; i >= 0; i--)
        (head: _root.children[i], depth: i == 0 ? 0 : 1),
    ];
    while (pending.isNotEmpty) {
      final (head: head, depth: depth) = pending.removeLast();
      final moves = <_Ply>[];
      final variations = <_Ply>[];
      for (_Ply? move = head; move != null; move = move.children.firstOrNull) {
        moves.add(move);
        variations.addAll(move.children.skip(1));
      }
      yield (moves: moves, depth: depth);
      for (final variation in variations.reversed) {
        pending.add((head: variation, depth: depth + 1));
      }
    }
  }

  Widget _notationMove(
    _Ply move,
    int depth, {
    required bool first,
    required BoardSettingsNew settings,
  }) {
    final white = move.ply.isOdd;
    final number = (move.ply + 1) ~/ 2;
    final prefix = white
        ? '$number. '
        : first
        ? '$number... '
        : '';
    return NotationMoveChip(
      key: ValueKey('repertoire-ply:${move.path}'),
      token: NotationDisplayToken(
        type: NotationTokenType.move,
        text: '$prefix${move.san}',
        depth: depth,
      ),
      isCurrent: identical(move, _current),
      pieceAssets: settings.pieceAssets,
      onTap: () => _jump(move),
    );
  }

  Widget _notation(BoardSettingsNew settings) {
    if (!widget.savingPosition) {
      final moves = _notationLines().first.moves;
      return SingleChildScrollView(
        key: const ValueKey('repertoire-opening-notation'),
        controller: _notationScroll,
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (var i = 0; i < moves.length; i++)
              _notationMove(moves[i], 0, first: i == 0, settings: settings),
          ],
        ),
      );
    }
    return Column(
      key: const ValueKey('repertoire-position-notation'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final line in _notationLines())
          Padding(
            padding: EdgeInsetsDirectional.only(
              start: math.min(line.depth, 4) * 12.0,
              bottom: 4,
            ),
            child: Wrap(
              spacing: 2,
              runSpacing: 2,
              children: [
                for (var i = 0; i < line.moves.length; i++)
                  _notationMove(
                    line.moves[i],
                    line.depth,
                    first: i == 0,
                    settings: settings,
                  ),
              ],
            ),
          ),
      ],
    );
  }

  void _rewind({required bool reset}) {
    setState(() {
      if (reset) {
        _resetLine();
      } else if (_current.parent case final parent?) {
        if (!widget.savingPosition) parent.children.clear();
        _current = parent;
      }
      _board.updatePosition(_game, animate: !reset);
    });
  }

  void _choose(OpeningSearchSelection opening) {
    final wasSearching = _search.text.trim().isNotEmpty;
    final before = _current.position.fen;
    _focus.unfocus();
    setState(() {
      _search.clear();
      _results = const [];
      if (_current.matches.retained && !wasSearching) {
        _selectCurrent(opening);
      } else {
        _load(opening);
        _board.updatePosition(_game, animate: false);
      }
    });
    // Back to the board only when the board changed; a row picked for the
    // position already there stays in view with its check.
    if ((wasSearching || _current.position.fen != before) &&
        _scroll.hasClients) {
      _scroll.jumpTo(0);
    }
    _revealLastOpeningMove();
  }

  @override
  Widget build(BuildContext context) {
    final settings =
        ref.watch(boardSettingsProviderNew).valueOrNull ??
        const BoardSettingsNew();
    final colors = context.colors;
    final gutter = SearchHeaderMetrics.gutter;
    final matches = _current.matches;
    final matching = matches.lines;
    final selectedOpening = matches.selected;
    final opening =
        selectedOpening ??
        (matching.length == 1 ? matching[0].selection : null);
    final query = _search.text.trim();
    final searching = query.isNotEmpty;
    final editing = widget.initial != null;
    final savingPosition = widget.savingPosition;
    final canSavePosition =
        RepertoirePosition.keyOf(_current.position.fen) !=
        RepertoirePosition.keyOf(Chess.initial.fen);
    OpeningSearchSuggestion? positionLabel;
    var overlaps = false;
    if (savingPosition && canSavePosition) {
      // Use the latest named position in the line. A catalog continuation is
      // not yet on the board, so it cannot supply a label or overlap warning.
      for (final ply in _activeLine()) {
        final names = ply.matches.lines;
        if (ply.matches.retained || names.endingCount == 0) continue;
        positionLabel = names[0];
        overlaps = Iterable<int>.generate(names.endingCount).any(
          (i) => names[i].filter.exactEcoCodes.any(
            widget.followedEcoCodes!.contains,
          ),
        );
        break;
      }
    }
    final visibleCount = savingPosition
        ? 0
        : searching
        ? _results.length
        : matching.length;
    bool isSelected(OpeningSearchSelection selection) =>
        opening != null &&
        opening.filter == selection.filter &&
        opening.hierarchyLabel == selection.hierarchyLabel &&
        listEquals(opening.movePath, selection.movePath);
    final meta = discoveryType(context, DiscoveryType.meta);
    final String? note = savingPosition
        ? null
        : searching
        ? (_results.isEmpty && query.length >= minimumOpeningSearchCharacters
              ? 'No openings found'
              : null)
        : (matching.length == 0 && _current.ply > 0 && selectedOpening == null
              ? 'No named opening yet. Keep playing or search.'
              : null);
    final String saveLabel = savingPosition
        ? 'Add Position'
        : opening == null && matching.length > 1 && !searching
        ? 'Choose an opening'
        : editing
        ? 'Save Change'
        : 'Add Opening';
    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        // One column on a tablet, as the Repertoire page keeps its own.
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: ResponsiveHelper.contentMaxWidth,
            ),
            child: Column(
              children: [
                PageHeaderRow(
                  title: savingPosition
                      ? 'Add Position'
                      : editing
                      ? 'Change Opening'
                      : 'Add Opening',
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, bounds) {
                      final boardSize = math.min(
                        math.min(bounds.maxWidth - 2 * gutter, 440.0),
                        math.max(
                          128.0,
                          bounds.maxHeight - (savingPosition ? 112 : 200),
                        ),
                      );
                      return CustomScrollView(
                        key: const ValueKey('repertoire-opening-tree'),
                        controller: _scroll,
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        slivers: [
                          SliverPadding(
                            padding: EdgeInsets.fromLTRB(
                              gutter,
                              4.h,
                              gutter,
                              0,
                            ),
                            sliver: SliverToBoxAdapter(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Center(
                                    child: _tiltingBoard(boardSize, settings),
                                  ),
                                  SizedBox(height: 4.h),
                                  _lineRow(
                                    settings: settings,
                                    canReset:
                                        _root.children.isNotEmpty ||
                                        opening != null,
                                  ),
                                  if (savingPosition &&
                                      _root.children.isNotEmpty)
                                    _notation(settings),
                                  if (savingPosition && positionLabel != null)
                                    Padding(
                                      padding: EdgeInsets.only(top: 4.h),
                                      child: Text(
                                        positionLabel.hierarchyLabel,
                                        softWrap: true,
                                        style: discoveryType(
                                          context,
                                          DiscoveryType.body,
                                        ),
                                      ),
                                    ),
                                  if (!savingPosition) ...[
                                    SizedBox(height: 8.h),
                                    _searchField(searching),
                                  ],
                                  if (note != null)
                                    Padding(
                                      padding: EdgeInsets.only(top: 16.h),
                                      child: Text(
                                        note,
                                        textAlign: TextAlign.center,
                                        style: meta,
                                      ),
                                    ),
                                  if (visibleCount > 0) ...[
                                    SizedBox(height: 16.h),
                                    DiscoverySectionHeader(
                                      title: searching
                                          ? 'Openings'
                                          : matches.retained
                                          ? 'Last matching openings'
                                          : 'Matching openings',
                                      count: visibleCount,
                                      gutter: 0,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                          SliverPadding(
                            padding: EdgeInsets.fromLTRB(
                              gutter,
                              0,
                              gutter,
                              12.h,
                            ),
                            sliver: SliverList.builder(
                              itemCount: visibleCount,
                              itemBuilder: (context, index) {
                                final result = searching
                                    ? _results[index]
                                    : matching[index];
                                final selection = result.selection;
                                final selected = isSelected(selection);
                                final end = openingLineEnd(
                                  moves: result.movePath,
                                );
                                return Padding(
                                  padding: EdgeInsets.only(bottom: 12.h),
                                  child: OpeningEventCard(
                                    key: ValueKey('result:${result.id}'),
                                    name: result.hierarchyLabel,
                                    fen: end.fen,
                                    lastMove: end.lastMove,
                                    caption: [
                                      result.codeLabel,
                                      ?openingAfterLine(result.movePath),
                                    ].join(' · '),
                                    trailing: selected
                                        ? Icon(
                                            Icons.check_rounded,
                                            size: 20.sp,
                                            color: colors.textPrimary,
                                            semanticLabel: 'Selected',
                                          )
                                        : null,
                                    onTap: () {
                                      HapticFeedbackService.cardTap();
                                      _choose(selection);
                                    },
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                if (savingPosition)
                  Padding(
                    padding: EdgeInsets.fromLTRB(gutter, 8.h, gutter, 0),
                    child: Text(
                      overlaps
                          ? 'Games that reach it show up, live ones too. Some may '
                                'also sit under an opening you follow.'
                          : 'Games that reach it show up, live ones too.',
                      textAlign: TextAlign.center,
                      style: meta,
                    ),
                  ),
                Padding(
                  padding: EdgeInsets.fromLTRB(gutter, 12.h, gutter, 8.h),
                  child: FilledButton(
                    key: ValueKey(
                      savingPosition
                          ? 'repertoire-save-position'
                          : 'repertoire-save-opening',
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.textPrimary,
                      foregroundColor: colors.textInverse,
                      disabledBackgroundColor: colors.surface,
                      disabledForegroundColor: colors.textSecondary,
                      minimumSize: Size.fromHeight(48.h),
                      elevation: 0,
                      textStyle: AppTypography.textSmBold,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12.br),
                      ),
                    ),
                    onPressed: savingPosition
                        ? (canSavePosition
                              ? () => _savePosition(positionLabel)
                              : null)
                        : opening == null || searching
                        ? null
                        : () => _save(opening),
                    child: Text(saveLabel),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The board the line is played on. A vertical drag tips it over to the
  /// other side.
  Widget _tiltingBoard(double boardSize, BoardSettingsNew settings) =>
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragStart: (_) => _holdTilt(),
        onVerticalDragUpdate: (details) {
          final delta = details.primaryDelta ?? 0;
          _tilt.value = (_tilt.value + delta / boardSize * _edgeOn).clamp(
            -_edgeOn,
            _edgeOn,
          );
        },
        onVerticalDragEnd: (details) =>
            _finishFlip(details.primaryVelocity ?? 0, boardSize),
        onVerticalDragCancel: _cancelFlip,
        // The drag is the only way to turn the board on screen, so a screen
        // reader gets the turn as an action of the board.
        child: Semantics(
          container: true,
          label: 'Board',
          value: _shownSide == Side.white
              ? 'White at the bottom'
              : 'Black at the bottom',
          customSemanticsActions: {
            const CustomSemanticsAction(label: 'Flip board'): _flipNow,
          },
          child: AnimatedBuilder(
            animation: _tilt,
            builder: (context, child) {
              final tilt = _tilt.value;
              // Past the edge the far side turns in from the opposite edge.
              final rotation =
                  (tilt.abs() > _edgeOn ? tilt - tilt.sign : tilt) * math.pi;
              final scale = 1 - .06 * math.sin(rotation.abs());
              return Transform(
                key: const ValueKey('repertoire-board-tilt'),
                alignment: Alignment.center,
                transformHitTests: false,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, .0014)
                  ..rotateX(rotation)
                  ..scaleByDouble(scale, scale, scale, 1),
                child: child,
              );
            },
            child: Chessboard(
              key: const ValueKey('repertoire-opening-board'),
              controller: _board,
              size: boardSize,
              orientation: _shownSide,
              settings: ChessboardSettings(
                colorScheme: settings.colorScheme,
                pieceAssets: settings.pieceAssets,
                enableCoordinates: settings.showCoordinates,
                pieceShiftMethod: PieceShiftMethod.tapTwoSquares,
                enablePremoves: false,
                animationDuration: const Duration(milliseconds: 180),
              ),
              onMove: _play,
            ),
          ),
        ),
      );

  /// Under the board: the line played so far (or, for a position, its name)
  /// and the two glyphs that take moves back.
  Widget _lineRow({
    required BoardSettingsNew settings,
    required bool canReset,
  }) {
    final colors = context.colors;
    final Widget lead;
    if (_root.children.isEmpty) {
      lead = Text(
        'Play moves',
        style: discoveryType(context, DiscoveryType.meta),
      );
    } else if (widget.savingPosition) {
      lead = const SizedBox.shrink();
    } else {
      lead = _notation(settings);
    }
    Widget glyph({
      required String tooltip,
      required IconData icon,
      required VoidCallback? onPressed,
    }) => IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      iconSize: 22.sp,
      color: colors.textPrimary,
      disabledColor: colors.textSecondary.withValues(alpha: .4),
      icon: Icon(icon),
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          Expanded(child: lead),
          glyph(
            tooltip: 'Undo move',
            icon: Icons.undo_rounded,
            onPressed: _current.parent == null
                ? null
                : () => _rewind(reset: false),
          ),
          Transform.translate(
            // The last glyph's ink ends on the gutter, as the header's does.
            offset: Offset(SearchHeaderMetrics.trailingReach, 0),
            child: glyph(
              tooltip: 'Reset board',
              icon: Icons.restart_alt_rounded,
              onPressed: canReset ? () => _rewind(reset: true) : null,
            ),
          ),
        ],
      ),
    );
  }

  /// The catalog search, in the same field as Library's and Calendar's.
  Widget _searchField(bool searching) => ListenableBuilder(
    listenable: _focus,
    child: ConstrainedBox(
      constraints: BoxConstraints(minHeight: HomeTopBarMetrics.fieldHeight),
      child: SimpleSearchBar(
        textFieldKey: const ValueKey('smart-builder-opening-search'),
        hintText: 'Search openings or ECO',
        controller: _search,
        focusNode: _focus,
        textInputAction: TextInputAction.search,
        onChanged: (value) => setState(() {
          _results = searchOpeningSuggestions(value, limit: 24);
        }),
        onCloseTap: () => setState(() {
          _search.clear();
          _results = const [];
        }),
      ),
    ),
    builder: (context, child) => ParkedMotionBuilder(
      value: _focus.hasFocus ? 1.0 : 0.0,
      motion: SearchMotion.morph,
      child: child,
      builder: (context, lift, child) => HomeSearchFieldSurface(
        lift: lift,
        child: RepaintBoundary(child: child),
      ),
    ),
  );
}
