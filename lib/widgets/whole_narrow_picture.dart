import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// [image] covering its box, or whole when it is clearly less wide than the
/// 2:1 box an event's picture sits in: a round club logo lost its top and
/// bottom there. The room beside a whole picture takes the picture's own edge
/// colours. The website draws its event pictures the same way.
class WholeNarrowPicture extends StatefulWidget {
  const WholeNarrowPicture({super.key, required this.image});

  /// For a network picture's `imageBuilder`. [cacheWidth] is the size the
  /// loader decoded: asking for the same one shares it instead of decoding the
  /// full picture again.
  static Widget Function(BuildContext, ImageProvider) builder([
    int? cacheWidth,
  ]) =>
      (context, image) => WholeNarrowPicture(
        image: ResizeImage.resizeIfNeeded(cacheWidth, null, image),
      );

  /// Only a 3:2 photograph or flag and anything wider still fills the box.
  static const double fillsFrom = 1.45;

  final ImageProvider image;

  @override
  State<WholeNarrowPicture> createState() => _WholeNarrowPictureState();
}

class _WholeNarrowPictureState extends State<WholeNarrowPicture> {
  late final ImageStreamListener _listener = ImageStreamListener(
    _decoded,
    onError: (_, _) {},
  );
  ImageStream? _stream;
  ImageInfo? _info;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _listen();
  }

  @override
  void didUpdateWidget(WholeNarrowPicture oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image != widget.image) _listen();
  }

  void _listen() {
    final stream = widget.image.resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = stream..addListener(_listener);
  }

  void _decoded(ImageInfo info, bool synchronous) {
    _info?.dispose();
    _info = info;
    if (!synchronous) setState(() {});
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _info?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _info?.image;
    if (image == null ||
        image.width >= image.height * WholeNarrowPicture.fillsFrom) {
      return Image(
        image: widget.image,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        gaplessPlayback: true,
        // As the loader draws it, so a wide cover looks the same as before.
        filterQuality: FilterQuality.low,
      );
    }
    return CustomPaint(
      size: Size.infinite,
      painter: _WholePicturePainter(image),
    );
  }
}

class _WholePicturePainter extends CustomPainter {
  const _WholePicturePainter(this.image);

  final ui.Image image;

  @override
  void paint(Canvas canvas, Size size) {
    final width = image.width.toDouble();
    final height = image.height.toDouble();
    final shown = size.height * width / height;
    final left = (size.width - shown) / 2;
    final flat = Paint()..filterQuality = FilterQuality.none;
    // One pixel in from the corner, past a soft edge. Each side runs a little
    // under the picture, so no seam shows between them.
    canvas.drawImageRect(
      image,
      const Rect.fromLTWH(1, 1, 1, 1),
      Rect.fromLTRB(0, 0, left + 1, size.height),
      flat,
    );
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(width - 2, 1, 1, 1),
      Rect.fromLTRB(left + shown - 1, 0, size.width, size.height),
      flat,
    );
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, width, height),
      Rect.fromLTWH(left, 0, shown, size.height),
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(_WholePicturePainter oldDelegate) =>
      oldDelegate.image != image;
}
