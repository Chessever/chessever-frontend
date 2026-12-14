import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/services/prep_analysis.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:chessever2/screens/my_prep/providers/prep_photo_provider.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/png_asset.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:chessever2/widgets/player_initials_avatar.dart';
import 'package:chessever2/widgets/time_control_glyph.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:motor/motor.dart';

/// Chess.com's green, used only on its own mark and source chips.
const Color kChessComGreen = Color(0xFF81B64C);

/// The spring My Prep's small toggles move on: a chevron turning, a list of
/// sources unfolding, the source switch's thumb sliding. It never overshoots,
/// so nothing it moves passes the edge it stops at.
const Motion kPrepToggleMotion = CupertinoMotion.smooth(
  duration: Duration(milliseconds: 280),
  snapToEnd: true,
);

double prepSegmentHeight(BuildContext context, {bool wrapLabels = false}) {
  final scaler = MediaQuery.textScalerOf(context);
  final lines = wrapLabels && scaler.scale(12) > 15 ? 2 : 1;
  return (scaler.scale(AppTypography.textSmMedium.fontSize ?? 14) *
              (AppTypography.textSmMedium.height ?? 1.4) *
              lines +
          16.h)
      .clamp(44.0, double.infinity);
}

/// The app's own time-control mark for a clock category, as desktop draws
/// them. Correspondence has no art, so it falls back to a plain glyph.
class PrepClockGlyph extends StatelessWidget {
  const PrepClockGlyph(this.clock, {super.key, required this.size});
  final PrepTimeControl clock;
  final double size;

  static String? assetFor(PrepTimeControl clock) => switch (clock) {
    PrepTimeControl.ultrabullet => PngAsset.ultraBulletIcon,
    PrepTimeControl.bullet => PngAsset.bulletIcon,
    PrepTimeControl.blitz => PngAsset.blitzIcon,
    PrepTimeControl.rapid => PngAsset.rapidIcon,
    PrepTimeControl.classical => PngAsset.classicalIcon,
    PrepTimeControl.correspondence => null,
  };

  @override
  Widget build(BuildContext context) {
    final asset = assetFor(clock);
    return asset == null
        ? Icon(
            Icons.mail_outline_rounded,
            size: size,
            color: context.colors.iconSecondary,
          )
        : TimeControlGlyph(asset, size: size);
  }
}

/// Real provider marks, directly on the app surface.
class PrepSourceMark extends StatelessWidget {
  const PrepSourceMark({super.key, required this.source, this.size = 20});

  final PrepSource source;
  final double size;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        width: size,
        height: size,
        child: switch (source) {
          PrepSource.lichess => SvgPicture.asset(
            'assets/svgs/lichess_logo.svg',
            width: size,
            height: size,
            colorFilter: ColorFilter.mode(
              context.colors.textPrimary,
              BlendMode.srcIn,
            ),
          ),
          PrepSource.chesscom => Image.asset(
            'assets/pngs/chesscom_pawn.png',
            width: size,
            height: size,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
          ),
          // Isolate the mark from the existing transparent logo lockup.
          // Its 504 x 480 bounds sit centered in a 528 x 528 source viewport;
          // the wordmark below it stays outside that viewport.
          PrepSource.chessever => ClipRect(
            child: Stack(
              children: [
                Positioned(
                  left: -size * 326 / 528,
                  top: size * 24 / 528,
                  width: size * 1180 / 528,
                  height: size * 624 / 528,
                  child: Image.asset(
                    'assets/pngs/chessever.png',
                    fit: BoxFit.contain,
                    filterQuality: FilterQuality.medium,
                  ),
                ),
              ],
            ),
          ),
          PrepSource.manual => Icon(
            Icons.description_outlined,
            size: size,
            color: context.colors.textPrimary,
          ),
        },
      ),
    );
  }
}

