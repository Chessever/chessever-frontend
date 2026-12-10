import 'dart:async';
import 'dart:math' as math;

import 'package:chessever2/screens/gamebase/models/models.dart';
import 'package:chessever2/screens/gamebase/providers/gamebase_explorer_state.dart';
import 'package:chessever2/screens/standings/providers/player_utils_provider.dart'
    show formatPlayerDisplayName;

import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/prep_access.dart';
import 'package:chessever2/screens/my_prep/prep_source_actions.dart';
import 'package:chessever2/screens/my_prep/prep_sources_screen.dart';
import 'package:chessever2/screens/my_prep/providers/prep_known_accounts_provider.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/my_prep/services/prep_analysis.dart';
import 'package:chessever2/screens/my_prep/services/prep_repository.dart';
import 'package:chessever2/screens/my_prep/tabs/prep_games_tab.dart';
import 'package:chessever2/screens/my_prep/tabs/prep_overview_tab.dart';
import 'package:chessever2/screens/my_prep/tabs/prep_trees_tab.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_filters.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_common.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_options_dialog.dart';
import 'package:chessever2/screens/player_profile/player_online_profile_stats.dart';
import 'package:chessever2/screens/player_profile/widgets/player_profile_empty_state.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/page_header_row.dart';
import 'package:chessever2/widgets/segmented_switcher.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

const profileCombinedSource = '@prep-combined';

PlayerOnlineSources savedOnlinePrepSources(PrepProfile? profile) => (
  profile: profile,
  accounts: [
    for (final account in profile?.accounts ?? const <PrepAccount>[])
      if (account.source.online || account.source == PrepSource.chessever)
        account,
  ],
);

final playerUnifiedSourcesProvider = Provider.autoDispose
    .family<PlayerOnlineSources, int>((ref, fideId) {
      final saved = ref.watch(prepProfilesProvider).valueOrNull ?? const [];
      final known =
          ref.watch(prepKnownAccountsNowProvider)['$fideId'] ?? const [];
      return resolvePlayerOnlineSources(
        fideId,
        saved,
        known,
        preferredProfileId: playerOpenedPrepProfiles[fideId],
      );
    });

/// A single FIDE profile's chosen game pool. The remote database is null;
/// every other key resolves to the exact account/workspace that owns it.
class PlayerPrepPool {
  const PlayerPrepPool({required this.id, this.profile, this.account});

  final String id;
  final PrepProfile? profile;
  final PrepAccount? account;
  bool get combined => id == profileCombinedSource;
  bool get hasIndex =>
      profile != null &&
      (combined ? profile!.gameCount > 0 : (account?.gameCount ?? 0) > 0);
  String get label => combined
      ? 'Combined downloads'
      : account!.source.online
      ? '${account!.source.label} · ${account!.username}'
      : account!.source == PrepSource.chessever
      ? 'ChessEver · Downloaded'
      : account!.displayName ?? account!.username;

  String get scopeLabel {
    if (combined) {
      final sources = profile!.accounts
          .where((a) => a.gameCount > 0)
          .map(
            (a) => a.source.online
                ? '${a.source.label} (${a.username})'
                : a.source.label,
          );
      return 'On this device · ${sources.join(', ')}';
    }
    final a = account!;
    if (a.syncedScope == 'chessever:all') {
      return 'Games from all dates · All time controls';
    }
    final parts = a.syncedScope?.replaceFirst('chessever:', '').split('|');
    if (parts == null || parts.length < 2) return 'Downloaded games';
    final start = int.tryParse(parts[1]);
    final until = parts.length < 3 ? null : int.tryParse(parts[2]);
    final dates = DateFormat.yMMMd();
    String format(int stamp) =>
        dates.format(DateTime.fromMillisecondsSinceEpoch(stamp));
    final period = [
      if (start != null) 'from ${format(start)}',
      if (until != null) 'through ${format(until - 1)}',
    ].join(' ');
    final clocks = parts.first == 'all'
        ? ''
        : parts.first.split(',').map(speedLabel).join(', ');
    return [
      period.isEmpty ? 'Games from all dates' : 'Games $period',
      clocks.isEmpty ? 'All time controls' : clocks,
    ].join(' · ');
  }

  AutoDisposeFutureProvider<PrepAnalysis>? get analysis => !hasIndex
      ? null
      : combined || profile!.accounts.length == 1
      ? prepAnalysisProvider(profile!.id)
      : prepSourceAnalysisProvider((
          profileId: profile!.id,
          accountKey: account!.key,
        ));
}

