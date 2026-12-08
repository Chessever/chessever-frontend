import 'dart:math' as math;

import 'package:chessever2/screens/gamebase/models/models.dart';
import 'package:chessever2/screens/gamebase/providers/gamebase_explorer_state.dart';
import 'package:chessever2/screens/my_prep/library/prep_library.dart';
import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/prep_source_actions.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_common.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_filter_popup.dart';
import 'package:chessever2/services/game_tree/game_tree_service.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/text_scale.dart';
import 'package:chessever2/widgets/game_tree/build_tree_button.dart';
import 'package:chessever2/widgets/alert_dialog/alert_modal.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class PrepTreesTab extends ConsumerStatefulWidget {
  const PrepTreesTab({
    super.key,
    required this.profile,
    required this.onSources,
    this.accountKey,
    this.picked,
    this.downloadedOnly = false,
    this.onDatabase,
    this.databaseGameCount,
    this.pendingSources = const [],
  });
  final PrepProfile? profile;
  final VoidCallback onSources;
  final String? accountKey;

  /// The sources the profile's title reads, or null for every one. Only
  /// their trees are offered; the combined tree is every source's, so it is
  /// offered only while every source is read.
  final Set<String>? picked;
  final bool downloadedOnly;
  final void Function(GamebasePlayerColor? color, TimeControl? timeControl)?
  onDatabase;
  final int? databaseGameCount;
  final List<({PrepAccount account, Widget download})> pendingSources;
  @override
  ConsumerState<PrepTreesTab> createState() => _PrepTreesTabState();
}

class _PrepTreesTabState extends ConsumerState<PrepTreesTab> {
  int _side = 0;
  int _clock = 0;