/// Says where a player's photo came from: the site's own mark, bare, in the
/// photo's top right corner, read aloud as "Photo via Chess.com". Without
/// [source] it is just [child]. The mark sits clear of the title band at
/// the bottom and never moves the avatar.
class PrepPhotoSourceMark extends StatelessWidget {
  const PrepPhotoSourceMark({
    super.key,
    required this.source,
    required this.child,
  });

  final PrepSource? source;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final source = this.source;
    if (source == null) return child;
    final inset = 6.w;
    return Semantics(
      label: 'Photo via ${source.label}',
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          child,
          Positioned(
            top: inset,
            right: inset,
            child: PrepSourceMark(source: source, size: 15.w),
          ),
        ],
      ),
    );
  }
}

/// Text for work in progress. A band of the primary ink travels across the
/// label, so "Downloading games…" reads as running rather than as a caption.
/// With animations disabled it is plain text.
class PrepShimmerText extends StatefulWidget {
  const PrepShimmerText(
    this.text, {
    super.key,
    required this.style,
    this.semanticsLabel,
    this.maxLines = 1,
    this.textAlign = TextAlign.start,
  });

  final String text;
  final TextStyle style;
  final String? semanticsLabel;

  /// Lines the label may take before it ellipsises. A centred placeholder
  /// lets its progress line wrap instead of losing the count and ETA.
  final int maxLines;
  final TextAlign textAlign;

  @override
  State<PrepShimmerText> createState() => _PrepShimmerTextState();
}

class _PrepShimmerTextState extends State<PrepShimmerText>
    with SingleTickerProviderStateMixin {
  // Constant motion, so the sweep is linear and never eases.
  late final _sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _sweep.stop();
    } else if (!_sweep.isAnimating) {
      _sweep.repeat();
    }
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Text(
      widget.text,
      maxLines: widget.maxLines,
      overflow: TextOverflow.ellipsis,
      textAlign: widget.textAlign,
      semanticsLabel: widget.semanticsLabel,
      style: widget.style,
    );
    if (MediaQuery.disableAnimationsOf(context)) return text;
    final base = widget.style.color ?? context.colors.textSecondary;
    final highlight = context.colors.textPrimary;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _sweep,
        child: text,
        builder: (context, child) {
          // The band starts fully off the left edge and leaves off the right.
          final center = -2 + 4 * _sweep.value;
          return ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (bounds) => LinearGradient(
              begin: Alignment(center - 1, 0),
              end: Alignment(center + 1, 0),
              colors: [base, highlight, base],
            ).createShader(bounds),
            child: child,
          );
        },
      ),
    );
  }
}

/// How far preparation has come, shown only when the server reported both
/// counts. A plain ink fill on a faint track: no glow, no cap at 99%, and
/// absent until the fraction is honestly known. The one download bar, shared
/// by the source popup and the profile's not-downloaded placeholder.
class PrepDownloadBar extends StatelessWidget {
  const PrepDownloadBar({super.key, required this.fraction});

