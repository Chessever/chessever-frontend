import 'dart:math' as math;

import 'package:chessever2/providers/board_settings_provider_new.dart';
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
  const RepertoireOpeningPicker({super.key, this.initial});

  final OpeningSearchSelection? initial;

  @override
  ConsumerState<RepertoireOpeningPicker> createState() =>
      _RepertoireOpeningPickerState();
}

typedef _MatchState = ({
  OpeningLineMatches lines,
  OpeningSearchSelection? selected,
  bool retained,
});
typedef _Ply = ({Position position, Move? move, _MatchState matches});

class _RepertoireOpeningPickerState
    extends ConsumerState<RepertoireOpeningPicker>
    with SingleTickerProviderStateMixin {
  static const _edgeOn = .5;
  static const _flipThreshold = .18;
  static const _flingThreshold = 600.0;
  static const _halfFlip = Duration(milliseconds: 220);

  late final _plies = <_Ply>[_startLine()];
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

  _Ply _startLine() => (
    position: Chess.initial,
    move: null,
    matches: (
      lines: OpeningLineMatches.empty(),
      selected: null,
      retained: false,
    ),
  );

  GameData get _game {
    final position = _plies.last.position;
    return GameData(
      fen: position.fen,
      playerSide: position.turn == Side.white
          ? PlayerSide.white
          : PlayerSide.black,
      sideToMove: position.turn,
      validMoves: makeLegalMoves(position),
      lastMove: _plies.last.move,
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
    _board.dispose();
    _tilt.dispose();
    super.dispose();
  }

  void _append(Move move) {
    final previous = _plies.last;
    final position = previous.position.playUnchecked(move);
    final lines = OpeningLineMatches.atPosition(position);
    final last = previous.matches;
    _plies.add((
      position: position,
      move: move,
      matches: lines.length > 0
          ? (lines: lines, selected: null, retained: false)
          : (lines: last.lines, selected: last.selected, retained: true),
    ));
  }

  void _selectCurrent(OpeningSearchSelection opening) {
    final current = _plies.last;
    _plies.last = (
      position: current.position,
      move: current.move,
      matches: (
        lines: current.matches.lines,
        selected: opening,
        retained: current.matches.retained,
      ),
    );
  }

  void _load(OpeningSearchSelection opening) {
    _resetLine();
    for (final san in opening.movePath) {
      final move = _plies.last.position.parseSan(san);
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

  void _play(Move move, {bool? viaDragAndDrop}) {
    if (!_plies.last.position.isLegal(move)) return;
    _focus.unfocus();
    setState(() {
      _search.clear();
      _results = const [];
      _append(move);
      _board.updatePosition(_game);
    });
  }

  void _resetLine() {
    _plies
      ..clear()
      ..add(_startLine());
  }

  void _rewind({required bool reset}) {
    setState(() {
      if (reset) {
        _resetLine();
      } else if (_plies.length > 1) {
        _plies.removeLast();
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
      if (_plies.last.matches.retained && !wasSearching) {
        _selectCurrent(opening);
      } else {
        _load(opening);
        _board.updatePosition(_game, animate: false);
      }
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final settings =
        ref.watch(boardSettingsProviderNew).valueOrNull ??
        const BoardSettingsNew();
    final theme = Theme.of(context).textTheme;
    final muted = context.colors.textSecondary;
    final matches = _plies.last.matches;
    final matching = matches.lines;
    final selectedOpening = matches.selected;
    final opening =
        selectedOpening ??
        (matching.length == 1 ? matching[0].selection : null);
    final query = _search.text.trim();
    final searching = query.isNotEmpty;
    final editing = widget.initial != null;
    final visibleCount = searching ? _results.length : matching.length;
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.background,
        title: Text(editing ? 'Change Opening' : 'Add Opening'),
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
                    math.max(128.0, bounds.maxHeight - 200),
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
                                      _plies.last.position.turn == Side.white
                                          ? 'White to move'
                                          : 'Black to move',
                                      style: theme.bodySmall?.copyWith(
                                        color: muted,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Undo move',
                                    onPressed: _plies.length == 1
                                        ? null
                                        : () => _rewind(reset: false),
                                    icon: const Icon(Icons.undo_rounded),
                                  ),
                                  IconButton(
                                    tooltip: 'Reset board',
                                    onPressed:
                                        _plies.length == 1 && opening == null
                                        ? null
                                        : () => _rewind(reset: true),
                                    icon: const Icon(Icons.restart_alt_rounded),
                                  ),
                                ],
                              ),
                              Text(
                                'Play moves or search by opening name or ECO.',
                                style: theme.bodySmall?.copyWith(color: muted),
                              ),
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
                                  prefixIcon: const Icon(Icons.search_rounded),
                                  suffixIcon: searching
                                      ? IconButton(
                                          tooltip: 'Clear search',
                                          onPressed: () => setState(() {
                                            _search.clear();
                                            _results = const [];
                                          }),
                                          icon: const Icon(Icons.close_rounded),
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
                                  _plies.length > 1 &&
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
                                        result.movePath.length >
                                            _plies.length - 1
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
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const ValueKey('repertoire-save-opening'),
                  onPressed: opening == null || searching
                      ? null
                      : () => _save(opening),
                  child: Text(editing ? 'Save Change' : 'Add Opening'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