  Future<void> _showFilters() async {
    final result = await showAlertModal<(int, int)>(
      context: context,
      child: _TreeFilterDialog(side: _side, clock: _clock),
    );
    if (result == null || !mounted) return;
    setState(() {
      _side = result.$1;
      _clock = result.$2;
    });
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    final accounts = (profile?.accounts ?? const <PrepAccount>[])
        .where((a) => !widget.downloadedOnly || a.gameCount > 0)
        .where((a) => widget.picked?.contains(a.key) ?? true)
        .toList();

    final colors = context.colors;
    final gutter = ResponsiveHelper.adaptive(phone: 16.w, tablet: 24.w);
    final color = switch (_side) {
      1 => GamebasePlayerColor.white,
      2 => GamebasePlayerColor.black,
      _ => null,
    };
    final clock = switch (_clock) {
      1 => TimeControl.blitz,
      2 => TimeControl.rapid,
      3 => TimeControl.classical,
      _ => null,
    };
    const sides = _sideLabels;
    final activeFilters = [
      if (_side > 0) sides[_side],
      if (_clock > 0) _clockLabels[_clock],
    ];
    return ListView(
      padding: EdgeInsets.fromLTRB(gutter, 12.h, gutter, 32.h),
      children: [
        if (widget.downloadedOnly)
          _TreeFilterBar(
            clock: _clock,
            side: _side,
            onClock: (index) =>
                setState(() => _clock = _clock == index ? 0 : index),
            onSide: (index) =>
                setState(() => _side = _side == index ? 0 : index),
          )
        else
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Opening trees', style: AppTypography.textSmBold),
                    if (activeFilters.isNotEmpty) ...[
                      SizedBox(height: 4.h),
                      Text(
                        activeFilters.join(' · '),
                        style: AppTypography.textXsRegular.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              PrepFilterButton(
                active: activeFilters.isNotEmpty,
                tooltip: 'Filter opening trees',
                onPressed: _showFilters,
              ),
            ],
          ),
        SizedBox(height: 12.h),
        if (widget.onDatabase case final open?) ...[
          _TreeCard(
            leading: PrepSourceMark(source: PrepSource.chessever, size: 24.sp),
            title: 'ChessEver database',
            meta: widget.databaseGameCount == null
                ? 'Every game on ChessEver'
                : prepGamesLabel(widget.databaseGameCount!),
            onTap: () => open(color, clock),
            trailing: Tooltip(
              message: 'Build tree from ChessEver database',
              child: BuildTreeActionPill(
                label: 'Tree',
                semanticLabel: 'Build tree from ChessEver database',
                onPressed: () => open(color, clock),
              ),
            ),
          ),
          SizedBox(height: 8.h),
        ],
        if (profile != null &&
            widget.accountKey == null &&
            widget.picked == null &&
            (!widget.downloadedOnly || accounts.length >= 2)) ...[
          _TreeRow(
            title: widget.downloadedOnly ? 'Combined tree' : 'Combined',
            leading: Icon(
              Icons.merge_rounded,
              size: 24.sp,
              color: colors.textPrimary,
            ),
            marks: PrepSourceMarks(
              sources: accounts.map((a) => a.source),
              size: 14.sp,
            ),
            target: PrepProfileTreeTarget(
              profile: profile,
              repository: ref.watch(prepRepositoryProvider),
            ),
            gameCount: profile.gameCount,
            profilePill: widget.downloadedOnly,
            color: color,
            clock: clock,
            onSources: widget.onSources,
          ),
          SizedBox(height: 8.h),
        ],
        if (widget.downloadedOnly) ...[
          if (accounts.length < 2 || widget.pendingSources.isNotEmpty)
            Padding(
              padding: EdgeInsets.fromLTRB(4.w, 4.h, 4.w, 4.h),
              child: Text(
                accounts.length < 2
                    ? 'A combined tree needs games from two sources.'
                    : 'Download the sources below to add them to it.',
                style: AppTypography.textXsRegular.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ),
          for (final pending in widget.pendingSources) ...[
            _PendingTreeSource(
              account: pending.account,
              download: pending.download,
            ),
            SizedBox(height: 8.h),
          ],
        ],
        // Same order and card as the My Games source list.
        if (profile != null)
          for (final source in PrepSource.values)
            for (final account in accounts.where(
              (a) =>
                  a.source == source &&
                  (widget.accountKey == null || a.key == widget.accountKey),
            )) ...[
              _TreeRow(
                title: account.source.online
                    ? account.username
                    : account.displayName ?? account.username,
                semanticsLabel: account.source.label,
                leading: PrepSourceMark(source: account.source, size: 24.sp),
                target: PrepAccountTreeTarget(
                  profile: profile,
                  account: account,
                  repository: ref.watch(prepRepositoryProvider),
                ),
                gameCount: account.gameCount,
                emptyLabel:
                    account.source != PrepSource.manual &&
                        account.lastSyncAtMs == null
                    ? 'Ready to download'
                    : 'No games yet',
                profilePill: widget.downloadedOnly,
                color: color,
                clock: clock,
                // A PGN has nothing to download; its games come from a file.
                onSources: account.source == PrepSource.manual
                    ? widget.onSources
                    : () => prepDownloadSource(context, ref, profile, account),
                actionLabel: account.source == PrepSource.manual
                    ? 'Sources'
                    : 'Download',
              ),
              SizedBox(height: 8.h),
            ],
        if (!widget.downloadedOnly &&
            accounts.isEmpty &&
            widget.picked == null) ...[
          SizedBox(height: 24.h),
          Center(
            child: BuildTreeActionPill(
              label: 'Add source',
              semanticLabel: 'Add source',
              icon: Icons.add_rounded,
              onPressed: widget.onSources,
            ),
          ),
        ],
      ],
    );
  }
}

class _PendingTreeSource extends ConsumerWidget {
  const _PendingTreeSource({required this.account, required this.download});
  final PrepAccount account;
  final Widget download;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final busy = ref.watch(
      prepSyncProvider.select((s) => s.containsKey(account.key)),
    );
    return _TreeCard(
      leading: PrepSourceMark(source: account.source, size: 24.sp),
      title: _treeSourceName(account),
      semanticsLabel: account.source.online ? account.source.label : null,
      meta: busy ? 'Downloading…' : 'Not downloaded',
      trailing: busy ? null : download,
    );
  }
}

String _treeSourceName(PrepAccount account) => account.source.online
    ? account.username
    : account.displayName ?? account.username;

