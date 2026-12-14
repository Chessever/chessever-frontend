import 'dart:async' show unawaited;

import 'package:chessever2/providers/auth_state_provider.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart'
    show GameRepository;
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/screens/chessboard/widgets/chess_board_from_fen_new.dart'
    show GameCardChessboard;
import 'package:chessever2/screens/collections/opening_event_card.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/discovery_common.dart'
    show DiscoverySectionHeader, DiscoveryType, discoveryType;
import 'package:chessever2/screens/library/widgets/library_context_menu.dart'
    show LibraryMenuAction;
import 'package:chessever2/screens/library/widgets/swipe_action_card.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_common.dart'
    show prepSegmentHeight;
import 'package:chessever2/screens/group_event/smart_event/smart_aggregate_event_provider.dart'
    show SmartAggregateEvent, smartAggregateEventRepositoryProvider;
import 'package:chessever2/screens/group_event/smart_event/smart_event_screen.dart';
import 'package:chessever2/screens/group_event/smart_event/smart_event_tiers.dart';
import 'package:chessever2/screens/my_space/providers/my_repertoire_provider.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_positions_provider.dart';
import 'package:chessever2/screens/my_space/widgets/repertoire_opening_picker.dart';
import 'package:chessever2/widgets/page_header_row.dart';
import 'package:chessever2/widgets/page_spring.dart';
import 'package:chessever2/screens/my_space/providers/repertoire_match.dart';
import 'package:chessever2/screens/my_space/widgets/repertoire_entry_games.dart';
import 'package:chessever2/screens/my_space/widgets/repertoire_star.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart' show kRedColor;
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/alert_dialog/alert_modal.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/card_context_menu.dart' show CardMoreButton;
import 'package:chessever2/widgets/game_filter/eco_filter_dropdown.dart'
    show warmEcoFilterBrowseTree;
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
import 'package:chessever2/widgets/space_shortcut_drafts.dart'
    show spaceEcoMovePath, spaceFenAfter;
import 'package:dartchess/dartchess.dart' show Move, Side;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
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
  const MyRepertoireScreen({super.key, this.positionKey, this.ecoCode});

  /// A push tap names the entry its game matched: the saved position's
  /// four-field key, or the ECO code of the opening it matched by.
  final String? positionKey;
  final String? ecoCode;

  static Future<void> open(
    BuildContext context, {
    String? positionKey,
    String? ecoCode,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) =>
          MyRepertoireScreen(positionKey: positionKey, ecoCode: ecoCode),
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(currentUserProvider.select((user) => user?.id));
    return _PrivateRepertoire(
      key: ValueKey(account),
      account: account,
      positionKey: positionKey,
      ecoCode: ecoCode,
    );
  }
}

class _PrivateRepertoire extends ConsumerStatefulWidget {
  const _PrivateRepertoire({
    required super.key,
    required this.account,
    this.positionKey,
    this.ecoCode,
  });

  final String? account;
  final String? positionKey;
  final String? ecoCode;

  @override
  ConsumerState<_PrivateRepertoire> createState() => _PrivateRepertoireState();
}

class _PrivateRepertoireState extends ConsumerState<_PrivateRepertoire> {
  static const _games = 0;
  static const _repertoire = 1;

  // The screen opens on Games when there are games the reader may see
  // without being asked; otherwise on the list, where Games asks first. A
  // repertoire of positions alone opens on the list too where the server is
  // known to answer by ECO code only: its feed could list nothing.
  late int _selectedTab = _hasEntries && _gamesAreOpen && !_unionUnreadable
      ? _games
      : _repertoire;

  /// The screen still shows the segment it opened on: the reader has not
  /// picked a segment or an entry, and the whole repertoire's first read has
  /// not answered. Only then does that read move the screen ([build]).
  bool _landed = true;

  /// Positions alone, on a server already known to answer by ECO code only.
  bool get _unionUnreadable =>
      ref
          .read(repertoireMatchProvider(widget.account))
          .fallbackEcoCodes
          .isEmpty &&
      GameRepository.repertoireRpcsMissing;

  /// The whole repertoire's feed has been shown. Built on first use and then
  /// kept, so leaving Games and coming back finds its rows and its place.
  late bool _unionOpened = _selectedTab == _games;

  /// The segments as pages, as on every other tabbed page: a swipe turns
  /// between them and a tap springs there ([_select]).
  late final PageController _pages = PageController(initialPage: _selectedTab);

