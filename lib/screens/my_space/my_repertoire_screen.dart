import 'package:chessever2/providers/auth_state_provider.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/screens/chessboard/widgets/chess_board_from_fen_new.dart'
    show GameCardChessboard;
import 'package:chessever2/screens/collections/opening_event_card.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/discovery_common.dart'
    show DiscoverySectionHeader, DiscoveryType, discoveryType;
import 'package:chessever2/screens/library/widgets/library_context_menu.dart'
    show LibraryMenuAction;
import 'package:chessever2/screens/group_event/smart_event/smart_event_screen.dart';
import 'package:chessever2/screens/group_event/smart_event/smart_event_tiers.dart';
import 'package:chessever2/screens/my_space/providers/my_repertoire_provider.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_positions_provider.dart';
import 'package:chessever2/screens/my_space/widgets/repertoire_opening_picker.dart';
import 'package:chessever2/widgets/page_header_row.dart';
import 'package:chessever2/screens/my_space/widgets/repertoire_position_games.dart';
import 'package:chessever2/screens/my_space/widgets/repertoire_star.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/game_filter/game_filter_dialog.dart';
import 'package:chessever2/widgets/ink_fab.dart' show InkFabStack;
import 'package:chessever2/widgets/paywall/premium_paywall_sheet.dart';
import 'package:chessever2/widgets/search/opening_position_preview.dart';
import 'package:chessever2/widgets/popover_add_fab.dart';
import 'package:chessever2/widgets/search/opening_search_suggestion.dart';
import 'package:chessever2/widgets/search_mode/search_mode_filter_button.dart';
import 'package:chessever2/widgets/search_mode/search_mode.dart'
    show SearchHeaderMetrics;
import 'package:chessever2/widgets/segmented_switcher.dart';
import 'package:dartchess/dartchess.dart' show Side;
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Asks for Premium for [feature]: the paywall sheet, with the watch-an-ad
/// unlock beside the subscription where [rewarded] allows it. Resolves to
/// whether the reader may go on.
typedef RepertoirePremiumPrompt =
    Future<bool> Function(
      BuildContext context,
      String feature, {
      required bool rewarded,
    });

/// The sheet Repertoire asks with, a provider so tests can stand in for it.
final repertoirePremiumPromptProvider = Provider<RepertoirePremiumPrompt>(
  (ref) =>
      (context, feature, {required rewarded}) => showPremiumPaywallSheet(
        context: context,
        featureId: feature,
        returnTo: 'my_space/my_repertoire',
        allowRewarded: rewarded,
      ),
);

class MyRepertoireScreen extends ConsumerWidget {
  const MyRepertoireScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const MyRepertoireScreen()));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(currentUserProvider.select((user) => user?.id));
    return _PrivateRepertoire(key: ValueKey(account), account: account);
  }
}

class _PrivateRepertoire extends ConsumerStatefulWidget {
  const _PrivateRepertoire({required super.key, required this.account});

  final String? account;

  @override
  ConsumerState<_PrivateRepertoire> createState() => _PrivateRepertoireState();
}

class _PrivateRepertoireState extends ConsumerState<_PrivateRepertoire> {
  static const _games = 0;
  static const _repertoire = 1;
  // Without access the screen opens on the list: Games asks first.
  late int _selectedTab =
      ref.read(_provider).openings.isEmpty || !ref.read(premiumAccessProvider)
      ? _repertoire
      : _games;
  bool _asking = false;
  bool _editing = false;
  RepertoirePosition? _activePosition;
  get _positionsProvider => repertoirePositionsProvider(widget.account);

  var _disposed = false;
  get _provider => myRepertoireProvider(widget.account);

  bool get _sameAccount =>
      !_disposed &&
      mounted &&
      ref.read(currentUserProvider)?.id == widget.account;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// Past [freeRepertoireEntries] only a paid subscription saves more.
  Future<void> _upgrade() => _ask('my_repertoire_entries', rewarded: false);

  /// Whether a free reader's openings and positions fill every free slot.
  bool get _full =>
      !ref.read(subscriptionProvider).isSubscribed &&
      repertoireFull(
        openings: ref.read(_provider).openings.length,
        positions: ref.read(_positionsProvider).length,
      );

  /// One prompt at a time: a second tap while one is open is a no.
  Future<bool> _ask(String feature, {required bool rewarded}) async {
    if (_asking) return false;
    _asking = true;
    try {
      return await ref.read(repertoirePremiumPromptProvider)(
        context,
        feature,
        rewarded: rewarded,
      );
    } finally {
      _asking = false;
    }
  }