const _sideLabels = ['Both colours', 'As White', 'As Black'];

const _clockLabels = ['All clocks', 'Blitz', 'Rapid', 'Classical'];

/// The Build Tree page's filters, one tap each: clocks, then colours, on
/// the switcher surface the page's tabs use.
class _TreeFilterBar extends StatelessWidget {
  const _TreeFilterBar({
    required this.clock,
    required this.side,
    required this.onClock,
    required this.onSide,
  });

  final int clock;
  final int side;
  final ValueChanged<int> onClock;
  final ValueChanged<int> onSide;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    Widget group(List<Widget> toggles) => DecoratedBox(
      decoration: BoxDecoration(
        color: colors.popup,
        borderRadius: BorderRadius.circular(8.br),
      ),
      child: Row(
        children: [for (final toggle in toggles) Expanded(child: toggle)],
      ),
    );
    Widget square(Color fill) => Container(
      width: 14.sp,
      height: 14.sp,
      decoration: BoxDecoration(
        color: fill,
        border: Border.all(color: colors.textSecondary),
        borderRadius: BorderRadius.circular(3.br),
      ),
    );
    return Row(
      children: [
        Expanded(
          flex: 3,
          child: group([
            for (final (index, glyph) in const [
              (3, PrepTimeControl.classical),
              (2, PrepTimeControl.rapid),
              (1, PrepTimeControl.blitz),
            ])
              _TreeFilterToggle(
                label: _clockLabels[index],
                selected: clock == index,
                stepsBack: clock != 0 && clock != index,
                onPressed: () => onClock(index),
                icon: PrepClockGlyph(glyph, size: 17.sp),
              ),
          ]),
        ),
        SizedBox(width: 8.w),
        Expanded(
          flex: 2,
          child: group([
            _TreeFilterToggle(
              label: _sideLabels[1],
              selected: side == 1,
              stepsBack: side == 2,
              onPressed: () => onSide(1),
              icon: square(Colors.white),
            ),
            _TreeFilterToggle(
              label: _sideLabels[2],
              selected: side == 2,
              stepsBack: side == 1,
              onPressed: () => onSide(2),
              icon: square(Colors.black),
            ),
          ]),
        ),
      ],
    );
  }
}

class _TreeFilterToggle extends StatelessWidget {
  const _TreeFilterToggle({
    required this.label,
    required this.selected,
    required this.onPressed,
    required this.icon,
    this.stepsBack = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onPressed;
  final Widget icon;

  /// Another glyph of the group is chosen: this one steps back, as a tab's
  /// word does. With none chosen every glyph stands, all of them counted.
  final bool stepsBack;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    toggled: selected,
    button: true,
    child: Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(8.br),
        child: SizedBox(
          height: math.max(44, context.textExtent(40.h)),
          child: Center(
            child: AnimatedOpacity(
              opacity: stepsBack ? .35 : 1,
              duration: const Duration(milliseconds: 250),
              child: ExcludeSemantics(child: icon),
            ),
          ),
        ),
      ),
    ),
  );
}

class _TreeFilterDialog extends StatefulWidget {
  const _TreeFilterDialog({required this.side, required this.clock});
  final int side;
  final int clock;

  @override
  State<_TreeFilterDialog> createState() => _TreeFilterDialogState();
}

class _TreeFilterDialogState extends State<_TreeFilterDialog> {
  late int _side = widget.side;
  late int _clock = widget.clock;

  @override
  Widget build(BuildContext context) {
    const sides = _sideLabels;
    return PrepFilterPopup(
      title: 'Tree filters',
      onReset: () => Navigator.of(context).pop((0, 0)),
      onApply: () => Navigator.of(context).pop((_side, _clock)),
      children: [
        Text('Player colour', style: AppTypography.textSmMedium),
        SizedBox(height: 8.h),
        PrepFilterSelect<int>(
          label: 'Player colour',
          value: _side,
          items: [
            for (final (i, label) in sides.indexed)
              DropdownMenuItem(value: i, child: Text(label)),
          ],
          onChanged: (value) => setState(() => _side = value),
        ),
        Text('Time control', style: AppTypography.textSmMedium),
        SizedBox(height: 8.h),
        PrepFilterSelect<int>(
          label: 'Time control',
          value: _clock,
          items: [
            for (final (i, label) in _clockLabels.indexed)
              DropdownMenuItem(value: i, child: Text(label)),
          ],
          onChanged: (value) => setState(() => _clock = value),
        ),
      ],
    );
  }
}

