import 'dart:math' as math;

import 'package:chessever2/providers/auth_state_provider.dart';
import 'package:chessever2/providers/board_settings_provider_new.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/screens/chessboard/analysis/chess_game_navigator.dart'
    show NotationDeleteScope;
import 'package:chessever2/screens/chessboard/notation/notation_token_builder.dart';
import 'package:chessever2/screens/chessboard/widgets/notation_action_menu.dart';
import 'package:chessever2/screens/chessboard/widgets/notation_move_chip.dart';
import 'package:chessever2/screens/chessboard/widgets/notation_scroll.dart';
import 'package:chessever2/screens/chessboard/widgets/notation_variation_block.dart';
import 'package:chessever2/screens/chessboard/widgets/smooth_sheet_config.dart'
    show ChessSheetRoutes;
import 'package:chessever2/screens/my_space/providers/my_repertoire_provider.dart'
    show RepertoireOpening;
import 'package:chessever2/screens/my_space/providers/repertoire_positions_provider.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_premium_gate.dart';
import 'package:chessever2/screens/my_space/widgets/repertoire_notation.dart';
import 'package:chessever2/screens/my_space/widgets/repertoire_opening_tree.dart';
import 'package:chessever2/screens/collections/opening_event_card.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/discovery_common.dart'
    show DiscoverySectionHeader, DiscoveryType, discoveryType;
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/main_button.dart';
import 'package:chessever2/widgets/page_header_row.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/game_filter/eco_filter_dropdown.dart'
    show
        EcoBrowseNode,
        ecoFilterBrowseTree,
        ecoFilterBrowseTreeIfReady,
        warmEcoFilterBrowseTree;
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

/// One selection flow: play a line, or tick any number of openings in the
/// catalog tree (searchable by name, ECO code or moves). Pops the picked
/// openings as a list.
///
/// [RepertoireOpeningPicker.position] is the board for positions: it stays
/// open while the reader plays on and adds any number of them.
class RepertoireOpeningPicker extends ConsumerStatefulWidget {
  const RepertoireOpeningPicker({
    super.key,
    this.initial,
    this.savedIds = const {},
  }) : followedEcoCodes = null;

  const RepertoireOpeningPicker.position({
    super.key,
    required Set<String> this.followedEcoCodes,
  }) : initial = null,
       savedIds = const {};

  final OpeningSearchSelection? initial;

  /// [RepertoireOpening.id]s already in the repertoire: shown ticked, and
  /// never picked again.
  final Set<String> savedIds;
  final Set<String>? followedEcoCodes;
  bool get savingPosition => followedEcoCodes != null;

  @override
  ConsumerState<RepertoireOpeningPicker> createState() =>
      _RepertoireOpeningPickerState();
}

