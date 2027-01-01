import 'dart:collection';
import 'dart:io' show File;

import 'package:chessever2/screens/favorites/story/story_face.dart'
    show largePlayerPhotoUrl;
import 'package:chessever2/screens/favorites/story/story_text.dart'
    show SnugText, drawnTextStyle;
import 'package:chessever2/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever2/screens/my_prep/models/prep_models.dart'
    show PrepSource;
import 'package:chessever2/screens/my_prep/widgets/prep_common.dart'
    show PrepPhotoSourceMark;
import 'package:chessever2/screens/standings/performance/performance_event.dart'
    show performanceEventForms;
import 'package:chessever2/screens/standings/performance/performance_story.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/text_scale.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:chessever2/widgets/player_initials_avatar.dart';
import 'package:chessever2/widgets/retrying_network_image.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The small shared pieces of the performance card.

/// What the card does with one of its games or opponents.
class PerformanceActions {
  const PerformanceActions({
    required this.openGame,
    required this.openOpponent,
    required this.shareGame,
    this.profiles = const [],
    this.nextPlayer,
    this.nextPlayerName,
    this.nextPlayerFederation,
  });

  final void Function(PerformanceGame game) openGame;
  final void Function(PlayerCard opponent) openOpponent;
  final void Function(PerformanceGame game) shareGame;

  /// "Full profile", or one link for each member of a pair.
  final List<(String, VoidCallback)> profiles;

  /// The next player in the standings, when the card is swiped through them.
  final VoidCallback? nextPlayer;
  final String? nextPlayerName;
  final String? nextPlayerFederation;
}

/// Everything on the card stands in one column; a tablet leaves the rest of
/// its width empty.
const performanceColumn = 640.0;

const performanceGold = Color(0xFFF0C244);
const performanceSilver = Color(0xFFCDD6DE);
const performanceBronze = Color(0xFFE0A070);
const performanceGreen = Color(0xFF4FD07A);

extension PerformanceToneColors on PerformanceTone {
  /// The color of the result, as ink and as a fill.
  Color ink(BuildContext context) {
    final light = context.isLightTheme;
    return switch (this) {
      PerformanceTone.gold => light ? const Color(0xFF8A6400) : performanceGold,
      PerformanceTone.silver =>
        light ? const Color(0xFF4A5A68) : performanceSilver,
      PerformanceTone.bronze =>
        light ? const Color(0xFF8F4D17) : performanceBronze,
      PerformanceTone.win => light ? const Color(0xFF00702F) : performanceGreen,
      PerformanceTone.none => context.colors.textPrimary,
    };
  }

  /// Text on that fill.
  Color onInk(BuildContext context) {
    if (this == PerformanceTone.none) return context.colors.background;
    if (context.isLightTheme) return Colors.white;
    return switch (this) {
      PerformanceTone.gold => const Color(0xFF221A00),
      PerformanceTone.silver => const Color(0xFF12181D),
      PerformanceTone.bronze => const Color(0xFF231000),
      _ => const Color(0xFF04160A),
    };
  }

  /// [base] with a breath of the color, for the bar and the tabs.
  Color tint(BuildContext context, Color base, double amount) =>
      this == PerformanceTone.none
      ? base
      : Color.alphaBlend(ink(context).withValues(alpha: amount), base);
}

/// The one edge every tab of the card keeps.
double get performanceGutter => 20.sp;

/// The ring and the open tab: no color, and a clear step up from the tabs'
/// own ground, which already carries a breath of the result's.
Color performanceQuiet(BuildContext context) => context.isLightTheme
    ? context.colors.surfaceRecessed
    : Color.alphaBlend(
        context.colors.textPrimary.withValues(alpha: .17),
        context.colors.surface,
      );

/// The chip of a place on the path: 1st, 2nd and 3rd have their own colors.
(Color, Color)? performancePlaceColors(BuildContext context, int place) =>
    switch (place) {
      1 => (performanceGold, const Color(0xFF221A00)),
      2 => (
        context.isLightTheme ? const Color(0xFFB4C1CC) : performanceSilver,
        const Color(0xFF12181D),
      ),
      3 => (performanceBronze, const Color(0xFF231000)),
      _ => null,
    };

/// White or black for the pieces, the score inside: the same circle in every
/// tab.
class PerformanceDisc extends StatelessWidget {
  const PerformanceDisc(this.game, {super.key, required this.size});

  final PerformanceGame game;
  final double size;

