import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:chessever2/screens/feed/widgets/feed_format.dart'
    show feedSurname;
import 'package:chessever2/utils/country_utils.dart';
import 'package:chessever2/utils/png_asset.dart';
import 'package:chessever2/utils/share_card_palette.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:country_flags/country_flags.dart'
    show CountryFlag, FlagCode, ImageTheme;
import 'package:flutter/material.dart';

/// The width every share poster is drawn at. [SharePoster] scales the result
/// to the capture's width, so a picture is the same on every phone.
const double kSharePosterWidth = 360;

/// Side margin of a poster, in its own units.
const double kSharePosterMargin = 22;

/// The frame every share picture stands in: the brand's lit ground, the event
/// along the top, the picture's own content, and one signature at the foot.
///
/// It is at least 4:5, the tallest shape Instagram and X show whole. The room
/// a short poster has left goes above and below [children], never under the
/// signature.
class SharePoster extends StatelessWidget {
  const SharePoster({
    super.key,
    required this.width,
    required this.children,
    this.kicker,
    this.kickerInset = 0,
    this.footnote,
    this.emphasizeFootnote = false,
    this.backdrop,
    this.margin = kSharePosterMargin,
  });

  final double width;

  /// The event or section the picture belongs to, along the top.
  final String? kicker;

  /// Kept free at the end of [kicker]'s lines, for what a preview lays over
  /// that corner.
  final double kickerInset;

  /// Said beside the signature: what the picture left out, or its scale.
  final String? footnote;

  /// Whether [footnote] is news (the move on the board) or an aside.
  final bool emphasizeFootnote;

  /// Painted over the ground and under everything else.
  final Widget? backdrop;

