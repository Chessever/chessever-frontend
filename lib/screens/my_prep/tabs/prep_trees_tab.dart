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
    this.downloadedOnly = false,
    this.onDatabase,
    this.databaseGameCount,
    this.pendingSources = const [],
  });
  final PrepProfile? profile;
  final VoidCallback onSources;
  final String? accountKey;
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
          Wrap(
            spacing: 12,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (index, clock) in const [
                    (3, PrepTimeControl.classical),
                    (2, PrepTimeControl.rapid),
                    (1, PrepTimeControl.blitz),
                  ])
                    _TreeFilterToggle(
                      label: _clockLabels[index],
                      selected: _clock == index,
                      onPressed: () =>
                          setState(() => _clock = _clock == index ? 0 : index),
                      icon: PrepClockGlyph(clock, size: 17),
                    ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (index, fill) in const [
                    (1, Colors.white),
                    (2, Colors.black),
                  ])
                    _TreeFilterToggle(
                      label: _sideLabels[index],
                      selected: _side == index,
                      onPressed: () =>
                          setState(() => _side = _side == index ? 0 : index),
                      icon: Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: fill,
                          border: Border.all(color: colors.textSecondary),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                ],
              ),
            ],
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
          Card(
            margin: EdgeInsets.zero,
            child: ListTile(
              leading: const PrepSourceMark(
                source: PrepSource.chessever,
                size: 24,
              ),
              title: const Text('ChessEver database'),
              subtitle: widget.databaseGameCount == null
                  ? null
                  : Text(prepGamesLabel(widget.databaseGameCount!)),
              trailing: Tooltip(
                message: 'Build tree from ChessEver database',
                child: BuildTreeActionPill(
                  semanticLabel: 'Build tree from ChessEver database',
                  onPressed: () => open(color, clock),
                ),
              ),
              onTap: () => open(color, clock),
            ),
          ),
          SizedBox(height: 12.h),
        ],
        if (profile != null &&
            widget.accountKey == null &&
            (!widget.downloadedOnly || accounts.length >= 2)) ...[
          _TreeRow(
            title: widget.downloadedOnly ? 'Combined tree' : 'Combined',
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
          if (accounts.length < 2) ...[
            Text('Combined tree', style: AppTypography.textSmBold),
            const SizedBox(height: 4),
            const Text(
              'A combined tree uses games downloaded from at least two sources.',
            ),
          ],
          if (accounts.length >= 2)
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                for (final account in accounts)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PrepSourceMark(source: account.source, size: 16),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          _treeSourceName(account),
                          semanticsLabel: _treeSourceSemantics(account),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          if (widget.pendingSources.isNotEmpty)
            const Text(
              'Download games from the sources below to include them in the combined tree.',
            ),
          for (final pending in widget.pendingSources)
            _PendingTreeSource(account: pending.account, download: pending.download),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: widget.onSources,
              child: const Text('Manage sources'),
            ),
          ),
          SizedBox(height: 12.h),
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
        if (!widget.downloadedOnly && accounts.isEmpty)
          TextButton(
            onPressed: widget.onSources,
            child: const Text('Attach a source'),
          ),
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
    final busy = ref.watch(prepSyncProvider.select((s) => s.containsKey(account.key)));
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          PrepSourceMark(source: account.source, size: 16),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_treeSourceName(account), semanticsLabel: _treeSourceSemantics(account)),
                Text(busy ? 'Downloading…' : 'Not downloaded', style: AppTypography.textXsRegular),
              ],
            ),
          ),
          if (!busy) ...[const SizedBox(width: 8), download],
        ],
      ),
    );
  }
}

String _treeSourceName(PrepAccount account) => account.source.online
    ? account.username
    : account.displayName ?? account.username;

String? _treeSourceSemantics(PrepAccount account) => account.source.online
    ? '${account.username} on ${account.source.label}'
    : null;

const _sideLabels = ['Both colours', 'As White', 'As Black'];

const _clockLabels = ['All clocks', 'Blitz', 'Rapid', 'Classical'];

class _TreeFilterToggle extends StatelessWidget {
  const _TreeFilterToggle({
    required this.label,
    required this.selected,
    required this.onPressed,
    required this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback onPressed;
  final Widget icon;

  @override
  Widget build(BuildContext context) {
    final accent = context.colors.accentText;
    return Semantics(
      label: label,
      toggled: selected,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: IconButton(
          onPressed: onPressed,
          icon: icon,
          style: IconButton.styleFrom(
            minimumSize: const Size(44, 44),
            backgroundColor: selected ? accent.withValues(alpha: 0.14) : null,
            side: BorderSide(color: selected ? accent : Colors.transparent),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        ),
      ),
    );
  }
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
    final colors = context.colors;
    final status = ref.watch(
      gameTreeStatusProvider.select((s) => s[target.scopeId]),
    );
    final busy = status?.busy == true;
    final meta = busy
        ? status?.message ?? 'Building tree…'
        : gameCount == 0
        ? emptyLabel
        : prepGamesLabel(gameCount);
    return Container(
      padding: EdgeInsets.fromLTRB(16.w, 14.h, 16.w, 14.h),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12.br),
      ),
      child: Row(
        children: [
          if (leading != null) ...[leading!, SizedBox(width: 14.w)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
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
                    if (marks != null) ...[SizedBox(width: 8.w), marks!],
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
          SizedBox(width: 12.w),
          if (gameCount > 0 || busy)
            BuildTreeButton(
              target: target,
              color: color,
              timeControl: clock,
              profilePill: profilePill,
              compact: MediaQuery.textScalerOf(context).scale(14) > 20
                  ? true
                  : null,
            )
          else
            // No trailing padding, so the label ends on the card's inset.
            TextButton(
              onPressed: onSources,
              style: TextButton.styleFrom(
                foregroundColor: colors.textPrimary,
                padding: EdgeInsets.only(left: 12.w),
                minimumSize: const Size(44, 44),
                alignment: Alignment.centerRight,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: AppTypography.textSmMedium,
              ),
              child: Text(actionLabel),
            ),
        ],
      ),
    );
  }
}
