import 'dart:async';

import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/popup_glass.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';
import 'package:terminate_restart/terminate_restart.dart';

/// The Shorebird patch dialog. Optional (the default): Update Now / Later.
/// [forced]: a required patch already downloaded (`ShorebirdPatchGate`), with
/// one Restart action, no Later, and no back or barrier dismissal.
///
/// Patches change only the app's Dart code, so the words say "update" and
/// "restart", never a new version or store install (App Store 3.3.2 / 2.5.2).
class ShorebirdUpdateDialog extends StatefulWidget {
  final UpdateStatus initialStatus;
  final bool forced;

  /// Restarts into the patch; false when the platform could not. Defaults to
  /// terminate_restart.
  final Future<bool> Function()? onRestart;

  /// Seconds to an automatic restart, which starts at 0; null for none.
  final ValueListenable<int?>? secondsLeft;

  /// The server's own words, over [forcedBody].
  final String? message;

  /// False on iOS, where the reader opens the app again.
  final bool reopensItself;

  /// The restart did not happen: the process is still here.
  final VoidCallback? onFailed;

  /// Closes the prompt after a restart that did not happen.
  final VoidCallback? onDismiss;

  const ShorebirdUpdateDialog({
    super.key,
    this.initialStatus = UpdateStatus.outdated,
    this.forced = false,
    this.onRestart,
    this.secondsLeft,
    this.message,
    this.reopensItself = true,
    this.onFailed,
    this.onDismiss,
  });

  static const forcedTitle = 'Update Ready';
  static const forcedBody =
      'ChessEver has a small update ready. '
      'It restarts and opens this page again.';
  static const reopenBody =
      'ChessEver has a small update ready. '
      'It closes to finish: open it again and you are up to date.';
  static const closeLabel = 'Close and Update';
  static const continueLabel = 'Not Now';
  static const restartFailedMessage =
      'Close ChessEver and open it again to finish updating.';

  @override
  State<ShorebirdUpdateDialog> createState() => _ShorebirdUpdateDialogState();
}

class _ShorebirdUpdateDialogState extends State<ShorebirdUpdateDialog> {
  // Only the optional flow downloads; a forced dialog never needs it.
  late final _shorebirdCodePush = ShorebirdUpdater();
  late bool _isDownloading;
  late bool _isReadyToRestart;
  bool _restarting = false;
  Timer? _restartWatchdog;
  String? _errorMessage;

  @override
  void dispose() {
    _restartWatchdog?.cancel();
    widget.secondsLeft?.removeListener(_onSecond);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _isDownloading = false;
    _isReadyToRestart = widget.initialStatus == UpdateStatus.restartRequired;
    widget.secondsLeft?.addListener(_onSecond);
  }

  void _onSecond() {
    if (!mounted || _restarting) return;
    if (widget.secondsLeft?.value == 0) {
      unawaited(_restartApp());
    } else {
      setState(() {});
    }
  }

  bool get _canDismiss =>
      widget.forced && widget.onDismiss != null && _errorMessage != null;

  String get _forcedText =>
      widget.message ??
      (widget.reopensItself
          ? ShorebirdUpdateDialog.forcedBody
          : ShorebirdUpdateDialog.reopenBody);

  String get _restartLabel {
    if (!widget.forced) return 'Restart App';
    if (!widget.reopensItself) return ShorebirdUpdateDialog.closeLabel;
    final left = widget.secondsLeft?.value;
    return left == null || left <= 0 || _restarting
        ? 'Restart'
        : 'Restart ($left)';
  }

  Future<void> _downloadUpdate() async {
    setState(() {
      _isDownloading = true;
      _errorMessage = null;
    });

    try {
      if (kDebugMode) {
        await Future.delayed(const Duration(seconds: 2));
      } else {
        await _shorebirdCodePush.update();
      }

      if (mounted) {
        setState(() {
          _isDownloading = false;
          _isReadyToRestart = true;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isDownloading = false;
          _errorMessage = 'Failed to download update. Please try again.';
        });
      }
    }
  }

  Future<void> _restartApp() async {
    if (_restarting) return;
    setState(() {
      _restarting = true;
      _errorMessage = null;
    });
    // Both platforms acknowledge before exiting. A true result alone does
    // not mean we left this process. Never restart again automatically.
    void manualRecovery() {
      if (!mounted) return;
      setState(() {
        _restarting = false;
        _errorMessage = ShorebirdUpdateDialog.restartFailedMessage;
      });
      widget.onFailed?.call();
    }

    final watchdog = Timer(const Duration(seconds: 5), manualRecovery);
    _restartWatchdog = watchdog;
    var restarted = false;
    try {
      final restart = widget.onRestart;
      restarted = restart != null
          ? await restart()
          : await TerminateRestart.instance.restartApp(
              options: const TerminateRestartOptions(terminate: true),
            );
    } catch (_) {
      restarted = false;
    }
    if (!restarted && watchdog.isActive) {
      watchdog.cancel();
      manualRecovery();
    }
  }