  final double margin;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = ShareCardPalette.of(context);
    final kickerText = kicker?.trim() ?? '';
    // MediaQuery and Material are the poster's own: the off-screen capture
    // gives it neither, and the reader's text size must not reach a picture.
    // Their Reduce Motion does: the preview on the share screen can move.
    return MediaQuery(
      data: MediaQueryData(
        devicePixelRatio: 3.0,
        disableAnimations:
            MediaQuery.maybeDisableAnimationsOf(context) ?? false,
      ),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Material(
          color: p.bg,
          child: SizedBox(
            width: width,
            child: FittedBox(
              fit: BoxFit.fitWidth,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: kSharePosterWidth,
                  maxWidth: kSharePosterWidth,
                  minHeight: kSharePosterWidth * 5 / 4,
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(gradient: p.ground),
                  child: Stack(
                    children: [
                      if (backdrop != null) Positioned.fill(child: backdrop!),
                      ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: kSharePosterWidth * 5 / 4,
                        ),
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(margin, 20, margin, 18),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // Always three parts, so a short poster's
                              // content rests midway between the other two.
                              if (kickerText.isEmpty)
                                const SizedBox.shrink()
                              else
                                Padding(
                                  padding: EdgeInsets.only(right: kickerInset),
                                  child: Text(
                                    kickerText,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: sharePosterText(
                                      p.textMid,
                                      size: 12.5,
                                      weight: FontWeight.w500,
                                      height: 1.25,
                                    ),
                                  ),
                                ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 14,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: children,
                                ),
                              ),
                              SharePosterSignature(
                                trailing: footnote,
                                emphasize: emphasizeFootnote,
                              ),
                            ],
                          ),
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

/// The mark and the address, the one place a poster names ChessEver.
class SharePosterSignature extends StatelessWidget {
  const SharePosterSignature({
    super.key,
    this.trailing,
    this.emphasize = false,
  });

  /// What the right end says, when the picture has something to say there.
  final String? trailing;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    final p = ShareCardPalette.of(context);
    final dpr = math.max(MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0, 3.0);
    return Row(
      children: [
        Image.asset(
          PngAsset.chesseverMark,
          width: 17,
          height: 17,
          cacheWidth: (17 * dpr).ceil(),
          filterQuality: FilterQuality.medium,
        ),
        const SizedBox(width: 7),
        Text(
          'chessever.com',
          style: sharePosterText(p.textHi, size: 12.5, weight: FontWeight.w700),
        ),
        const Spacer(),
        if (trailing != null)
          Text(
            trailing!,
            style: emphasize
                ? sharePosterText(p.textHi, size: 15, weight: FontWeight.w700)
                : sharePosterText(p.textLo, size: 11.5),
          ),
      ],
    );
  }
}

/// Inter as a poster sets it.
TextStyle sharePosterText(
  Color color, {
  required double size,
  FontWeight weight = FontWeight.w500,
  double height = 1.2,
  double spacing = 0,
}) => TextStyle(
  fontFamily: 'InterDisplay',
  color: color,
  fontSize: size,
  fontWeight: weight,
  height: height,
  letterSpacing: spacing,
  fontFeatures: const [FontFeature.tabularFigures()],
);

/// The brand's display serif, for the one line a poster is about.
TextStyle sharePosterDisplay(
  Color color, {
  required double size,
  double height = 1,
}) => TextStyle(
  fontFamily: 'InstrumentSerif',
  fontFamilyFallback: const ['InterDisplay'],
  color: color,
  fontSize: size,
  fontWeight: FontWeight.w400,
  height: height,
  letterSpacing: -size * 0.018,
);

/// Federations whose players are known surname first: Wei Yi, Le Quang Liem.
const _surnameFirst = {
  'CHN',
  'CN',
  'HKG',
  'HK',
  'MAC',
  'MO',
  'TPE',
  'TW',
  'KOR',
  'KR',
  'VIE',
  'VN', //
};

/// "Sindarov, Javokhir" as a headline says it: "Javokhir Sindarov". A name
/// with no comma is already in the order its owner uses.
String sharePosterName(String name, {String federation = ''}) {
  final comma = name.indexOf(',');
  if (comma <= 0) return name.trim();
  final surname = name.substring(0, comma).trim();
  final given = name.substring(comma + 1).trim();
  if (given.isEmpty) return surname;
  return _surnameFirst.contains(federation.trim().toUpperCase())
      ? '$surname $given'
      : '$given $surname';
}

/// One line set as large as the poster allows, up to [size]; below [minSize]
/// it takes a second line instead of getting any smaller.
class SharePosterHeadline extends StatelessWidget {
  const SharePosterHeadline(
    this.text, {
    super.key,
    this.size = 46,
    this.minSize = 34,
    this.maxLines = 2,
    this.textAlign = TextAlign.start,
  });

  final String text;
  final double size;
  final double minSize;
  final int maxLines;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) {
    final p = ShareCardPalette.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        TextStyle at(double s) =>
            sharePosterDisplay(p.textHi, size: s, height: 1.02);
        bool fits(double s, int lines) {
          final painter = TextPainter(
            text: TextSpan(text: text, style: at(s)),
            textDirection: TextDirection.ltr,
            maxLines: lines,
          )..layout(maxWidth: constraints.maxWidth);
          final ok = !painter.didExceedMaxLines;
          painter.dispose();
          return ok;
        }

        for (var lines = 1; lines <= maxLines; lines++) {
          for (var s = size; s >= minSize; s -= 1) {
            if (fits(s, lines)) {
              return Text(
                text,
                maxLines: lines,
                textAlign: textAlign,
                style: at(s),
              );
            }
          }
        }
        return Text(
          text,
          maxLines: maxLines,
          textAlign: textAlign,
          overflow: TextOverflow.ellipsis,
          style: at(minSize * 0.8),
        );
      },
    );
  }
}

/// A player's photo, or their flag when there is none: a poster never shows
/// initials, which say nothing to someone who was not in the app.
class SharePosterPortrait extends StatelessWidget {
  const SharePosterPortrait({
    super.key,
    required this.photo,
    required this.federation,
    required this.name,
    required this.size,
    this.radius = 22,
  });

  final ImageProvider? photo;
  final String federation;
  final String name;
  final double size;
  final double radius;

  /// Whether there is a picture to show: a poster led by one player drops the
  /// portrait rather than open on a lone letter.
  static bool hasPicture(ImageProvider? photo, String federation) =>
      photo != null || FederationFlag.hasVisibleFlag(federation);

  @override
  Widget build(BuildContext context) {
    final p = ShareCardPalette.of(context);
    final shape = BorderRadius.circular(radius);
    final Widget fill;
    if (photo != null) {
      fill = Image(
        image: photo!,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.high,
        // A photo is taken with the face in its upper half.
        alignment: const Alignment(0, -0.4),
      );
    } else if (FederationFlag.hasVisibleFlag(federation)) {
      fill = _bigFlag(size, size);
    } else {
      fill = ColoredBox(
        color: p.surface,
        child: Center(
          child: Text(
            name.trim().isEmpty ? '' : name.trim().characters.first,
            style: sharePosterDisplay(p.textMid, size: size * 0.6),
          ),
        ),
      );
    }
    return SizedBox.square(
      dimension: size,
      child: ClipRRect(borderRadius: shape, child: fill),
    );
  }