  void _showMessage(String message) {
    showAppSnack(context, message, tone: AppSnackTone.danger);
  }

  Future<void> _pickOpening() async {
    if (_editing) return;
    _editing = true;
    try {
      if (_full) {
        await _upgrade();
        return;
      }
      final opening = await Navigator.of(context).push<OpeningSearchSelection>(
        MaterialPageRoute(builder: (_) => const RepertoireOpeningPicker()),
      );
      if (opening == null || !_sameAccount) return;
      final result = await ref
          .read(_provider.notifier)
          .save(opening, premium: ref.read(subscriptionProvider).isSubscribed);
      if (!mounted || !_sameAccount) return;
      switch (result) {
        case RepertoireSave.saved:
          setState(() => _selectedTab = _repertoire);
          showAppSnack(
            context,
            'Opening added',
            tone: AppSnackTone.success,
            actionLabel: 'See games',
            onAction: () => _select(_games),
          );
        case RepertoireSave.duplicate:
          _showMessage('That opening is already in your repertoire.');
        case RepertoireSave.limit:
          await _upgrade();
        case RepertoireSave.unavailable:
          _showMessage('Couldn’t save this opening. Try again.');
      }
    } finally {
      _editing = false;
    }
  }

  Future<void> _pickPosition() async {
    if (_editing) return;
    _editing = true;
    try {
      if (_full) {
        await _upgrade();
        return;
      }
      final followed =
          ref.read(_provider).gamesFilter?.eco.exactEcoCodes.toSet() ??
          <String>{};
      final position = await Navigator.of(context).push<RepertoirePosition>(
        MaterialPageRoute(
          builder: (_) =>
              RepertoireOpeningPicker.position(followedEcoCodes: followed),
        ),
      );
      if (position == null || !_sameAccount) return;
      final result = await ref
          .read(_positionsProvider.notifier)
          .save(position, premium: ref.read(subscriptionProvider).isSubscribed);
      if (!_sameAccount) return;
      switch (result) {
        case PositionSave.saved:
          setState(() => _selectedTab = _repertoire);
        case PositionSave.duplicate:
          _showMessage('That position is already in your repertoire.');
        case PositionSave.limit:
          await _upgrade();
        case PositionSave.unavailable:
          _showMessage('Couldn’t save this position. Try again.');
      }
    } finally {
      _editing = false;
    }
  }

  Future<void> _removePosition(RepertoirePosition position) async {
    final saved = await ref
        .read(_positionsProvider.notifier)
        .remove(position.id);
    if (!_sameAccount) return;
    if (!saved) {
      _showMessage('Couldn’t remove this position.');
    } else if (_activePosition?.id == position.id) {
      setState(() => _activePosition = null);
    }
  }

  void _showPositionGames(RepertoirePosition position) => setState(() {
    _activePosition = position;
    _selectedTab = _games;
  });

  Future<void> _setFilters() async {
    final next = await showGameFilterDialog(
      context: context,
      currentFilter: ref.read(_provider).filters,
      levelTiers: kSmartEventRatingTiers,
      showSortSection: true,
      showLiveFilter: false,
      showResultFilter: false,
      showFormatFilter: false,
      showColorFilter: false,
      showYearFilter: false,
    );
    if (next == null || !_sameAccount) return;
    final saved = await ref.read(_provider.notifier).setFilters(next);
    if (!saved && _sameAccount) _showMessage('Couldn’t save your filters.');
  }

  Future<void> _remove(RepertoireOpening opening) async {
    final saved = await ref.read(_provider.notifier).remove(opening.id);
    if (!_sameAccount) return;
    if (!saved) _showMessage('Couldn’t remove this opening.');
  }

