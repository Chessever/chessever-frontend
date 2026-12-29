import 'dart:math' as math;

import 'package:chessever2/repository/gamebase/memorial_player_about.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

// The parts of a player's About page, shared by Memorial and current players,
// in the order chessever.com shows them on a phone: dates, life story, sources.

class PlayerAboutCard extends StatelessWidget {
  const PlayerAboutCard({super.key, required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(18.sp),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(14.br),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Heading(title),
          SizedBox(height: 12.h),
          child,
        ],
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      style: AppTypography.textMdBold.copyWith(
        color: context.colors.textPrimary,
      ),
    ),
  );
}

typedef PlayerAboutFact = ({String label, String value, String? detail});

/// "At a glance": each fact's name on the left, its value on the right.
class PlayerAboutFacts extends StatelessWidget {
  const PlayerAboutFacts({super.key, required this.facts});

  final List<PlayerAboutFact> facts;

  @override
  Widget build(BuildContext context) {
    return PlayerAboutCard(
      title: 'At a glance',
      child: Column(
        children: [
          for (final (index, fact) in facts.indexed) ...[
            if (index > 0)
              Divider(
                height: 21.h,
                thickness: 1,
                color: context.colors.divider,
              ),
            MergeSemantics(child: _FactRow(fact)),
          ],
        ],
      ),
    );
  }
}

class _FactRow extends StatelessWidget {
  const _FactRow(this.fact);

  final PlayerAboutFact fact;

  @override
  Widget build(BuildContext context) {
    final detail = fact.detail?.trim() ?? '';
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Flexible(
          flex: 2,
          child: Text(
            fact.label,
            style: AppTypography.textSmMedium.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
        ),
        SizedBox(width: 12.w),
        Flexible(
          flex: 3,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                fact.value,
                textAlign: TextAlign.right,
                style: AppTypography.textSmBold.copyWith(
                  color: context.colors.textPrimary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (detail.isNotEmpty)
                Text(
                  detail,
                  textAlign: TextAlign.right,
                  style: AppTypography.textXsRegular.copyWith(
                    color: context.colors.textSecondary,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The life story, then the career as a timeline.
class PlayerAboutStory extends StatelessWidget {
  const PlayerAboutStory({
    super.key,
    required this.summary,
    required this.highlights,
  });

  final List<String> summary;
  final List<MemorialPlayerAchievement> highlights;

  @override
  Widget build(BuildContext context) {
    final longestYear = highlights.fold(
      0,
      (longest, item) => math.max(longest, item.year.length),
    );
    // Some entries span years ("1950s–1970s") or decades ("2010s").
    final yearWidth = longestYear > 6
        ? 88.w
        : longestYear > 4
        ? 52.w
        : longestYear > 0
        ? 42.w
        : 0.0;
    return PlayerAboutCard(
      title: 'Life & career',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (index, paragraph) in summary.indexed)
            Padding(
              padding: EdgeInsets.only(top: index == 0 ? 0 : 12.h),
              child: ConstrainedBox(
                // On a tablet, longer lines are hard to follow.
                constraints: const BoxConstraints(maxWidth: 760),
                child: Text(
                  paragraph,
                  style: AppTypography.textSmRegular.copyWith(
                    color: context.textInk(0.78),
                    fontSize: 15.f,
                    height: 1.6,
                  ),
                ),
              ),
            ),
          if (highlights.isNotEmpty) ...[
            SizedBox(height: 26.h),
            const _Heading('Career highlights'),
            SizedBox(height: 14.h),
            for (final (index, highlight) in highlights.indexed)
              _Highlight(
                highlight: highlight,
                yearWidth: yearWidth,
                last: index == highlights.length - 1,
              ),
          ],
        ],
      ),
    );
  }
}

/// One step on the career timeline. The line runs from dot to dot.
class _Highlight extends StatelessWidget {
  const _Highlight({
    required this.highlight,
    required this.yearWidth,
    required this.last,
  });

  final MemorialPlayerAchievement highlight;
  final double yearWidth;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final style = AppTypography.textSmRegular.copyWith(height: 1.45);
    final dot = 8.sp;
    // Centres the dot on the first line, whatever the reader's text size.
    final line =
        MediaQuery.textScalerOf(context).scale(style.fontSize ?? 14.0) * 1.45;
    final dotTop = (line - dot) / 2;
    return MergeSemantics(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (!last)
            Positioned(
              left: dot / 2 - 0.5,
              top: dotTop + dot + 3,
              bottom: 3 - dotTop,
              width: 1,
              child: ColoredBox(
                color: context.colors.textPrimary.withValues(alpha: 0.2),
              ),
            ),
          Padding(
            padding: EdgeInsets.only(bottom: last ? 0 : 14.h),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: dot,
                  height: dot,
                  margin: EdgeInsets.only(top: dotTop),
                  decoration: BoxDecoration(
                    color: context.colors.brand,
                    shape: BoxShape.circle,
                  ),
                ),
                SizedBox(width: 12.w),
                if (yearWidth > 0) ...[
                  SizedBox(
                    width:
                        yearWidth *
                        math.max(
                          1,
                          MediaQuery.textScalerOf(context).scale(14) / 14,
                        ),
                    child: Text(
                      highlight.year,
                      style: style.copyWith(
                        color: context.colors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  SizedBox(width: 8.w),
                ],
                Expanded(
                  child: Text(
                    highlight.label,
                    style: style.copyWith(color: context.textInk(0.78)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Where the facts come from; each source opens in the browser.
class PlayerAboutSources extends StatelessWidget {
  const PlayerAboutSources({super.key, required this.sources});

  final List<MemorialPlayerSource> sources;

  @override
  Widget build(BuildContext context) {
    return PlayerAboutCard(
      title: 'Sources',
      child: Column(
        children: [for (final source in sources) _SourceLink(source: source)],
      ),
    );
  }
}

class _SourceLink extends StatelessWidget {
  const _SourceLink({required this.source});

  final MemorialPlayerSource source;

  Future<void> _open(BuildContext context) async {
    final uri = Uri.tryParse(source.url);
    try {
      if (uri != null &&
          await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        return;
      }
    } catch (_) {
      // Fall through to the app's transient failure message.
    }
    if (!context.mounted) return;
    showAppSnack(
      context,
      'Could not open this source.',
      tone: AppSnackTone.danger,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      link: true,
      label: 'Open source: ${source.label}',
      excludeSemantics: true,
      onTap: () => _open(context),
      child: InkWell(
        onTap: () => _open(context),
        borderRadius: BorderRadius.circular(8.br),
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 13.h),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  source.label,
                  style: AppTypography.textSmMedium.copyWith(
                    color: context.colors.textPrimary,
                  ),
                ),
              ),
              SizedBox(width: 12.w),
              Icon(
                Icons.open_in_new_rounded,
                size: 18.ic,
                color: context.colors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