  /// The vector flag where there is one: the app's raster flags are made for
  /// list rows and blur at this size.
  Widget _bigFlag(double width, double height) {
    final code = federation.trim().toUpperCase();
    final iso2 = code.length == 2 ? code : CountryUtils.toIso2Code(code);
    // Without a country the code is XX, which the package draws as a white box.
    if (!CountryUtils.isWithoutCountry(code) &&
        iso2.length == 2 &&
        FlagCode.fromCountryCode(iso2) != null) {
      return CountryFlag.fromCountryCode(
        iso2,
        theme: ImageTheme(width: width, height: height),
      );
    }
    return FederationFlag(federation: federation, width: width, height: height);
  }
}

/// A name on one line of a list: "Javokhir Sindarov", then "J. Sindarov",
/// then the surname, set smaller before it is ever cut. With [surnameOnly]
/// it starts at the surname.
class SharePosterListName extends StatelessWidget {
  const SharePosterListName(
    this.name, {
    super.key,
    this.federation = '',
    this.size = 14.5,
    this.weight = FontWeight.w500,
    this.surnameOnly = false,
    this.textAlign = TextAlign.start,
  });

  final String name;

  /// Decides which name comes first ([sharePosterName]).
  final String federation;
  final double size;
  final FontWeight weight;
  final bool surnameOnly;
  final TextAlign textAlign;

  static List<String> _forms(String name, String federation) {
    final comma = name.indexOf(',');
    if (comma <= 0) return [name.trim(), feedSurname(name)];
    final surname = name.substring(0, comma).trim();
    final initials = name
        .substring(comma + 1)
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .map((part) => '${part.characters.first}.')
        .join(' ');
    return [
      sharePosterName(name, federation: federation),
      if (initials.isNotEmpty) '$initials $surname',
      surname,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final p = ShareCardPalette.of(context);
    final style = sharePosterText(p.textHi, size: size, weight: weight);
    final all = _forms(name, federation);
    final candidates = surnameOnly ? [all.last] : all;
    return LayoutBuilder(
      builder: (context, constraints) {
        double widthOf(String text) {
          final painter = TextPainter(
            text: TextSpan(text: text, style: style),
            textDirection: TextDirection.ltr,
            maxLines: 1,
          )..layout();
          final width = painter.width;
          painter.dispose();
          return width;
        }

        final chosen = candidates.firstWhere(
          (form) => widthOf(form) * 0.96 <= constraints.maxWidth,
          orElse: () => candidates.last,
        );
        return Align(
          alignment: textAlign == TextAlign.center
              ? Alignment.center
              : Alignment.centerLeft,
          heightFactor: 1,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(chosen, maxLines: 1, softWrap: false, style: style),
          ),
        );
      },
    );
  }
}

/// A small flag beside a name; nothing for a federation with no flag.
class SharePosterFlag extends StatelessWidget {
  const SharePosterFlag(
    this.federation, {
    super.key,
    this.height = 12,
    this.gap = 7,
  });

  final String federation;
  final double height;

  /// Space after the flag, dropped with it.
  final double gap;

  @override
  Widget build(BuildContext context) {
    if (!FederationFlag.hasVisibleFlag(federation)) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: EdgeInsets.only(right: gap),
      child: FederationFlag(
        federation: federation,
        height: height,
        width: height * 1.42,
        borderRadius: BorderRadius.circular(height * 0.18),
      ),
    );
  }
}

/// A figure and the word for it.
class SharePosterFigure extends StatelessWidget {
  const SharePosterFigure({
    super.key,
    required this.value,
    required this.label,
    this.color,
    this.size = 21,
  });

  final String value;
  final String label;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = ShareCardPalette.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          maxLines: 1,
          style: sharePosterText(
            color ?? p.textHi,
            size: size,
            weight: FontWeight.w700,
            height: 1.1,
            spacing: -0.4,
          ),
        ),
        const SizedBox(height: 2),
        Text(label, maxLines: 1, style: sharePosterText(p.textMid, size: 11.5)),
      ],
    );
  }
}

/// How a result chip is filled.
enum SharePosterResult { win, draw, loss, none }

