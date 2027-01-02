import 'dart:async';

import 'package:chessever2/repository/rankings/rankings_repository.dart';
import 'package:chessever2/screens/collections/event_view_shell.dart';
import 'package:chessever2/screens/rankings/ranked_players_view.dart';
import 'package:chessever2/screens/rankings/rankings_common.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:chessever2/widgets/home_top_bar.dart' show PageTitle;
import 'package:chessever2/widgets/search_no_matches.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The federations by the average of their ten best players. One opens its
/// own ranking.
class FederationsView extends ConsumerStatefulWidget {
  const FederationsView({super.key, this.search = ''});

  final String search;

  @override
  ConsumerState<FederationsView> createState() => _FederationsViewState();
}

class _FederationsViewState extends ConsumerState<FederationsView>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final read = ref.watch(rankedFederationsProvider);
    final needle = widget.search.trim().toLowerCase();
    final rows = [
      for (final entry in read.valueOrNull ?? const <RankedFederation>[])
        if (entry.name.toLowerCase().contains(needle) ||
            entry.code.toLowerCase().contains(needle))
          entry,
    ];
    return RankingListView(
      listKey: needle,
      onRefresh: () => ref
          .refresh(rankedFederationsProvider.future)
          .then<void>((_) {}, onError: (Object _) {}),
      slivers: [
        if (rows.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.only(bottom: 12.h),
              child: Text(
                'By the average classical rating of each top 10.',
                style: AppTypography.textXsRegular.copyWith(
                  color: context.colors.textSecondary,
                ),
              ),
            ),
          ),
          SliverList.builder(
            itemCount: rows.length,
            itemBuilder: (context, index) => _FederationRow(rows[index]),
          ),
        ] else
          SliverToBoxAdapter(
            child: read.isLoading
                ? const RankingSpinner()
                : read.hasError
                ? RankingNote.error(
                    read.error!,
                    onRetry: () => ref.invalidate(rankedFederationsProvider),
                  )
                : SearchNoMatches(query: widget.search, subject: 'countries'),
          ),
      ],
    );
  }
}

class _FederationRow extends StatelessWidget {
  const _FederationRow(this.entry);

  final RankedFederation entry;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return RankingCard(
      onTap: () {
        HapticFeedbackService.cardTap();
        unawaited(
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => FederationRankingScreen(federation: entry),
            ),
          ),
        );
      },
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 14.h),
        child: Row(
          children: [
            SizedBox(
              width: 32.w,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${entry.rank ?? '–'}',
                  style: AppTypography.textSmMedium.copyWith(
                    color: colors.textTertiary,
                  ),
                ),
              ),
            ),
            SizedBox(width: 12.w),
            FederationFlag(
              federation: entry.code,
              width: 30.w,
              height: 20.w,
              borderRadius: BorderRadius.circular(3.br),
            ),
            SizedBox(width: 12.w),
            Expanded(
              child: Text(
                entry.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.textSmBold.copyWith(
                  color: colors.textPrimary,
                ),
              ),
            ),
            SizedBox(width: 12.w),
            Text(
              '${entry.average ?? '–'}',
              style: AppTypography.textSmMedium.copyWith(
                color: colors.textSecondary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            SizedBox(width: 4.w),
            Icon(
              Icons.chevron_right_rounded,
              size: 20.ic,
              color: colors.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}

/// One federation's players, ranked as the website ranks them.
class FederationRankingScreen extends StatefulWidget {
  const FederationRankingScreen({super.key, required this.federation});

  final RankedFederation federation;

  @override
  State<FederationRankingScreen> createState() =>
      _FederationRankingScreenState();
}

class _FederationRankingScreenState extends State<FederationRankingScreen> {
  String _search = '';

  @override
  Widget build(BuildContext context) => EventViewShell(
    title: widget.federation.name,
    titleIcon: Center(
      child: FederationFlag(
        federation: widget.federation.code,
        width: PageTitle.markSize,
        height: PageTitle.markSize * 0.72,
        borderRadius: BorderRadius.circular(2),
      ),
    ),
    tabs: const ['Players'],
    tabStripOverride: const SizedBox.shrink(),
    search: EventViewSearch(
      hintText: 'Name or FIDE ID',
      label: 'Search players',
      onQuery: (query) => setState(() => _search = query),
    ),
    pageBuilder: (context, _) =>
        RankedPlayersView(federation: widget.federation, search: _search),
  );
}
