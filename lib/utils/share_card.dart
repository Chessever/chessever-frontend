import 'dart:async';
import 'dart:io' as io;
import 'dart:ui' as ui;

import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/share_card_palette.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/main_button.dart';
import 'package:chessever2/widgets/smooth_bottom_sheet.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Renders [child] to PNG bytes by briefly mounting it off-screen in a real
/// [Overlay] wrapped in a [RepaintBoundary], pumping a few frames so async
/// images (network photos, country flags, bundle icons) resolve, then
/// snapshotting the boundary.
///
/// This avoids `ScreenshotController.captureFromWidget`/`captureFromLongWidget`,
/// which build a detached pipeline and do a single synchronous paint flush —
/// any image that settles mid-capture dirties a repaint boundary with no layer
/// and throws `'node._layerHandle.layer != null'`. A boundary in the live tree
/// is driven by the engine's frame loop, so every image paints before capture.
///
/// [child] must supply its own Directionality/MediaQuery/Material. The width is
/// pinned to [width]; a minimum height of `width * minHeightFactor` enforces a
/// consistent portrait aspect (default 4:5) that looks aligned in an X/Twitter
/// post — short cards gain brand-bg breathing room, long ones grow past it and
/// are captured in full (intrinsic height, no clipping). [SharePoster] spends
/// that room around its content, so its signature sits on the bottom edge.
/// Returns null if the boundary never mounts.
///
/// The card paints with [palette], handed down through [ShareCardScope]. Left
/// null, it follows the APP theme (read from the root overlay, not from
/// [context]): a share started inside a forced-dark island such as the feed
/// still matches the theme the user picked.
Future<Uint8List?> captureCardPng(
  BuildContext context, {
  required Widget child,
  required double width,
  required double pixelRatio,
  double minHeightFactor = 5 / 4,
  ShareCardPalette? palette,
}) async {
  final overlayState = Overlay.of(context, rootOverlay: true);
  final resolvedPalette =
      palette ??
      ShareCardPalette.forBrightness(Theme.of(overlayState.context).brightness);
  final boundaryKey = GlobalKey();

  final entry = OverlayEntry(
    builder: (_) => Positioned(
      // Painted (so it owns a compositing layer to snapshot) where it lies,
      // at 1% opacity and out of reach of taps, so the user never sees the
      // measurement pass. It used to be pushed 100,000 px off-screen; shared
      // player reports then came out with stray black stripes across rows
      // (X post, 2026-12-04). The boundary's own layer is snapshotted, so
      // the opacity above it never reaches the image. Never 0: an Opacity
      // of 0 skips painting and leaves the boundary with no layer.
      // Positioned with only left/top passes UNBOUNDED constraints, so the
      // ConstrainedBox pins the width and imposes the minimum height.
      left: 0,
      top: 0,
      child: IgnorePointer(
        child: Opacity(
          opacity: 0.01,
          child: RepaintBoundary(
            key: boundaryKey,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: width,
                maxWidth: width,
                minHeight: width * minHeightFactor,
              ),
              child: ShareCardScope(palette: resolvedPalette, child: child),
            ),
          ),
        ),
      ),
    ),
  );

  overlayState.insert(entry);
  try {
    // Let real frames run so async images finish loading and painting.
    for (var i = 0; i < 5; i++) {
      await WidgetsBinding.instance.endOfFrame;
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await WidgetsBinding.instance.endOfFrame;

    final boundary =
        boundaryKey.currentContext?.findRenderObject()
            as RenderRepaintBoundary?;
    if (boundary == null) return null;

    final image = await boundary.toImage(pixelRatio: pixelRatio);
    try {
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      return byteData?.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  } finally {
    entry.remove();
  }
}

/// Snapshots a [RepaintBoundary] that is already live in the widget tree to PNG
/// bytes. Unlike [captureCardPng] (which mounts a fresh widget off-screen), this
/// captures whatever the boundary is currently painting — used for the bracket
/// "share" where the boundary wraps the pannable/zoomable canvas viewport, so
/// the snapshot is exactly the area the user framed. Returns null if [key] isn't
/// attached to a [RenderRepaintBoundary] yet.
Future<Uint8List?> captureBoundaryPng(
  GlobalKey key, {
  double pixelRatio = 3.0,
}) async {
  // A frame boundary lets any in-flight paint settle before we snapshot.
  await WidgetsBinding.instance.endOfFrame;
  final boundary =
      key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
  if (boundary == null) return null;

  final image = await boundary.toImage(pixelRatio: pixelRatio);
  try {
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    return byteData?.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}

/// Shares [files] through the native sheet, dropping [text] on Android.
///
/// X (Twitter) on Android ignores `EXTRA_STREAM` whenever `EXTRA_TEXT` is also
/// set, so an image-plus-URL share arrives in its composer as text only and the
/// card is silently lost. Every share here pairs the image with a "Share Link"
/// action (and the board overlay's link bar), so the URL stays reachable
/// without riding along on the file share. iOS and web keep the text — they
/// attach both correctly.
///
/// Use this instead of calling [Share.shareXFiles] with a `text:` directly.
///
/// Logs `Content Shared` with the sheet's result; [telemetryObject] says
/// what was shared (`standings`, `scorecard`, `game`...), `image` by default.
Future<void> shareFilesWithText(
  List<XFile> files, {
  String? text,
  String? subject,
  Rect? sharePositionOrigin,
  String telemetryObject = 'image',
  String? telemetryPicture,
}) async {
  final isAndroid = !kIsWeb && io.Platform.isAndroid;
  final result = await Share.shareXFiles(
    files,
    text: isAndroid ? null : text,
    subject: subject,
    sharePositionOrigin: sharePositionOrigin,
  );
  logContentShared(
    object: telemetryObject,
    method: 'system_sheet',
    contentKind: 'image',
    picture: telemetryPicture,
    status: result.status,
  );
}

/// Logs `Content Shared` for a finished share sheet. [object] and [method]
/// are fixed words; [status] is the sheet's answer when known. [picture] says
/// which of several pictures of it was chosen.
void logContentShared({
  required String object,
  required String method,
  String? contentKind,
  String? picture,
  ShareResultStatus? status,
}) {
  Telemetry.log(TelemetryEvents.contentShared, {
    'object': object,
    'method': method,
    'content_kind': ?contentKind,
    'picture': ?picture,
    'result': switch (status) {
      ShareResultStatus.success => 'completed',
      ShareResultStatus.dismissed => 'dismissed',
      _ => 'unknown',
    },
  });
}

/// Where the preview sheet's last tapped action stood on screen. Set just
/// before that action's callback runs (the sheet closes first).
Rect? _lastSharePreviewActionOrigin;

/// The iPad share popover's anchor for a share started from the preview
/// sheet: the action the reader tapped there, else the bottom centre of the
/// screen. Never the top-left corner, where the popover points at nothing.
Rect sharePreviewOrigin() =>
    _lastSharePreviewActionOrigin ?? shareScreenBottomOrigin();

/// A 1x1 anchor at the bottom centre of the app's screen, for a share with
/// no control on screen to rise from.
Rect shareScreenBottomOrigin() {
  final view = WidgetsBinding.instance.platformDispatcher.implicitView;
  if (view == null || view.devicePixelRatio <= 0) {
    return const Rect.fromLTWH(0, 0, 1, 1);
  }
  final size = view.physicalSize / view.devicePixelRatio;
  return Rect.fromLTWH(size.width / 2, size.height - 1, 1, 1);
}

/// The iPad share popover's anchor for a share started from the control
/// [buttonContext] belongs to: that control's box on screen, else the
/// bottom centre of the screen ([shareScreenBottomOrigin]). iPhone and
/// Android ignore the anchor.
Rect shareOriginOf(BuildContext buttonContext) =>
    _globalRectOf(buttonContext) ?? shareScreenBottomOrigin();

Rect? _globalRectOf(BuildContext context) {
  final box = context.findRenderObject();
  return box is RenderBox && box.attached && box.hasSize
      ? box.localToGlobal(Offset.zero) & box.size
      : null;
}

void _rememberSharePreviewOrigin(BuildContext buttonContext) {
  _lastSharePreviewActionOrigin = _globalRectOf(buttonContext);
}

@visibleForTesting
void debugResetSharePreviewOrigin() => _lastSharePreviewActionOrigin = null;

/// Shares a picture: the preview opens the moment the reader asks for it, and
/// the picture is made under it. A face may take seconds to arrive, and a
/// button that shows nothing for so long looks broken.
///
/// [card] answers with what to draw, [width] wide, or null when there is
/// nothing to picture. The preview then closes and [without] runs; with no
/// [without] the reader is told [failure], as for a picture that fails.
/// The link, when there is one, can be sent while the picture is still made.
Future<void> sharePicture(
  BuildContext context, {
  required Future<Widget?> Function(BuildContext context) card,
  required double width,
  double pixelRatio = 3,
  double aspectRatio = 4 / 5,
  required String fileName,
  required String subject,
  required String? url,
  required String telemetryObject,
  required String failure,
  Future<void> Function()? without,
}) async {
  // One at a time: a second tap opens no second preview.
  if (_SharePreviewSheetState.isOpen) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  void sayFailed() {
    if (messenger != null && messenger.mounted) {
      showAppSnackOn(messenger, failure, tone: AppSnackTone.danger);
    }
  }

  // The preview is closed by then, so what goes wrong is said on the page.
  Future<void> send(Future<void> Function() share) async {
    try {
      await share();
    } catch (error) {
      debugPrint('The share failed: $error');
      sayFailed();
    }
  }

  final link = url?.trim() ?? '';
  // The sheet's surface is the popups' frosted glass, toned to the surface
  // it used to be painted on; the scrim under it is a plain tint.
  final made = await showGlassModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    constraints: BoxConstraints(
      maxWidth: ResponsiveHelper.bottomSheetMaxWidth,
      maxHeight: MediaQuery.sizeOf(context).height * 0.85,
    ),
    builder: (sheetContext) => GlassSheet(
      radius: 16.br,
      tone: sheetContext.colors.surface,
      inkSurface: true,
      child: OutlastsDoubleTap(
        child: SharePreviewSheet(
          aspectRatio: aspectRatio,
          draw: (context) async {
            final drawn = await card(context);
            if (drawn == null || !context.mounted) return null;
            final bytes = await captureCardPng(
              context,
              width: width,
              pixelRatio: pixelRatio,
              child: drawn,
            );
            if (bytes == null) throw StateError('The picture came out empty');
            final folder = await getTemporaryDirectory();
            final file = io.File('${folder.path}/$fileName');
            await file.writeAsBytes(bytes);
            return (bytes: bytes, path: file.path);
          },
          onShareImage: (path) => send(
            () => shareFilesWithText(
              [XFile(path, mimeType: 'image/png')],
              text: link.isEmpty ? null : link,
              subject: subject,
              sharePositionOrigin: sharePreviewOrigin(),
              telemetryObject: telemetryObject,
            ),
          ),
          onShareLink: link.isEmpty
              ? null
              : () => send(() async {
                  final shared = await Share.share(
                    link,
                    subject: subject,
                    sharePositionOrigin: sharePreviewOrigin(),
                  );
                  logContentShared(
                    object: telemetryObject,
                    method: 'system_sheet',
                    contentKind: 'link',
                    status: shared.status,
                  );
                }),
        ),
      ),
    ),
  );
  if (made != false) return;
  if (without != null) return without();
  sayFailed();
}

/// A sheet that a double tap on its button opens and does not close again:
/// the second tap lands on the page behind it.
class OutlastsDoubleTap extends StatefulWidget {
  const OutlastsDoubleTap({super.key, required this.child});

  final Widget child;

  @override
  State<OutlastsDoubleTap> createState() => _OutlastsDoubleTapState();
}

class _OutlastsDoubleTapState extends State<OutlastsDoubleTap> {
  bool _closes = false;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 600), () {
      if (mounted) setState(() => _closes = true);
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      PopScope(canPop: _closes, child: widget.child);
}

/// Bottom sheet that previews a share picture before committing to the native
/// share flow, and makes it first. The image is scrollable so tall cards are
/// fully previewable. It closes with false when there is no picture.
class SharePreviewSheet extends StatefulWidget {
  const SharePreviewSheet({
    super.key,
    required this.draw,
    required this.aspectRatio,
    required this.onShareImage,
    required this.onShareLink,
  });

  /// Makes the picture and saves it. Null when there is none to make.
  final Future<({Uint8List bytes, String path})?> Function(BuildContext context)
  draw;

  /// Of the place kept for the picture.
  final double aspectRatio;
  final Future<void> Function(String path) onShareImage;

  /// Null when no shareable link is available, in which case only the
  /// "Share Image" action is shown.
  final Future<void> Function()? onShareLink;

  @override
  State<SharePreviewSheet> createState() => _SharePreviewSheetState();
}

class _SharePreviewSheetState extends State<SharePreviewSheet> {
  static _SharePreviewSheetState? _last;

  /// Asked of the sheet itself, so that one that went in any way blocks
  /// nothing.
  static bool get isOpen {
    final last = _last;
    return last != null &&
        last.mounted &&
        ModalRoute.of(last.context)?.isCurrent == true;
  }

  ({Uint8List bytes, String path})? _picture;

  @override
  void initState() {
    super.initState();
    _last = this;
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_draw()));
  }

  @override
  void dispose() {
    if (identical(_last, this)) _last = null;
    super.dispose();
  }

  Future<void> _draw() async {
    if (!mounted) return;
    ({Uint8List bytes, String path})? picture;
    try {
      picture = await widget.draw(context);
    } catch (error) {
      debugPrint('The share picture failed: $error');
    }
    // Closed meanwhile, or closing: the reader has left or sent the link.
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    if (picture == null) {
      Navigator.of(context).pop(false);
    } else {
      setState(() => _picture = picture);
    }
  }

  @override
  Widget build(BuildContext context) {
    final picture = _picture;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Handle bar
        Container(
          margin: EdgeInsets.only(top: 10.h, bottom: 12.h),
          width: 36.w,
          height: 3.h,
          decoration: BoxDecoration(
            color: context.colors.textPrimary.withValues(alpha: 0.3),
            borderRadius: BorderRadius.circular(2.br),
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 16.sp),
          child: Row(
            children: [
              Text(
                'Share Preview',
                style: AppTypography.textMdBold.copyWith(
                  color: context.colors.textPrimary,
                ),
              ),
              const Spacer(),
              IconButton(
                icon: Icon(
                  Icons.close,
                  color: context.colors.textPrimaryMuted,
                  size: 20.ic,
                ),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: 16.sp, vertical: 8.h),
            child: Container(
              // A paper card on the paper sheet needs an edge to sit on.
              foregroundDecoration: context.isLightTheme
                  ? BoxDecoration(
                      borderRadius: BorderRadius.circular(12.br),
                      border: Border.all(color: context.colors.divider),
                    )
                  : null,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12.br),
                // The place is kept from the start; a taller picture grows
                // out of it.
                child: AnimatedSize(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: _ReservedAspect(
                    aspectRatio: picture == null
                        ? widget.aspectRatio
                        : shareImageAspectRatio(picture.bytes),
                    // Under the picture too, until it is decoded.
                    child: ColoredBox(
                      color: context.colors.skeleton,
                      child: picture == null
                          ? null
                          // Decoded at the size it is shown (never above the
                          // render's own), not at the full share render's.
                          : LayoutBuilder(
                              builder: (context, constraints) => Image.memory(
                                picture.bytes,
                                fit: BoxFit.fitWidth,
                                width: double.infinity,
                                cacheWidth: constraints.maxWidth.isFinite
                                    ? (constraints.maxWidth *
                                              MediaQuery.devicePixelRatioOf(
                                                context,
                                              ))
                                          .ceil()
                                    : null,
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            16.sp,
            12.h,
            16.sp,
            MediaQuery.of(context).padding.bottom + 16.h,
          ),
          child: SharePreviewActions(
            busy: picture == null,
            onShareImage: () async {
              if (picture == null) return;
              Navigator.of(context).pop();
              await widget.onShareImage(picture.path);
            },
            onShareLink: widget.onShareLink == null
                ? null
                : () async {
                    Navigator.of(context).pop();
                    await widget.onShareLink!();
                  },
          ),
        ),
      ],
    );
  }
}

/// "Share Link" and "Share Image" at the foot of a share preview.
class SharePreviewActions extends StatelessWidget {
  const SharePreviewActions({
    super.key,
    required this.onShareImage,
    required this.onShareLink,
    this.busy = false,
  });

  final Future<void> Function() onShareImage;

  /// Null when there is no link to share.
  final Future<void> Function()? onShareLink;

  /// The picture is being made.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final onShareLink = this.onShareLink;
    return Row(
      children: [
        if (onShareLink != null) ...[
          Expanded(
            child: Builder(
              builder: (buttonContext) => OutlinedButton.icon(
                onPressed: () async {
                  // The iPad popover rises from this button.
                  _rememberSharePreviewOrigin(buttonContext);
                  await onShareLink();
                },
                icon: Icon(Icons.link, size: 18.ic),
                label: const Text('Share Link'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: context.colors.textPrimary,
                  // Paper: a recessed fill with no edge, the secondary the
                  // game share overlay uses, so the row is not an outline
                  // beside a fill. Same box either way; dark keeps its
                  // brand-cyan edge.
                  backgroundColor: context.isLightTheme
                      ? context.colors.surfaceRecessed
                      : null,
                  side: context.isLightTheme
                      ? BorderSide.none
                      : BorderSide(color: context.colors.brand),
                  padding: EdgeInsets.symmetric(vertical: 14.h),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12.br),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(width: 12.w),
        ],
        Expanded(
          child: Builder(
            builder: (buttonContext) => FilledButton.icon(
              onPressed: () async {
                if (busy) return;
                // The iPad popover rises from this button.
                _rememberSharePreviewOrigin(buttonContext);
                await onShareImage();
              },
              icon: busy
                  ? MainButtonSpinner(size: 18.ic)
                  : Icon(Icons.ios_share, size: 18.ic),
              label: const Text('Share Image'),
              style: mainButtonStyle(
                context,
                padding: EdgeInsets.symmetric(horizontal: 18, vertical: 14.h),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Width over height of an encoded share image, read from its header
/// without decoding it: a PNG's IHDR (every share render is one), else a
/// JPEG's first start-of-frame. Null when neither header is readable.
///
/// The share preview reserves this box before the image decodes, so the
/// sheet opens at its final height instead of growing under the reader's
/// eyes once the picture lands.
double? shareImageAspectRatio(Uint8List bytes) {
  int u16(int at) => (bytes[at] << 8) | bytes[at + 1];
  int u32(int at) =>
      (bytes[at] << 24) |
      (bytes[at + 1] << 16) |
      (bytes[at + 2] << 8) |
      bytes[at + 3];
  double? ratio(int width, int height) =>
      width > 0 && height > 0 ? width / height : null;

  const png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
  if (bytes.length >= 24 &&
      List.generate(8, (i) => bytes[i] == png[i]).every((same) => same)) {
    // Signature, then the IHDR chunk: length, type, width, height.
    return ratio(u32(16), u32(20));
  }
  if (bytes.length >= 4 && bytes[0] == 0xFF && bytes[1] == 0xD8) {
    var at = 2;
    while (at + 9 < bytes.length) {
      if (bytes[at] != 0xFF) return null;
      final marker = bytes[at + 1];
      // Start of frame (baseline, progressive, ...), not DHT/JPG/DAC.
      if (marker >= 0xC0 &&
          marker <= 0xCF &&
          marker != 0xC4 &&
          marker != 0xC8 &&
          marker != 0xCC) {
        return ratio(u16(at + 7), u16(at + 5));
      }
      at += 2 + u16(at + 2);
    }
  }
  return null;
}

/// [child] in a box of [aspectRatio], or as it lays itself out when that is
/// unknown.
class _ReservedAspect extends StatelessWidget {
  const _ReservedAspect({required this.aspectRatio, required this.child});

  final double? aspectRatio;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ratio = aspectRatio;
    if (ratio == null) return child;
    return AspectRatio(aspectRatio: ratio, child: child);
  }
}