/// "1", "½" or "0" in the colour of what it meant: wins carry the picture,
/// draws stay quiet.
class SharePosterResultChip extends StatelessWidget {
  const SharePosterResultChip({
    super.key,
    required this.text,
    required this.result,
    this.size = 19,
  });

  final String text;
  final SharePosterResult result;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = ShareCardPalette.of(context);
    final (fill, ink) = switch (result) {
      SharePosterResult.win => (p.winFill, Colors.white),
      SharePosterResult.loss => (p.lossFill, Colors.white),
      SharePosterResult.draw || SharePosterResult.none => (p.chip, p.textHi),
    };
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: Text(
        text,
        maxLines: 1,
        style: sharePosterText(
          ink,
          size: size * 0.63,
          weight: FontWeight.w700,
          height: 1,
        ),
      ),
    );
  }
}

/// One place on a [SharePosterPodium].
class SharePosterPlace {
  const SharePosterPlace({
    required this.rank,
    required this.name,
    required this.score,
    required this.picture,
    this.outOf,
  });

  final int rank;

  /// Already in the form to print; it is set smaller to fit, never cut.
  final Widget name;
  final String score;

  /// What [score] is out of, set in the second colour.
  final String? outOf;

  /// The face or flag, built for the width it gets.
  final Widget Function(double width) picture;
}

/// The first three, the leader in the middle and larger; or the two sides of
/// a match, as equals.
class SharePosterPodium extends StatelessWidget {
  const SharePosterPodium({super.key, required this.places});

  /// Two or three, best first.
  final List<SharePosterPlace> places;

  static const _leader = 116.0;
  static const _other = 86.0;
  static const _side = 136.0;

  @override
  Widget build(BuildContext context) {
    if (places.length == 2) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (final (i, place) in places.indexed)
            _place(context, place, _side, leads: i == 0),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _place(context, places[1], _other),
        _place(context, places[0], _leader, leads: true),
        _place(context, places[2], _other),
      ],
    );
  }

  Widget _place(
    BuildContext context,
    SharePosterPlace place,
    double width, {
    bool leads = false,
  }) {
    final p = ShareCardPalette.of(context);
    const badge = 24.0;
    return SizedBox(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.bottomCenter,
            children: [
              place.picture(width),
              Positioned(
                bottom: -badge / 2,
                child: Container(
                  height: badge,
                  width: badge,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: leads ? p.display : p.badge,
                  ),
                  child: Text(
                    '${place.rank}',
                    style: sharePosterText(
                      leads ? p.onDisplay : p.textHi,
                      size: 12.5,
                      weight: FontWeight.w700,
                      height: 1,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: badge / 2 + 7),
          place.name,
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text.rich(
              TextSpan(
                text: place.score,
                children: [
                  if (place.outOf != null)
                    TextSpan(
                      text: '/${place.outOf}',
                      style: TextStyle(color: p.display),
                    ),
                ],
              ),
              maxLines: 1,
              style: sharePosterDisplay(
                p.textHi,
                size: width == _other ? 30 : 42,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The photo behind [photoUrl], decoded and ready to paint on a capture's
/// first frame, or null when there is none or it does not arrive in time. A
/// missing photo never holds up or stops a share. A face no larger than the
/// app's own avatars does without the [large] file.
Future<ImageProvider?> loadSharePhoto(
  BuildContext context,
  FutureOr<String?>? photoUrl, {
  bool large = true,
}) => _loadSharePhoto(
  context,
  photoUrl,
  large: large,
).timeout(const Duration(seconds: 5), onTimeout: () => null);

Future<ImageProvider?> _loadSharePhoto(
  BuildContext context,
  FutureOr<String?>? photoUrl, {
  required bool large,
}) async {
  try {
    final url = await photoUrl;
    if (url == null || url.isEmpty) return null;
    // The app's avatars ask the image CDN for 300 px; a poster shows a face
    // several times larger, so it asks for more before settling for theirs.
    final larger = url
        .replaceFirst('width=300', 'width=900')
        .replaceFirst('height=300', 'height=900');
    for (final candidate in {if (large) larger, url}) {
      if (!context.mounted) return null;
      final provider = CachedNetworkImageProvider(candidate);
      var failed = false;
      await precacheImage(provider, context, onError: (_, _) => failed = true);
      if (!failed) return provider;
    }
  } catch (_) {
    // Falls through to the flag.
  }
  return null;
}