  /// Opening games are Premium, with the watch-an-ad unlock beside the
  /// subscription. Declined, the list stays where it is.
  Future<void> _select(int tab) async {
    if (tab == _games &&
        ref.read(_provider).openings.isNotEmpty &&
        !ref.read(premiumAccessProvider)) {
      // The switch stays on the list while access is asked for.
      setState(() {});
      if (!await _ask('my_repertoire_games', rewarded: true)) return;
      if (!_sameAccount) return;
    }
    setState(() {
      _selectedTab = tab;
      if (tab == _games) _activePosition = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final repertoire = ref.watch(_provider);
    final subscribed = ref.watch(
      subscriptionProvider.select((state) => state.isSubscribed),
    );
    final query = repertoire.gamesFilter;
    final positions = ref.watch(_positionsProvider);
    final hasEntries = query != null || positions.isNotEmpty;
    final activePosition = _activePosition;
    final gamesSelected = _selectedTab == _games;
    final gutter = SearchHeaderMetrics.gutter;
    return Scaffold(
      backgroundColor: context.colors.background,
      // The app's one add: the ink button with its choices, as on My Space
      // and Prep. Games keeps its corner for its own Live first capsule.
      floatingActionButton: hasEntries && gamesSelected
          ? null
          : InkFabStack(
              children: [
                PopoverAddFab<_RepertoireAdd>(
                  key: const ValueKey('repertoire_add'),
                  label: 'Add to Repertoire',
                  choices: const [
                    PopoverAddChoice(
                      leading: Icon(Icons.auto_stories_outlined),
                      label: 'Add Opening',
                      value: _RepertoireAdd.opening,
                    ),
                    PopoverAddChoice(
                      leading: Icon(Icons.grid_view_outlined),
                      label: 'Add Position',
                      value: _RepertoireAdd.position,
                    ),
                  ],
                  onPicked: (add) => add == _RepertoireAdd.opening
                      ? _pickOpening()
                      : _pickPosition(),
                ),
              ],
            ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeaderRow(
              title: 'Repertoire',
              trailing: [
                if (query != null) const RepertoireStar(title: 'Repertoire'),
                if (gamesSelected &&
                    query != null &&
                    activePosition == null) ...[
                  const SmartEventGamesLayoutButton(),
                  SearchModeFilterButton(
                    count:
                        repertoire.filters.activeFilterCount +
                        repertoire.filters.activeSortCount,
                    onTap: _setFilters,
                  ),
                ],
              ],
            ),
            if (hasEntries)
              Padding(
                padding: EdgeInsets.fromLTRB(gutter, 4.h, gutter, 12.h),
                child: SegmentedSwitcher(
                  height: 40,
                  options: const ['Games', 'Repertoire'],
                  currentSelection: _selectedTab,
                  initialSelection: _selectedTab,
                  onSelectionChanged: _select,
                ),
              ),
            Expanded(
              child: !hasEntries
                  ? const _EmptyRepertoire()
                  : gamesSelected
                  ? (activePosition != null
                        ? RepertoirePositionGames(
                            key: ValueKey(activePosition.id),
                            position: activePosition,
                            onClear: () =>
                                setState(() => _activePosition = null),
                          )
                        : query != null
                        ? RepertoireSmartEventGames(
                            key: ValueKey(query.eco),
                            filter: query,
                          )
                        : const _QuietNote(
                            'Tap a saved position to see its games.',
                          ))
                  : _RepertoireList(
                      repertoire: repertoire,
                      subscribed: subscribed,
                      onSeeGames: () => _select(_games),
                      onRemove: _remove,
                      positions: positions,
                      onRemovePosition: _removePosition,
                      onViewPosition: _showPositionGames,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _RepertoireAdd { opening, position }

/// The back row every pushed page shares ([SearchHeaderMetrics]): the
/// chevron at the leading inset, the page's name in [PageTitle], bare
/// glyphs last, the final one on the gutter.
/// Nothing saved yet: a real opening on a real board, what the page does in
/// one line, and the add button under the thumb.
class _EmptyRepertoire extends StatelessWidget {
  const _EmptyRepertoire();

  /// The Ruy Lopez after 3.Bb5, its last move marked as a game card marks it.
  static const _example = ['e4', 'e5', 'Nf3', 'Nc6', 'Bb5'];

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final gutter = SearchHeaderMetrics.gutter;
    final end = openingLineEnd(moves: _example);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      padding: EdgeInsets.fromLTRB(
        gutter,
        40.h,
        gutter,
        MediaQuery.viewPaddingOf(context).bottom + 120.h,
      ),
      children: [
        Center(
          child: ExcludeSemantics(
            child: GameCardChessboard(
              fen: end.fen,
              lastMove: end.lastMove,
              boardSize: 132.sp,
              orientation: Side.white,
              showCoordinates: false,
              animateEnding: false,
              grounded: false,
            ),
          ),
        ),
        SizedBox(height: 24.h),
        Text(
          'Follow your openings',
          textAlign: TextAlign.center,
          style: AppTypography.textLgBold.copyWith(color: colors.textPrimary),
        ),
        SizedBox(height: 8.h),
        Text(
          'Save an opening or a position with +.\n'
          'Every game that reaches it gathers here.',
          textAlign: TextAlign.center,
          style: AppTypography.textSmRegular.copyWith(
            color: colors.textSecondary,
            height: 20 / 14,
          ),
        ),
        SizedBox(height: 16.h),
        const Center(child: _PrivacyNote()),
      ],
    );
  }
}

/// One quiet line where a list would be.
class _QuietNote extends StatelessWidget {
  const _QuietNote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: EdgeInsets.all(32.sp),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: AppTypography.textSmMedium.copyWith(
          color: context.colors.textSecondary,
        ),
      ),
    ),
  );
}

class _PrivacyNote extends StatelessWidget {
  const _PrivacyNote({this.allowance});

  /// "2 of 5 free", for a reader without a subscription.
  final String? allowance;

  @override
  Widget build(BuildContext context) {
    final style = discoveryType(context, DiscoveryType.meta);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.lock_outline_rounded, size: 13.sp, color: style.color),
        SizedBox(width: 6.w),
        Flexible(child: Text('Only you can see your repertoire', style: style)),
        if (allowance case final free?) ...[
          Text(' · ', style: style),
          Text(
            free,
            key: const ValueKey('repertoire_free_count'),
            style: style.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ],
    );
  }
}

/// "After 3.Bb5" / "After 5...a6": where a line stops, as a saved opening
/// on My Space says it.
class _RepertoireList extends StatelessWidget {
  const _RepertoireList({
    required this.repertoire,
    required this.subscribed,
    required this.onSeeGames,
    required this.onRemove,
    required this.positions,
    required this.onRemovePosition,
    required this.onViewPosition,
  });

  final RepertoireState repertoire;

  /// Only a paid subscription lifts [freeRepertoireEntries].
  final bool subscribed;
  final VoidCallback onSeeGames;
  final ValueChanged<RepertoireOpening> onRemove;
  final List<RepertoirePosition> positions;
  final ValueChanged<RepertoirePosition> onRemovePosition;
  final ValueChanged<RepertoirePosition> onViewPosition;

  @override
  Widget build(BuildContext context) {
    final gutter = SearchHeaderMetrics.gutter;
    final openings = repertoire.openings;
    Widget card(Widget child, Key key) => Padding(
      key: key,
      padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 12.h),
      child: child,
    );
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewPaddingOf(context).bottom + 120.h,
      ),
      children: [
        if (openings.isNotEmpty) ...[
          DiscoverySectionHeader(
            title: 'Openings',
            count: openings.length,
            gutter: gutter,
          ),
          SizedBox(height: 8.h),
          for (final opening in openings)
            card(
              _savedCard(
                name: opening.selection.hierarchyLabel,
                code: opening.selection.codeLabel,
                moves: opening.selection.movePath,
                onTap: onSeeGames,
                onRemove: () => onRemove(opening),
                removeLabel: 'Remove opening',
              ),
              ValueKey(opening.id),
            ),
        ],
        if (positions.isNotEmpty) ...[
          if (openings.isNotEmpty) SizedBox(height: 12.h),
          DiscoverySectionHeader(
            title: 'Positions',
            count: positions.length,
            gutter: gutter,
          ),
          SizedBox(height: 8.h),
          for (final position in positions)
            card(
              _savedCard(
                name: position.title,
                moves: position.moves,
                fen: position.fen,
                onTap: () => onViewPosition(position),
                onRemove: () => onRemovePosition(position),
                removeLabel: 'Remove position',
              ),
              ValueKey(position.id),
            ),
        ],
        SizedBox(height: 8.h),
        Center(
          child: _PrivacyNote(
            allowance: subscribed
                ? null
                : '${openings.length + positions.length} of '
                      '$freeRepertoireEntries free',
          ),
        ),
      ],
    );
  }

  /// A saved line as every opening card draws it ([OpeningEventCard]): the
  /// line's position with its last move marked, its name, its code and
  /// where it stops. Remove sits in the card's menu, not on its face.
  Widget _savedCard({
    required String name,
    required List<String> moves,
    required VoidCallback onTap,
    required VoidCallback onRemove,
    required String removeLabel,
    String? code,
    String? fen,
  }) {
    final end = openingLineEnd(moves: moves, fen: fen);
    // A family saved by its code alone plays its catalog line on the card.
    final familyOnly = end.fen == null && code != null;
    return OpeningEventCard(
      name: name,
      eco: familyOnly ? code : null,
      fen: end.fen,
      lastMove: end.lastMove,
      caption: [
        if (code != null && !familyOnly) code,
        ?openingAfterLine(moves),
      ].join(' · '),
      onTap: () {
        HapticFeedbackService.cardTap();
        onTap();
      },
      menuActions: (_) => [
        LibraryMenuAction(
          icon: Icons.grid_view_outlined,
          label: 'See games',
          onSelected: onTap,
        ),
        LibraryMenuAction(
          icon: Icons.delete_outline_rounded,
          label: removeLabel,
          destructive: true,
          onSelected: onRemove,
        ),
      ],
    );
  }
}
