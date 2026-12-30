import 'dart:math' as math;

import 'package:chessever2/screens/favorites/story/favorite_story.dart';
import 'package:chessever2/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/retrying_network_image.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The ground of a player's card. The same player always has the same one;
/// neighbours differ, so two dark photos never run into each other.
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
      : tone;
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
  });

  final String name;
  final int? fideId;

  /// Without color: a player who is not followed yet.
  final bool muted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plate = _NamePlate(name: name, fideId: fideId, muted: muted);
    final url = ref.watch(playerPhotoProvider(fideId)).valueOrNull;
    if (url == null || url.isEmpty) return plate;
    final photo = RetryingNetworkImage(
      imageUrl: largePlayerPhotoUrl(url),
      imageBuilder: (context, image) => _Photo(image: image),
      placeholder: (_) => const SizedBox.expand(),
      errorWidget: (_) => plate,
    );
    if (!muted) return photo;
    return ColorFiltered(
      colorFilter: const ColorFilter.matrix([
        .2126, .7152, .0722, 0, 0, //
        .2126, .7152, .0722, 0, 0, //
        .2126, .7152, .0722, 0, 0, //
        0, 0, 0, .75, 0,
      ]),
      child: photo,
    );
  }
}

/// A photo as large as its own pixels allow. Some players only have an old
/// thumbnail: it stays small and sharp on the card's ground.
class _Photo extends StatefulWidget {
  const _Photo({required this.image});

  final ImageProvider image;

  @override
  State<_Photo> createState() => _PhotoState();
}

class _PhotoState extends State<_Photo> {
  ImageStream? _stream;
  late final ImageStreamListener _listener = ImageStreamListener((info, _) {
    final width = info.image.width;
    info.dispose();
    if (mounted && width != _width) setState(() => _width = width);
  }, onError: (_, _) {});
  int? _width;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(_Photo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image != widget.image) _resolve();
  }

  void _resolve() {
    final stream = widget.image.resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = stream..addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = _width;
    if (width == null) return const SizedBox.expand();
    return LayoutBuilder(
      builder: (context, box) {
        final pixels =
            box.maxWidth * MediaQuery.devicePixelRatioOf(context);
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
  });

  final String name;
  final int? fideId;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    // The app's own board and title colors.
    const plates = [Color(0xFF6B939F), Color(0xFFE9EDCC), Color(0xFFD1E9E9)];
    final player = StoryPlayer(name: name, fideId: fideId);
    final said = player.first.isEmpty ? player.last : player.first;
    final word = said
        .split(RegExp(r'\s+'))
        .firstWhere(
          (w) => w.replaceAll('.', '').length > 1,
          orElse: () => said,
        );
    return ExcludeSemantics(
      child: ColoredBox(
        color: muted
            ? context.colors.textPrimary.withValues(alpha: .07)
            : plates[(fideId ?? 0).abs() % plates.length],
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
                        : const Color(0xFF0C0C0E),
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
