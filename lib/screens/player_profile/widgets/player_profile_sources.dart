import 'dart:async';
import 'dart:math' as math;

import 'package:chessever2/screens/gamebase/models/models.dart';
import 'package:chessever2/screens/gamebase/providers/gamebase_explorer_state.dart';
import 'package:chessever2/screens/standings/providers/player_utils_provider.dart'
    show formatPlayerDisplayName;

import 'package:chessever2/screens/my_prep/data/prep_favorites.dart';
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
import 'package:chessever2/screens/my_prep/services/prep_source_preview.dart';
import 'package:chessever2/screens/my_prep/widgets/import_progress.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_common.dart';
import 'package:chessever2/services/import_jobs/import_jobs_provider.dart';
import 'package:chessever2/services/import_jobs/import_progress_copy.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_options_dialog.dart';
import 'package:chessever2/screens/player_profile/player_online_profile_stats.dart';
import 'package:chessever2/screens/player_profile/widgets/player_profile_empty_state.dart';
import 'package:chessever2/screens/player_profile/widgets/source_bar_collapse.dart';
import 'package:chessever2/utils/text_scale.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/page_header_row.dart';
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
          ref.watch(prepPlayerAccountsProvider(fideId)).valueOrNull ??
          kPrepBundledAccounts['$fideId'] ??
          const [];
      return resolvePlayerOnlineSources(
        fideId,
        saved,
        known,
        preferredProfileId: playerOpenedPrepProfiles[fideId],
      );
    });

/// Keep an unavailable directory distinct from a player with no accounts.
class PlayerAccountLookupStatus extends ConsumerWidget {
  const PlayerAccountLookupStatus({super.key, required this.fideId});