  final double fraction;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final still = MediaQuery.disableAnimationsOf(context);
    return ExcludeSemantics(
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: fraction.clamp(0.0, 1.0)),
        duration: still ? Duration.zero : const Duration(milliseconds: 300),
        curve: Curves.linear,
        builder: (context, value, _) => ClipRRect(
          borderRadius: BorderRadius.circular(1.5.br),
          child: SizedBox(
            height: 3.h,
            child: Stack(
              children: [
                Positioned.fill(
                  child: ColoredBox(
                    color: colors.textPrimary.withValues(alpha: 0.12),
                  ),
                ),
                FractionallySizedBox(
                  widthFactor: value.clamp(0.0, 1.0),
                  alignment: Alignment.centerLeft,
                  child: ColoredBox(color: colors.textPrimary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A stacked full-width action in Prep's voice: the filled one, or the
/// quieter one under it. The source popup and the player profile's
/// not-downloaded placeholder ask for a download with this one button;
/// [compact] is the same button sized to its label, for the end of a row.
class PrepActionButton extends StatelessWidget {
  const PrepActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.primary = true,
    this.leading,
    this.trailing,
    this.compact = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final bool compact;
  final Widget? leading;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final glyph = compact ? 16.ic : 18.ic;
    // An icon and the spinner that replaces it fill the same square, so the
    // label holds still when one becomes the other.
    Widget slot(Widget child) => SizedBox.square(
      dimension: glyph,
      child: Center(
        child: child is Icon
            ? child
            : SizedBox.square(dimension: glyph - 3, child: child),
      ),
    );
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        minimumSize: compact ? const Size(64, 36) : const Size.fromHeight(48),
        // A row's button keeps a 44pt target around its 36pt shape.
        tapTargetSize: MaterialTapTargetSize.padded,
        padding: compact
            ? EdgeInsets.symmetric(horizontal: 12.w, vertical: 8.h)
            : EdgeInsets.symmetric(horizontal: 16.w, vertical: 12.h),
        backgroundColor: primary
            ? colors.textPrimary
            : colors.textPrimary.withValues(alpha: 0.06),
        foregroundColor: primary ? colors.textInverse : colors.textPrimary,
        iconSize: glyph,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(compact ? 10.br : 12.br),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leading != null) ...[
            slot(leading!),
            SizedBox(width: compact ? 6.w : 8.w),
          ],
          Flexible(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: AppTypography.textSmBold,
            ),
          ),
          if (trailing != null) ...[SizedBox(width: 8.w), slot(trailing!)],
        ],
      ),
    );
  }
}

/// Evenly spaced source marks. No brand is covered by its neighbour.
class PrepSourceMarks extends StatelessWidget {
  const PrepSourceMarks({super.key, required this.sources, this.size = 18});

  final Iterable<PrepSource> sources;
  final double size;

  @override
  Widget build(BuildContext context) {
    final list = sources.toSet().toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    if (list.isEmpty) return const SizedBox.shrink();
    final step = size + 6;
    return SizedBox(
      width: size + step * (list.length - 1),
      height: size,
      child: Stack(
        children: [
          for (var i = 0; i < list.length; i++)
            Positioned(
              left: step * i,
              child: PrepSourceMark(source: list[i], size: size),
            ),
        ],
      ),
    );
  }
}

/// The player's photo, with quiet initials while loading or unavailable.
/// A rectangular My Space thumbnail uses the whole plate, without a second
/// square tile inside it. Failed photos try the next known account photo.
class PrepAvatar extends ConsumerWidget {
  const PrepAvatar({
    super.key,
    required this.name,
    required this.size,
    this.width,
    this.profileId,
    this.photoUrl,
    this.fideId,
    this.title,
    this.borderRadius,
  });

  final String name;
  final double size;
  final double? width;
  final String? profileId;
  final String? photoUrl;
  final String? fideId;
  final String? title;
  final double? borderRadius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fidePhoto = fideId == null || fideId!.isEmpty
        ? null
        : ref.watch(prepFidePhotoProvider(fideId!)).valueOrNull;
    final resolved = profileId == null
        ? null
        : ref.watch(prepProfilePhotoProvider(profileId!)).valueOrNull;
    final savedProfile = profileId == null
        ? null
        : ref.watch(prepProfileProvider(profileId!));
    final urls = {
      for (final url in [
        fidePhoto,
        resolved,
        photoUrl,
        ...?savedProfile?.accounts.map((a) => a.avatarUrl),
      ])
        if (url != null && url.trim().isNotEmpty) url.trim(),
    }.toList();
    final colors = context.colors;
    final label = title?.trim();
    final hasTitle = label != null && label.isNotEmpty;
    final band = hasTitle ? (size * 0.23).clamp(16.0, size).toDouble() : 0.0;
    final placeholder = ColoredBox(
      color: colors.surfaceRecessed,
      child: Padding(
        padding: EdgeInsets.only(bottom: band),
        child: Center(
          child: Text(
            prepInitials(name),
            maxLines: 1,
            softWrap: false,
            textScaler: TextScaler.noScaling,
            style: AppTypography.textSmMedium.copyWith(
              fontSize: size * 0.32,
              height: 1,
              leadingDistribution: TextLeadingDistribution.even,
              color: colors.textPrimaryMuted,
            ),
          ),
        ),
      ),
    );