  @override
  Widget build(BuildContext context) {
    final white = game.isWhite;
    final light = context.isLightTheme;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: white ? Colors.white : Colors.black,
        border: white
            ? (light
                  ? Border.all(color: context.colors.textTertiary, width: 1.1)
                  : null)
            : light
            ? null
            : Border.all(
                color: Colors.white.withValues(alpha: .32),
                width: 1.1,
              ),
      ),
      child: game.isPlaying
          ? Container(
              width: size * .32,
              height: size * .32,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: context.colors.brand,
              ),
            )
          : Padding(
              padding: EdgeInsets.all(size * .1),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  game.label == '-' ? '–' : game.label,
                  textScaler: TextScaler.noScaling,
                  style: AppTypography.textXsBold.copyWith(
                    fontSize: size * .54,
                    height: 1.1,
                    color: white ? Colors.black : Colors.white,
                  ),
                ),
              ),
            ),
    );
  }
}

class PerformanceFlag extends StatelessWidget {
  const PerformanceFlag(this.federation, {super.key, required this.height});

  final String federation;
  final double height;

  @override
  Widget build(BuildContext context) => FederationFlag(
    federation: federation,
    height: height,
    width: height * 1.4,
    borderRadius: BorderRadius.circular(2),
  );
}

/// "GM Praggnanandhaa 2728" on one line: the type gets a little smaller
/// before anything is cut.
class PerformanceName extends StatelessWidget {
  const PerformanceName({
    super.key,
    required this.title,
    required this.name,
    this.candidates,
    this.rating,
    required this.style,
    this.minScale = .8,
    this.alignEnd = false,
    this.ratingGivesWay = false,
    this.ratingChange,
  });

  final String? title;
  final String name;

  /// Optional shorter fallback forms (longest first). When provided, the first
  /// candidate that fits at full scale is picked in the same single layout
  /// pass before scaling down.
  final List<String>? candidates;
  final int? rating;
  final TextStyle style;
  final double minScale;
  final bool alignEnd;

  /// Leaves the rating out before the name gets smaller for it.
  final bool ratingGivesWay;

  /// Said after the rating, as quietly. The first to go where there is no
  /// room.
  final int? ratingChange;

  @override
  Widget build(BuildContext context) {
    final drawn = drawnTextStyle(context, style);
    final colors = context.colors;
    final scaler = MediaQuery.textScalerOf(context);
    final hasTitle = (title ?? '').isNotEmpty;
    var hasRating = (rating ?? 0) > 0;
    final titleText = hasTitle ? '$title ' : '';
    final change = ratingChange ?? 0;
    final plainRating = hasRating ? '\u2002$rating' : '';
    final changedRating = !hasRating || change == 0
        ? plainRating
        : '$plainRating\u2009${change > 0 ? '+' : '\u2212'}${change.abs()}';
    var ratingText = changedRating;
    final baseFontSize = drawn.fontSize!;

    TextSpan span(String displayName, double scale) {
      final size = baseFontSize * scale;
      return TextSpan(
        style: drawn.copyWith(fontSize: size),
        children: [
          if (hasTitle)
            TextSpan(
              text: titleText,
              style: TextStyle(color: colors.titleAccent),
            ),
          TextSpan(text: displayName),
          if (hasRating)
            TextSpan(
              text: ratingText,
              style: TextStyle(
                fontSize: size * .87,
                fontWeight: FontWeight.w500,
                color: colors.textSecondary,
              ),
            ),
        ],
      );
    }

    double measure(String displayName, double scale) {
      final scaledSize = baseFontSize * scale;
      final scaledStyle = drawn.copyWith(fontSize: scaledSize);
      final base = _cachedTextWidth(
        hasTitle ? '$titleText$displayName' : displayName,
        scaledStyle,
        scaler,
      );
      if (!hasRating) return base;
      final ratingStyle = scaledStyle.copyWith(
        fontSize: scaledSize * .87,
        fontWeight: FontWeight.w500,
      );
      return base + _cachedTextWidth(ratingText, ratingStyle, scaler);
    }

    return LayoutBuilder(
      builder: (context, box) {
        var displayName = name;
        var scale = 1.0;
        hasRating = (rating ?? 0) > 0;
        ratingText = changedRating;
        if (box.hasBoundedWidth) {
          final maxWidth = box.maxWidth;
          if (measure(name, 1) > maxWidth) ratingText = plainRating;
          if (ratingGivesWay && hasRating && measure(name, 1) > maxWidth) {
            hasRating = false;
          }
          final forms = candidates;
          if (forms != null && forms.isNotEmpty) {
            displayName = forms.last;
            for (final form in forms) {
              if (measure(form, 1.0) <= maxWidth) {
                displayName = form;
                break;
              }
            }
          }
          if (measure(displayName, 1.0) > maxWidth) {
            if (measure(displayName, minScale) > maxWidth) {
              scale = minScale;
            } else {
              // Binary search over discrete 0.04 scale steps matching the
              // original step granularity in at most 3-4 measurements.
              // Index k = 0 maps to minScale; k = steps maps to 1.0.
              final steps = ((1.0 - minScale) / .04).ceil();
              var low = 0;
              var high = steps;
              while (low < high) {
                final mid = (low + high + 1) >> 1;
                final candidateScale =
                    (minScale + (1.0 - minScale) * (mid / steps)).clamp(
                      minScale,
                      1.0,
                    );
                if (measure(displayName, candidateScale) <= maxWidth) {
                  low = mid;
                } else {
                  high = mid - 1;
                }
              }
              scale = (minScale + (1.0 - minScale) * (low / steps)).clamp(
                minScale,
                1.0,
              );
            }
          }
        }
        return Text.rich(
          span(displayName, scale),
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          textAlign: alignEnd ? TextAlign.end : TextAlign.start,
        );
      },
    );
  }
}

