import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'message.dart';

/// One full-screen ad a day on a phone, whichever ad it is and whoever is
/// signed in.
abstract final class FullScreenAds {
  static const _dayKey = 'full_screen_ad.day';

  static String? _openedOn;

  /// Whether one opened in this launch: the rating question then waits for
  /// another one.
  static bool get opened => _openedOn != null;

  static String _today() => DateTime.now().toIso8601String().substring(0, 10);

  static bool hadOneToday(SharedPreferences preferences) =>
      _openedOn == _today() || preferences.getString(_dayKey) == _today();

  static Future<void> remember(SharedPreferences preferences) async {
    final day = _openedOn = _today();
    try {
      await preferences.setString(_dayKey, day);
    } catch (_) {
      // Then the next one is held back until the app closes.
    }
  }
}

final _easeOutTween = CurveTween(curve: Curves.easeOut);

ImageProvider _image(BuildContext context, InAppPicture picture) {
  final maxPx =
      (MediaQuery.sizeOf(context).width *
              MediaQuery.devicePixelRatioOf(context))
          .ceil()
          .clamp(360, 1440);
  return ResizeImage.resizeIfNeeded(
    maxPx,
    null,
    CachedNetworkImageProvider(picture.url),
  );
}

/// Loads the picture before anything opens. No picture, no ad: the reader
/// never waits in front of an empty screen.
Future<bool> loadInAppPicture(
  BuildContext context,
  InAppPicture picture,
) async {
  var drawn = true;
  try {
    await precacheImage(
      _image(context, picture),
      context,
      onError: (_, _) => drawn = false,
    ).timeout(const Duration(seconds: 5));
  } on TimeoutException {
    return false;
  }
  return drawn;
}

/// A dialog and not a page, so that the message host and the guest prompt
/// see something open and wait.
ModalRoute<Uri?> inAppPictureRoute({
  required BuildContext context,
  required InAppPicture picture,
  required void Function(BuildContext context, Uri? destination) onAction,
}) => RawDialogRoute<Uri?>(
  barrierDismissible: false,
  barrierColor: Colors.transparent,
  transitionDuration: MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : const Duration(milliseconds: 280),
  transitionBuilder: (_, animation, _, child) =>
      FadeTransition(opacity: animation.drive(_easeOutTween), child: child),
  pageBuilder: (context, _, _) => InAppPictureAd(
    picture: picture,
    complete: (destination) => onAction(context, destination),
  ),
);

/// The whole screen is the picture, and all of it opens the link.
class InAppPictureAd extends StatelessWidget {
  const InAppPictureAd({
    required this.picture,
    required this.complete,
    super.key,
  });

  final InAppPicture picture;
  final ValueChanged<Uri?> complete;

  /// How much of its height a picture may lose before it is shown whole,
  /// with its edge color beside it.
  static const _crop = .06;

  void _open() {
    HapticFeedbackService.buttonPress();
    complete(picture.link);
  }

  void _close() {
    HapticFeedbackService.navigation();
    complete(null);
  }

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.viewPaddingOf(context);
    final buttonColor = Color(picture.buttonColor);
    final hasWords =
        picture.showWords &&
        (picture.title.isNotEmpty || picture.text.isNotEmpty);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: Color(picture.edge).computeLuminance() > .4
          ? SystemUiOverlayStyle.dark
          : SystemUiOverlayStyle.light,
      child: Material(
        color: Color(picture.edge),
        child: LayoutBuilder(
          builder: (context, box) {
            final whole =
                1 - picture.aspectRatio / (box.maxWidth / box.maxHeight) >
                _crop;
            return Stack(
              fit: StackFit.expand,
              children: [
                Semantics(
                  button: true,
                  label: [
                    picture.title,
                    picture.text,
                    picture.button,
                  ].where((words) => words.isNotEmpty).join('. '),
                  excludeSemantics: true,
                  onTap: _open,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _open,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Image(
                          image: _image(context, picture),
                          fit: whole ? BoxFit.contain : BoxFit.cover,
                          gaplessPlayback: true,
                        ),
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: hasWords
                                  ? const LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      stops: [0, .55, 1],
                                      colors: [
                                        Color(0x00000000),
                                        Color(0xAA000000),
                                        Color(0xCC000000),
                                      ],
                                    )
                                  : null,
                            ),
                            child: SizedBox(
                              width: double.infinity,
                              child: Padding(
                                padding: EdgeInsets.fromLTRB(
                                  24,
                                  hasWords ? 120 : 0,
                                  24,
                                  math.max(insets.bottom + 6, 22),
                                ),
                                child: MediaQuery.withClampedTextScaling(
                                  maxScaleFactor: 1.2,
                                  child: _Words(
                                    picture: picture,
                                    showWords: hasWords,
                                    buttonColor: buttonColor,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  top: math.max(insets.top, 8) + 4,
                  right: 14,
                  child: IconButton(
                    tooltip: 'Close',
                    onPressed: _close,
                    style: IconButton.styleFrom(
                      fixedSize: const Size.square(44),
                      backgroundColor: const Color(0xA6000000),
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.close_rounded, size: 24),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Words extends StatelessWidget {
  const _Words({
    required this.picture,
    required this.showWords,
    required this.buttonColor,
  });

  final InAppPicture picture;
  final bool showWords;
  final Color buttonColor;

  static const _style = TextStyle(
    fontFamily: 'InterDisplay',
    color: Colors.white,
  );

  @override
  Widget build(BuildContext context) => Center(
    heightFactor: 1,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showWords && picture.title.isNotEmpty)
            Text(
              picture.title,
              style: _style.copyWith(
                fontSize: picture.title.length > 34 ? 32 : 40,
                height: 1.02,
                letterSpacing: -1.4,
                fontWeight: FontWeight.w700,
              ),
            ),
          if (showWords && picture.text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                picture.text,
                style: _style.copyWith(
                  color: const Color(0xDDFFFFFF),
                  fontSize: 17,
                  height: 1.35,
                ),
              ),
            ),
          if (picture.button.isNotEmpty)
            Container(
              margin: EdgeInsets.only(top: showWords ? 18 : 0),
              constraints: const BoxConstraints(minHeight: 54),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: buttonColor,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                picture.button,
                textAlign: TextAlign.center,
                style: _style.copyWith(
                  color: buttonColor.computeLuminance() > .179
                      ? const Color(0xFF0C0C0E)
                      : Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