    Widget photo(int index) {
      if (index >= urls.length) return placeholder;
      return CachedNetworkImage(
        key: ValueKey(urls[index]),
        imageUrl: urls[index],
        width: width ?? size,
        height: size,
        fit: BoxFit.cover,
        memCacheWidth:
            ((width ?? size) * MediaQuery.devicePixelRatioOf(context)).round(),
        fadeInDuration: const Duration(milliseconds: 120),
        fadeOutDuration: Duration.zero,
        placeholder: (_, _) => placeholder,
        errorWidget: (_, _, _) => photo(index + 1),
      );
    }

    return Material(
      type: MaterialType.transparency,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius ?? 8.br),
        child: SizedBox(
          width: width ?? size,
          height: size,
          child: Stack(
            fit: StackFit.expand,
            children: [
              photo(0),
              if (hasTitle)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: band,
                  child: ColoredBox(
                    color: colors.background.withValues(alpha: 0.85),
                    child: Center(
                      child: Text(
                        label,
                        maxLines: 1,
                        softWrap: false,
                        textScaler: TextScaler.noScaling,
                        style: AppTypography.textXsMedium.copyWith(
                          fontSize: band * 0.58,
                          height: 1,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

String prepInitials(String name) {
  return getPlayerInitials(name.replaceAll(RegExp(r'[_\-]+'), ' '));
}

/// A small flag, or nothing when the country is unknown.
class PrepFlag extends StatelessWidget {
  const PrepFlag({super.key, required this.country});
  final String? country;

  @override
  Widget build(BuildContext context) {
    if (!FederationFlag.hasVisibleFlag(country)) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(right: 6.w),
      child: FederationFlag(
        federation: country,
        width: 16.w,
        height: 11.h,
        borderRadius: BorderRadius.circular(2.br),
      ),
    );
  }
}

/// Wins, draws and losses as one proportional bar.
class PrepResultBar extends StatelessWidget {
  const PrepResultBar({super.key, required this.tally, this.height = 6});

  final PrepTally tally;
  final double height;

  @override
  Widget build(BuildContext context) {
    final total = tally.total;
    final colors = context.colors;
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        child: total == 0
            ? ColoredBox(color: colors.surfaceRecessed)
            : Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (tally.wins > 0)
                    Expanded(
                      flex: tally.wins,
                      child: ColoredBox(color: colors.brand),
                    ),
                  if (tally.draws > 0)
                    Expanded(
                      flex: tally.draws,
                      child: ColoredBox(color: colors.textTertiary),
                    ),
                  if (tally.losses > 0)
                    Expanded(
                      flex: tally.losses,
                      child: ColoredBox(color: colors.danger),
                    ),
                ],
              ),
      ),
    );
  }
}

/// `+12 =4 −3`, coloured like the bar.
class PrepTallyText extends StatelessWidget {
  const PrepTallyText({super.key, required this.tally, this.style});

  final PrepTally tally;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final base = (style ?? AppTypography.textXsMedium).copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final colors = context.colors;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '+${tally.wins}',
            style: base.copyWith(color: colors.accentText),
          ),
          TextSpan(
            text: '  =${tally.draws}',
            style: base.copyWith(color: colors.textSecondary),
          ),
          TextSpan(
            text: '  −${tally.losses}',
            style: base.copyWith(color: colors.danger),
          ),
        ],
      ),
      semanticsLabel:
          '${tally.wins} wins, ${tally.draws} draws, ${tally.losses} losses',
    );
  }
}