/// The event's name on one line: a long one is said shorter, not cut. A hair
/// too long is only drawn a little smaller.
class PerformanceEventLine extends StatelessWidget {
  const PerformanceEventLine(this.name, {super.key, required this.style});

  final String name;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final forms = performanceEventForms(name);
      if (forms.isEmpty) return const SizedBox.shrink();
      return Semantics(
        label: forms.first,
        excludeSemantics: true,
        child: SnugText(
          forms.firstWhere(
            (form) =>
                performanceTextWidth(context, form, style) * .92 <=
                box.maxWidth,
            orElse: () => forms.last,
          ),
          minScale: .8,
          style: style,
        ),
      );
    },
  );
}

/// A round photo, whole from the top of the head, or the initials.
class PerformanceFace extends ConsumerWidget {
  const PerformanceFace({
    super.key,
    required this.fideId,
    required this.initials,
    required this.size,
    this.photoFile,
  });

  final int? fideId;

  /// The Chess.com photo of a downloaded player, on screen only and marked
  /// as theirs. Used when there is no FIDE photo.
  final File? photoFile;
  final String initials;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plain = PrepPhotoSourceMark(
      source: photoFile == null ? null : PrepSource.chesscom,
      child: PlayerInitialsAvatar(
        photoFile: photoFile,
        initials: initials,
        size: size,
        borderRadius: size / 2,
      ),
    );
    final url = ref.watch(playerPhotoProvider(fideId)).valueOrNull;
    if (url == null || url.isEmpty) return plain;
    final cachePx = (size * MediaQuery.devicePixelRatioOf(context))
        .round()
        .clamp(64, 512);
    return SizedBox.square(
      dimension: size,
      child: ClipOval(
        child: RetryingNetworkImage(
          imageUrl: cachePx > 150 ? largePlayerPhotoUrl(url) : url,
          memCacheWidth: cachePx,
          imageBuilder: (context, image) => Image(
            image: image,
            fit: BoxFit.cover,
            alignment: const Alignment(0, -.76),
            width: size,
            height: size,
            excludeFromSemantics: true,
          ),
          placeholder: (_) => ColoredBox(color: context.colors.skeleton),
          errorWidget: (_) => plain,
        ),
      ),
    );
  }
}

final _initialsWhitespaceRegex = RegExp(r'\s+');

/// "Durarbayli, Vasif" and "Vasif Durarbayli" → "DV".
String performanceInitials(String name) {
  final parts = name.contains(',')
      ? name.split(',')
      : name.trim().split(_initialsWhitespaceRegex).reversed.toList();
  return [
    for (final part in parts.take(2))
      if (part.trim().isNotEmpty) part.trim()[0].toUpperCase(),
  ].join();
}

/// The two lines at the top: the answer in the color of the result, then what
/// it is measured against. Both lines share one size, and the wording gives
/// way before the type gets small.
class PerformanceHeadlineText extends StatelessWidget {
  const PerformanceHeadlineText({
    super.key,
    required this.headline,
    required this.tone,
    this.size = 24,
    this.smallest = 17,
    this.quiet,
  });

  final PerformanceHeadline headline;
  final Color tone;
  final double size;
  final double smallest;
  final Color? quiet;

