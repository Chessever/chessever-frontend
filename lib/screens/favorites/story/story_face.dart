import 'dart:collection';
import 'dart:math' as math;

import 'package:chessever2/screens/favorites/story/favorite_story.dart';
import 'package:chessever2/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/retrying_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The ground of a player's card. The same player always has the same one;
/// neighbours differ a little, and the photos bring the color.
Color storyTone(BuildContext context, int? fideId) {
  const tones = [
    Color(0xFF1C2A33),
    Color(0xFF2B2620),
    Color(0xFF33201F),
    Color(0xFF182840),
    Color(0xFF2A3230),
    Color(0xFF2A3344),
    Color(0xFF262629),
  ];
  final tone = tones[(fideId ?? 0).abs() % tones.length];
  return context.isLightTheme
      ? Color.alphaBlend(tone.withValues(alpha: .13), context.colors.surface)
      : Color.lerp(tone, const Color(0xFF1A1A1C), .5)!;
}

/// The photo the app already found, whole and at its own size: the shared
/// link is a 300-pixel square, which a face this large would blur and crop at
/// the forehead.
String largePlayerPhotoUrl(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.path.contains('/render/image/')) return url;
  return uri
      .replace(
        queryParameters: {
          'width': '480',
          'height': '600',
          'resize': 'contain',
          'quality': '80',
        },
      )
      .toString();
}

/// A player's portrait, filling its box: the photo from the top of the head,
/// or their first name set as a name card when there is none.
class StoryFace extends ConsumerWidget {
  const StoryFace({
    super.key,
    required this.name,
    required this.fideId,
    this.muted = false,
    this.small = false,
    this.player,
  });

  final String name;
  final int? fideId;

  /// Without color: a player who is not followed yet.
  final bool muted;

  /// Compact 70sp tile on a small card: reuses the 300px square asset with a
  /// small decode width and skips the pixel-width probe.
  final bool small;

  /// Optional parsed player so [_NamePlate] does not re-parse [name].
  final StoryPlayer? player;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plate = _NamePlate(
      name: name,
      fideId: fideId,
      muted: muted,
      player: player,
    );
    final url = ref.watch(playerPhotoProvider(fideId)).valueOrNull;
    if (url == null || url.isEmpty) return plate;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final imageUrl = small ? url : largePlayerPhotoUrl(url);
    final memCacheWidth = small
        ? (70.sp * dpr).round().clamp(64, 300)
        : (MediaQuery.sizeOf(context).width * 0.5 * dpr).round().clamp(
            240,
            480,
          );
    final photo = RetryingNetworkImage(
      imageUrl: imageUrl,
      memCacheWidth: memCacheWidth,
      imageBuilder: small
          ? (context, image) => Image(
              image: image,
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
              excludeFromSemantics: true,
            )
          : (context, image) =>
                _Photo(imageUrl: imageUrl, image: image, placeholder: plate),
      placeholder: (_) => plate,
      errorWidget: (_) => plate,
    );
    if (!muted) return photo;
    return RepaintBoundary(
      child: ColorFiltered(
        colorFilter: const ColorFilter.matrix([
          .2126, .7152, .0722, 0, 0, //
          .2126, .7152, .0722, 0, 0, //
          .2126, .7152, .0722, 0, 0, //
          0, 0, 0, .75, 0,
        ]),
        child: photo,
      ),
    );
  }
}

/// Bounded LRU cache of decoded pixel widths per photo URL so scrolled-back
/// cards paint on frame 1 without a second stream resolve or setState.
const int _kPhotoWidthCacheMax = 256;
final LinkedHashMap<String, int> _resolvedPhotoWidths = LinkedHashMap();

int? _cachedPhotoWidth(String url) {
  final width = _resolvedPhotoWidths.remove(url);
  if (width != null) _resolvedPhotoWidths[url] = width;
  return width;
}