  bool _detailOpen = false;
  bool _asking = false;
  bool _editing = false;

  NotifierFamilyProvider<
    RepertoirePositionsNotifier,
    List<RepertoirePosition>,
    String?
  >
  get _positionsProvider => repertoirePositionsProvider(widget.account);

  NotifierFamilyProvider<MyRepertoireNotifier, RepertoireState, String?>
  get _provider => myRepertoireProvider(widget.account);

  var _disposed = false;

  bool get _sameAccount =>
      !_disposed &&
      mounted &&
      ref.read(currentUserProvider)?.id == widget.account;

  bool get _hasEntries =>
      ref.read(_provider).openings.isNotEmpty ||
      ref.read(_positionsProvider).isNotEmpty;

  /// Opening games are Premium, with the watch-an-ad unlock beside the
  /// subscription; a saved position's games are free. So the whole
  /// repertoire's feed is open to a reader with access, and to one who
  /// saved positions only.
  bool get _gamesAreOpen =>
      ref.read(_provider).openings.isEmpty || ref.read(premiumAccessProvider);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _openPushedEntry();
      // The opening picker shows the whole catalog tree: build it off the
      // UI isolate now, so the picker opens with it ready.
      if (mounted) unawaited(warmEcoFilterBrowseTree());
    });
  }

  /// A repertoire push named the entry its standout game matched: open
  /// that entry's games. An entry no longer saved just leaves the
  /// repertoire where it opened.
  void _openPushedEntry() {
    if (!_sameAccount) return;
    final key = widget.positionKey?.trim();
    final eco = widget.ecoCode?.trim().toUpperCase();
    if ((key == null || key.isEmpty) && (eco == null || eco.isEmpty)) {
      return;
    }
    if (key != null && key.isNotEmpty) {
      for (final position in ref.read(_positionsProvider)) {
        if (position.id == key) {
          _showPosition(position);
          return;
        }
      }
      for (final opening in ref.read(_provider).openings) {
        if (opening.match.positionKeys.contains(key)) {
          unawaited(_showOpening(opening));
          return;
        }
      }
    }
    if (eco != null && eco.isNotEmpty) {
      for (final opening in ref.read(_provider).openings) {
        if (opening.match.ecoCodes.contains(eco) ||
            opening.match.fallbackEcoCodes.contains(eco)) {
          unawaited(_showOpening(opening));
          return;
        }
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _pages.dispose();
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

  /// A failure by default. Something that did not fail (the entry is
  /// already saved) says so in the neutral tone.
  void _showMessage(String message, {AppSnackTone tone = AppSnackTone.danger}) {
    showAppSnack(context, message, tone: tone);
  }

  Future<void> _pickOpening() async {
    if (_editing) return;
    _editing = true;
    try {
      if (_full) {
        await _upgrade();
        return;
      }
      final savedIds = {
        for (final opening in ref.read(_provider).openings) opening.id,
      };
      final picks = await Navigator.of(context)
          .push<List<OpeningSearchSelection>>(
            MaterialPageRoute(
              builder: (_) => RepertoireOpeningPicker(savedIds: savedIds),
            ),
          );
      if (picks == null || picks.isEmpty || !_sameAccount) return;
      final result = await ref
          .read(_provider.notifier)
          .saveAll(picks, premium: ref.read(subscriptionProvider).isSubscribed);
      if (!mounted || !_sameAccount) return;
      final single = picks.length == 1;
      if (result.failed) {
        _showMessage(
          single
              ? 'Couldn’t save this opening. Try again.'
              : 'Couldn’t save these openings. Try again.',
        );
        return;
      }
      final added = result.added;
      if (added.isNotEmpty) {
        setState(() => _selectedTab = _repertoire);
        _jumpToTab(_repertoire);
        final one = added.length == 1
            ? ref
                  .read(_provider)
                  .openings
                  .where((item) => item.id == added.single.id)
                  .firstOrNull
            : null;
        showAppSnack(
          context,
          added.length == 1
              ? 'Opening added'
              : '${added.length} openings added',
          tone: AppSnackTone.success,
          actionLabel: 'See games',
          onAction: () => one == null ? _select(_games) : _showOpening(one),
        );
      } else if (result.duplicates > 0 && !result.limited) {
        _showMessage(
          single
              ? 'That opening is already in your repertoire.'
              : 'Those openings are already in your repertoire.',
          tone: AppSnackTone.neutral,
        );
      }
      if (result.limited) await _upgrade();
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
      if (!mounted || !_sameAccount) return;
      switch (result) {
        case PositionSave.saved:
          setState(() => _selectedTab = _repertoire);
          _jumpToTab(_repertoire);
          showAppSnack(
            context,
            'Position added',
            tone: AppSnackTone.success,
            actionLabel: 'See games',
            onAction: () => _showPosition(position),
          );
        case PositionSave.duplicate:
          _showMessage(
            'That position is already in your repertoire.',
            tone: AppSnackTone.neutral,
          );
        case PositionSave.limit:
          await _upgrade();
        case PositionSave.unavailable:
          _showMessage('Couldn’t save this position. Try again.');
      }
    } finally {
      _editing = false;
    }
  }

  /// What the screen holds of an entry that is no longer saved.
  void _forget() {
    setState(() {
      if (!_hasEntries) {
        _selectedTab = _repertoire;
        _unionOpened = false;
      }
    });
    _jumpToTab(_selectedTab);
  }

  /// Lands the pages on [tab] without motion: a programmatic move (an
  /// entry just saved, the landing settled), as Prep Home jumps for the
  /// same.
  void _jumpToTab(int tab) {
    if (_pages.hasClients) _pages.jumpToPage(tab);
  }

  /// Removal is at once and undone from its snack. Undo saves the entry
  /// again through the same path a new one takes, so it comes back as the
  /// last of its section. The snack can outlive this screen: it works on
  /// the account's own providers, never on this State.
  Future<void> _removeOpening(RepertoireOpening opening) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final provider = _provider;
    final star = ref.read(provider).star;
    final removed = await ref.read(provider.notifier).remove(opening.id);
    if (!_sameAccount) return;
    if (!removed) {
      _showMessage('Couldn’t remove this opening.');
      return;
    }
    _forget();
    showAppSnackOn(
      messenger,
      'Opening removed',
      actionLabel: 'Undo',
      onAction: () async {
        final result = await container
            .read(provider.notifier)
            .save(
              opening.selection,
              premium: container.read(subscriptionProvider).isSubscribed,
            );
        // Removing the last opening took the star with it.
        if (result == RepertoireSave.saved &&
            star != RepertoireStarChoice.off &&
            container.read(provider).star == RepertoireStarChoice.off) {
          await container.read(provider.notifier).setStar(star);
        }
        if (!_sameAccount) return;
        if (result == RepertoireSave.limit) await _upgrade();
        if (result == RepertoireSave.unavailable) {
          _showMessage('Couldn’t bring this opening back.');
        }
      },
    );
  }

  Future<void> _removePosition(RepertoirePosition position) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final provider = _positionsProvider;
    final removed = await ref.read(provider.notifier).remove(position.id);
    if (!_sameAccount) return;
    if (!removed) {
      _showMessage('Couldn’t remove this position.');
      return;
    }
    _forget();
    showAppSnackOn(
      messenger,
      'Position removed',
      actionLabel: 'Undo',
      onAction: () async {
        final result = await container
            .read(provider.notifier)
            .save(
              position,
              premium: container.read(subscriptionProvider).isSubscribed,
            );
        if (!_sameAccount) return;
        if (result == PositionSave.limit) await _upgrade();
        if (result == PositionSave.unavailable) {
          _showMessage('Couldn’t bring this position back.');
        }
      },
    );
  }

  /// One saved position's games. Free, as they always were.
  void _showPosition(RepertoirePosition position) {
    if (!_sameAccount) return;
    _showEntry(_Entry.position(position), () => _removePosition(position));
  }

  /// One saved opening's games: Premium like the whole repertoire's, asked
  /// for the same way.
  Future<void> _showOpening(RepertoireOpening opening) async {
    if (!_sameAccount) return;
    if (!ref.read(premiumAccessProvider)) {
      if (!await _ask('my_repertoire_games', rewarded: true)) return;
      if (!_sameAccount) return;
    }
    _showEntry(_Entry.opening(opening), () => _removeOpening(opening));
  }

  Future<void> _showEntry(_Entry entry, Future<void> Function() remove) async {
    if (_detailOpen || !mounted) return;
    setState(() {
      _landed = false;
      _detailOpen = true;
    });
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (pageContext) => Consumer(
            builder: (context, ref, _) {
              final repertoire = ref.watch(_provider);
              final positions = ref.watch(_positionsProvider);
              final saved =
                  repertoire.openings.any(
                    (opening) => opening.id == entry.id,
                  ) ||
                  positions.any((position) => position.id == entry.id);
              return Scaffold(
                backgroundColor: context.colors.background,
                body: SafeArea(
                  bottom: false,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: ResponsiveHelper.contentMaxWidth,
                      ),
                      child: Column(
                        children: [
                          PageHeaderRow(
                            title: 'Repertoire',
                            trailing: [
                              if (repertoire.openings.isNotEmpty ||
                                  positions.isNotEmpty)
                                const RepertoireStar(title: 'Repertoire'),
                              const SmartEventGamesLayoutButton(),
                              SearchModeFilterButton(
                                count:
                                    repertoire.filters.activeFilterCount +
                                    repertoire.filters.activeSortCount,
                                onTap: _setFilters,
                              ),
                            ],
                          ),
                          Expanded(
                            child: RepertoireEntryGames(
                              key: ValueKey('repertoire_entry:${entry.id}'),
                              title: entry.title,
                              caption: entry.caption,
                              boardFen: entry.boardFen,
                              lastMove: entry.lastMove,
                              match: entry.match,
                              historyFen: entry.historyFen,
                              filter: repertoire.filters,
                              onClose: () => Navigator.of(pageContext).pop(),
                              onRemove: saved
                                  ? () => _confirmRemoveEntry(
                                      pageContext,
                                      entry,
                                      remove,
                                    )
                                  : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _detailOpen = false);
    }
  }

  /// Asks before an entry's games page removes it, then leaves the page once
  /// the entry is no longer saved. The removal itself offers Undo.
  Future<void> _confirmRemoveEntry(
    BuildContext pageContext,
    _Entry entry,
    Future<void> Function() remove,
  ) async {
    final confirmed = await showSmoothConfirmDialog(
      context: pageContext,
      title: 'Remove from Repertoire?',
      message:
          '${entry.title} leaves your Repertoire. You can restore it with Undo.',
      confirmText: 'Remove',
      isDangerous: true,
    );
    if (confirmed != true || !pageContext.mounted || !_sameAccount) return;
    await remove();
    if (!pageContext.mounted || !_sameAccount) return;
    final stillSaved =
        ref.read(_provider).openings.any((o) => o.id == entry.id) ||
        ref.read(_positionsProvider).any((p) => p.id == entry.id);
    if (!stillSaved) Navigator.of(pageContext).pop();
  }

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

  /// Games is the whole repertoire. With an opening saved it is Premium,
  /// with the watch-an-ad unlock beside the subscription. Declined, the
  /// list stays where it is.
  Future<void> _select(int tab) async {
    if (!_sameAccount) return;
    _landed = false;
    if (tab == _games && !_gamesAreOpen) {
      // The switch stays on the list while access is asked for.
      setState(() {});
      if (!await _ask('my_repertoire_games', rewarded: true)) return;
      if (!_sameAccount) return;
    }
    setState(() {
      _selectedTab = tab;
      if (tab == _games) {
        _unionOpened = true;
      }
    });
    if (!mounted) return;
    unawaited(_pages.springTo(tab, context: context));
  }

  @override
  Widget build(BuildContext context) {
    final repertoire = ref.watch(_provider);
    final subscribed = ref.watch(
      subscriptionProvider.select((state) => state.isSubscribed),
    );
    final gamesOpen =
        repertoire.openings.isEmpty || ref.watch(premiumAccessProvider);
    final positions = ref.watch(_positionsProvider);
    final hasEntries = repertoire.openings.isNotEmpty || positions.isNotEmpty;
    final gamesSelected = _selectedTab == _games;
    final gutter = SearchHeaderMetrics.gutter;
    if (_landed && _unionOpened && gamesSelected) {
      _settleLanding(repertoire);
    }
    final unionMatch = ref.watch(repertoireMatchProvider(widget.account));
    // Positions alone, on a server that answers by ECO code only: the whole
    // repertoire's feed can list nothing ([_union]).
    final unionUnread =
        unionMatch.fallbackEcoCodes.isEmpty &&
        repertoireFeedIsEcoOnly(
          ref,
          filter: repertoire.filters,
          match: unionMatch,
        );
    final feedShown =
        hasEntries && gamesSelected && !unionMatch.isEmpty && !unionUnread;
    return Scaffold(
      backgroundColor: context.colors.background,
      // The app's one add: the ink button with its choices, as on My Space
      // and Prep. Games keeps its corner for its own Live first capsule, on
      // the same edge: the page's column's, on a tablet too.
      floatingActionButtonLocation: _ColumnEndFloat(
        ResponsiveHelper.contentMaxWidth,
      ),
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
        // One column on a tablet, as Prep, Library and Likes keep theirs.
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: ResponsiveHelper.contentMaxWidth,
            ),
            child: Column(
              children: [
                PageHeaderRow(
                  title: 'Repertoire',
                  // Every glyph keeps its place whether or not it shows, so
                  // the star never moves as the segments and entries change.
                  trailing: [
                    _HeaderSlot(
                      visible: hasEntries,
                      child: const RepertoireStar(title: 'Repertoire'),
                    ),
                    _HeaderSlot(
                      visible: feedShown,
                      child: const SmartEventGamesLayoutButton(),
                    ),
                    _HeaderSlot(
                      visible: feedShown,
                      child: SearchModeFilterButton(
                        count:
                            repertoire.filters.activeFilterCount +
                            repertoire.filters.activeSortCount,
                        onTap: _setFilters,
                      ),
                    ),
                  ],
                ),
                if (hasEntries)
                  Padding(
                    padding: EdgeInsets.fromLTRB(gutter, 4.h, gutter, 12.h),
                    child: SegmentedSwitcher(
                      height: prepSegmentHeight(context),
                      options: const ['Games', 'Saved'],
                      currentSelection: _selectedTab,
                      initialSelection: _selectedTab,
                      onSelectionChanged: _select,
                    ),
                  ),
                Expanded(
                  // The segments are pages, as on every other tabbed
                  // page: a swipe turns between them, a tap springs
                  // there ([_select]), and each page is kept once built.
                  // Without access Games asks first ([_select]), so the
                  // swipe is locked until it is open. A page off screen
                  // holds no live stream and does not refresh
                  // ([RepertoireSmartEventGames.active]).
                  child: PageView(
                    controller: _pages,
                    physics: hasEntries && gamesOpen
                        ? null
                        : const NeverScrollableScrollPhysics(),
                    onPageChanged: (index) {
                      if (index == _selectedTab) return;
                      _landed = false;
                      setState(() {
                        _selectedTab = index;
                        if (index == _games) {
                          _unionOpened = true;
                        }
                      });
                    },
                    children: [
                      if (!hasEntries)
                        const _EmptyRepertoire()
                      else if (_unionOpened)
                        _union(
                          repertoire,
                          positions,
                          match: unionMatch,
                          unread: unionUnread,
                        )
                      else
                        const SizedBox.shrink(),
                      if (!hasEntries)
                        const _EmptyRepertoire()
                      else
                        _RepertoireList(
                          repertoire: repertoire,
                          subscribed: subscribed,
                          onOpenOpening: _showOpening,
                          onRemoveOpening: _removeOpening,
                          positions: positions,
                          onOpenPosition: _showPosition,
                          onRemovePosition: _removePosition,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Waits for the whole repertoire's first read while the screen is where
  /// it opened. A repertoire of positions alone that the server answers by
  /// ECO code only moves to the list: its feed can list nothing, while each
  /// position still has its own games there.
  void _settleLanding(RepertoireState repertoire) {
    final match = ref.read(repertoireMatchProvider(widget.account));
    if (match.isEmpty) return;
    ref.listen<AsyncValue<SmartAggregateEvent>>(
      smartAggregateEventRepositoryProvider(
        repertoireFeedQuery(filter: repertoire.filters, match: match),
      ),
      (_, next) {
        if (next.isLoading || !_landed || !mounted) return;
        _landed = false;
        final unread =
            next.valueOrNull?.repertoireEcoOnly == true &&
            match.fallbackEcoCodes.isEmpty;
        if (unread && _selectedTab == _games && !_detailOpen) {
          setState(() => _selectedTab = _repertoire);
          _jumpToTab(_repertoire);
        }
      },
    );
  }

  /// The whole repertoire's games: every opening and every position
  /// together ([match]), so a repertoire of positions alone has its feed
  /// too. [unread]: positions alone, on a server that answers by ECO code
  /// only, where nothing can be listed here while each position still has
  /// its Gamebase list.
  Widget _union(
    RepertoireState repertoire,
    List<RepertoirePosition> positions, {
    required RepertoireMatch match,
    required bool unread,
  }) {
    if (match.isEmpty) {
      return const _QuietNote('Nothing here to match games by yet.');
    }
    return RepertoireSmartEventGames(
      // A changed repertoire is another feed: it starts from its top.
      key: ValueKey<RepertoireMatch>(match),
      filter: repertoire.filters,
      match: match,
      replayFens: [
        for (final position in positions) position.fen,
        for (final opening
            in (repertoire.openings.toList()..sort(
              (a, b) => b.selection.movePath.length.compareTo(
                a.selection.movePath.length,
              ),
            )))
          ?_Entry.opening(opening).boardFen,
      ],
      active: _selectedTab == _games && !_detailOpen,
      // Its controls are hidden there ([build]): the line says where the
      // games are, whatever filters are saved.
      narrowable: !unread,
      emptyMessage: unread
          ? 'Open a position to see its games.'
          : 'No recent games in your repertoire yet.',
      // The feed reaches back only as far as the server has indexed a saved
      // position's games; each position's own page goes further.
      footer: positions.isEmpty || unread
          ? null
          : RepertoireUnionOlderGames(onOpenList: () => _select(_repertoire)),
    );
  }
}

/// A header glyph's place, held whether or not the glyph shows.
class _HeaderSlot extends StatelessWidget {
  const _HeaderSlot({required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) => Visibility(
    visible: visible,
    maintainSize: true,
    maintainAnimation: true,
    maintainState: true,
    child: child,
  );
}

/// The end-float corner of the page's column rather than of the window:
/// where the Games feed stands its Live first capsule, so the corner
/// control does not move sideways between the segments on a tablet, whose
/// column is held to [maxWidth] and centred. On a phone it is the end-float
/// corner exactly.
class _ColumnEndFloat extends StandardFabLocation
    with FabEndOffsetX, FabFloatOffsetY {
  const _ColumnEndFloat(this.maxWidth);

  final double maxWidth;

  @override
  double getOffsetX(
    ScaffoldPrelayoutGeometry scaffoldGeometry,
    double adjustment,
  ) {
    final x = super.getOffsetX(scaffoldGeometry, adjustment);
    // The column is centred inside the safe area ([SafeArea] in the body).
    final insets = scaffoldGeometry.minInsets;
    final available =
        scaffoldGeometry.scaffoldSize.width - insets.left - insets.right;
    if (!(available > maxWidth)) return x;
    final gutter = (available - maxWidth) / 2;
    return switch (scaffoldGeometry.textDirection) {
      TextDirection.ltr => x - gutter,
      TextDirection.rtl => x + gutter,
    };
  }

  @override
  bool operator ==(Object other) =>
      other is _ColumnEndFloat && other.maxWidth == maxWidth;

  @override
  int get hashCode => maxWidth.hashCode;

  @override
  String toString() => '_ColumnEndFloat($maxWidth)';
}

/// A saved line as its card and its games view draw it: the position it
/// ends on with its last move marked, and "B90 · After 6.Be3" under its
/// name.
class _SavedLine {
  factory _SavedLine({required List<String> moves, String? code, String? fen}) {
    final end = openingLineEnd(moves: moves, fen: fen);
    // A family saved by its code alone plays its catalog line on the card.
    final familyOnly = end.fen == null && code != null;
    return _SavedLine._(
      fen: end.fen,
      lastMove: end.lastMove,
      familyCode: familyOnly ? code : null,
      caption: [
        if (code != null && !familyOnly) code,
        ?openingAfterLine(moves),
      ].join(' · '),
    );
  }

  const _SavedLine._({
    required this.fen,
    required this.lastMove,
    required this.familyCode,
    required this.caption,
  });

  final String? fen;
  final Move? lastMove;
  final String? familyCode;
  final String caption;

  /// The position the card's board shows ([OpeningEventCard] plays a
  /// family's catalog line the same way).
  String? get boardFen {
    final code = familyCode;
    return fen ??
        (code == null
            ? null
            : spaceFenAfter(spaceEcoMovePath(code.split('-').first)));
  }

  /// The line under [name] where the card is not there to print it.
  String captionUnder(String name) {
    final code = familyCode;
    return [
      if (code != null && !name.startsWith(code)) code,
      if (caption.isNotEmpty) caption,
    ].join(' · ');
  }
}

/// One saved opening or position as its games view shows it: what its card
/// draws, and what its games are matched by.
class _Entry {
  _Entry.opening(RepertoireOpening opening)
    : id = opening.id,
      title = opening.selection.hierarchyLabel,
      match = opening.match,
      historyFen = opening.positionFen,
      _line = _SavedLine(
        moves: opening.selection.movePath,
        code: opening.selection.codeLabel,
      );

  _Entry.position(RepertoirePosition position)
    : id = position.id,
      title = position.title,
      match = position.match,
      historyFen = position.fen,
      _line = _SavedLine(moves: position.moves, fen: position.fen);

  final String id;
  final String title;
  final RepertoireMatch match;

  /// The position Gamebase is asked by; null for an opening matched by its
  /// ECO code.
  final String? historyFen;
  final _SavedLine _line;

  String? get boardFen => _line.boardFen;
  Move? get lastMove => _line.lastMove;
  String get caption => _line.captionUnder(title);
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

  /// "2 of 4 free" ([freeRepertoireEntries]), for a reader without a
  /// subscription.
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

/// The saved openings and positions, each a card that opens its own games.
class _RepertoireList extends StatelessWidget {
  const _RepertoireList({
    required this.repertoire,
    required this.subscribed,
    required this.onOpenOpening,
    required this.onRemoveOpening,
    required this.positions,
    required this.onOpenPosition,
    required this.onRemovePosition,
  });

  final RepertoireState repertoire;

  /// Only a paid subscription lifts [freeRepertoireEntries].
  final bool subscribed;
  final ValueChanged<RepertoireOpening> onOpenOpening;
  final Future<void> Function(RepertoireOpening) onRemoveOpening;
  final List<RepertoirePosition> positions;
  final ValueChanged<RepertoirePosition> onOpenPosition;
  final Future<void> Function(RepertoirePosition) onRemovePosition;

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
      key: const PageStorageKey<String>('repertoire_saved_list'),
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
                context: context,
                id: opening.id,
                name: opening.selection.hierarchyLabel,
                line: _SavedLine(
                  moves: opening.selection.movePath,
                  code: opening.selection.codeLabel,
                ),
                onOpen: () => onOpenOpening(opening),
                onRemove: () => onRemoveOpening(opening),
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
                context: context,
                id: position.id,
                name: position.title,
                line: _SavedLine(moves: position.moves, fen: position.fen),
                onOpen: () => onOpenPosition(position),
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
  /// where it stops. A tap opens that entry's own games. Remove is in the
  /// card's menu, which the trailing ⋮ and a long-press open alike (as on
  /// Prep's sources and Library's folders), behind a swipe left (as on
  /// Likes), and among a screen reader's actions. Every way runs [onRemove],
  /// the one removal, which offers Undo.
  Widget _savedCard({
    required BuildContext context,
    required String id,
    required String name,
    required _SavedLine line,
    required VoidCallback onOpen,
    required Future<void> Function() onRemove,
    required String removeLabel,
  }) {
    return SwipeActionCard(
      dismissKey: ValueKey('repertoire_remove_$id'),
      icon: Icons.delete_outline_rounded,
      label: 'Remove',
      backgroundColor: context.isLightTheme ? context.colors.danger : kRedColor,
      behavior: SwipeActionBehavior.dismiss,
      borderRadius: 8,
      // The Saved list is a page: a drag the other way turns back to Games.
      actionDirectionOnly: true,
      onAction: onRemove,
      child: OpeningEventCard(
        name: name,
        eco: line.familyCode,
        fen: line.fen,
        lastMove: line.lastMove,
        caption: line.caption,
        onTap: () {
          HapticFeedbackService.cardTap();
          onOpen();
        },
        trailing: CardMoreButton(
          key: ValueKey('repertoire_more_$id'),
          vertical: true,
          // The size Prep's Library gives its ⋮: found at a glance, still in
          // the card's quiet ink.
          size: 22.ic,
          tooltip: 'Actions for $name',
        ),
        customSemanticsActions: {
          const CustomSemanticsAction(label: 'Remove from repertoire'):
              onRemove,
        },
        menuActions: (_) => [
          LibraryMenuAction(
            icon: Icons.open_in_new_rounded,
            label: 'See games',
            onSelected: onOpen,
          ),
          LibraryMenuAction(
            icon: Icons.delete_outline_rounded,
            label: removeLabel,
            destructive: true,
            onSelected: onRemove,
          ),
        ],
      ),
    );
  }
}
