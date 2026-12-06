import 'package:chessever2/providers/auth_state_provider.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/screens/group_event/smart_event/smart_event_screen.dart';
import 'package:chessever2/screens/group_event/smart_event/smart_event_tiers.dart';
import 'package:chessever2/screens/my_space/providers/my_repertoire_provider.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_positions_provider.dart';
import 'package:chessever2/screens/my_space/widgets/repertoire_opening_picker.dart';
import 'package:chessever2/screens/my_space/widgets/repertoire_position_games.dart';
import 'package:chessever2/screens/my_space/widgets/repertoire_star.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/game_filter/game_filter_dialog.dart';
import 'package:chessever2/widgets/paywall/premium_paywall_sheet.dart';
import 'package:chessever2/widgets/search/opening_position_preview.dart';
import 'package:chessever2/widgets/search/opening_search_suggestion.dart';
import 'package:chessever2/widgets/segmented_switcher.dart';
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
  bool _justAdded = false;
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
      if (!_sameAccount) return;
      switch (result) {
        case RepertoireSave.saved:
          setState(() {
            _selectedTab = _repertoire;
            _justAdded = true;
          });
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
          setState(() {
            _selectedTab = _repertoire;
            _justAdded = false;
          });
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
    _justAdded = false;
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
    if (!saved) {
      _showMessage('Couldn’t remove this opening.');
    } else {
      setState(() => _justAdded = false);
    }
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
      if (tab == _games) {
        _justAdded = false;
        _activePosition = null;
      }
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
    return Scaffold(
      backgroundColor: context.colors.background,
      appBar: AppBar(
        backgroundColor: context.colors.background,
        title: const Text('Repertoire'),
        actions: [
          if (query != null) const RepertoireStar(title: 'Repertoire'),
          if (gamesSelected && query != null && activePosition == null) ...[
            const SmartEventGamesLayoutButton(),
            Badge.count(
              isLabelVisible:
                  repertoire.filters.hasActiveFilters ||
                  repertoire.filters.hasActiveSorts,
              count:
                  repertoire.filters.activeFilterCount +
                  repertoire.filters.activeSortCount,
              alignment: AlignmentDirectional.topEnd,
              offset: const Offset(-7, 5),
              child: IconButton(
                tooltip: 'Filters',
                onPressed: _setFilters,
                icon: const Icon(Icons.tune_rounded),
              ),
            ),
          ],
          const SizedBox(width: 6),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            if (hasEntries)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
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
                  ? _EmptyRepertoire(
                      onAdd: _pickOpening,
                      onAddPosition: _pickPosition,
                    )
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
                        : Center(
                            child: TextButton(
                              onPressed: () => _select(_repertoire),
                              child: const Text('Choose a saved position'),
                            ),
                          ))
                  : _RepertoireList(
                      repertoire: repertoire,
                      subscribed: subscribed,
                      justAdded: _justAdded,
                      onAdd: _pickOpening,
                      onSeeGames: () => _select(_games),
                      onRemove: _remove,
                      positions: positions,
                      onAddPosition: _pickPosition,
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

class _EmptyRepertoire extends StatelessWidget {
  const _EmptyRepertoire({required this.onAdd, required this.onAddPosition});
  final VoidCallback onAdd;
  final VoidCallback onAddPosition;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(32, 24, 32, 64),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Follow the openings and positions you play',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Text(
            'Add an opening or an exact board position to follow matching games.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: 208,
            child: FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add Opening'),
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: 208,
            child: FilledButton.icon(
              onPressed: onAddPosition,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add Position'),
            ),
          ),
          const SizedBox(height: 12),
          _PrivacyNote(),
        ],
      ),
    ),
  );
}

class _PrivacyNote extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(
        Icons.lock_outline_rounded,
        size: 14,
        color: context.colors.textSecondary,
      ),
      const SizedBox(width: 5),
      Flexible(
        child: Text(
          'Only you can see your repertoire',
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: context.colors.textSecondary),
        ),
      ),
    ],
  );
}

class _RepertoireList extends StatelessWidget {
  const _RepertoireList({
    required this.repertoire,
    required this.subscribed,
    required this.justAdded,
    required this.onAdd,
    required this.onSeeGames,
    required this.onRemove,
    required this.positions,
    required this.onAddPosition,
    required this.onRemovePosition,
    required this.onViewPosition,
  });

  final RepertoireState repertoire;

  /// Only a paid subscription lifts [freeRepertoireEntries].
  final bool subscribed;
  final bool justAdded;
  final VoidCallback onAdd;
  final VoidCallback onSeeGames;
  final ValueChanged<RepertoireOpening> onRemove;
  final List<RepertoirePosition> positions;
  final VoidCallback onAddPosition;
  final ValueChanged<RepertoirePosition> onRemovePosition;
  final ValueChanged<RepertoirePosition> onViewPosition;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
    children: [
      if (justAdded)
        Card(
          margin: const EdgeInsets.only(bottom: 14),
          color: context.colors.surface,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.check_circle_outline_rounded,
                      size: 19,
                      color: context.colors.titleAccent,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Opening added',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                const Text(
                  'Add another opening or see the games in your repertoire.',
                ),
                Wrap(
                  spacing: 4,
                  children: [
                    TextButton(
                      onPressed: onAdd,
                      child: const Text('Add Another Opening'),
                    ),
                    TextButton(
                      onPressed: onSeeGames,
                      child: const Text('See Games'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      // One free allowance for openings and positions together.
      if (!subscribed)
        Align(
          alignment: Alignment.centerRight,
          child: Text(
            '${repertoire.openings.length + positions.length} of '
            '$freeRepertoireEntries free',
            key: const ValueKey('repertoire_free_count'),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
        ),
      Row(
        children: [
          Expanded(
            child: Text(
              'Saved openings',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          if (!justAdded)
            IconButton(
              tooltip: 'Add Opening',
              onPressed: onAdd,
              icon: const Icon(Icons.add_rounded),
            ),
          if (justAdded) const SizedBox(height: 48),
        ],
      ),
      for (final opening in repertoire.openings)
        Padding(
          key: ValueKey(opening.id),
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: OpeningPositionPreview(
                  title: opening.selection.hierarchyLabel,
                  code: opening.selection.codeLabel,
                  moves: opening.selection.movePath,
                  size: 58,
                ),
              ),
              IconButton(
                tooltip: 'Delete opening',
                onPressed: () => onRemove(opening),
                icon: const Icon(Icons.delete_outline_rounded),
              ),
            ],
          ),
        ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: Text(
              'Saved positions',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          if (positions.isNotEmpty)
            IconButton(
              tooltip: 'Add Position',
              onPressed: onAddPosition,
              icon: const Icon(Icons.add_rounded),
            ),
        ],
      ),
      if (positions.isEmpty)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: onAddPosition,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add Position'),
          ),
        ),
      for (final position in positions)
        Row(
          key: ValueKey(position.id),
          children: [
            Expanded(
              child: InkWell(
                onTap: () => onViewPosition(position),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: OpeningPositionPreview(
                    title: position.title,
                    code: 'Position',
                    moves: position.moves,
                    fen: position.fen,
                    size: 58,
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Delete position',
              onPressed: () => onRemovePosition(position),
              icon: const Icon(Icons.delete_outline_rounded),
            ),
          ],
        ),
      const SizedBox(height: 16),
      Align(alignment: Alignment.centerLeft, child: _PrivacyNote()),
    ],
  );
}