  /// Fill of the one action: brand cyan to download, green once the patch
  /// is ready (the deep paper green in light, the bright one in dark).
  Color _actionFill(BuildContext context) {
    final colors = context.colors;
    if (!_isReadyToRestart) return colors.brand;
    return context.isLightTheme ? colors.successStrong : colors.success;
  }

  /// Label ink on [_actionFill]. The old white label read 2.4:1 on cyan and
  /// 3.6:1 on green; these clear AA (dark ink ~6-7:1, paper on the deep
  /// green ~6:1).
  Color _actionInk(BuildContext context) {
    final colors = context.colors;
    return _isReadyToRestart && context.isLightTheme
        ? colors.surface
        : colors.inkOnAccent;
  }

  @override
  Widget build(BuildContext context) {
    // Centred, so the card keeps its own width on the route's full screen.
    return PopScope(
      canPop: !widget.forced,
      child: Center(child: _buildCard(context)),
    );
  }

  Widget _buildCard(BuildContext context) {
    return PopupGlass(
      width: ResponsiveHelper.isTablet ? 400.w : 340.w,
      padding: EdgeInsets.all(24.sp),
      borderRadius: BorderRadius.circular(20.sp),
      tone: context.colors.popup,
      child: _scrollableContent(context),
    );
  }

  Widget _scrollableContent(BuildContext context) {
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Icon
          // A bare mark, no tinted disc behind it; the padding keeps the
          // dialog's rhythm.
          Padding(
            padding: EdgeInsets.all(8.sp),
            child: Icon(
              _isReadyToRestart
                  ? Icons.check_rounded
                  : Icons.system_update_rounded,
              // successStrong is kGreenColor in dark; on paper it deepens.
              color: _isReadyToRestart
                  ? context.colors.successStrong
                  : context.colors.accentText,
              size: 32.sp,
            ),
          ),
          SizedBox(height: 24.h),

          // Title
          Text(
            _isReadyToRestart
                ? ShorebirdUpdateDialog.forcedTitle
                : 'Update Available',
            style: AppTypography.textLgMedium.copyWith(
              color: context.colors.textPrimary,
            ),
            textAlign: TextAlign.center,
          ),
          SizedBox(height: 12.h),

          // Description
          Text(
            widget.forced
                ? _forcedText
                : _isReadyToRestart
                ? 'The update has been downloaded successfully. Restart the app to apply the changes.'
                : 'A new version of ChessEver is available. Update now to get the latest features and improvements.',
            style: AppTypography.textSmRegular.copyWith(
              color: context.colors.textSecondary,
              height: 1.5,
            ),
            textAlign: TextAlign.center,
          ),
          SizedBox(height: 32.h),

          // Error Message
          if (_errorMessage != null)
            Padding(
              padding: EdgeInsets.only(bottom: 16.h),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _errorMessage!,
                  style: AppTypography.textXsRegular.copyWith(
                    color: context.colors.danger,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ),

          // Progress Indicator
          if (_isDownloading)
            Column(
              children: [
                LinearProgressIndicator(
                  backgroundColor: context.colors.surfaceRecessed,
                  // accentText is kPrimaryColor in dark; cyan on the
                  // recessed paper track is ~1.5:1.
                  valueColor: AlwaysStoppedAnimation<Color>(
                    context.colors.accentText,
                  ),
                  borderRadius: BorderRadius.circular(2.sp),
                ),
                SizedBox(height: 12.h),
                Text(
                  'Downloading update...',
                  style: AppTypography.textXsRegular.copyWith(
                    color: context.colors.textSecondary,
                  ),
                ),
              ],
            )
          else
            // Buttons
            Row(
              children: [
                // Later Button
                if ((!_isReadyToRestart && !widget.forced) || _canDismiss)
                  Expanded(
                    child: TextButton(
                      onPressed: _canDismiss
                          ? widget.onDismiss
                          : () => Navigator.of(context).pop(),
                      // A quiet text decline beside the one filled action,
                      // not an outlined twin of it.
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.symmetric(vertical: 12.h),
                        foregroundColor: context.colors.textSecondary,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12.sp),
                        ),
                      ),
                      child: Text(
                        _canDismiss
                            ? ShorebirdUpdateDialog.continueLabel
                            : 'Later',
                        style: AppTypography.textSmMedium.copyWith(
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                if ((!_isReadyToRestart && !widget.forced) || _canDismiss)
                  SizedBox(width: 12.w),

                // Action Button
                Expanded(
                  child: ElevatedButton(
                    onPressed: _restarting
                        ? null
                        : _isReadyToRestart
                        ? _restartApp
                        : _downloadUpdate,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _actionFill(context),
                      foregroundColor: _actionInk(context),
                      // Held while a restart is under way, not greyed out.
                      disabledBackgroundColor: _actionFill(context),
                      disabledForegroundColor: _actionInk(context),
                      padding: EdgeInsets.symmetric(vertical: 12.h),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12.sp),
                      ),
                    ),
                    child: Text(
                      _isReadyToRestart ? _restartLabel : 'Update Now',
                      style: AppTypography.textSmMedium.copyWith(
                        color: _actionInk(context),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
