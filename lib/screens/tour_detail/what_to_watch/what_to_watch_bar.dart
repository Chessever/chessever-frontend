import 'package:chessever2/providers/country_dropdown_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/round_expansion_provider.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/player_form_marks.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/what_to_watch.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/what_to_watch_provider.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:chessever2/widgets/press_spring.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// One line of filters above a big round, each with how many of its boards it
/// leaves. A filter that matches nothing is not there, and a round without
/// any takes no room.
class WhatToWatchBar extends ConsumerWidget {
  const WhatToWatchBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final round = ref.watch(
      whatToWatchRoundProvider.select(
        (round) => round == null
            ? null
            : (tourId: round.tourId, roundId: round.roundId),
      ),
    );
    final chips = ref.watch(whatToWatchChipsProvider);
    if (round == null || chips.isEmpty) return const SizedBox.shrink();
    final watch = whatToWatchProvider(round.tourId);
    final pool = ref.watch(watch.select((state) => state.pool));
    final selected = ref.watch(
      whatToWatchFilterProvider.select((watched) => watched?.filter),
    );
    // The list's own gutter, so the first chip starts where the boards do.
    final gutter = ResponsiveHelper.adaptive(phone: 16.sp, tablet: 24.sp);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      primary: false,
      padding: EdgeInsets.symmetric(horizontal: gutter),
      child: Row(
        children: [
          for (final (index, chip) in chips.indexed) ...[
            if (index > 0) SizedBox(width: 6.w),
            _WatchChip(
              key: ValueKey('what_to_watch_${chip.filter.name}'),
              filter: chip.filter,
              count: chip.count,
              meaning: watchFilterMeaning(chip.filter, pool: pool),
              selected: chip.filter == selected,
              onTap: () {
                HapticFeedbackService.selection();
                // Boards asked for are shown, also in a folded round.
                ref
                    .read(roundExpansionProvider.notifier)
                    .expandRound(round.roundId);
                ref.read(watch.notifier).toggle(chip.filter);
                // Told now, the list goes to its top in the very frame that
                // brings the filter's boards.
                ref.read(whatToWatchFilterProvider);
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _WatchChip extends StatelessWidget {
  const _WatchChip({
    super.key,
    required this.filter,
    required this.count,
    required this.meaning,
    required this.selected,
    required this.onTap,
  });

  final WatchFilter filter;
  final int count;
  final String meaning;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final name = watchFilterName(filter);
    // "Unbeaten in 10+ blitz games" names itself.
    final words = meaning.startsWith(name) ? meaning : '$name: $meaning';
    return Tooltip(
      message: words,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        selected: selected,
        label: '$words. $count ${count == 1 ? 'game' : 'games'}',
        onTap: onTap,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          // A finger's height around a chip that reads small.
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: EdgeInsets.symmetric(vertical: 6.sp),
            child: Center(
              widthFactor: 1,
              child: PressSpring(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  constraints: BoxConstraints(minHeight: 32.sp),
                  padding: EdgeInsets.symmetric(
                    horizontal: 10.w,
                    vertical: 6.sp,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? kPrimaryColor
                        : context.isLightTheme
                        ? context.colors.surface
                        : context.colors.surfaceRecessed,
                    borderRadius: BorderRadius.circular(8.br),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _WatchGlyph(filter: filter, selected: selected),
                      SizedBox(width: 6.w),
                      Text(
                        '$count',
                        maxLines: 1,
                        softWrap: false,
                        style: AppTypography.textXsMedium.copyWith(
                          color: selected
                              ? kBlackColor
                              : context.colors.textPrimary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WatchGlyph extends ConsumerWidget {
  const _WatchGlyph({required this.filter, required this.selected});

  final WatchFilter filter;

  /// On the accent fill every glyph is ink; only a flag keeps its colours.
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final light = context.isLightTheme;
    // Beside a number that grows with the reader's text size.
    final grown = MediaQuery.textScalerOf(context).scale(12) / 12;
    final size = 16.ic * grown;
    Widget icon(IconData data, Color color, [double scale = 1]) =>
        SizedBox.square(
          dimension: size,
          child: Center(
            child: Icon(
              data,
              size: size * scale,
              color: selected ? kBlackColor : color,
            ),
          ),
        );
    return switch (filter) {
      WatchFilter.favorites => icon(
        Icons.favorite_rounded,
        context.colors.danger,
      ),
      WatchFilter.countrymen => FederationFlag(
        federation:
            ref.watch(countryDropdownProvider).valueOrNull?.countryCode ?? '',
        width: 18.ic * grown,
        height: 12.ic * grown,
        borderRadius: BorderRadius.circular(2.br),
      ),
      WatchFilter.onFire => icon(
        Icons.local_fire_department_rounded,
        WatchMarkColors.fire(onLight: light),
        1.08,
      ),
      WatchFilter.unbeaten => icon(
        Icons.shield_rounded,
        WatchMarkColors.shield(onLight: light),
      ),
      WatchFilter.upsets => CustomPaint(
        size: Size.square(size),
        painter: BrokenCrownPainter(
          color: selected ? kBlackColor : WatchMarkColors.crown(onLight: light),
        ),
      ),
    };
  }
}

/// A crown with a crack through it: the favorite fell. Drawn as on
/// chessever.com.
class BrokenCrownPainter extends CustomPainter {
  const BrokenCrownPainter({required this.color});

  final Color color;

  /// The crown on a 24 by 24 square. The crack is cut out of the shape, so it
  /// shows whatever the chip's fill is, without a layer of its own.
  static final Path _shape = () {
    const crown = [
      Offset(2.2, 6.5),
      Offset(7.5, 10.8),
      Offset(12, 3.5),
      Offset(16.5, 10.8),
      Offset(21.8, 6.5),
      Offset(19.5, 20.5),
      Offset(4.5, 20.5),
    ];
    const crack = [
      Offset(12.6, 2),
      Offset(10.3, 9),
      Offset(13.7, 12.3),
      Offset(10.4, 16),
      Offset(12.2, 22.5),
    ];
    return Path.combine(
      PathOperation.difference,
      _penned(
        [...crown, crown.first],
        width: 1.6,
        onto: Path()..addPolygon(crown, true),
      ),
      _penned(crack, width: 2.2, onto: Path()),
    );
  }();

  /// [onto] with the line through [points] added, as a pen of [width] with
  /// round joins draws it.
  static Path _penned(
    List<Offset> points, {
    required double width,
    required Path onto,
  }) {
    var shape = onto;
    void add(Path part) =>
        shape = Path.combine(PathOperation.union, shape, part);
    for (var i = 1; i < points.length; i++) {
      final from = points[i - 1];
      final along = points[i] - from;
      final side = Offset(-along.dy, along.dx) / along.distance * (width / 2);
      add(
        Path()..addPolygon([
          from + side,
          points[i] + side,
          points[i] - side,
          from - side,
        ], true),
      );
      if (i < points.length - 1 || points.first == points.last) {
        add(
          Path()
            ..addOval(Rect.fromCircle(center: points[i], radius: width / 2)),
        );
      }
    }
    return shape;
  }

  @override
  void paint(Canvas canvas, Size size) => canvas
    ..save()
    ..scale(size.width / 24)
    ..drawPath(_shape, Paint()..color = color)
    ..restore();

  @override
  bool shouldRepaint(BrokenCrownPainter oldDelegate) =>
      oldDelegate.color != color;
}
