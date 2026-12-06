import 'dart:math' as math;

import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/screens/chessboard/notation/notation_token_builder.dart';
import 'package:chessever2/screens/chessboard/widgets/notation_move_chip.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_positions_provider.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/widgets/search/opening_search_suggestion.dart';
import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:hooks_riverpod/hooks_riverpod.dart';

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
  static const _halfFlip = Duration(milliseconds: 220);

  late _Ply _root = _startLine();
  late _Ply _current = _root;
  final _notationScroll = ScrollController();
  final _search = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  Side _orientation = Side.white;
  late final _tilt = AnimationController(
    vsync: this,
    lowerBound: -_edgeOn,
    upperBound: _edgeOn,
    value: 0,
  );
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

  Future<void> _finishFlip(double velocity) async {
    final direction = velocity.abs() >= _flingThreshold
        ? velocity.sign
        : _tilt.value.abs() >= _flipThreshold
        ? _tilt.value.sign
        : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      if (direction != 0) setState(() => _orientation = _orientation.opposite);
      _tilt.value = 0;
      return;
    }
    final target = direction * _edgeOn;
    final distance = (target - _tilt.value).abs();
    try {
      await _tilt
          .animateTo(
            target,
            duration: Duration(
              milliseconds: math.max(
                1,
                (_halfFlip.inMilliseconds * distance / _edgeOn).round(),
              ),
            ),
            curve: Curves.easeInOutCubic,
          )
          .orCancel;
      if (!mounted || direction == 0) return;
      setState(() => _orientation = _orientation.opposite);
      HapticFeedback.lightImpact();
      _tilt.value = -target;
      await _tilt
          .animateTo(0, duration: _halfFlip, curve: Curves.easeInOutCubic)
          .orCancel;
    } on TickerCanceled {
      // A new drag can take over from the current tilt, or the route closed.
    }
  }

  void _cancelFlip() {
    _tilt.animateTo(0, duration: _halfFlip, curve: Curves.easeInOutCubic);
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
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _revealLastOpeningMove();
  }

  @override
  Widget build(BuildContext context) {
    final settings =
        ref.watch(boardSettingsProviderNew).valueOrNull ??
        const BoardSettingsNew();
    final theme = Theme.of(context).textTheme;
    final muted = context.colors.textSecondary;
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
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.background,
        title: Text(
          savingPosition
              ? 'Add Position'
              : editing
              ? 'Change Opening'
              : 'Add Opening',
        ),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, bounds) {
                  final boardSize = math.min(
                    math.min(bounds.maxWidth - 32, 440.0),
                    math.max(
                      128.0,
                      bounds.maxHeight - (savingPosition ? 112 : 200),
                    ),
                  );
                  return CustomScrollView(
                    key: const ValueKey('repertoire-opening-tree'),
                    controller: _scroll,
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
                        sliver: SliverToBoxAdapter(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Center(
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onVerticalDragStart: (_) => _tilt.stop(),
                                  onVerticalDragUpdate: (details) {
                                    final delta = details.primaryDelta ?? 0;
                                    _tilt.value =
                                        (_tilt.value +
                                                delta / boardSize * _edgeOn)
                                            .clamp(-_edgeOn, _edgeOn);
                                  },
                                  onVerticalDragEnd: (details) =>
                                      _finishFlip(details.primaryVelocity ?? 0),
                                  onVerticalDragCancel: _cancelFlip,
                                  child: AnimatedBuilder(
                                    animation: _tilt,
                                    builder: (context, child) {
                                      final rotation = _tilt.value * math.pi;
                                      final scale =
                                          1 - .06 * math.sin(rotation.abs());
                                      return Transform(
                                        key: const ValueKey(
                                          'repertoire-board-tilt',
                                        ),
                                        alignment: Alignment.center,
                                        transformHitTests: false,
                                        transform: Matrix4.identity()
                                          ..setEntry(3, 2, .0014)
                                          ..rotateX(rotation)
                                          ..scaleByDouble(
                                            scale,
                                            scale,
                                            scale,
                                            1,
                                          ),
                                        child: child,
                                      );
                                    },
                                    child: Chessboard(
                                      key: const ValueKey(
                                        'repertoire-opening-board',
                                      ),
                                      controller: _board,
                                      size: boardSize,
                                      orientation: _orientation,
                                      settings: ChessboardSettings(
                                        colorScheme: settings.colorScheme,
                                        pieceAssets: settings.pieceAssets,
                                        enableCoordinates:
                                            settings.showCoordinates,
                                        pieceShiftMethod:
                                            PieceShiftMethod.tapTwoSquares,
                                        enablePremoves: false,
                                        animationDuration: const Duration(
                                          milliseconds: 180,
                                        ),
                                      ),
                                      onMove: _play,
                                    ),
                                  ),
                                ),
                              ),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Play moves',
                                      style: theme.bodySmall?.copyWith(
                                        color: muted,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Undo move',
                                    onPressed: _current.parent == null
                                        ? null
                                        : () => _rewind(reset: false),
                                    icon: const Icon(Icons.undo_rounded),
                                  ),
                                  IconButton(
                                    tooltip: 'Reset board',
                                    onPressed:
                                        _root.children.isEmpty &&
                                            opening == null
                                        ? null
                                        : () => _rewind(reset: true),
                                    icon: const Icon(Icons.restart_alt_rounded),
                                  ),
                                ],
                              ),
                              if (_root.children.isNotEmpty)
                                _notation(settings),
                              if (savingPosition && positionLabel != null) ...[
                                const SizedBox(height: 8),
                                Text(
                                  positionLabel.hierarchyLabel,
                                  style: theme.titleSmall,
                                ),
                              ],
                              if (!savingPosition) ...[
                                const SizedBox(height: 8),
                                TextField(
                                  key: const ValueKey(
                                    'smart-builder-opening-search',
                                  ),
                                  controller: _search,
                                  focusNode: _focus,
                                  textInputAction: TextInputAction.search,
                                  onChanged: (value) => setState(() {
                                    _results = searchOpeningSuggestions(
                                      value,
                                      limit: 24,
                                    );
                                  }),
                                  decoration: InputDecoration(
                                    hintText: 'Search openings or ECO',
                                    prefixIcon: const Icon(
                                      Icons.search_rounded,
                                    ),
                                    suffixIcon: searching
                                        ? IconButton(
                                            tooltip: 'Clear search',
                                            onPressed: () => setState(() {
                                              _search.clear();
                                              _results = const [];
                                            }),
                                            icon: const Icon(
                                              Icons.close_rounded,
                                            ),
                                          )
                                        : null,
                                    filled: true,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(12),
                                      borderSide: BorderSide.none,
                                    ),
                                  ),
                                ),
                                if (!searching && selectedOpening != null) ...[
                                  const SizedBox(height: 12),
                                  Text(
                                    selectedOpening.hierarchyLabel,
                                    style: theme.titleMedium,
                                  ),
                                  Text(
                                    '${selectedOpening.codeLabel} · Selected opening',
                                    style: theme.bodySmall?.copyWith(
                                      color: muted,
                                    ),
                                  ),
                                ],
                                if (searching &&
                                    _results.isEmpty &&
                                    query.length >=
                                        minimumOpeningSearchCharacters)
                                  const ListTile(
                                    title: Text('No openings found'),
                                  ),
                                if (!searching &&
                                    matching.length == 0 &&
                                    _current.ply > 0 &&
                                    selectedOpening == null)
                                  const ListTile(
                                    title: Text(
                                      'No named opening yet. Keep playing or search by name.',
                                    ),
                                  ),
                                if (!searching && matching.length > 0) ...[
                                  const SizedBox(height: 12),
                                  Text(
                                    matches.retained
                                        ? 'Last matching openings'
                                        : 'Matching openings',
                                    style: theme.titleSmall,
                                  ),
                                  if (matching.length > 1 &&
                                      selectedOpening == null)
                                    Text(
                                      'Choose a line or play more moves.',
                                      style: theme.bodySmall?.copyWith(
                                        color: muted,
                                      ),
                                    ),
                                ],
                              ],
                            ],
                          ),
                        ),
                      ),
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        sliver: SliverList.builder(
                          itemCount: visibleCount,
                          itemBuilder: (context, index) {
                            final result = searching
                                ? _results[index]
                                : matching[index];
                            final selection = result.selection;
                            final selected =
                                opening != null &&
                                opening.filter == selection.filter &&
                                opening.hierarchyLabel ==
                                    selection.hierarchyLabel &&
                                listEquals(
                                  opening.movePath,
                                  selection.movePath,
                                );
                            return ListTile(
                              key: ValueKey('result:${result.id}'),
                              contentPadding: EdgeInsetsDirectional.only(
                                start:
                                    !searching &&
                                        result.movePath.length > _current.ply
                                    ? 12
                                    : 0,
                              ),
                              title: Text(result.hierarchyLabel),
                              subtitle: Text(result.codeLabel),
                              selected: selected,
                              trailing: Icon(
                                selected
                                    ? Icons.check_rounded
                                    : Icons.chevron_right_rounded,
                              ),
                              onTap: () => _choose(selection),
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
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Live games aren’t included. Matching games appear after they finish and are indexed.',
                      style: theme.bodySmall?.copyWith(color: muted),
                    ),
                    if (overlaps) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Some games may appear under both this opening and the saved position.',
                        style: theme.bodySmall?.copyWith(color: muted),
                      ),
                    ],
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: ValueKey(
                    savingPosition
                        ? 'repertoire-save-position'
                        : 'repertoire-save-opening',
                  ),
                  onPressed: savingPosition
                      ? (canSavePosition
                            ? () => _savePosition(positionLabel)
                            : null)
                      : opening == null || searching
                      ? null
                      : () => _save(opening),
                  child: Text(
                    savingPosition
                        ? 'Add Position'
                        : editing
                        ? 'Save Change'
                        : 'Add Opening',
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