void _rememberPhotoWidth(String url, int width) {
  _resolvedPhotoWidths.remove(url);
  _resolvedPhotoWidths[url] = width;
  if (_resolvedPhotoWidths.length > _kPhotoWidthCacheMax) {
    _resolvedPhotoWidths.remove(_resolvedPhotoWidths.keys.first);
  }
}

/// A photo as large as its own pixels allow. Some players only have an old
/// thumbnail: it stays small and sharp on the card's ground.
class _Photo extends StatefulWidget {
  const _Photo({
    required this.imageUrl,
    required this.image,
    required this.placeholder,
  });

  final String imageUrl;
  final ImageProvider image;
  final Widget placeholder;

  @override
  State<_Photo> createState() => _PhotoState();
}

class _PhotoState extends State<_Photo> {
  ImageStream? _stream;
  late final ImageStreamListener _listener = ImageStreamListener((info, sync) {
    final width = info.image.width;
    info.dispose();
    _rememberPhotoWidth(widget.imageUrl, width);
    _detach();
    if (!mounted || width == _width) return;
    final inBuild =
        sync ||
        SchedulerBinding.instance.schedulerPhase ==
            SchedulerPhase.persistentCallbacks;
    if (inBuild) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && width != _width) setState(() => _width = width);
      });
    } else {
      setState(() => _width = width);
    }
  }, onError: (_, _) => _detach());
  int? _width;

  @override
  void initState() {
    super.initState();
    _width = _cachedPhotoWidth(widget.imageUrl);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_width == null) _resolve();
  }

  @override
  void didUpdateWidget(_Photo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl ||
        oldWidget.image != widget.image) {
      _detach();
      _width = _cachedPhotoWidth(widget.imageUrl);
      if (_width == null) _resolve();
    }
  }

  void _detach() {
    final stream = _stream;
    _stream = null;
    stream?.removeListener(_listener);
  }

  void _resolve() {
    final stream = widget.image.resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    _detach();
    _stream = stream..addListener(_listener);
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = _width;
    if (width == null) return widget.placeholder;
    return LayoutBuilder(
      builder: (context, box) {
        final pixels = box.maxWidth * MediaQuery.devicePixelRatioOf(context);
        if (width * 3.4 >= pixels || box.maxWidth < 90.sp) {
          return Image(
            image: widget.image,
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
            width: box.maxWidth,
            height: box.maxHeight,
            excludeFromSemantics: true,
          );
        }
        final side = math.min(box.maxWidth, box.maxHeight) * .62;
        return Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12.br),
            child: Image(
              image: widget.image,
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
              width: side,
              height: side,
              excludeFromSemantics: true,
            ),
          ),
        );
      },
    );
  }
}

class _NamePlate extends StatelessWidget {
  const _NamePlate({
    required this.name,
    required this.fideId,
    required this.muted,
    this.player,
  });

  static final RegExp _whitespace = RegExp(r'\s+');

  final String name;
  final int? fideId;
  final bool muted;
  final StoryPlayer? player;

  @override
  Widget build(BuildContext context) {
    final resolved = player ?? StoryPlayer(name: name, fideId: fideId);
    final said = resolved.first.isEmpty ? resolved.last : resolved.first;
    final word = said
        .split(_whitespace)
        .firstWhere(
          (w) => w.replaceAll('.', '').length > 1,
          orElse: () => said,
        );
    return ExcludeSemantics(
      child: ColoredBox(
        color: muted
            ? context.colors.textPrimary.withValues(alpha: .07)
            // The card's own ground, a step apart from the words' half.
            : Color.alphaBlend(
                context.colors.textPrimary.withValues(alpha: .05),
                storyTone(context, fideId),
              ),
        child: LayoutBuilder(
          builder: (context, box) => Center(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: box.maxWidth * .09),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  word,
                  maxLines: 1,
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontFamily: 'InstrumentSerif',
                    fontSize: math.min(box.maxWidth, box.maxHeight) * .5,
                    height: 1,
                    letterSpacing: -.5,
                    color: muted
                        ? context.colors.textSecondary
                        : context.colors.textPrimary.withValues(alpha: .7),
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