List<PlayerPrepPool> playerPrepPools(PlayerOnlineSources sources) {
  final profile = sources.profile;
  final saved = <String, PrepAccount>{
    for (final a in profile?.accounts ?? const <PrepAccount>[]) a.key: a,
  };
  return [
    for (final a in sources.accounts)
      PlayerPrepPool(
        id: a.key,
        account: a,
        profile: saved.containsKey(a.key) ? profile : null,
      ),
    if (profile != null) ...[
      if ((profile.kind == PrepKind.mine
              ? profile.accounts.length
              : profile.accounts.where((a) => a.gameCount > 0).length) >
          1)
        PlayerPrepPool(id: profileCombinedSource, profile: profile),
      for (final a in profile.accounts.where(
        (a) => a.source == PrepSource.manual,
      ))
        PlayerPrepPool(id: a.key, account: a, profile: profile),
    ],
  ];
}

PlayerPrepPool playerDatabaseDownloadPool({
  required int fideId,
  required String playerName,
  required PrepProfile? profile,
  String? gamebaseId,
}) {
  final saved = profile?.databaseAccount;
  final account =
      saved ??
      PrepAccount(
        source: PrepSource.chessever,
        username: playerName,
        displayName: playerName,
        fideId: '$fideId',
        externalId: gamebaseId ?? '$fideId',
        preferences: const PrepDownloadPreferences(range: PrepDateRange.all),
      );
  return PlayerPrepPool(
    id: account.key,
    account: account,
    profile: saved == null ? null : profile,
  );
}

Future<void> managePlayerProfileSources(
  BuildContext context,
  WidgetRef ref, {
  required int fideId,
  required String playerName,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute<void>(
    builder: (_) => Consumer(
      builder: (context, ref, _) {
        final provider = playerUnifiedSourcesProvider(fideId);
        final profile = ref.watch(provider).profile;
        final displayName = formatPlayerDisplayName(playerName);
        return PrepSourcesScreen(
          profileId: profile?.id,
          playerDisplayName: displayName,
          knownSourceRows: (ref) {
            final sources = ref.watch(provider);
            return [
              for (final pool in [
                playerDatabaseDownloadPool(
                  fideId: fideId,
                  playerName: playerName,
                  profile: sources.profile,
                ),
                ...playerPrepPools(sources),
              ])
                if (pool.account case final account? when pool.profile == null)
                  ListTile(
                    key: ValueKey('known-source-${account.key}'),
                    leading: PrepSourceMark(source: account.source, size: 24),
                    title: Text(
                      account.source == PrepSource.chessever
                          ? displayName
                          : account.username,
                      semanticsLabel: account.source.online
                          ? '${account.username} on ${account.source.label}'
                          : null,
                    ),
                    trailing: PlayerPoolDownload(
                      inline: true,
                      fideId: fideId,
                      name: playerName,
                      pool: pool,
                    ),
                  ),
            ];
          },
          ensureProfileForSource: () =>
              _setUpPlayerSources(context, ref, fideId, playerName),
        );
      },
    ),
  ),
);

Future<PrepProfile?> _setUpPlayerSources(
  BuildContext context,
  WidgetRef ref,
  int fideId,
  String playerName,
) async {
  final provider = playerUnifiedSourcesProvider(fideId);
  final existing = ref.read(provider).profile;
  if (existing != null) return existing;
  if (!await prepMayAttach(context, null) || !context.mounted) return null;
  try {
    return ref.read(provider).profile ??
        ref
            .read(prepProfilesProvider.notifier)
            .create(
              kind: PrepKind.opponent,
              name: playerName,
              fideIdentity: '$fideId',
              accounts: const [],
            );
  } on PrepException catch (error) {
    if (context.mounted) {
      showAppSnack(context, error.message, tone: AppSnackTone.danger);
    }
    return null;
  }
}

String speedLabel(String speed) => switch (speed) {
  'ultraBullet' => 'UltraBullet',
  _ when speed.isNotEmpty => '${speed[0].toUpperCase()}${speed.substring(1)}',
  _ => speed,
};

/// One segment of [PrepSourceTabs]: "All" when [source] is null, else the
/// source's mark. [label] is what a screen reader and the tooltip say.
typedef PrepSourceTab = ({PrepSource? source, String label});

/// The source switch under a profile's tabs, the same on a player's profile,
/// a Prep player and My Games: "All", then each source's mark, then Add.
class PrepSourceTabs extends StatelessWidget {
  const PrepSourceTabs({
    super.key,
    required this.tabs,
    required this.current,
    required this.onSelect,
    this.onAdd,
    this.addLabel = 'Add source',
  });

  final List<PrepSourceTab> tabs;
  final int current;
  final ValueChanged<int> onSelect;
  final VoidCallback? onAdd;
  final String addLabel;

  @override
  Widget build(BuildContext context) {
    final selected = tabs.isEmpty
        ? 0
        : math.min(math.max(current, 0), tabs.length - 1);
    // Add is the switch's last segment, so the switch spans the page tabs'
    // width above it, edge for edge. It runs Add and is never selected.
    final addIndex = onAdd == null ? null : tabs.length;
    return SegmentedSwitcher(
      options: [for (final tab in tabs) tab.label, if (onAdd != null) addLabel],
      optionLabels: [
        for (final (i, tab) in tabs.indexed)
          Tooltip(
            message: tab.label,
            child: tab.source == null
                ? const Text('All')
                // A mark keeps its colours, so the segments it is not
                // selected in step back as the words' ink does.
                : AnimatedOpacity(
                    opacity: i == selected ? 1 : .4,
                    duration: const Duration(milliseconds: 250),
                    child: PrepSourceMark(source: tab.source!, size: 18.sp),
                  ),
          ),
        if (onAdd != null)
          Tooltip(
            message: addLabel,
            child: Semantics(
              button: true,
              label: addLabel,
              excludeSemantics: true,
              child: Icon(
                Icons.add_rounded,
                size: 22.sp,
                color: context.colors.textPrimary,
              ),
            ),
          ),
      ],
      currentSelection: selected,
      onSelectionChanged: (index) {
        if (index != addIndex) onSelect(index);
      },
      actionFor: (index) => index == addIndex ? onAdd : null,
    );
  }
}

class PlayerProfileSourcePicker extends StatelessWidget {
  const PlayerProfileSourcePicker({
    super.key,
    required this.pools,
    required this.selected,
    required this.onSelect,
    this.onAdd,
    this.includeDatabase = true,
    this.addLabel = 'Add source',
  });

  final bool includeDatabase;
  final String addLabel;
  final List<PlayerPrepPool> pools;
  final PlayerPrepPool? selected;
  final ValueChanged<PlayerPrepPool?> onSelect;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final all = pools.where((p) => p.combined).firstOrNull;
    final sources = [
      for (final source in [
        PrepSource.chesscom,
        PrepSource.lichess,
        PrepSource.chessever,
        PrepSource.manual,
      ])
        ...pools.where((p) => p.account?.source == source),
    ];
    // All (once two sources can be combined), ChessEver, then each attached
    // account.
    final entries = <PlayerPrepPool?>[
      ?all,
      if (includeDatabase) null,
      ...sources,
    ];
    String label(PlayerPrepPool? pool) {
      if (pool == null) return 'ChessEver';
      if (pool.combined) return 'All sources';
      final source = pool.account!.source;
      if (source == PrepSource.manual) return pool.label;
      return sources.where((p) => p.account?.source == source).length > 1
          ? pool.label
          : source.label;
    }

    final found = selected == null
        ? entries.indexOf(null)
        : selected!.combined
        ? entries.indexWhere((p) => p?.combined == true)
        : entries.indexWhere((p) => p?.id == selected!.id);
    return PrepSourceTabs(
      tabs: [
        for (final pool in entries)
          (
            source: pool?.combined == true
                ? null
                : pool?.account?.source ?? PrepSource.chessever,
            label: label(pool),
          ),
      ],
      current: found < 0 ? 0 : found,
      onSelect: (index) => onSelect(entries[index]),
      onAdd: onAdd,
      addLabel: addLabel,
    );
  }
}