/// The mark of a position in the Repertoire: its own open book, filled.
const IconData _repertoireMark = Icons.auto_stories_rounded;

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

  final _line = RepertoireNotation();
  RepertoirePly get _root => _line.root;
  RepertoirePly get _current => _line.current;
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
  bool _adding = false;
  late final ChessboardController _board;

  /// The catalog tree, once built (off the UI isolate when it can be).
  Map<String, List<EcoBrowseNode>>? _tree;
  Animation<double>? _routeAnimation;
  List<OpeningTreeRow> _rows = const [];

  /// Ticked openings by [RepertoireOpening.id], in the order ticked. Kept
  /// through searches and folds.
  final _picked = <String, OpeningSearchSelection>{};
  final _expanded = <String>{};
  final _collapsedVolumes = <String>{};
  final _searchExpanded = <String>{};
  final _searchCollapsed = <String>{};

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
    if (!widget.savingPosition) {
      _tree = ecoFilterBrowseTreeIfReady();
      if (_tree == null) {
        warmEcoFilterBrowseTree().then((_) {
          _adoptTree(ecoFilterBrowseTreeIfReady());
        });
      } else {
        _refreshTree();
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.savingPosition || _tree != null || _routeAnimation != null) {
      return;
    }
    // Still building off the isolate once the page has slid in (or no
    // isolate at all): build it here, after the transition, not during it.
    final animation = ModalRoute.of(context)?.animation;
    if (animation == null || animation.isCompleted) {
      _routeAnimation = kAlwaysCompleteAnimation;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _adoptTree(ecoFilterBrowseTree()),
      );
    } else {
      _routeAnimation = animation..addStatusListener(_onRouteStatus);
    }
  }

  void _onRouteStatus(AnimationStatus status) {
    if (!status.isCompleted) return;
    _routeAnimation?.removeStatusListener(_onRouteStatus);
    _adoptTree(ecoFilterBrowseTree());
  }

  void _adoptTree(Map<String, List<EcoBrowseNode>>? tree) {
    if (!mounted || _tree != null || tree == null) return;
    setState(() {
      _tree = tree;
      _refreshTree();
    });
  }

  bool get _searching => _search.text.trim().isNotEmpty;

  /// Recomputes the visible rows: on a new query, a fold or the tree's
  /// arrival, never on a board frame.
  void _refreshTree() {
    final tree = _tree;
    _rows = tree == null
        ? const []
        : openingTreeRows(
            tree: tree,
            query: _search.text,
            expanded: _expanded,
            collapsedVolumes: _collapsedVolumes,
            searchExpanded: _searchExpanded,
            searchCollapsed: _searchCollapsed,
          );
  }

  void _clearSearch() {
    _search.clear();
    _searchExpanded.clear();
    _searchCollapsed.clear();
    _refreshTree();
  }

  void _togglePick(OpeningSearchSelection selection) {
    final id = RepertoireOpening(selection).id;
    if (widget.savedIds.contains(id)) return;
    HapticFeedback.selectionClick();
    setState(() {
      if (_picked.remove(id) == null) _picked[id] = selection;
    });
  }

  void _toggleBranch(OpeningTreeEntry row) {
    final id = row.suggestion.id;
    setState(() {
      if (_searching) {
        if (row.expanded) {
          _searchExpanded.remove(id);
          _searchCollapsed.add(id);
        } else {
          _searchCollapsed.remove(id);
          _searchExpanded.add(id);
        }
      } else if (!_expanded.add(id)) {
        _expanded.remove(id);
      }
      _refreshTree();
    });
  }

  void _toggleVolume(String letter) {
    setState(() {
      if (!_collapsedVolumes.add(letter)) _collapsedVolumes.remove(letter);
      _refreshTree();
    });
  }

  @override
  void dispose() {
    _routeAnimation?.removeStatusListener(_onRouteStatus);
    _focus.dispose();
    _search.dispose();
    _scroll.dispose();
    _notationScroll.dispose();
    _board.dispose();
    _tilt.dispose();
    super.dispose();
  }

  void _append(Move move) => _line.play(move, sublines: widget.savingPosition);

  void _selectCurrent(OpeningSearchSelection opening) {
    _current.matches = (
      lines: _current.matches.lines,
      selected: opening,
      retained: _current.matches.retained,
    );
  }

  void _load(OpeningSearchSelection opening) {
    _line.reset();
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

  void _save(List<OpeningSearchSelection> openings) {
    if (_returning) return;
    _returning = true;
    Navigator.of(context).pop(openings);
  }

  /// Adds the position on the board and stays: nothing here moves, only the
  /// move's mark and the button follow what the Repertoire then holds. The
  /// snack can outlive this page: Undo works on the account's own provider.
  Future<void> _addPosition(OpeningSearchSuggestion? label) async {
    if (_adding) return;
    _adding = true;
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final provider = repertoirePositionsProvider(
      ref.read(currentUserProvider)?.id,
    );
    final position = RepertoirePosition(
      fen: _current.position.fen,
      title: label?.hierarchyLabel ?? 'Saved position',
      moves: [for (final move in RepertoireNotation.lineTo(_current)) move.san],
    );
    try {
      final result = await ref
          .read(provider.notifier)
          .save(position, premium: ref.read(subscriptionProvider).isSubscribed);
      if (!mounted) return;
      switch (result) {
        case PositionSave.saved:
          showAppSnackOn(
            messenger,
            'Position added',
            tone: AppSnackTone.success,
            actionLabel: 'Undo',
            onAction: () async {
              final removed = await container
                  .read(provider.notifier)
                  .remove(position.id);
              if (removed || !messenger.mounted) return;
              showAppSnackOn(
                messenger,
                'Couldn’t remove this position.',
                tone: AppSnackTone.danger,
              );
            },
          );
        case PositionSave.duplicate:
          showAppSnackOn(
            messenger,
            'That position is already in your repertoire.',
          );
        case PositionSave.limit:
          await ref.read(repertoirePremiumPromptProvider)(
            context,
            'my_repertoire_entries',
            rewarded: false,
          );
        case PositionSave.unavailable:
          showAppSnackOn(
            messenger,
            'Couldn’t save this position. Try again.',
            tone: AppSnackTone.danger,
          );
      }
    } finally {
      _adding = false;
    }
  }

  void _play(Move move, {bool? viaDragAndDrop}) {
    if (!_current.position.isLegal(move)) return;
    _focus.unfocus();
    setState(() {
      _clearSearch();
      _append(move);
      _board.updatePosition(_game);
    });
    _revealMove();
  }

  /// Keeps the move on the board in view: a position's notation centres it,
  /// as the regular board does; an opening's line shows its end.
  void _revealMove() {
    if (widget.savingPosition) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_notationScroll.hasClients) return;
        final chip = GlobalObjectKey(_current).currentContext;
        if (chip == null) {
          _notationScroll.jumpTo(0);
          return;
        }
        scrollNotationToMove(
          _notationScroll,
          chip,
          animate: !MediaQuery.disableAnimationsOf(context),
        );
      });
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _notationScroll.hasClients) {
        _notationScroll.jumpTo(_notationScroll.position.maxScrollExtent);
      }
    });
  }

  void _jump(RepertoirePly node) {
    _focus.unfocus();
    setState(() {
      _clearSearch();
      _line.current = node;
      _board.updatePosition(_game, animate: false);
    });
    if (widget.savingPosition) _revealMove();
  }

  /// After an edit of the notation: the board shows the move it left.
  void _showEdit(VoidCallback edit) {
    setState(() {
      edit();
      _board.updatePosition(_game, animate: false);
    });
    _revealMove();
  }

  /// Reset board on a position's notation: at once, and undone from its
  /// snack like the deletes.
  void _clearBoard() {
    late final VoidCallback undo;
    _showEdit(() => undo = _line.clear());
    showAppSnack(
      context,
      'Board cleared',
      tone: AppSnackTone.danger,
      actionLabel: 'Undo',
      onAction: () {
        if (mounted) _showEdit(undo);
      },
    );
  }

  /// A held move's choices, the regular board's own menu: Promote for a
  /// subline, and Delete.
  Future<void> _showMoveActions(RepertoirePly ply) async {
    final colors = context.colors;
    NotationActionItem delete(
      NotationDeleteScope scope,
      IconData icon,
      String label,
      String message,
    ) => NotationActionItem(
      icon: icon,
      label: label,
      color: colors.danger,
      enabled: _line.canDelete(scope, ply),
      showTrailing: false,
      onSelected: (_) {
        if (!mounted) return;
        bool Function()? undo;
        _showEdit(() => undo = _line.delete(scope, ply));
        if (undo == null) return;
        showAppSnack(
          context,
          message,
          tone: AppSnackTone.danger,
          actionLabel: 'Undo',
          onAction: () {
            if (mounted) _showEdit(() => undo!());
          },
        );
      },
    );
    final deletes = [
      delete(
        NotationDeleteScope.variation,
        Icons.account_tree_outlined,
        'Delete Variation',
        'Variation removed',
      ),
      delete(
        NotationDeleteScope.remaining,
        Icons.content_cut_rounded,
        'Delete Remaining Moves',
        'Remaining moves removed',
      ),
      delete(
        NotationDeleteScope.previous,
        Icons.keyboard_tab_rounded,
        'Delete Previous Moves',
        'Previous moves removed',
      ),
    ];
    final actions = [
      if (_line.sublineHead(ply) != null)
        NotationActionItem(
          icon: Icons.upgrade_rounded,
          label: 'Promote',
          color: colors.accentText,
          onSelected: (_) {
            if (!mounted) return;
            HapticFeedback.heavyImpact();
            _showEdit(() => _line.promote(ply));
          },
        ),
      if (deletes.any((item) => item.enabled))
        NotationActionItem(
          icon: Icons.delete_outline,
          label: 'Delete',
          color: colors.danger,
          onSelected: (_) {},
          children: deletes,
        ),
    ];
    if (actions.isEmpty) return;
    await Navigator.of(context).push(
      ChessSheetRoutes.actionMenu(
        context: context,
        barrierColor: Colors.transparent,
        builder: (_) => NotationActionSheet(
          title: '${ply.number} ${ply.san}',
          actions: actions,
          hostContext: context,
        ),
      ),
    );
  }

  Widget _notationMove(
    RepertoirePly move,
    int depth, {
    required bool first,
    required BoardSettingsNew settings,
    Set<String>? saved,
  }) {
    final marked = saved?.contains(move.positionKey) ?? false;
    final current = identical(move, _current);
    void jump() => _jump(move);
    void actions() => _showMoveActions(move);
    final chip = NotationMoveChip(
      key: saved == null ? ValueKey('repertoire-ply:${move.path}') : null,
      token: NotationDisplayToken(
        type: NotationTokenType.move,
        text: '${move.ply.isOdd || first ? '${move.number} ' : ''}${move.san}',
        depth: depth,
      ),
      isCurrent: current,
      pieceAssets: settings.pieceAssets,
      // The mark's box is there on every move, so a mark that comes or goes
      // moves nothing.
      reserveMarkSlot: saved != null,
      mark: marked
          ? Icon(
              _repertoireMark,
              size: kNotationMarkSize.sp,
              color: context.colors.accentText,
            )
          : null,
      onTap: jump,
      onLongPress: saved == null ? null : actions,
    );
    if (saved == null) return chip;
    // The chip draws its piece as a picture: said in full here, with the mark.
    return Semantics(
      key: GlobalObjectKey(move),
      button: true,
      selected: current,
      label: '${move.number} ${move.san}${marked ? ', in Repertoire' : ''}',
      onTap: jump,
      onLongPress: actions,
      excludeSemantics: true,
      child: chip,
    );
  }

  /// An opening's one line of moves, scrolling sideways.
  Widget _openingLine(BoardSettingsNew settings) {
    final moves = <RepertoirePly>[];
    for (
      var move = _root.children.firstOrNull;
      move != null;
      move = move.children.firstOrNull
    ) {
      moves.add(move);
    }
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

  /// The line from [head] with every subline where it leaves it, as the
  /// regular board lays its notation out. [alternatives] are the other moves
  /// played instead of [head].
  List<Widget> _notationRows(
    RepertoirePly head, {
    required Iterable<RepertoirePly> alternatives,
    required int depth,
    required BoardSettingsNew settings,
    required Set<String> saved,
  }) {
    final rows = <Widget>[];
    var run = <Widget>[];
    void flush() {
      if (run.isEmpty) return;
      rows.add(NotationMoveRun(children: run));
      run = [];
    }

    var others = alternatives;
    for (
      RepertoirePly? move = head;
      move != null;
      move = move.children.firstOrNull
    ) {
      run.add(
        _notationMove(
          move,
          depth,
          first: run.isEmpty,
          settings: settings,
          saved: saved,
        ),
      );
      if (others.isNotEmpty) flush();
      for (final other in others) {
        rows.add(
          NotationVariationBlock(
            depth: depth + 1,
            accent: notationVariationAccent(
              context,
              depth + 1,
              seed: other.path,
            ),
            headerText: 'Alt to ${move.number}${move.san}',
            onHeaderTap: () => _jump(other),
            onHeaderLongPress: () => _showMoveActions(other),
            rows: _notationRows(
              other,
              alternatives: const [],
              depth: depth + 1,
              settings: settings,
              saved: saved,
            ),
          ),
        );
      }
      others = move.children.skip(1);
    }
    flush();
    return rows;
  }

  void _rewind({required bool reset}) {
    setState(() {
      if (reset) {
        _line.reset();
      } else if (!identical(_current, _root)) {
        final parent = _current.parent!;
        if (!widget.savingPosition) parent.children.clear();
        _line.current = parent;
      }
      _board.updatePosition(_game, animate: !reset);
    });
    if (widget.savingPosition) _revealMove();
  }

  void _choose(OpeningSearchSelection opening) {
    final wasSearching = _searching;
    final before = _current.position.fen;
    _focus.unfocus();
    setState(() {
      _clearSearch();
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
    _revealMove();
  }

  @override
  Widget build(BuildContext context) {
    final settings =
        ref.watch(boardSettingsProviderNew).valueOrNull ??
        const BoardSettingsNew();
    if (widget.savingPosition) return _positionPage(settings);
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
    // The catalog tree stands where the board's matches would: before a
    // move is played, and under any search.
    final showTree = searching || _root.children.isEmpty;
    final visibleCount = showTree ? _rows.length : matching.length;
    bool isSelected(OpeningSearchSelection selection) =>
        opening != null &&
        opening.filter == selection.filter &&
        opening.hierarchyLabel == selection.hierarchyLabel &&
        listEquals(opening.movePath, selection.movePath);
    bool isSaved(OpeningSearchSelection selection) =>
        widget.savedIds.contains(RepertoireOpening(selection).id);
    // What the button adds: every ticked opening, and the board's own line
    // while it is on screen.
    final picks = {..._picked};
    if (!searching && opening != null) {
      final id = RepertoireOpening(opening).id;
      if (!widget.savedIds.contains(id)) picks.putIfAbsent(id, () => opening);
    }
    final meta = discoveryType(context, DiscoveryType.meta);
    final String? note = searching
        ? (_rows.isEmpty && _tree != null
              ? (query.replaceAll(RegExp(r'\s+'), '').length <
                        minimumOpeningSearchCharacters
                    ? 'Type at least $minimumOpeningSearchCharacters letters'
                    : 'No openings found')
              : null)
        : (matching.length == 0 && _current.ply > 0 && selectedOpening == null
              ? 'No named opening yet. Keep playing or search.'
              : null);
    final String saveLabel = editing
        ? 'Save Change'
        : picks.isEmpty
        ? (opening == null && matching.length > 1 && !searching
              ? 'Choose an opening'
              : 'Add openings')
        : picks.length == 1
        ? 'Add 1 opening'
        : 'Add ${picks.length} openings';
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
                  title: editing ? 'Change Opening' : 'Add Opening',
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, bounds) {
                      final boardSize = math.min(
                        math.min(bounds.maxWidth - 2 * gutter, 440.0),
                        math.max(128.0, bounds.maxHeight - 200),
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
                                  SizedBox(height: 8.h),
                                  _searchField(searching),
                                  if (note != null)
                                    Padding(
                                      padding: EdgeInsets.only(top: 16.h),
                                      child: Text(
                                        note,
                                        textAlign: TextAlign.center,
                                        style: meta,
                                      ),
                                    ),
                                  // The whole catalog needs no head: its
                                  // ECO volumes name themselves and start
                                  // right under the search.
                                  if (visibleCount > 0 &&
                                      (searching || !showTree)) ...[
                                    SizedBox(height: 16.h),
                                    DiscoverySectionHeader(
                                      title: showTree
                                          ? 'Openings'
                                          : matches.retained
                                          ? 'Last matching openings'
                                          : 'Matching openings',
                                      count: showTree
                                          ? _rows
                                                .whereType<OpeningTreeEntry>()
                                                .where((row) => row.matched)
                                                .length
                                          : visibleCount,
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
                                if (showTree) {
                                  return switch (_rows[index]) {
                                    final OpeningTreeVolume volume =>
                                      _volumeRow(volume),
                                    final OpeningTreeEntry entry => _treeRow(
                                      entry,
                                      query,
                                    ),
                                  };
                                }
                                final result = matching[index];
                                final selection = result.selection;
                                final selected = isSelected(selection);
                                final saved = isSaved(selection);
                                final end = openingLineEnd(
                                  moves: result.movePath,
                                );
                                return Padding(
                                  padding: EdgeInsets.only(bottom: 12.h),
                                  child: OpeningEventCard(
                                    key: ValueKey('result:${result.id}'),
                                    name: result.fullTitle,
                                    fen: end.fen,
                                    lastMove: end.lastMove,
                                    caption: [
                                      result.codeLabel,
                                      ?openingAfterLine(result.movePath),
                                    ].join(' · '),
                                    trailing: saved
                                        ? Text('In Repertoire', style: meta)
                                        : selected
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
                Padding(
                  padding: EdgeInsets.fromLTRB(gutter, 12.h, gutter, 8.h),
                  child: FilledButton(
                    key: const ValueKey('repertoire-save-opening'),
                    style: mainButtonStyle(
                      context,
                      minimumSize: Size.fromHeight(48.h),
                    ),
                    onPressed: picks.isEmpty
                        ? null
                        : () => _save(picks.values.toList()),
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

  /// The board for positions: the board and the button stand still, and the
  /// notation scrolls between them however long it grows.
  Widget _positionPage(BoardSettingsNew settings) {
    final gutter = SearchHeaderMetrics.gutter;
    // The account of the moment: a guest can sign in from the paywall here.
    final account = ref.watch(currentUserProvider.select((user) => user?.id));
    final saved = {
      for (final position in ref.watch(repertoirePositionsProvider(account)))
        position.id,
    };
    final atStart =
        _current.positionKey == RepertoirePosition.keyOf(Chess.initial.fen);
    final inRepertoire = saved.contains(_current.positionKey);
    OpeningSearchSuggestion? label;
    var overlaps = false;
    if (!atStart) {
      // Use the latest named position in the line. A catalog continuation is
      // not yet on the board, so it cannot supply a label or overlap warning.
      for (final ply in RepertoireNotation.lineTo(_current).reversed) {
        final names = ply.matches.lines;
        if (ply.matches.retained || names.endingCount == 0) continue;
        label = names[0];
        overlaps = Iterable<int>.generate(names.endingCount).any(
          (i) => names[i].filter.exactEcoCodes.any(
            widget.followedEcoCodes!.contains,
          ),
        );
        break;
      }
    }
    Widget column(Widget child) => Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: ResponsiveHelper.contentMaxWidth),
        child: child,
      ),
    );
    return Scaffold(
      backgroundColor: context.colors.background,
      // The bar's place, so a snack stands over the button, never on it.
      bottomNavigationBar: SafeArea(
        top: false,
        child: column(
          Padding(
            padding: EdgeInsets.fromLTRB(gutter, 8.h, gutter, 8.h),
            child: FilledButton(
              key: const ValueKey('repertoire-save-position'),
              style: mainButtonStyle(
                context,
                minimumSize: Size.fromHeight(48.h),
              ),
              onPressed: atStart || inRepertoire
                  ? null
                  : () => _addPosition(label),
              child: inRepertoire
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(_repertoireMark, size: 16.sp),
                        SizedBox(width: 8.w),
                        const Flexible(child: Text('In Repertoire')),
                      ],
                    )
                  : const Text('Add Position'),
            ),
          ),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: column(
          Column(
            children: [
              const PageHeaderRow(title: 'Add Position'),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, bounds) {
                    // The board gives way on a short phone or to large text,
                    // so a few lines of moves always show under it.
                    final notation = MediaQuery.textScalerOf(context).scale(96);
                    final boardSize = math.min(
                      math.min(bounds.maxWidth - 2 * gutter, 440.0),
                      math.max(128.0, bounds.maxHeight - 60 - notation),
                    );
                    return Padding(
                      padding: EdgeInsets.fromLTRB(gutter, 4.h, gutter, 0),
                      child: Column(
                        children: [
                          _tiltingBoard(boardSize, settings),
                          SizedBox(height: 4.h),
                          _lineRow(
                            settings: settings,
                            canReset: _root.children.isNotEmpty,
                            name: label?.fullTitle,
                          ),
                          Expanded(
                            child: SingleChildScrollView(
                              key: const ValueKey(
                                'repertoire-position-notation',
                              ),
                              controller: _notationScroll,
                              // Room for the last move to rise over a snack.
                              padding: EdgeInsets.only(bottom: 64.h),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (_root.children.firstOrNull
                                      case final first?)
                                    ..._notationRows(
                                      first,
                                      alternatives: _root.children.skip(1),
                                      depth: 0,
                                      settings: settings,
                                      saved: saved,
                                    ),
                                  SizedBox(height: 12.h),
                                  Text(
                                    overlaps
                                        ? 'Games that reach it show up, live '
                                              'ones too. Some may also sit '
                                              'under an opening you follow.'
                                        : 'Games that reach it show up, live '
                                              'ones too.',
                                    textAlign: TextAlign.center,
                                    style: discoveryType(
                                      context,
                                      DiscoveryType.meta,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The chevron's place at the end of every tree row, held even when the
  /// row has nothing under it so the ECO codes stand in one column. Its ink
  /// ends on the gutter, as the header's last glyph does.
  Widget _branchSlot({
    required bool expanded,
    required String label,
    Key? key,
    VoidCallback? onPressed,
  }) {
    final colors = context.colors;
    return Transform.translate(
      offset: Offset(SearchHeaderMetrics.trailingReach, 0),
      child: SizedBox.square(
        dimension: 48,
        child: onPressed == null
            ? null
            : IconButton(
                key: key,
                onPressed: onPressed,
                tooltip: '${expanded ? 'Collapse' : 'Expand'} $label',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 48,
                  height: 48,
                ),
                icon: AnimatedRotation(
                  turns: expanded ? .5 : 0,
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 22.sp,
                    color: colors.textSecondary,
                  ),
                ),
              ),
      ),
    );
  }

  /// The width a tick takes at the start of a tree row; a volume's letter
  /// stands centred over the same column.
  static const double _tickSlot = 24;

  /// An ECO volume: its letter over the ticks' column and its name over the
  /// openings', folding everything under it while browsing.
  Widget _volumeRow(OpeningTreeVolume volume) {
    final colors = context.colors;
    final style = discoveryType(context, DiscoveryType.body);
    return Padding(
      key: ValueKey('repertoire-tree-volume:${volume.letter}'),
      padding: EdgeInsets.only(top: 12.h),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              button: volume.collapsible,
              expanded: volume.collapsible ? volume.expanded : null,
              label: 'ECO ${volume.letter}, ${volume.name}',
              excludeSemantics: true,
              onTap: volume.collapsible
                  ? () => _toggleVolume(volume.letter)
                  : null,
              child: InkWell(
                onTap: volume.collapsible
                    ? () => _toggleVolume(volume.letter)
                    : null,
                borderRadius: BorderRadius.circular(12.br),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    children: [
                      SizedBox(
                        width: _tickSlot,
                        child: Text(
                          volume.letter,
                          textAlign: TextAlign.center,
                          style: style.copyWith(color: colors.textSecondary),
                        ),
                      ),
                      SizedBox(width: 12.w),
                      Expanded(
                        child: Text(
                          volume.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: style,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          _branchSlot(
            key: ValueKey('repertoire-tree-volume-fold:${volume.letter}'),
            expanded: volume.expanded,
            label: volume.name,
            onPressed: volume.collapsible
                ? () => _toggleVolume(volume.letter)
                : null,
          ),
        ],
      ),
    );
  }

  /// One opening in the tree: the row (and its tick) picks it, the chevron
  /// folds what is under it. An opening already saved stays ticked and
  /// cannot be picked again.
  Widget _treeRow(OpeningTreeEntry row, String query) {
    final colors = context.colors;
    final suggestion = row.suggestion;
    final selection = suggestion.selection;
    final id = RepertoireOpening(selection).id;
    final saved = widget.savedIds.contains(id);
    final ticked = saved || _picked.containsKey(id);
    final parts = suggestion.fullTitle.split(' › ');
    final title = parts.last;
    // The rest of the name only where the tree does not already say it. A
    // line, and a code inside a family (often named as the family is), is
    // told apart by the move that makes it.
    final after = openingAfterLine(suggestion.movePath);
    final String? detail = saved
        ? 'In Repertoire'
        : !suggestion.isAggregate || (!suggestion.isFamily && row.depth > 0)
        // A line named by its move ("6.f4") needs no "After 6.f4".
        ? (after != null && after.endsWith(title) ? null : after)
        : row.depth == 0 && parts.length > 1
        ? parts.take(parts.length - 1).join(' › ')
        : null;
    final searching = query.isNotEmpty;
    final base = discoveryType(
      context,
      DiscoveryType.label,
      color: searching && !row.matched
          ? colors.textSecondary
          : colors.textPrimary,
      weight: row.matched ? FontWeight.w600 : null,
    );
    final hit = row.matched ? openingTreeHighlight(title, query) : null;
    final meta = discoveryType(context, DiscoveryType.meta);
    final toggle = saved ? null : () => _togglePick(selection);
    final tick = SizedBox(
      width: _tickSlot,
      child: Checkbox(
        value: ticked,
        onChanged: toggle == null ? null : (_) => toggle(),
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: const VisualDensity(
          horizontal: VisualDensity.minimumDensity,
          vertical: VisualDensity.minimumDensity,
        ),
        checkColor: colors.textInverse,
        fillColor: WidgetStateProperty.resolveWith(
          (states) => !states.contains(WidgetState.selected)
              ? Colors.transparent
              : states.contains(WidgetState.disabled)
              ? colors.textSecondary
              : colors.textPrimary,
        ),
        side: WidgetStateBorderSide.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? BorderSide.none
              : BorderSide(color: colors.textSecondary, width: 1.5),
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      ),
    );
    final body = Semantics(
      container: true,
      checked: ticked,
      enabled: !saved,
      label: [
        suggestion.fullTitle,
        'ECO ${suggestion.codeLabel}',
        if (saved) 'in Repertoire',
      ].join(', '),
      onTap: toggle,
      excludeSemantics: true,
      child: InkWell(
        onTap: toggle,
        borderRadius: BorderRadius.circular(12.br),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: EdgeInsetsDirectional.only(
              start: math.min(row.depth, 4) * 20.w,
              top: 6.h,
              bottom: 6.h,
            ),
            child: Row(
              children: [
                tick,
                SizedBox(width: 12.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text.rich(
                        hit == null
                            ? TextSpan(text: title)
                            : TextSpan(
                                children: [
                                  TextSpan(text: title.substring(0, hit.$1)),
                                  TextSpan(
                                    text: title.substring(hit.$1, hit.$2),
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                  TextSpan(text: title.substring(hit.$2)),
                                ],
                              ),
                        style: base,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (detail != null)
                        Text(
                          detail,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: meta,
                        ),
                    ],
                  ),
                ),
                SizedBox(width: 8.w),
                Text(
                  suggestion.codeLabel,
                  maxLines: 1,
                  style: discoveryType(
                    context,
                    DiscoveryType.meta,
                    tabular: true,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return Row(
      key: ValueKey('repertoire-tree:${suggestion.id}'),
      children: [
        Expanded(child: body),
        _branchSlot(
          key: ValueKey('repertoire-tree-expand:${suggestion.id}'),
          expanded: row.expanded,
          label: suggestion.fullTitle,
          onPressed: row.hasChildren ? () => _toggleBranch(row) : null,
        ),
      ],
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
    String? name,
  }) {
    final colors = context.colors;
    final Widget lead;
    if (_root.children.isEmpty) {
      lead = Text(
        'Play moves',
        style: discoveryType(context, DiscoveryType.meta),
      );
    } else if (widget.savingPosition) {
      lead = Text(
        name ?? '',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: discoveryType(context, DiscoveryType.body),
      );
    } else {
      lead = _openingLine(settings);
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
            onPressed: identical(_current, _root)
                ? null
                : () => _rewind(reset: false),
          ),
          Transform.translate(
            // The last glyph's ink ends on the gutter, as the header's does.
            offset: Offset(SearchHeaderMetrics.trailingReach, 0),
            child: glyph(
              tooltip: 'Reset board',
              icon: Icons.restart_alt_rounded,
              onPressed: !canReset
                  ? null
                  : widget.savingPosition
                  ? _clearBoard
                  : () => _rewind(reset: true),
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
        onChanged: (_) => setState(() {
          // A new query opens its own answers.
          _searchExpanded.clear();
          _searchCollapsed.clear();
          _refreshTree();
        }),
        onCloseTap: () => setState(_clearSearch),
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