/// One tree to build, laid out like the My Games source card
/// ([PrepAccountRow]): mark, name over a status line, then the action.
class _TreeRow extends ConsumerWidget {
  const _TreeRow({
    required this.title,
    required this.target,
    required this.gameCount,
    required this.onSources,
    this.leading,
    this.marks,
    this.semanticsLabel,
    this.emptyLabel = 'No games yet',
    this.actionLabel = 'Download',
    this.profilePill = false,
    this.color,
    this.clock,
  });
  final String title;

  /// The source the title belongs to, for screen readers.
  final String? semanticsLabel;

  /// A single source's mark, ahead of the title.
  final Widget? leading;

  /// Several sources' marks, trailing the title.
  final Widget? marks;
  final GameTreeTarget target;
  final int gameCount;

  /// The status line while there are no games to build from.
  final String emptyLabel;

  /// The button standing in for Build Tree while there are no games.
  final String actionLabel;
  final bool profilePill;
  final GamebasePlayerColor? color;
  final TimeControl? clock;
  final VoidCallback onSources;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(
      gameTreeStatusProvider.select((s) => s[target.scopeId]),
    );
    final busy = status?.busy == true;
    final meta = busy
        ? status?.message ?? 'Building tree…'
        : gameCount == 0
        ? emptyLabel
        : prepGamesLabel(gameCount);
    final ready = gameCount > 0 || busy;
    return _TreeCard(
      leading: leading,
      title: title,
      marks: marks,
      semanticsLabel: semanticsLabel,
      meta: meta,
      onTap: ready
          ? () => openOrBuildGameTree(
              context,
              ref,
              target,
              color: color,
              timeControl: clock,
            )
          : onSources,
      trailing: ready
          ? BuildTreeButton(
              target: target,
              color: color,
              timeControl: clock,
              profilePill: profilePill,
              compact: MediaQuery.textScalerOf(context).scale(14) > 20
                  ? true
                  : null,
            )
          : BuildTreeActionPill(
              label: actionLabel,
              semanticLabel: actionLabel,
              icon: actionLabel == 'Download'
                  ? Icons.download_rounded
                  : Icons.tune_rounded,
              onPressed: onSources,
            ),
    );
  }
}

/// Every tree on the page in one card: a source's mark, its name over one
/// quiet line, and the pill that builds or opens it. The whole card is the
/// pill's target too.
class _TreeCard extends StatelessWidget {
  const _TreeCard({
    required this.title,
    required this.meta,
    this.leading,
    this.marks,
    this.semanticsLabel,
    this.trailing,
    this.onTap,
  });

  final String title;
  final String meta;
  final Widget? leading;
  final Widget? marks;
  final String? semanticsLabel;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Material(
      color: colors.surface,
      borderRadius: BorderRadius.circular(12.br),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16.w, 12.h, 12.w, 12.h),
          child: Row(
            children: [
              if (leading != null) ...[leading!, SizedBox(width: 14.w)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // In a narrow pane the marks shrink and the title
                    // fades to an ellipsis; neither runs past the card.
                    Row(
                      children: [
                        Flexible(
                          flex: 2,
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            semanticsLabel: semanticsLabel == null
                                ? null
                                : '$title on $semanticsLabel',
                            style: AppTypography.textSmBold.copyWith(
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                        if (marks != null) ...[
                          SizedBox(width: 8.w),
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: AlignmentDirectional.centerStart,
                              child: marks,
                            ),
                          ),
                        ],
                      ],
                    ),
                    SizedBox(height: 4.h),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.textXsRegular.copyWith(
                        color: colors.textSecondary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              if (trailing != null) ...[SizedBox(width: 12.w), trailing!],
            ],
          ),
        ),
      ),
    );
  }
}