typedef _PublicOverview = ({OnlineRecord? record, String? scope});

/// Public summaries require no PGN download. Spell out narrower coverage
/// instead of presenting one Lichess ladder as an account-wide total.
final _publicOverviewProvider = Provider.autoDispose
    .family<_PublicOverview, (PrepSource, String)>((ref, key) {
      final (source, handle) = key;
      final chess = source == PrepSource.chesscom;
      final summary = chess
          ? null
          : ref.watch(playerLichessSummaryProvider(handle));
      final played = summary?.valueOrNull?.entries
          .where((e) => (e.value.games ?? 0) > 0)
          .toList();
      played?.sort(
        (a, b) => (b.value.games ?? 0).compareTo(a.value.games ?? 0),
      );
      final speed =
          played == null || played.any((entry) => entry.key == 'blitz')
          ? 'blitz'
          : played.firstOrNull?.key;
      final chessStats = chess
          ? ref.watch(playerChessComStatsProvider(handle))
          : null;
      final lichessStats = !chess && speed != null && summary?.isLoading != true
          ? ref.watch(playerLichessStatsProvider((handle, speed)))
          : null;
      final records = chessStats?.valueOrNull?.values
          .map((s) => s.record)
          .whereType<OnlineRecord>()
          .toList();
      final record = chess
          ? (records == null || records.isEmpty
                ? null
                : (
                    wins: records.fold(0, (sum, r) => sum + r.wins),
                    draws: records.fold(0, (sum, r) => sum + r.draws),
                    losses: records.fold(0, (sum, r) => sum + r.losses),
                  ))
          : lichessStats?.valueOrNull?.record;
      return (
        record: record,
        scope: chess || speed == null ? null : speedLabel(speed),
      );
    });

