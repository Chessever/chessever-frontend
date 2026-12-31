import 'package:chessever2/utils/share_card.dart' show shareScreenBottomOrigin;
import 'package:flutter/widgets.dart';
import 'package:share_plus/share_plus.dart';
// share_plus keeps the setter of its implementation in this package.
// ignore: depend_on_referenced_packages
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';

/// Every share of the app, with an anchor iOS accepts.
///
/// Where iOS shows the share sheet as a popover it refuses an anchor that is
/// missing or reaches out of the screen: nothing opens then. A row that is
/// half scrolled away, or a card taller than the screen, is such an anchor.
class AnchoredSharePlatform extends SharePlatform {
  AnchoredSharePlatform(this._share);

  final SharePlatform _share;

  /// Once, before the first share.
  static void install() {
    final current = SharePlatform.instance;
    if (current is! AnchoredSharePlatform) {
      SharePlatform.instance = AnchoredSharePlatform(current);
    }
  }

  @override
  Future<ShareResult> shareUri(Uri uri, {Rect? sharePositionOrigin}) =>
      _share.shareUri(
        uri,
        sharePositionOrigin: shareAnchorOnScreen(sharePositionOrigin),
      );

  @override
  Future<ShareResult> share(
    String text, {
    String? subject,
    Rect? sharePositionOrigin,
  }) => _share.share(
    text,
    subject: subject,
    sharePositionOrigin: shareAnchorOnScreen(sharePositionOrigin),
  );

  @override
  Future<ShareResult> shareXFiles(
    List<XFile> files, {
    String? subject,
    String? text,
    Rect? sharePositionOrigin,
    List<String>? fileNameOverrides,
  }) => _share.shareXFiles(
    files,
    subject: subject,
    text: text,
    sharePositionOrigin: shareAnchorOnScreen(sharePositionOrigin),
    fileNameOverrides: fileNameOverrides,
  );
}

/// The part of [anchor] that is on the screen, or the bottom centre of the
/// screen when none of it is.
Rect shareAnchorOnScreen(Rect? anchor) {
  final view = WidgetsBinding.instance.platformDispatcher.implicitView;
  if (anchor == null || !anchor.isFinite || view == null) {
    return shareScreenBottomOrigin();
  }
  final seen = anchor.intersect(
    Offset.zero & (view.physicalSize / view.devicePixelRatio),
  );
  return seen.isEmpty ? shareScreenBottomOrigin() : seen;
}
