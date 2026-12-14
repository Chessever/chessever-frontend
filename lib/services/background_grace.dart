import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Off with `--dart-define=CHESSEVER_BACKGROUND_GRACE=false`.
const bool kBackgroundGraceEnabled = bool.fromEnvironment(
  'CHESSEVER_BACKGROUND_GRACE',
  defaultValue: true,
);

/// The first native build whose AppDelegate answers
/// `com.chessever/background_grace` (40.5.16+4164). A Shorebird patch
/// running on an older binary has no such channel: the native build
/// number, which a patch cannot change, keeps it from ever being called.
const int kBackgroundGraceFirstBuild = 4164;

/// iOS's background grace period (import contract 6.2): when the app
/// leaves the screen with a download running, iOS lends it some time
/// (typically up to about 30 s) to commit the batch in flight, checkpoint
/// and, when the work finishes inside it, notify. iOS still suspends the
/// app after; the download continues from its cursor on the next open.
/// No-op on other platforms, in older binaries, and with the flag off.
class BackgroundGrace {
  BackgroundGrace._();

  /// A fresh gate, for tests.
  @visibleForTesting
  factory BackgroundGrace.test() => BackgroundGrace._();

  static final BackgroundGrace instance = BackgroundGrace._();

  static const _channel = MethodChannel('com.chessever/background_grace');

  bool? _available;
  bool _held = false;
  bool _listening = false;
  final StreamController<void> _expiring = StreamController.broadcast();

  /// Fires when iOS is about to end the grace: checkpoint now.
  Stream<void> get expiring => _expiring.stream;

  bool get held => _held;

  Future<bool> _supported() async {
    if (_available case final known?) return known;
    if (!kBackgroundGraceEnabled ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.iOS) {
      return _available = false;
    }
    try {
      final build = int.tryParse(
        (await PackageInfo.fromPlatform()).buildNumber,
      );
      _available = build != null && build >= kBackgroundGraceFirstBuild;
    } catch (_) {
      _available = false;
    }
    return _available!;
  }

  /// Asks iOS for the grace. True when it was granted (or already held).
  Future<bool> begin() async {
    if (_held) return true;
    if (!await _supported()) return false;
    if (!_listening) {
      _listening = true;
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'expiring') {
          _held = false;
          _expiring.add(null);
        }
        return null;
      });
    }
    try {
      _held = await _channel.invokeMethod<bool>('begin') ?? false;
    } on MissingPluginException {
      // A binary without the channel: never asked again.
      _available = false;
      _held = false;
    } catch (error) {
      debugPrint('[Grace] not granted: $error');
      _held = false;
    }
    return _held;
  }

  /// Ends the grace: the work is done, or the app is back on screen.
  Future<void> end() async {
    if (!_held) return;
    _held = false;
    try {
      await _channel.invokeMethod<void>('end');
    } catch (error) {
      debugPrint('[Grace] not ended: $error');
    }
  }
}