class _PlayerOnlineOverview extends StatelessWidget {
  const _PlayerOnlineOverview({
    super.key,
    required this.account,
    required this.overview,
  });

  final PrepAccount account;
  final _PublicOverview overview;

  @override
  Widget build(BuildContext context) {
    final record = overview.record;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextButton(
          onPressed: () => launchUrl(
            Uri.parse(account.profileUrl),
            mode: LaunchMode.externalApplication,
          ),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 4),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              PrepSourceMark(source: account.source, size: 16),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  '@${account.username}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 5),
              const Icon(Icons.open_in_new, size: 13),
            ],
          ),
        ),
        if (record != null) ...[
          const SizedBox(height: 12),
          Text('Overall Performance', style: AppTypography.textSmBold),
          if (overview.scope case final scope?)
            Text(scope, style: AppTypography.textXsRegular),
          const SizedBox(height: 8),
          PlayerPoolResults(record: record, countLabel: 'Account games'),
        ],
      ],
    );
  }
}

class PlayerPoolResults extends StatelessWidget {
  const PlayerPoolResults({
    super.key,
    required this.record,
    required this.countLabel,
    this.totalGames,
    this.avgOpponentRating,
    this.selectedResult,
    this.onResult,
  });
  final OnlineRecord record;
  final String countLabel;
  final int? totalGames;
  final int? avgOpponentRating;
  final int? selectedResult;
  final ValueChanged<int>? onResult;
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final count = NumberFormat.decimalPattern();
    final results = [record.wins, record.draws, record.losses];
    final accents = [colors.successStrong, colors.textSecondary, colors.danger];
    Widget item(String label, String value, [Color? color]) => Column(
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: AppTypography.textMdBold.copyWith(color: color),
          ),
        ),
        Text(
          label,
          style: AppTypography.textXsRegular.copyWith(
            color: colors.textSecondary,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Row(
            children: [
              for (final (i, value) in results.indexed)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(left: i == 0 ? 0 : 6),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: accents[i].withValues(alpha: .12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        child: item(
                          const ['Win Rate', 'Draw Rate', 'Loss Rate'][i],
                          record.total == 0
                              ? '–'
                              : '${(value * 100 / record.total).toStringAsFixed(1)}%',
                          accents[i],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: item(
                  countLabel,
                  count.format(totalGames ?? record.total),
                ),
              ),
              Expanded(
                child: item(
                  'Score',
                  record.score == null
                      ? '–'
                      : '${(record.score! * 100).toStringAsFixed(1)}%',
                ),
              ),
              if (avgOpponentRating case final rating? when rating > 0)
                Expanded(child: item('Avg. Opponent', '$rating')),
            ],
          ),
          if (record.total > 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: SizedBox(
                  height: 7,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (i, value) in results.indexed)
                        if (value > 0)
                          Expanded(
                            flex: value,
                            child: ColoredBox(color: accents[i]),
                          ),
                    ],
                  ),
                ),
              ),
            ),
          Row(
            children: [
              for (final (i, value) in results.indexed)
                Expanded(
                  child: onResult == null
                      ? item(
                          const ['Wins', 'Draws', 'Losses'][i],
                          count.format(value),
                          accents[i],
                        )
                      : Semantics(
                          selected: selectedResult == i,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => onResult!(i),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(8),
                                border: selectedResult == i
                                    ? Border.all(color: accents[i])
                                    : null,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 6,
                                ),
                                child: item(
                                  const ['Wins', 'Draws', 'Losses'][i],
                                  count.format(value),
                                  accents[i],
                                ),
                              ),
                            ),
                          ),
                        ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class PlayerPrepPoolBody extends ConsumerWidget {
  const PlayerPrepPoolBody({
    super.key,
    required this.pool,
    required this.filter,
    required this.onFilterChanged,
    required this.fideId,
    required this.playerName,
    required this.games,
    this.gamesController,
    this.selectionInHeader = false,
    this.search,
    this.onClearSearch,
    this.databaseDetailsOnly = false,
    this.knownGameCount,
  });
  final PlayerPrepPool pool;
  final PrepFilter filter;
  final ValueChanged<PrepFilter> onFilterChanged;
  final int? fideId;
  final String playerName;
  final bool games;
  final PrepGamesController? gamesController;
  final bool selectionInHeader;

  /// Games' query, typed in the profile's search header (opened from its
  /// floating button): the list has no search row of its own.
  final ValueListenable<String>? search;
  final VoidCallback? onClearSearch;
  final bool databaseDetailsOnly;

  /// Every game ChessEver holds for this player, when known: the Games
  /// placeholder says it before the first ChessEver download.
  final int? knownGameCount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = pool.analysis;
    final access = provider != null && ref.watch(premiumAccessProvider);
    final account = pool.account;
    final progress = account == null
        ? null
        : ref.watch(prepSyncProvider.select((s) => s[account.key]));
    final action = PlayerPoolDownload(
      fideId: fideId,
      name: playerName,
      pool: pool,
    );
    final profile = pool.profile;
    final scope = Row(
      children: [
        Expanded(
          child: Text(pool.scopeLabel, style: AppTypography.textXsRegular),
        ),
        if (profile != null &&
            account != null &&
            account.source != PrepSource.manual)
          TextButton(
            onPressed: progress != null
                ? null
                : () => prepEditDownloadOptions(context, ref, profile, account),
            child: const Text('Edit'),
          ),
      ],
    );
    final statsLocked =
        !games &&
        profile?.kind == PrepKind.mine &&
        !ref.watch(premiumAccessProvider);
    final overview = !games && !statsLocked && account?.source.online == true
        ? ref.watch(
            _publicOverviewProvider((
              account!.source,
              account.username.toLowerCase(),
            )),
          )
        : null;
    final accountStats = overview == null
        ? null
        : _PlayerOnlineOverview(
            key: ValueKey(account!.key),
            account: account,
            overview: overview,
          );
    if (games && provider != null && !access) {
      return Center(
        child: FilledButton(
          onPressed: () => ensurePrepAccess(context, feature: 'prep_games'),
          child: const Text('Open downloaded games'),
        ),
      );
    }
    final analysis = provider == null || statsLocked
        ? null
        : ref.watch(provider);
    if (analysis?.valueOrNull case final data?
        when games && data.games.isNotEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: scope,
          ),
          Expanded(
            child: PrepGamesTab(
              key: ValueKey(pool.id),
              profile: pool.profile,
              analysis: data,
              games: data.games.where(filter.matches).toList(),
              filter: filter,
              controller: gamesController,
              selectionInHeader: selectionInHeader,
              search: search,
              onClearSearch: onClearSearch,
              onFilterChanged: onFilterChanged,
            ),
          ),
        ],
      );
    }
    if (games) {
      // Nothing to list: the centred placeholder, in every state (not
      // downloaded, downloading, failed, offline, downloaded with none).
      return PlayerPoolGamesPlaceholder(
        pool: pool,
        playerName: playerName,
        fideId: fideId,
        knownGameCount: knownGameCount,
        readingGames: analysis?.isLoading == true,
        readFailed: analysis?.hasError == true,
        onRetryRead: provider == null ? null : () => ref.invalidate(provider),
      );
    }
    final local = analysis?.valueOrNull;
    final showDetails = !games && local != null && local.games.isNotEmpty;
    final contents = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (statsLocked)
          TextButton.icon(
            icon: const Icon(Icons.lock_outline_rounded),
            label: const Text('Stats · Premium'),
            onPressed: () =>
                ensurePrepAccess(context, feature: 'prep_statistics'),
          ),
        if (accountStats != null) ...[accountStats, const SizedBox(height: 8)],
        if (!showDetails &&
            account != null &&
            account.source != PrepSource.manual)
          // Not on this device yet: the Games tab's placeholder, worded for
          // statistics, in every state of the download.
          PlayerPoolGamesPlaceholder(
            pool: pool,
            playerName: playerName,
            fideId: fideId,
            knownGameCount: knownGameCount,
            statistics: true,
            readingGames: analysis?.isLoading == true,
            readFailed: analysis?.hasError == true,
            onRetryRead: provider == null
                ? null
                : () => ref.invalidate(provider),
          )
        else if (analysis?.isLoading == true || progress != null) ...[
          Text(progress?.message ?? 'Reading downloaded games…'),
          const LinearProgressIndicator(),
        ] else if (analysis?.hasError == true)
          TextButton(
            onPressed: () => ref.invalidate(provider!),
            child: const Text('Could not read downloaded games · Retry'),
          )
        else if (!showDetails) ...[
          if (account?.downloadError case final error?) Text(error),
          if (account?.lastSyncAtMs != null) ...[
            scope,
            const Text('No games match the downloaded scope.'),
          ],
          action,
        ],
        if (showDetails) ...[
          scope,
          const SizedBox(height: 8),
          InlinePrepStatistics(
            profile: pool.profile!,
            analysis: local,
            filter: filter,
            account: account,
            onFilterChanged: onFilterChanged,
            detailsOnly: databaseDetailsOnly,
            overallBuilder: (stats) => overview?.record != null
                ? const SizedBox.shrink()
                : PlayerPoolResults(
                    record: (
                      wins: stats.overall.wins,
                      draws: stats.overall.draws,
                      losses: stats.overall.losses,
                    ),
                    countLabel: 'Games analyzed',
                    totalGames: stats.games,
                    avgOpponentRating: stats.averageOpponent,
                    selectedResult: const <PrepOutcome?>[
                      PrepOutcome.win,
                      PrepOutcome.draw,
                      PrepOutcome.loss,
                    ].indexOf(filter.outcome),
                    onResult: (i) async {
                      if (!access &&
                          !await ensurePrepAccess(
                            context,
                            feature: 'prep_statistics',
                          )) {
                        return;
                      }
                      if (!context.mounted) return;
                      onFilterChanged(
                        filter.toggleOutcome(
                          const [
                            PrepOutcome.win,
                            PrepOutcome.draw,
                            PrepOutcome.loss,
                          ][i],
                        ),
                      );
                    },
                  ),
            onUnlock: access
                ? null
                : () => ensurePrepAccess(context, feature: 'prep_statistics'),
          ),
        ],
      ],
    );
    return contents;
  }
}