  final int fideId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = prepPlayerAccountsProvider(fideId);
    final lookup = ref.watch(provider);
    if (lookup.isLoading) {
      return const LinearProgressIndicator(
        semanticsLabel: 'Loading online accounts',
      );
    }
    if (lookup.hasError) {
      return TextButton(
        onPressed: () => ref.invalidate(provider),
        child: const Text('Could not load online accounts · Retry'),
      );
    }
    return const SizedBox.shrink();
  }
}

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

  /// The pool in one phrase, for a tooltip and a screen reader: "All
  /// sources", "@kai on Chess.com", "ChessEver database", "Najdorf files,
  /// PGN file". Never a raw file name or id ([prepSourceSpoken]).
  String get label => combined ? 'All sources' : prepSourceSpoken(account!);

  String get scopeLabel {
    if (combined) {
      final sources = profile!.accounts
          .where((a) => a.gameCount > 0)
          .map(
            (a) => a.source.online
                ? '${a.source.label} @${a.username}'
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
              PlayerAccountLookupStatus(fideId: fideId),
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
/// source's mark. [label] is what its tooltip and a screen reader say, in
/// full ("@kai on Chess.com", "ChessEver database").
typedef PrepSourceTab = ({PrepSource? source, String label});

/// What the open bar says once, under its strip, about the chosen source:
/// [name] in the ink ("@kai", "ChessEver database", "Najdorf files"), then
/// the quieter [detail] ("Chess.com · 1,204 games"), which may be empty.
typedef PrepSourceCaption = ({String name, String detail});

/// The source switch under a profile's tabs, the same on a player's profile,
/// a Prep player and My Games: "All", then each source's mark, then Add.
///
/// One rule for names: a segment is its mark alone, the same optical size
/// in every segment, unless another segment wears the same mark (two
/// Chess.com accounts, two PGN files). Only then does it carry its name
/// beside the mark, long enough to tell them apart, and the strip scrolls
/// sideways rather than squeeze a name to a few letters. Segments are sized
/// to what they hold; when they all fit, the spare width is shared out
/// evenly so the strip spans the page tabs above it edge to edge.
///
/// The whole name of the chosen source is said in one place: with
/// [collapse] and a [caption], the line under the strip ("@kai · Chess.com
/// · 1,204 games") while the list is at its top. Scrolling on, that line
/// slides up under the strip and the bar is compact; the strip itself
/// never changes. Every segment's tooltip and screen-reader label is its
/// full [PrepSourceTab.label].
class PrepSourceTabs extends StatelessWidget {
  const PrepSourceTabs({
    super.key,
    required this.tabs,
    required this.current,
    required this.onSelect,
    this.onAdd,
    this.addLabel = 'Add source',
    this.names,
    this.caption,
    this.collapse,
    this.onRemove,
    this.removeHint = 'Detach source',
  });

  final List<PrepSourceTab> tabs;
  final int current;
  final ValueChanged<int> onSelect;
  final VoidCallback? onAdd;
  final String addLabel;

  /// Each tab's account name as a reader says it ([prepAccountName]), null
  /// where a tab has none ("All", the ChessEver database). The strip shows
  /// one only beside a mark that another tab shares.
  final List<String?>? names;

  /// The chosen source, said in full under the open bar ([collapse]).
  final PrepSourceCaption? caption;

  /// Opens and folds the bar with the list under it. Without it, or
  /// without a [caption], the bar keeps the compact height.
  final SourceBarCollapse? collapse;

  /// Opt-in, the reader's own sources only (My Games): what holding tab
  /// `index` does, or null for a tab that cannot be removed. Null
  /// altogether, a hold does nothing (a player's public profile).
  final VoidCallback? Function(int index)? onRemove;

  /// What a screen reader announces for a removable tab's hold.
  final String removeHint;

  /// The strip's height: the compact bar's.
  static double compactHeight(BuildContext context) => context.textExtent(40.h);

  /// The caption line's room under the strip.
  static double captionHeight(BuildContext context) => context.textExtent(24.h);

  /// The open bar's height: the strip and its caption.
  static double openHeight(BuildContext context) =>
      compactHeight(context) + captionHeight(context);

  /// Which tabs carry their name in the strip: those whose mark another tab
  /// wears too.
  List<String?> get stripNames => [
    for (final (i, tab) in tabs.indexed)
      tab.source != null &&
              tabs.where((other) => other.source == tab.source).length > 1
          ? names?.elementAtOrNull(i)
          : null,
  ];

  @override
  Widget build(BuildContext context) {
    final selected = tabs.isEmpty
        ? 0
        : math.min(math.max(current, 0), tabs.length - 1);
    final strip = _SourceStrip(
      tabs: tabs,
      names: stripNames,
      current: selected,
      onSelect: onSelect,
      onAdd: onAdd,
      addLabel: addLabel,
      onRemove: onRemove,
      removeHint: removeHint,
      height: compactHeight(context),
    );
    final collapse = this.collapse;
    final caption = this.caption;
    if (collapse == null || caption == null) {
      collapse?.range = 0;
      return strip;
    }
    final compact = compactHeight(context);
    final room = captionHeight(context);
    collapse.range = room;
    final line = _SourceCaptionLine(caption: caption);
    return SourceBarCarry(
      controller: collapse,
      child: ValueListenableBuilder<double>(
        valueListenable: collapse,
        child: strip,
        builder: (context, t, strip) => SizedBox(
          height: compact + room * t,
          child: Stack(
            children: [
              // The caption slides up under the strip as the bar folds,
              // fading as it goes, so no edge ever slices a line of it.
              Positioned(
                top: compact - room * (1 - t),
                left: 0,
                right: 0,
                height: room,
                child: Opacity(opacity: t * t, child: line),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: compact,
                child: strip!,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The chosen source said once, in full, under the strip.
class _SourceCaptionLine extends StatelessWidget {
  const _SourceCaptionLine({required this.caption});

  final PrepSourceCaption caption;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: EdgeInsetsDirectional.only(start: 12.w, end: 12.w, top: 2.h),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: caption.name,
                style: AppTypography.textXsMedium.copyWith(
                  color: colors.textPrimary,
                ),
              ),
              if (caption.detail.isNotEmpty)
                TextSpan(
                  text: ' · ${caption.detail}',
                  // Counts in even figures; a name keeps its own.
                  style: const TextStyle(
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
          key: const ValueKey('source-caption'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.textXsRegular.copyWith(
            color: colors.textSecondary,
          ),
        ),
      ),
    );
  }
}

/// The strip of segments: sized to what each holds, the spare width shared
/// out when they fit, scrolling sideways (the chosen one kept in view) when
/// they do not. The chosen segment sits on a seat one tone off the strip,
/// which slides to the next one chosen.
class _SourceStrip extends StatefulWidget {
  const _SourceStrip({
    required this.tabs,
    required this.names,
    required this.current,
    required this.onSelect,
    required this.onAdd,
    required this.addLabel,
    required this.onRemove,
    required this.removeHint,
    required this.height,
  });

  final List<PrepSourceTab> tabs;
  final List<String?> names;
  final int current;
  final ValueChanged<int> onSelect;
  final VoidCallback? onAdd;
  final String addLabel;
  final VoidCallback? Function(int index)? onRemove;
  final String removeHint;
  final double height;

  @override
  State<_SourceStrip> createState() => _SourceStripState();
}

class _SourceStripState extends State<_SourceStrip> {
  final _scroll = ScrollController();

  /// Where each segment starts and how wide it is, from the last layout.
  List<double> _starts = const [];
  List<double> _widths = const [];
  double _viewport = 0;
  int? _shown;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Scrolls the chosen segment into the middle of the strip: at once the
  /// first time, then gliding.
  void _showCurrent() {
    if (!mounted || !_scroll.hasClients) return;
    final index = widget.current;
    if (_shown == index || index >= _widths.length) return;
    final first = _shown == null;
    _shown = index;
    final target = (_starts[index] + _widths[index] / 2 - _viewport / 2).clamp(
      0.0,
      _scroll.position.maxScrollExtent,
    );
    if (first || MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(target);
    } else {
      unawaited(
        _scroll.animateTo(
          target,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final calm = MediaQuery.disableAnimationsOf(context);
    final tabs = widget.tabs;
    final addIndex = widget.onAdd == null ? null : tabs.length;
    final count = tabs.length + (widget.onAdd == null ? 0 : 1);
    final pad = 12.w;
    final gap = 6.w;
    final mark = 20.sp;
    final addSize = 22.sp;
    // Even leading, so a word's glyphs sit on the strip's middle, as the
    // marks do.
    final wordStyle = AppTypography.textSmMedium.copyWith(
      height: 1.25,
      leadingDistribution: TextLeadingDistribution.even,
    );
    final nameStyle = wordStyle.copyWith(
      fontSize: (wordStyle.fontSize ?? 14) * 13 / 14,
    );
    double measure(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final width = painter.width.ceilToDouble();
      painter.dispose();
      return width;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final bounded = constraints.hasBoundedWidth;
        // A name is never squeezed below a readable length: past this the
        // strip scrolls, and only a very long handle ends in an ellipsis
        // (the caption and the tooltip still say it whole).
        final nameCap =
            math.max(88.w, (bounded ? constraints.maxWidth : 390) * .36) *
            math.min(context.textGrowth, 1.5);
        final nameWidths = <int, double>{};
        final naturals = <double>[
          for (var i = 0; i < count; i++)
            if (i == addIndex)
              addSize + 2 * pad
            else if (tabs[i].source == null)
              measure('All', wordStyle) + 2 * pad
            else if (widget.names[i] case final name? when name.isNotEmpty)
              mark +
                  gap +
                  (nameWidths[i] = math.min(
                    measure(name, nameStyle),
                    nameCap,
                  )) +
                  2 * pad
            else
              mark + 2 * pad,
        ].map((w) => math.max(w, 44.0)).toList();
        final natural = naturals.fold(0.0, (sum, w) => sum + w);
        final room = bounded ? constraints.maxWidth : natural;
        final fits = natural <= room + .5;
        final spare = fits && count > 0 ? (room - natural) / count : 0.0;
        final widths = [for (final w in naturals) w + spare];
        final starts = <double>[];
        var run = 0.0;
        for (final w in widths) {
          starts.add(run);
          run += w;
        }
        final content = run;
        _starts = starts;
        _widths = widths;
        _viewport = room;
        if (!fits) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _showCurrent());
        } else {
          _shown = null;
        }

        final selected = widget.current;
        final radius = 8.br;
        final inset = 3.h;
        final seatStart = tabs.isEmpty ? 0.0 : starts[selected];
        final seatWidth = tabs.isEmpty ? 0.0 : widths[selected];

        Widget segment(int i) {
          final isAdd = i == addIndex;
          final on = !isAdd && i == selected;
          final label = isAdd ? widget.addLabel : tabs[i].label;
          final hold = isAdd ? null : widget.onRemove?.call(i);
          final VoidCallback? onLongPress = hold == null
              ? null
              : () {
                  unawaited(HapticFeedbackService.medium());
                  hold();
                };
          void onTap() {
            if (isAdd) {
              widget.onAdd!();
              return;
            }
            if (i == selected) return;
            unawaited(HapticFeedbackService.selection());
            widget.onSelect(i);
          }

          final Widget face;
          if (isAdd) {
            face = Icon(
              Icons.add_rounded,
              size: addSize,
              color: colors.textSecondary,
            );
          } else if (tabs[i].source case final source?) {
            final sourceMark = _SourceMarkTone(
              source: source,
              size: mark,
              on: on,
              calm: calm,
            );
            final name = widget.names[i];
            face = name == null || name.isEmpty
                ? sourceMark
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      sourceMark,
                      SizedBox(width: gap),
                      SizedBox(
                        width: nameWidths[i],
                        child: AnimatedDefaultTextStyle(
                          duration: calm
                              ? Duration.zero
                              : const Duration(milliseconds: 200),
                          style: nameStyle.copyWith(
                            color: on
                                ? colors.textPrimary
                                : colors.textSecondary,
                          ),
                          child: Text(
                            name,
                            key: ValueKey('source-name-$name'),
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  );
          } else {
            face = AnimatedDefaultTextStyle(
              duration: calm
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
              style: wordStyle.copyWith(
                color: on ? colors.textPrimary : colors.tabInactive,
              ),
              child: const Text('All', maxLines: 1, softWrap: false),
            );
          }

          return Tooltip(
            message: label,
            excludeFromSemantics: true,
            // A hold removes a removable source, so it never opens the
            // tooltip there.
            triggerMode: hold == null ? null : TooltipTriggerMode.manual,
            child: Semantics(
              container: true,
              button: true,
              selected: isAdd ? null : on,
              label: label,
              onTap: onTap,
              onLongPress: onLongPress,
              onLongPressHint: onLongPress == null ? null : widget.removeHint,
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTap: onTap,
                onLongPress: onLongPress,
                child: SizedBox(
                  width: widths[i],
                  height: widget.height,
                  child: Center(child: face),
                ),
              ),
            ),
          );
        }

        final body = SizedBox(
          width: content,
          height: widget.height,
          child: Stack(
            children: [
              if (tabs.isNotEmpty)
                AnimatedPositionedDirectional(
                  key: const ValueKey('source-seat'),
                  duration: calm
                      ? Duration.zero
                      : const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  start: seatStart + inset,
                  width: math.max(0, seatWidth - 2 * inset),
                  top: inset,
                  bottom: inset,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      // One tone off the strip, from its own ink: lighter in
                      // the dark theme, deeper in the light one.
                      color: Color.alphaBlend(
                        colors.textPrimary.withValues(alpha: .09),
                        colors.popup,
                      ),
                      borderRadius: BorderRadius.circular(
                        math.max(0, radius - inset),
                      ),
                    ),
                  ),
                ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [for (var i = 0; i < count; i++) segment(i)],
              ),
            ],
          ),
        );
        return Container(
          key: const ValueKey('source-strip'),
          height: widget.height,
          decoration: BoxDecoration(
            color: colors.popup,
            borderRadius: BorderRadius.circular(radius),
          ),
          clipBehavior: Clip.antiAlias,
          child: fits
              ? body
              : SingleChildScrollView(
                  controller: _scroll,
                  scrollDirection: Axis.horizontal,
                  physics: const ClampingScrollPhysics(),
                  child: body,
                ),
        );
      },
    );
  }
}

/// A source's mark in its segment. Chosen, it shows in its own colours at
/// full strength; otherwise it steps back to grey and part strength, so the
/// coloured marks (Chess.com's green pawn, ChessEver's) recede as much as
/// the monochrome ones do. Every mark is drawn in one box and brought to
/// one optical size: the PGN glyph's page and Chess.com's narrow pawn sit
/// inside their boxes, so both are drawn a little larger.
class _SourceMarkTone extends StatelessWidget {
  const _SourceMarkTone({
    required this.source,
    required this.size,
    required this.on,
    required this.calm,
  });

  final PrepSource source;
  final double size;
  final bool on;
  final bool calm;

  static const _optical = {PrepSource.manual: 1.14, PrepSource.chesscom: 1.06};

  static List<double> _saturation(double s) {
    const r = .2126, g = .7152, b = .0722;
    final k = 1 - s;
    return [
      r * k + s, g * k, b * k, 0, 0, //
      r * k, g * k + s, b * k, 0, 0,
      r * k, g * k, b * k + s, 0, 0,
      0, 0, 0, 1, 0,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final drawn = Transform.scale(
      scale: _optical[source] ?? 1,
      child: PrepSourceMark(source: source, size: size),
    );
    return TweenAnimationBuilder<double>(
      tween: Tween(end: on ? 1 : 0),
      duration: calm ? Duration.zero : const Duration(milliseconds: 200),
      curve: Curves.easeOut,
      child: drawn,
      builder: (context, v, child) => Opacity(
        opacity: .5 + .5 * v,
        // Always filtered, so the mark is never rebuilt as its tone turns.
        child: ColorFiltered(
          colorFilter: ColorFilter.matrix(_saturation(v)),
          child: child,
        ),
      ),
    );
  }
}

/// The order of a player's sources in the switch, after All and the
/// database read live.
const _sourceOrder = [
  PrepSource.chesscom,
  PrepSource.lichess,
  PrepSource.chessever,
  PrepSource.manual,
];

/// The chosen pool said in full under the open source bar: who ("@kai",
/// "ChessEver database", "Najdorf files", "All sources"), then where and
/// how many ("Chess.com · 1,204 games"). Null [pool] is the ChessEver
/// database read live.
PrepSourceCaption playerPoolCaption(PlayerPrepPool? pool) {
  String games(int n) => n > 0 ? prepGamesLabel(n) : '';
  String join(List<String> parts) =>
      parts.where((p) => p.isNotEmpty).join(' · ');
  if (pool == null) return (name: 'ChessEver database', detail: '');
  if (pool.combined) {
    final accounts = pool.profile?.accounts ?? const <PrepAccount>[];
    // In the strip's order.
    final platforms = [
      for (final source in _sourceOrder)
        if (accounts.any((a) => a.source == source)) source.label,
    ];
    return (
      name: 'All sources',
      detail: join([platforms.join(', '), games(pool.profile?.gameCount ?? 0)]),
    );
  }
  final account = pool.account!;
  return switch (account.source) {
    PrepSource.lichess || PrepSource.chesscom => (
      name: '@${account.username}',
      detail: join([account.source.label, games(account.gameCount)]),
    ),
    PrepSource.chessever => (
      name: 'ChessEver database',
      detail: games(account.gameCount),
    ),
    PrepSource.manual => (
      name: prepAccountName(account),
      detail: join(['PGN file', games(account.gameCount)]),
    ),
  };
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
    this.collapse,
    this.onRemoveSource,
  });

  final bool includeDatabase;
  final String addLabel;
  final List<PlayerPrepPool> pools;
  final PlayerPrepPool? selected;
  final ValueChanged<PlayerPrepPool?> onSelect;
  final VoidCallback? onAdd;

  /// Opens the bar at the top of the list and folds it as the list scrolls
  /// ([PrepSourceTabs.collapse]).
  final SourceBarCollapse? collapse;

  /// My Games only, where the sources are the reader's own: holding an
  /// attached account asks to detach it. Null, a hold does nothing: a
  /// player's public profile has nothing of the reader's to remove.
  final ValueChanged<PlayerPrepPool>? onRemoveSource;

  @override
  Widget build(BuildContext context) {
    final all = pools.where((p) => p.combined).firstOrNull;
    final sources = [
      for (final source in _sourceOrder)
        ...pools.where((p) => p.account?.source == source),
    ];
    // All (once two sources can be combined), ChessEver, then each attached
    // account.
    final entries = <PlayerPrepPool?>[
      ?all,
      if (includeDatabase) null,
      ...sources,
    ];
    // Every segment's tooltip and screen-reader label says the source in
    // full; the strip shows a name only beside a mark two segments share.
    String label(PlayerPrepPool? pool) =>
        pool == null ? 'ChessEver database' : pool.label;

    String? name(PlayerPrepPool? pool) {
      final account = pool?.account;
      if (account == null || account.source == PrepSource.chessever) {
        return null;
      }
      return prepAccountName(account);
    }

    final found = selected == null
        ? entries.indexOf(null)
        : selected!.combined
        ? entries.indexWhere((p) => p?.combined == true)
        : entries.indexWhere((p) => p?.id == selected!.id);
    final remove = onRemoveSource;
    final chosen = found < 0 ? null : entries[found];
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
      names: [for (final pool in entries) name(pool)],
      caption: entries.isEmpty
          ? null
          : playerPoolCaption(found < 0 ? entries.first : chosen),
      collapse: collapse,
      current: found < 0 ? 0 : found,
      onSelect: (index) => onSelect(entries[index]),
      onAdd: onAdd,
      addLabel: addLabel,
      onRemove: remove == null
          ? null
          : (index) {
              final pool = entries[index];
              // Only an account attached to the reader's profile: never All,
              // the ChessEver database or an account only known by name.
              if (pool == null ||
                  pool.combined ||
                  pool.account == null ||
                  pool.profile == null) {
                return null;
              }
              return () => remove(pool);
            },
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
    required this.header,
    required this.overview,
  });

  /// The account's own row ([PlayerPoolSourceRow]): handle, link and the
  /// download's action.
  final Widget header;
  final _PublicOverview overview;

  @override
  Widget build(BuildContext context) {
    final record = overview.record;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        if (record != null) ...[
          SizedBox(height: 16.h),
          Text('Overall Performance', style: AppTypography.textSmBold),
          if (overview.scope case final scope?) ...[
            SizedBox(height: 2.h),
            Text(
              scope,
              style: AppTypography.textXsRegular.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
          ],
          SizedBox(height: 8.h),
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
          // All sources says which accounts it reads in the source bar,
          // a name on each segment: no line of their names over the games.
          // One account keeps its download's scope and Edit.
          if (!pool.combined)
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
    // A source not on this device asks for its download at the end of its
    // own row, never as a separate block under the statistics.
    final rowDownload =
        !showDetails && account != null && account.source != PrepSource.manual;
    final sourceRow = account == null || account.source == PrepSource.manual
        ? null
        : PlayerPoolSourceRow(
            pool: pool,
            playerName: playerName,
            fideId: fideId,
            knownGameCount: knownGameCount,
            download: rowDownload,
            readingGames: analysis?.isLoading == true,
            readFailed: analysis?.hasError == true,
            onRetryRead: provider == null
                ? null
                : () => ref.invalidate(provider),
          );
    final accountStats = overview == null || sourceRow == null
        ? null
        : _PlayerOnlineOverview(
            key: ValueKey(account!.key),
            header: sourceRow,
            overview: overview,
          );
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
        if (accountStats != null) accountStats else if (rowDownload) sourceRow!,
        // The row speaks for a source not on this device; below, the
        // states of a downloaded one, and of Combined and PGN sources.
        if (!rowDownload)
          if (showDetails && progress != null) ...[
            SizedBox(height: 16.h),
            PrepShimmerText(
              progress.message,
              semanticsLabel: 'Download progress: ${progress.message}',
              maxLines: 2,
              style: AppTypography.textXsRegular.copyWith(
                color: context.colors.textSecondary,
              ),
            ),
            if (progress.fraction case final fraction?) ...[
              SizedBox(height: 8.h),
              PrepDownloadBar(fraction: fraction),
            ],
          ] else if (!showDetails &&
              (analysis?.isLoading == true || progress != null)) ...[
            Text(progress?.message ?? 'Reading downloaded games…'),
            const LinearProgressIndicator(),
          ] else if (!showDetails && analysis?.hasError == true)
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
          if (accountStats != null || statsLocked) SizedBox(height: 16.h),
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

/// What a source not on this device says and offers, in every state of its
/// download. The Games tab's centred block and the About tab's source row
/// both read it, so a state is never worded or acted on two ways.
class _PoolDownloadView {
  const _PoolDownloadView({
    required this.title,
    this.line,
    this.rowLine,
    this.danger = false,
    this.running,
    this.action,
    this.jobProfileId,
  });

  /// A running import job of the pool's profile: the Games block shows its
  /// panel, every source with its step track (contract 5.1).
  final String? jobProfileId;

  /// The Games tab block's title.
  final String title;

  /// The quiet line under that title.
  final String? line;

  /// The line under the About tab's source row; none while there is
  /// nothing to say but the action itself.
  final String? rowLine;

  /// A failure the reader has to act on.
  final bool danger;

  /// A download in progress: Prep's own line (counts, ETA) and fraction.
  final PrepSyncStatus? running;

  /// The one action, full width in the block or [compact] at a row's end.
  final Widget Function({required bool compact})? action;
}

_PoolDownloadView _poolDownloadView(
  WidgetRef ref, {
  required PlayerPrepPool pool,
  required String playerName,
  int? fideId,
  int? knownGameCount,
  bool readingGames = false,
  bool readFailed = false,
  VoidCallback? onRetryRead,
}) {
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

  Widget Function({required bool compact}) button(
    String label,
    String shortLabel,
    IconData icon,
    VoidCallback onPressed,
  ) =>
      ({required bool compact}) => PrepActionButton(
        label: compact ? shortLabel : label,
        compact: compact,
        leading: Icon(icon),
        onPressed: onPressed,
      );

  Widget Function({required bool compact}) download(
    String label,
    String shortLabel,
    IconData icon,
  ) =>
      ({required bool compact}) => PlayerPoolDownload(
        fideId: fideId,
        name: playerName,
        pool: pool,
        label: compact ? shortLabel : label,
        icon: icon,
        primary: true,
        compact: compact,
      );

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

  // The profile's running job, for this pool: every source together, or
  // this source while it is part of the job. Combined never says "No
  // downloaded games yet" while one runs (contract 3.6).
  final job = profile == null
      ? null
      : ref.watch(
          importJobsProvider.select(
            (jobs) => importCurrentJob(jobs, profile.id),
          ),
        );
  if (job != null &&
      job.isOpen &&
      (account == null || job.task(account.key)?.phase.isOpen == true)) {
    return _PoolDownloadView(
      title: account == null ? importJobTitle(job) : 'Downloading $games',
      rowLine: importJobLine(
        job,
        nowMs: DateTime.now().millisecondsSinceEpoch,
        buildLine: kImportBuildLinePhone,
      ),
      running: status,
      jobProfileId: job.profileId,
      action: status == null || account == null
          ? null
          : ({required bool compact}) => PrepActionButton(
              key: const ValueKey('player_pool_stop'),
              label: compact ? 'Stop' : 'Stop download',
              compact: compact,
              primary: false,
              onPressed: () {
                HapticFeedbackService.buttonPress();
                ref.read(prepSyncProvider.notifier).cancel(account);
              },
            ),
    );
  }
  if (status != null) {
    return _PoolDownloadView(
      title: 'Downloading $games',
      running: status,
      action: ({required bool compact}) => PrepActionButton(
        key: const ValueKey('player_pool_stop'),
        label: compact ? 'Stop' : 'Stop download',
        compact: compact,
        leading: CircularProgressIndicator(
          strokeWidth: 2,
          color: ref.context.colors.textInverse,
        ),
        onPressed: () {
          HapticFeedbackService.buttonPress();
          ref.read(prepSyncProvider.notifier).cancel(account!);
        },
      ),
    );
  }
  if (readingGames) {
    return const _PoolDownloadView(
      title: 'Reading downloaded games…',
      rowLine: 'Reading downloaded games…',
    );
  }
  if (account == null) {
    // All sources together, with none of them downloaded.
    return const _PoolDownloadView(
      title: 'No downloaded games yet',
      line: 'Download a source above to browse its games here.',
    );
  }
  if (account.source == PrepSource.manual) {
    return const _PoolDownloadView(title: 'No games in this PGN');
  }
  if (readFailed) {
    return _PoolDownloadView(
      title: 'Could not read downloaded games',
      rowLine: 'Could not read downloaded games.',
      danger: true,
      action: onRetryRead == null
          ? null
          : button('Retry', 'Retry', Icons.refresh_rounded, onRetryRead),
    );
  }
  if (account.downloadError case final error?) {
    // A download that got no answer at all is the connection being gone
    // (PrepSyncController._failureOf); everything else failed outright.
    const offlinePrefix = 'No connection. ';
    final offline = error.startsWith(offlinePrefix);
    return _PoolDownloadView(
      title: offline ? 'No connection' : 'Download failed',
      line: offline ? error.substring(offlinePrefix.length) : error,
      rowLine: error,
      danger: !offline,
      action: account.hasPendingDownload && profile != null
          ? button(
              'Try again',
              'Try again',
              Icons.refresh_rounded,
              checkPending,
            )
          : canDownload
          ? download('Try again', 'Try again', Icons.refresh_rounded)
          : null,
    );
  }
  if (account.hasPendingDownload) {
    return _PoolDownloadView(
      title: 'Preparing $games',
      line:
          'It keeps going on our server while you are away, and this '
          'device finishes the download when it is ready.',
      rowLine: 'Preparing on our server. It keeps going while you are away.',
      action: profile == null
          ? null
          : button(
              'Check now',
              'Check now',
              Icons.refresh_rounded,
              checkPending,
            ),
    );
  }
  if (account.lastSyncAtMs != null) {
    return _PoolDownloadView(
      title: 'No games in this download',
      line: pool.scopeLabel,
      rowLine: 'No games in this download. ${pool.scopeLabel}',
      action: canDownload
          ? download('Refresh games', 'Refresh', Icons.refresh_rounded)
          : null,
    );
  }
  // The action in the title, short enough for two lines on the Duo's
  // narrow pane; what it gives under it. ChessEver's count is the most a
  // download can hold: the reader may narrow it in the next step. What the
  // source holds is said before anything is downloaded (import contract
  // 13): never a bare zero while games are waiting.
  final previewKey = prepPreviewKeyOf(account);
  final preview = previewKey == null
      ? null
      : ref.watch(prepSourcePreviewProvider(previewKey)).valueOrNull;
  if (preview?.headline case final headline?) {
    final detail = preview!.detail;
    return _PoolDownloadView(
      title: 'Download $games',
      line: detail == null
          ? '$headline. Choose dates and time controls next.'
          : '$headline. $detail.',
      rowLine: headline,
      action: canDownload
          ? download('Download games', 'Download', Icons.download_rounded)
          : null,
    );
  }
  final count = account.source == PrepSource.chessever ? knownGameCount : null;
  return _PoolDownloadView(
    title: 'Download $games',
    line: count != null && count > 0
        ? 'Browse and prepare from up to ${prepGamesLabel(count)}. '
              'Choose dates and time controls next.'
        : 'Browse and prepare from them here. '
              'Choose dates and time controls next.',
    action: canDownload
        ? download('Download games', 'Download', Icons.download_rounded)
        : null,
  );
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
  });

  final PlayerPrepPool pool;
  final String playerName;
  final int? fideId;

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
    final view = _poolDownloadView(
      ref,
      pool: pool,
      playerName: playerName,
      fideId: fideId,
      knownGameCount: knownGameCount,
      readingGames: readingGames,
      readFailed: readFailed,
      onRetryRead: onRetryRead,
    );
    final running = view.running;
    final jobProfileId = view.jobProfileId;
    final Widget? detail = jobProfileId != null
        ? ImportJobPanel(profileId: jobProfileId, padding: EdgeInsets.zero)
        : running != null
        ? Semantics(
            liveRegion: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PrepShimmerText(
                  running.message,
                  key: const ValueKey('player_pool_download_progress'),
                  semanticsLabel: 'Download progress: ${running.message}',
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  style: AppTypography.textSmRegular.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                if (running.fraction case final fraction?) ...[
                  SizedBox(height: 12.h),
                  PrepDownloadBar(fraction: fraction),
                ],
              ],
            ),
          )
        : view.line == null
        ? null
        : PlayerProfileEmptyDetail(view.line!, danger: view.danger);
    return PlayerProfileEmptyState(
      key: const ValueKey('player_pool_placeholder'),
      controller: controller,
      mark: account != null
          ? PrepSourceMark(source: account.source, size: 32.sp)
          : profile != null && profile.accounts.isNotEmpty
          ? PrepSourceMarks(
              sources: profile.accounts.map((a) => a.source),
              size: 24.sp,
            )
          : null,
      title: view.title,
      detail: detail,
      action: view.action?.call(compact: false),
    );
  }
}

/// A source's own row on the About tab: its bare mark and name (the
/// account's handle, linking to it, for Lichess and Chess.com), and, while
/// its games are not on this device, the download's one action at the
/// row's end. Whatever the download has to say (progress with its bar, a
/// failure, no connection) sits on one line under the row, on the same
/// left edge. The words and actions are the Games tab placeholder's.
class PlayerPoolSourceRow extends ConsumerWidget {
  const PlayerPoolSourceRow({
    super.key,
    required this.pool,
    required this.playerName,
    this.fideId,
    this.knownGameCount,
    this.download = true,
    this.readingGames = false,
    this.readFailed = false,
    this.onRetryRead,
  });

  final PlayerPrepPool pool;
  final String playerName;
  final int? fideId;
  final int? knownGameCount;

  /// The source's games are not on this device: offer the download.
  final bool download;
  final bool readingGames;
  final bool readFailed;
  final VoidCallback? onRetryRead;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final account = pool.account!;
    final view = download
        ? _poolDownloadView(
            ref,
            pool: pool,
            playerName: playerName,
            fideId: fideId,
            knownGameCount: knownGameCount,
            readingGames: readingGames,
            readFailed: readFailed,
            onRetryRead: onRetryRead,
          )
        : null;
    final count = account.source == PrepSource.chessever
        ? knownGameCount
        : null;
    final Widget name = account.source.online
        ? Semantics(
            link: true,
            label: '${account.source.label} profile, @${account.username}',
            excludeSemantics: true,
            child: InkWell(
              key: const ValueKey('player_pool_source_link'),
              borderRadius: BorderRadius.circular(6.br),
              onTap: () => launchUrl(
                Uri.parse(account.profileUrl),
                mode: LaunchMode.externalApplication,
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 10.h),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PrepSourceMark(source: account.source, size: 16.sp),
                    SizedBox(width: 8.w),
                    Flexible(
                      child: Text(
                        '@${account.username}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.textSmMedium.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    SizedBox(width: 6.w),
                    Icon(
                      Icons.open_in_new_rounded,
                      size: 14.ic,
                      color: colors.textSecondary,
                    ),
                  ],
                ),
              ),
            ),
          )
        : Row(
            children: [
              PrepSourceMark(source: account.source, size: 16.sp),
              SizedBox(width: 8.w),
              Flexible(
                child: Text(
                  account.source == PrepSource.chessever
                      ? 'ChessEver database'
                      : prepAccountName(account),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.textSmMedium.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
              ),
              if (count != null && count > 0) ...[
                SizedBox(width: 8.w),
                // Name and count share a narrow row, each cut with an ellipsis.
                Flexible(
                  child: Text(
                    prepGamesLabel(count),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.textSmRegular.copyWith(
                      color: colors.textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ],
          );
    final action = view?.action?.call(compact: true);
    final running = view?.running;
    final line = view?.rowLine;
    final lineStyle = AppTypography.textXsRegular.copyWith(
      color: view?.danger == true ? colors.danger : colors.textSecondary,
    );
    return Column(
      key: ValueKey('player_pool_source_row_${account.key}'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: 44.h),
          child: Row(
            children: [
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: name,
                ),
              ),
              if (action != null) ...[SizedBox(width: 12.w), action],
            ],
          ),
        ),
        if (running != null)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: EdgeInsets.only(top: 4.h),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PrepShimmerText(
                    running.message,
                    key: const ValueKey('player_pool_row_progress'),
                    semanticsLabel: 'Download progress: ${running.message}',
                    maxLines: 2,
                    style: lineStyle,
                  ),
                  if (running.fraction case final fraction?) ...[
                    SizedBox(height: 8.h),
                    PrepDownloadBar(fraction: fraction),
                  ],
                ],
              ),
            ),
          )
        else if (line != null)
          Padding(
            padding: EdgeInsets.only(top: 4.h),
            child: Text(line, style: lineStyle),
          ),
      ],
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
    this.compact = false,
    this.icon = Icons.download_rounded,
  });
  final String label;
  final bool inline;

  /// The primary form sized to its label, for the end of a source row.
  final bool compact;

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
        compact: widget.compact,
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
