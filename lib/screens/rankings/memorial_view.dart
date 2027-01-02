import 'dart:async';

import 'package:chessever2/repository/gamebase/memorial_player_local_search.dart';
import 'package:chessever2/repository/rankings/rankings_repository.dart';
import 'package:chessever2/screens/favorites/rankings/ranking_filter_controls.dart';
import 'package:chessever2/screens/player_profile/player_profile_screen.dart';
import 'package:chessever2/screens/rankings/rankings_common.dart';
import 'package:chessever2/screens/standings/player_standing_model.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:chessever2/widgets/figma_player_card.dart';
import 'package:chessever2/widgets/search_no_matches.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

enum _MemorialSort {
  peak('Peak rating', descending: true),
  name('Name'),
  born('Born'),
  died('Died', descending: true),
  peakYear('Peak year', descending: true);

  const _MemorialSort(this.label, {this.descending = false});
  final String label;

  /// The order its first tap gives.
  final bool descending;

  Comparable<Object>? of(MemorialEntry player) => switch (this) {
    peak => player.peakRating,
    name => player.name.toLowerCase(),
    born => player.born,
    died => player.died,
    peakYear => player.peakYear,
  };
}

/// The titled players who have died, by their highest published rating.
class MemorialView extends ConsumerStatefulWidget {
  const MemorialView({super.key, this.search = ''});

  final String search;

  @override
  ConsumerState<MemorialView> createState() => _MemorialViewState();
}

class _MemorialViewState extends ConsumerState<MemorialView>
    with AutomaticKeepAliveClientMixin {
  _MemorialSort _sort = _MemorialSort.peak;
  bool _descending = _MemorialSort.peak.descending;

  @override
  bool get wantKeepAlive => true;

  /// Another order, or the same one the other way round.
  void _sortBy(_MemorialSort sort) {
    HapticFeedbackService.selection();
    setState(() {
      _descending = sort == _sort ? !_descending : sort.descending;
      _sort = sort;
    });
  }

  List<MemorialEntry> _rows(List<MemorialEntry> players) {
    final words = widget.search.toLowerCase().split(RegExp(r'[\s,]+'));
    return [
      for (final player in players)
        if (words.every(
          [
            player.name,
            player.title,
            player.federation,
            player.federationName,
            player.peakRating,
          ].nonNulls.join(' ').toLowerCase().contains,
        ))
          player,
    ]..sort((left, right) {
      final a = _sort.of(left), b = _sort.of(right);
      // What is not known goes last either way.
      if (a == null || b == null) {
        if (a == null && b == null) return left.rank.compareTo(right.rank);
        return a == null ? 1 : -1;
      }
      final order = _descending ? b.compareTo(a) : a.compareTo(b);
      return order != 0 ? order : left.rank.compareTo(right.rank);
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final read = ref.watch(memorialCatalogProvider);
    final catalog = read.valueOrNull;
    final rows = _rows(catalog?.players ?? const []);
    final contribute = catalog?.contribute;
    return RankingListView(
      listKey: (widget.search, _sort, _descending),
      onRefresh: () => ref
          .refresh(memorialCatalogProvider.future)
          .then<void>((_) {}, onError: (Object _) {}),
      filters: RankingChoiceRail(
        choices: [
          for (final sort in _MemorialSort.values)
            (
              label: sort == _sort
                  ? '${sort.label} ${_descending ? '↓' : '↑'}'
                  : sort.label,
              selected: sort == _sort,
              onTap: () => _sortBy(sort),
            ),
        ],
      ),
      slivers: [
        if (catalog != null && widget.search.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.only(bottom: 12.h),
              child: Text(
                [
                  '${catalog.players.length} titled players',
                  if (catalog.addedSinceLaunch > 0)
                    '${catalog.addedSinceLaunch} added since launch',
                ].join(' · '),
                style: AppTypography.textXsRegular.copyWith(
                  color: context.colors.textSecondary,
                ),
              ),
            ),
          ),
        SliverList.builder(
          itemCount: rows.length,
          itemBuilder: (context, index) => _MemorialRow(rows[index]),
        ),
        SliverToBoxAdapter(
          child: catalog == null
              ? read.hasError && !read.isLoading
                    ? RankingNote.error(
                        read.error!,
                        onRetry: () => ref.invalidate(memorialCatalogProvider),
                      )
                    : const RankingSpinner()
              : rows.isEmpty
              ? SearchNoMatches(query: widget.search, subject: 'players')
              : contribute == null
              ? const SizedBox.shrink()
              : RankingNote(
                  'Is somebody missing, or something wrong?',
                  action: 'Contribute to the Memorial',
                  onAction: () => unawaited(
                    launchUrl(contribute, mode: LaunchMode.externalApplication),
                  ),
                ),
        ),
      ],
    );
  }
}

class _MemorialRow extends StatelessWidget {
  const _MemorialRow(this.player);

  final MemorialEntry player;

  /// The profile the app has for them. A few are on the website only, with
  /// an identity this build does not know: their Wikipedia page then.
  Future<void> _open(BuildContext context) async {
    final routeId = player.routeId ?? '';
    final known = await findBundledMemorialPlayerByRouteId(routeId);
    if (!context.mounted) return;
    final fideId = int.tryParse(known?.fideId ?? routeId);
    if (known == null && fideId == null) {
      final page = Uri.tryParse(player.wikipediaUrl ?? '');
      if (page?.scheme == 'https') {
        await launchUrl(page!, mode: LaunchMode.externalApplication);
      }
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerProfileScreen(
          fideId: fideId,
          playerName: known?.name ?? player.name,
          title: player.title,
          federation: player.federation,
          rating: player.peakRating,
          gamebasePlayerId: known?.gamebasePlayerId,
          memorialSourceIdentity: known?.sourceIdentity,
          memorialRouteId: known?.routeId,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => RankingCard(
    child: FigmaPlayerCard(
      player: PlayerStandingModel(
        name: player.name,
        countryCode: player.federation,
        title: player.title,
        score: player.peakRating ?? 0,
        hasRating: player.peakRating != null,
        scoreChange: 0,
        matchScore: null,
        fideId: int.tryParse(player.routeId ?? ''),
      ),
      // By peak rating, whatever the order shown.
      rank: player.rank,
      detail: [
        // The Soviet Union and the like have no flag here.
        if (!FederationFlag.hasVisibleFlag(player.federation))
          player.federationName,
        if (player.born != null || player.died != null)
          '${player.born ?? '?'} – ${player.died ?? '?'}',
        if (player.peakYear != null) 'Peak in ${player.peakYear}',
      ].join(' · '),
      showDivider: false,
      trailing: const SizedBox.shrink(),
      onTap: () => unawaited(_open(context)),
    ),
  );
}