/// A tab of the player's profile when the selected source holds nothing on
/// this device yet: one centred block, the source's bare mark, what
/// downloading gives, the state line, one primary action, instead of a
/// pill in a corner over an empty screen. Every state of a download shows
/// in that one place: Prep's own progress line (counts and ETA,
/// [PrepSyncStatus.message]), [PrepDownloadBar] and the source popup's
/// action, worded as the popup words it.
class PlayerPoolGamesPlaceholder extends ConsumerWidget {
  const PlayerPoolGamesPlaceholder({
    super.key,
    required this.pool,
    required this.playerName,
    this.fideId,
    this.knownGameCount,
    this.readingGames = false,
    this.readFailed = false,
    this.onRetryRead,
    this.controller,
    this.statistics = false,
  });

  final PlayerPrepPool pool;
  final String playerName;
  final int? fideId;

  /// A section of the About tab rather than a whole tab: worded for the
  /// statistics a download completes, no mark (the source switch above
  /// shows it), laid in the tab's own scroll.
  final bool statistics;

  /// Every game ChessEver holds for this player, when the profile has read
  /// it; said before the first ChessEver download.
  final int? knownGameCount;

  /// The downloaded games are being read from the device right now.
  final bool readingGames;

  /// They are downloaded but could not be read; [onRetryRead] tries again.
  final bool readFailed;
  final VoidCallback? onRetryRead;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final account = pool.account;
    final profile = pool.profile;
    final status = account == null
        ? null
        : ref.watch(prepSyncProvider.select((s) => s[account.key]));
    final who = account?.source.online == true
        ? account!.username
        : formatPlayerDisplayName(playerName);
    final whose = who.toLowerCase().endsWith('s') ? "$who'" : "$who's";
    final games = account == null
        ? 'games'
        : '$whose ${account.source.label} games';
    // Downloading needs a saved profile or a player to save one under.
    final canDownload =
        account != null &&
        account.source != PrepSource.manual &&
        (profile != null || fideId != null);