  @override
  Widget build(BuildContext context) {
    final style = drawnTextStyle(
      context,
      AppTypography.textXlBold.copyWith(height: 1.17, letterSpacing: -.3),
    );
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        double width(String text, double fontSize) =>
            _cachedTextWidth(text, style.copyWith(fontSize: fontSize), scaler);

        // As small as it is ever drawn: the reader's larger text comes on top
        // of a size, so a line that fits at [smallest] no longer did.
        final least = smallest / context.textGrowth;

        // The full wording at a size that still reads as a headline, else the
        // shorter one.
        String choose(List<String> lines) => lines.firstWhere(
          (line) => width(line, size * .81) <= box.maxWidth,
          orElse: () => lines.last,
        );
        final first = choose(headline.first);
        final second = choose(headline.second);
        bool fits(double candidate) =>
            width(first, candidate) <= box.maxWidth &&
            width(second, candidate) <= box.maxWidth;

        double fit;
        if (fits(size)) {
          fit = size;
        } else if (!fits(least)) {
          fit = least;
        } else {
          // Binary search over 0.5pt steps between least and size.
          final steps = ((size - least) * 2).floor();
          var low = 0;
          var high = steps;
          while (low < high) {
            final mid = (low + high + 1) >> 1;
            final candidate = least + mid * .5;
            if (fits(candidate)) {
              low = mid;
            } else {
              high = mid - 1;
            }
          }
          fit = least + low * .5;
        }
        return Semantics(
          header: true,
          label: '$first $second',
          excludeSemantics: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (text, color) in [
                (first, tone),
                (second, quiet ?? context.colors.textSecondary),
              ])
                Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.copyWith(fontSize: fit, color: color),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// A quiet link at the end of a tab.
class PerformanceLink extends StatelessWidget {
  const PerformanceLink({
    super.key,
    required this.text,
    required this.onTap,
    this.leading,
  });

  final String text;
  final VoidCallback onTap;
  final Widget? leading;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: onTap,
      child: Container(
        constraints: BoxConstraints(minHeight: 52.sp),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: context.colors.divider, width: .7),
          ),
        ),
        child: Row(
          children: [
            if (leading != null) ...[leading!, SizedBox(width: 9.sp)],
            Expanded(
              child: SnugText(
                text,
                style: AppTypography.textSmMedium.copyWith(
                  fontSize: 15.f,
                  color: context.colors.textPrimary,
                ),
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              size: 20.ic,
              color: context.colors.textTertiary,
            ),
          ],
        ),
      ),
    ),
  );
}

/// Full profile, and the next player in the standings.
class PerformanceLinks extends StatelessWidget {
  const PerformanceLinks({super.key, required this.actions});

  final PerformanceActions actions;

  @override
  Widget build(BuildContext context) {
    final next = actions.nextPlayer;
    final name = actions.nextPlayerName;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: performanceColumn),
        child: Padding(
          padding: EdgeInsets.fromLTRB(20.sp, 14.sp, 20.sp, 0),
          child: Column(
            children: [
              for (final (text, open) in actions.profiles)
                PerformanceLink(text: text, onTap: open),
              if (next != null && name != null)
                PerformanceLink(
                  text: name,
                  onTap: next,
                  leading: PerformanceFlag(
                    actions.nextPlayerFederation ?? '',
                    height: 14.sp,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

const int _maxTextWidthCacheEntries = 512;

typedef _TextWidthKey = (
  String text,
  int fontSizeTenths,
  FontWeight? fontWeight,
  String? fontFamily,
  double? letterSpacing,
  FontStyle? fontStyle,
  TextScaler textScaler,
);

final LinkedHashMap<_TextWidthKey, double> _textWidthLruCache =
    LinkedHashMap<_TextWidthKey, double>();

double _cachedTextWidth(String text, TextStyle drawn, TextScaler scaler) {
  final key = (
    text,
    ((drawn.fontSize ?? 14.0) * 10).round(),
    drawn.fontWeight,
    drawn.fontFamily,
    drawn.letterSpacing,
    drawn.fontStyle,
    scaler,
  );
  final hit = _textWidthLruCache.remove(key);
  if (hit != null) {
    _textWidthLruCache[key] = hit;
    return hit;
  }
  final painter = TextPainter(
    text: TextSpan(text: text, style: drawn),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  _textWidthLruCache[key] = width;
  if (_textWidthLruCache.length > _maxTextWidthCacheEntries) {
    _textWidthLruCache.remove(_textWidthLruCache.keys.first);
  }
  return width;
}

/// How wide [text] will be drawn here.
double performanceTextWidth(
  BuildContext context,
  String text,
  TextStyle style,
) => _cachedTextWidth(
  text,
  drawnTextStyle(context, style),
  MediaQuery.textScalerOf(context),
);