/// A row of headline numbers, in the player profile's stat style.
class PrepStatStrip extends StatelessWidget {
  const PrepStatStrip({super.key, required this.items});

  final List<(String label, String value)> items;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 8.sp, vertical: 14.sp),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(12.br),
      ),
      child: Row(
        children: [
          for (final (label, value) in items)
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.textXsMedium.copyWith(
                      color: context.colors.textPrimaryMuted,
                    ),
                  ),
                  SizedBox(height: 4.h),
                  Text(
                    value,
                    maxLines: 1,
                    style: AppTypography.textLgBold.copyWith(
                      color: context.colors.textPrimary,
                      fontFeatures: const [FontFeature.tabularFigures()],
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

/// "Synced 3 h ago" style wording.
String prepSyncedAgo(int? ms) {
  if (ms == null) return 'Not downloaded yet';
  final diff = DateTime.now().difference(
    DateTime.fromMillisecondsSinceEpoch(ms),
  );
  if (diff.inMinutes < 1) return 'Updated just now';
  if (diff.inMinutes < 60) return 'Updated ${diff.inMinutes} min ago';
  if (diff.inHours < 24) return 'Updated ${diff.inHours} h ago';
  if (diff.inDays == 1) return 'Updated yesterday';
  return 'Updated ${diff.inDays} days ago';
}

String prepCount(int n) {
  if (n < 1000) return '$n';
  final text = n.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    if (i > 0 && (text.length - i) % 3 == 0) buffer.write(',');
    buffer.write(text[i]);
  }
  return buffer.toString();
}

String prepGamesLabel(int n) => n == 1 ? '1 game' : '${prepCount(n)} games';

/// A source's name where its mark already stands beside it: the handle
/// online, the player's name for a database source, and for a PGN source
/// its file's name as a reader would say it ([prepPgnName]).
String prepAccountName(PrepAccount account) => switch (account.source) {
  PrepSource.lichess || PrepSource.chesscom => account.username,
  PrepSource.manual => prepPgnName(account.displayName ?? account.username),
  PrepSource.chessever => account.displayName ?? account.username,
};

/// What a PGN source is called, from the name it was imported under (a
/// picked file's name, "Pasted PGN"): no folders, no `.pgn` / `.zst` /
/// `.bz2` ending, underscores read as spaces. A name that is only an id
/// (digits, a hash, a UUID) or nothing at all reads "PGN file".
String prepPgnName(String raw) {
  var name = raw.trim();
  final folder = name.lastIndexOf(RegExp(r'[/\\]'));
  if (folder >= 0) name = name.substring(folder + 1);
  final ending = RegExp(r'\.(pgn|zst|bz2|gz|zip|txt)$', caseSensitive: false);
  while (ending.hasMatch(name)) {
    name = name.replaceFirst(ending, '');
  }
  name = name.replaceAll('_', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (name.isEmpty || _looksLikeId.hasMatch(name)) return 'PGN file';
  return name;
}

final _looksLikeId = RegExp(
  r'^(\d{10,}(-\d+)?|[0-9a-f]{16,}|'
  r'[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})$',
  caseSensitive: false,
);

/// A source in one phrase, for a tooltip or a screen reader: "@kai on
/// Chess.com", "ChessEver database", "Najdorf files, PGN file".
String prepSourceSpoken(PrepAccount account) => switch (account.source) {
  PrepSource.lichess ||
  PrepSource.chesscom => '@${account.username} on ${account.source.label}',
  PrepSource.chessever => 'ChessEver database',
  PrepSource.manual => switch (prepAccountName(account)) {
    // "Pasted PGN" and "PGN file" already say what they are.
    final name when name.toLowerCase().contains('pgn') => name,
    final name => '$name, PGN file',
  },
};