    void checkPending() {
      HapticFeedbackService.buttonPress();
      unawaited(
        ref
            .read(prepSyncProvider.notifier)
            .syncAccount(
              profile!.id,
              account!,
              force: account.pendingForceRefresh,
            ),
      );
    }

    Widget download(String label, IconData icon) => PlayerPoolDownload(
      fideId: fideId,
      name: playerName,
      pool: pool,
      label: label,
      icon: icon,
      primary: true,
    );

    final String title;
    Widget? detail;
    Widget? action;
    if (status != null) {
      title = 'Downloading $games';
      detail = Semantics(
        liveRegion: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PrepShimmerText(
              status.message,
              key: const ValueKey('player_pool_download_progress'),
              semanticsLabel: 'Download progress: ${status.message}',
              maxLines: 2,
              textAlign: TextAlign.center,
              style: AppTypography.textSmRegular.copyWith(
                color: colors.textSecondary,
              ),
            ),
            if (status.fraction case final fraction?) ...[
              SizedBox(height: 12.h),
              PrepDownloadBar(fraction: fraction),
            ],
          ],
        ),
      );
      action = PrepActionButton(
        key: const ValueKey('player_pool_stop'),
        label: 'Stop download',
        leading: CircularProgressIndicator(
          strokeWidth: 2,
          color: colors.textInverse,
        ),
        onPressed: () {
          HapticFeedbackService.buttonPress();
          ref.read(prepSyncProvider.notifier).cancel(account!);
        },
      );
    } else if (readingGames) {
      title = 'Reading downloaded games…';
    } else if (account == null) {
      // All sources together, with none of them downloaded.
      title = 'No downloaded games yet';
      detail = const PlayerProfileEmptyDetail(
        'Download a source above to browse its games here.',
      );
    } else if (account.source == PrepSource.manual) {
      title = 'No games in this PGN';
    } else if (readFailed) {
      title = 'Could not read downloaded games';
      if (onRetryRead case final retry?) {
        action = PrepActionButton(
          label: 'Retry',
          leading: const Icon(Icons.refresh_rounded),
          onPressed: retry,
        );
      }
    } else if (account.downloadError case final error?) {
      // A download that got no answer at all is the connection being gone
      // (PrepSyncController._failureOf); everything else failed outright.
      const offlinePrefix = 'No connection. ';
      final offline = error.startsWith(offlinePrefix);
      title = offline ? 'No connection' : 'Download failed';
      detail = PlayerProfileEmptyDetail(
        offline ? error.substring(offlinePrefix.length) : error,
        danger: !offline,
      );
      if (account.hasPendingDownload && profile != null) {
        action = PrepActionButton(
          label: 'Try again',
          leading: const Icon(Icons.refresh_rounded),
          onPressed: checkPending,
        );
      } else if (canDownload) {
        action = download('Try again', Icons.refresh_rounded);
      }
    } else if (account.hasPendingDownload) {
      title = 'Preparing $games';
      detail = const PlayerProfileEmptyDetail(
        'It keeps going on our server while you are away, and this device '
        'finishes the download when it is ready.',
      );
      if (profile != null) {
        action = PrepActionButton(
          label: 'Check now',
          leading: const Icon(Icons.refresh_rounded),
          onPressed: checkPending,
        );
      }
    } else if (account.lastSyncAtMs != null) {
      title = 'No games in this download';
      detail = PlayerProfileEmptyDetail(pool.scopeLabel);
      if (canDownload) {
        action = download('Refresh games', Icons.refresh_rounded);
      }
    } else {
      // The action in the title, short enough for two lines on the Duo's
      // narrow pane; what it gives under it. ChessEver's count is the most
      // a download can hold: the reader may narrow it in the next step.
      title = statistics
          ? 'Download games for more complete statistics'
          : 'Download $games';
      final count = account.source == PrepSource.chessever
          ? knownGameCount
          : null;
      detail = PlayerProfileEmptyDetail(
        count != null && count > 0
            ? 'Browse and prepare from up to ${prepGamesLabel(count)}. '
                  'Choose dates and time controls next.'
            : 'Browse and prepare from them here. '
                  'Choose dates and time controls next.',
      );
      if (canDownload) {
        action = download('Download games', Icons.download_rounded);
      }
    }
    return PlayerProfileEmptyState(
      key: const ValueKey('player_pool_placeholder'),
      controller: controller,
      scrolls: !statistics,
      mark: statistics
          ? null
          : account != null
          ? PrepSourceMark(source: account.source, size: 32.sp)
          : profile != null && profile.accounts.isNotEmpty
          ? PrepSourceMarks(
              sources: profile.accounts.map((a) => a.source),
              size: 24.sp,
            )
          : null,
      title: title,
      detail: detail,
      action: action,
    );
  }
}

class PlayerPoolDownload extends ConsumerStatefulWidget {
  const PlayerPoolDownload({
    super.key,
    required this.fideId,
    required this.name,
    required this.pool,
    this.label = 'Download',
    this.inline = false,
    this.primary = false,
    this.icon = Icons.download_rounded,
  });
  final String label;
  final bool inline;

  /// The filled primary form (the empty tab placeholder); the outlined
  /// form stays for rows that already carry their own hierarchy.
  final bool primary;
  final IconData icon;
  final int? fideId;
  final String name;
  final PlayerPrepPool pool;

  @override
  ConsumerState<PlayerPoolDownload> createState() => _PlayerPoolDownloadState();
}

class _PlayerPoolDownloadState extends ConsumerState<PlayerPoolDownload> {
  bool _busy = false;

  Future<void> _download() async {
    final expected = widget.pool.account!;
    setState(() => _busy = true);
    try {
      final source = widget.pool.profile;
      if (source != null) {
        if (expected.lastSyncAtMs == null) {
          await prepEditDownloadOptions(
            context,
            ref,
            source,
            expected,
            download: true,
          );
        } else {
          await prepDownloadSource(context, ref, source, expected);
        }
        return;
      }
      // An account-only Prep profile already owns every displayed source.
      final fideId = widget.fideId;
      if (fideId == null) return;
      // A first download is opt-in. Cancellation here creates no profile,
      // starts no index, and never loses an existing source or its games.
      final prefs = await showPrepDownloadOptionsDialog(
        context,
        account: expected,
        download: true,
        initial: PrepDownloadPreferences.initialFor(expected.source),
      );
      if (prefs == null || !mounted) return;
      final current = ref.read(playerUnifiedSourcesProvider(fideId)).profile;
      if (!await prepMayAttach(context, current) || !mounted) return;
      final store = ref.read(prepProfilesProvider.notifier);
      final destination = ref
          .read(playerUnifiedSourcesProvider(fideId))
          .profile;
      if (destination?.id != current?.id) {
        throw const PrepException('Your saved sources changed. Try again.');
      }
      if (expected.source == PrepSource.chessever &&
          destination?.databaseAccount != null) {
        throw const PrepException(
          'This player already has a ChessEver source. Try again.',
        );
      }
      final owner = store.owning(
        expected.source,
        expected.externalId ?? expected.username,
      );
      if (owner != null) {
        throw const PrepException(
          'This account is already attached to a Prep profile.',
        );
      }
      final account = expected.copyWith(preferences: prefs);
      final String id;
      if (destination != null) {
        store.attach(destination.id, [account]);
        id = destination.id;
      } else {
        id = store
            .create(
              kind: PrepKind.opponent,
              name: widget.name,
              accounts: [account],
              fideIdentity: '$fideId',
            )
            .id;
      }
      unawaited(ref.read(prepSyncProvider.notifier).syncAccount(id, account));
    } on PrepException catch (error) {
      if (mounted) {
        showAppSnack(context, error.message, tone: AppSnackTone.danger);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = widget.pool.account;
    if (account == null || account.source == PrepSource.manual) {
      return const SizedBox.shrink();
    }
    final busy = ref.watch(
      prepSyncProvider.select((s) => s.containsKey(account.key)),
    );
    final onPressed = _busy || busy ? null : _download;
    if (widget.primary) {
      return PrepActionButton(
        key: const ValueKey('player_pool_download'),
        label: widget.label,
        leading: Icon(widget.icon),
        onPressed: onPressed,
      );
    }
    final button = OutlinedButton(
      onPressed: onPressed,
      child: Text(widget.label),
    );
    return widget.inline
        ? button
        : Align(alignment: AlignmentDirectional.centerStart, child: button);
  }
}

Future<void> openPlayerProfileTrees(
  BuildContext context, {
  required int? fideId,
  String? onlinePrepProfileId,
  required String playerName,
  required String? gamebaseId,
  int? databaseGameCount,
  required ValueChanged<BuildContext> onManage,
  required void Function(BuildContext, GamebasePlayerColor?, TimeControl?)?
  onDatabase,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute<void>(
    builder: (context) => Scaffold(
      backgroundColor: context.colors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeaderRow(
              title: 'Build Tree',
              trailing: [
                IconButton(
                  tooltip: 'Manage sources',
                  onPressed: () => onManage(context),
                  iconSize: 20.sp,
                  color: context.colors.textPrimary,
                  icon: const Icon(Icons.tune),
                ),
              ],
            ),
            Expanded(
              child: Consumer(
                builder: (context, ref, _) {
                  final sources = onlinePrepProfileId != null
                      ? savedOnlinePrepSources(
                          ref.watch(prepProfileProvider(onlinePrepProfileId)),
                        )
                      : ref.watch(playerUnifiedSourcesProvider(fideId!));
                  final pools = [
                    if (fideId != null &&
                        (onDatabase != null ||
                            sources.profile?.databaseAccount != null))
                      playerDatabaseDownloadPool(
                        fideId: fideId,
                        playerName: playerName,
                        profile: sources.profile,
                        gamebaseId: gamebaseId,
                      ),
                    ...playerPrepPools(
                      sources,
                    ).where((pool) => pool.account?.source.online == true),
                  ];
                  return PrepTreesTab(
                    profile: sources.profile,
                    onSources: () => onManage(context),
                    downloadedOnly: true,
                    onDatabase: onDatabase == null
                        ? null
                        : (color, clock) => onDatabase(context, color, clock),
                    databaseGameCount: databaseGameCount,
                    pendingSources: [
                      for (final pool in pools)
                        if (pool.account case final account?
                            when !pool.hasIndex)
                          (
                            account: account.source == PrepSource.chessever
                                ? account.copyWith(
                                    displayName: formatPlayerDisplayName(
                                      playerName,
                                    ),
                                  )
                                : account,
                            download: PlayerPoolDownload(
                              key: ValueKey('combined-download-${account.key}'),
                              fideId: fideId,
                              name: playerName,
                              pool: pool,
                              inline: true,
                            ),
                          ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  ),
);
