import 'dart:async';
import 'dart:math' as math;

import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/screens/home/widget/bottom_nav_bar.dart';
import 'package:chessever2/screens/settings/chess_username.dart';
import 'package:chessever2/screens/settings/friend_rewards.dart';
import 'package:chessever2/services/analytics/analytics_service.dart';
import 'package:chessever2/services/deep_link_service.dart';
import 'package:chessever2/services/in_app_messaging/picture.dart';
import 'package:chessever2/services/in_app_messaging/surface.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/png_asset.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/smooth_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:share_plus/share_plus.dart';

/// The year-end referral contest ends with January 4 in UTC, as on
/// chessever.com/referrals/year-end.
final _ends = DateTime.utc(2027, 1, 5);

const _seenKey = 'contest_ad.year_end_2026';

const _hill = AssetImage(PngAsset.contestHill);
const _wordmark = AssetImage(PngAsset.chesseverWordmark);
final _easeOutTween = CurveTween(curve: Curves.easeOut);

/// Shows the contest's full-screen ad, once per phone.
///
/// Only an account that has an invite link sees it, and only on Home with
/// nothing over it: a link, a push, a sheet or an in-app message that came
/// first keeps the screen, and the ad waits for the next launch. So it does
/// when the reader signed up or in during this one, when the link takes too
/// long, or when they went to another section or started to type, because
/// they are busy by then.
Future<void> maybeShowContestAd(BuildContext context, WidgetRef ref) async {
  if (!DateTime.now().toUtc().isBefore(_ends)) return;
  if (inAppMessageRoutes.hadSignIn) return;
  final section = ref.read(selectedBottomNavBarItemProvider);
  final prefs = await SharedPreferencesService.instance.ensureInitialized();
  if (prefs == null || prefs.getBool(_seenKey) == true) return;
  if (FullScreenAds.hadOneToday(prefs)) return;
  if (!context.mounted) return;
  final owner = ref.read(chessUsernameOwnerProvider);
  if (owner == null) return;

  bool isBlockedNow() {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    return ModalRoute.of(context)?.isCurrent != true ||
        ref.read(selectedBottomNavBarItemProvider) != section ||
        View.of(context).viewInsets.bottom > 0 ||
        // Away, or under a system question such as the tracking one.
        (lifecycle != null && lifecycle != AppLifecycleState.resumed) ||
        !inAppMessageRoutes.isPageCurrent ||
        FullScreenAds.hadOneToday(prefs) ||
        DeepLinkService.instance.hadDestination;
  }

  // Run cheap synchronous guards before hitting the network or decoding PNGs.
  if (isBlockedNow()) return;

  // Held while it loads: nothing on Home listens to it.
  final dashboard = ref.listenManual(
    friendDashboardProvider(owner).future,
    (_, _) {},
  );
  final String? code;
  try {
    final data = await dashboard.read().timeout(const Duration(seconds: 5));
    code = data['available'] == false ? null : data['code'] as String?;
  } catch (_) {
    return;
  } finally {
    dashboard.close();
  }
  if (code == null || !context.mounted || isBlockedNow()) return;
  // Its words cannot be read without the hill: no picture, no ad, and it is
  // not marked as seen.
  var drawn = true;
  void failed(Object _, StackTrace? _) => drawn = false;
  await Future.wait([
    precacheImage(_hill, context, onError: failed),
    precacheImage(_wordmark, context, onError: failed),
  ]);
  if (!drawn || !context.mounted || isBlockedNow()) return;

  // Before it opens: an app closed on the ad must not open on it again.
  unawaited(FullScreenAds.remember(prefs));
  await prefs.setBool(_seenKey, true);
  if (!context.mounted) return;
  _track('Shown');
  await showContestAd(context, Uri.https('chessever.com', '/r/$code'));
}

/// A dialog and not a page, so that in-app messages and the guest prompt
/// see something open and wait.
@visibleForTesting
Future<void> showContestAd(BuildContext context, Uri invite) =>
    showGeneralDialog<void>(
      context: context,
      barrierColor: Colors.transparent,
      transitionDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 280),
      transitionBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation.drive(_easeOutTween), child: child),
      pageBuilder: (_, _, _) => ContestAd(invite: invite),
    );

void _track(String action) =>
    AnalyticsService.instance.trackEventDetached('Contest Ad $action');

/// Five lit houses on a snowy hill, one for each prize, and the player at
/// the bottom of it. The art and the prizes are the contest page's.
///
/// The picture and the words on it are laid out once, on a [_width] by
/// [_height] board, and scaled together, so each prize stays beside its
/// house on every screen. The picture is wider than the board: a tablet
/// sees more of the hill. The buttons keep their real size under it.
class ContestAd extends StatelessWidget {
  const ContestAd({super.key, required this.invite});

  final Uri invite;

  static const _width = 430.0;
  static const _height = 932.0;

  /// The picture's width on the board, centred on it.
  static const _pictureWidth = 1350.0;

  /// Where the header starts and the snow ends.
  static const _head = 50.0;
  static const _snowEnd = 806.0;

  static const _sky = Color(0xFF0E171D);
  static const _lamp = Color(0xFFFFD9A0);
  static const _amber = Color(0xFFF2B65C);
  static const _onAmber = Color(0xFF1A1206);
  static const _quiet = Color(0xFFB9C6CF);

  static const _buttonHeight = 56.0;
  static const _rulesHeight = 44.0;
  static const _gap = 8.0;

  void _close(BuildContext context) {
    HapticFeedbackService.navigation();
    _track('Closed');
    Navigator.of(context).pop();
  }

  Future<void> _invite(BuildContext context, BuildContext button) async {
    HapticFeedbackService.buttonPress();
    _track('Invite Tapped');
    final box = button.findRenderObject() as RenderBox?;
    try {
      final result = await Share.share(
        'I use ChessEver to follow live chess tournaments. '
        'Join me here: $invite',
        // Where the sheet points on a tablet.
        sharePositionOrigin: box == null || !box.hasSize
            ? const Rect.fromLTWH(0, 0, 1, 1)
            : box.localToGlobal(Offset.zero) & box.size,
      );
      if (result.status == ShareResultStatus.success && context.mounted) {
        Navigator.of(context).pop();
      }
    } catch (_) {
      // No share menu: they get the link anyway. The ad closes first, because
      // the message shows on the page under it.
      try {
        await Clipboard.setData(ClipboardData(text: '$invite'));
      } catch (_) {
        return;
      }
      if (!context.mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      showAppSnackOn(messenger, 'Invite link copied');
    }
  }

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.viewPaddingOf(context);
    final top = math.max(insets.top - 9, 8.0);
    final bottom = math.max(insets.bottom - 12, 10.0);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Material(
        color: _sky,
        child: LayoutBuilder(
          builder: (context, box) {
            final width = box.maxWidth;
            final controls = _buttonHeight + _rulesHeight + bottom;
            final snow = box.maxHeight - controls - _gap;
            final scale = math.max(
              .1,
              math.min(width / _width, (snow - top) / (_snowEnd - _head)),
            );
            final boardTop = snow - _snowEnd * scale;
            return Stack(
              children: [
                Positioned(
                  left: (width - _pictureWidth * scale) / 2,
                  top: boardTop,
                  width: _pictureWidth * scale,
                  height: _height * scale,
                  child: const Image(
                    image: _hill,
                    fit: BoxFit.fill,
                    filterQuality: FilterQuality.none,
                    excludeFromSemantics: true,
                  ),
                ),
                Positioned(
                  left: (width - _width * scale) / 2,
                  top: boardTop,
                  width: _width * scale,
                  height: _height * scale,
                  child: const RepaintBoundary(
                    child: FittedBox(
                      fit: BoxFit.fill,
                      child: SizedBox(
                        width: _width,
                        height: _height,
                        child: _Words(),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 14,
                  top: boardTop + 74 * scale - 24,
                  child: IconButton(
                    tooltip: 'Close',
                    onPressed: () => _close(context),
                    style: IconButton.styleFrom(
                      fixedSize: const Size.square(44),
                      backgroundColor: const Color(0x1AFFFFFF),
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.close_rounded, size: 24),
                  ),
                ),
                Positioned(
                  left: 24,
                  right: 24,
                  bottom: bottom,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: MediaQuery.withClampedTextScaling(
                        maxScaleFactor: 1.2,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(
                              height: _buttonHeight,
                              child: Builder(
                                builder: (button) => FilledButton(
                                  onPressed: () => _invite(context, button),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: _amber,
                                    foregroundColor: _onAmber,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    textStyle: AppTypography.textMdBold
                                        .copyWith(fontSize: 18),
                                  ),
                                  child: const Text('Get my invite link'),
                                ),
                              ),
                            ),
                            SizedBox(
                              height: _rulesHeight,
                              child: Center(
                                child: TextButton(
                                  onPressed: () => _showRules(context),
                                  style: TextButton.styleFrom(
                                    foregroundColor: _quiet,
                                    textStyle: AppTypography.textSmRegular
                                        .copyWith(
                                          fontSize: 14,
                                          decoration: TextDecoration.underline,
                                        ),
                                  ),
                                  child: const Text('Contest rules'),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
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

/// Everything written on the picture, in the board's own units.
class _Words extends StatelessWidget {
  const _Words();

  static const _ink = Color(0xFF14212A);

  static const _serif = TextStyle(
    fontFamily: 'InstrumentSerif',
    leadingDistribution: TextLeadingDistribution.even,
  );
  static const _sans = TextStyle(
    fontFamily: 'InterDisplay',
    leadingDistribution: TextLeadingDistribution.even,
  );

  /// The logo as in the app icon and chessever.com's: five joined squares,
  /// the king in the middle one (`BrandMark` draws them apart).
  static const _logo =
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="4 4 24 24">'
      '<path fill="#0fb4e5" d="'
      'M4.5 4H11.5q0.5 0 0.5 0.5V12H4.5q-0.5 0 -0.5 -0.5V4.5'
      'q0 -0.5 0.5 -0.5zM20.5 4H27.5q0.5 0 0.5 0.5V11.5q0 0.5 -0.5 0.5'
      'H20V4.5q0 -0.5 0.5 -0.5zM12 12H20V20H12V12zM4.5 20H12V27.5'
      'q0 0.5 -0.5 0.5H4.5q-0.5 0 -0.5 -0.5V20.5q0 -0.5 0.5 -0.5zM20 20'
      'H27.5q0.5 0 0.5 0.5V27.5q0 0.5 -0.5 0.5H20.5q-0.5 0 -0.5 -0.5V20'
      'zM12 11.3Q12 12 12.7 12H12zM12 12.7Q12 12 11.3 12H12zM20 11.3'
      'Q20 12 19.3 12H20zM20 12.7Q20 12 20.7 12H20zM12 19.3'
      'Q12 20 11.3 20H12zM12 20.7Q12 20 12.7 20H12zM20 19.3'
      'Q20 20 20.7 20H20zM20 20.7Q20 20 19.3 20H20z'
      '"/><path fill="#0e171d" d="'
      'M16 12.783H16.21V13.001H16.367Q16.546 13.001 16.546 13.176'
      'T16.367 13.351H16.21V13.613'
      'C16.525 13.788 16.944 13.875 17.128 13.985'
      'Q17.322 14.094 17.27 14.313'
      'C17.154 14.706 16.787 15.056 16.708 15.419H16.839'
      'Q17.175 15.419 17.175 15.677T16.839 15.93H16.713'
      'C16.708 16.761 16.944 17.46 17.448 18.181L17.416 18.334'
      'C17.731 18.509 17.941 18.728 17.941 18.925'
      'Q17.941 19.222 17.548 19.222H16ZM16 12.783H15.79V13.001H15.633'
      'Q15.454 13.001 15.454 13.176T15.633 13.351H15.79V13.613'
      'C15.475 13.788 15.056 13.875 14.872 13.985'
      'Q14.678 14.094 14.73 14.313'
      'C14.846 14.706 15.213 15.056 15.292 15.419H15.161'
      'Q14.825 15.419 14.825 15.677T15.161 15.93H15.287'
      'C15.292 16.761 15.056 17.46 14.552 18.181L14.584 18.334'
      'C14.269 18.509 14.059 18.728 14.059 18.925'
      'Q14.059 19.222 14.452 19.222H16Z'
      '"/></svg>';

  /// [left] or [right] is the side of the house it stands beside.
  static Widget _prize(
    String place,
    String prize, {
    required double top,
    double? left,
    double? right,
    double size = 34,
  }) => Positioned(
    top: top,
    left: left,
    right: right,
    child: MergeSemantics(
      child: Column(
        crossAxisAlignment: left == null
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          Text(
            place,
            style: _sans.copyWith(
              color: _ink,
              fontSize: 14,
              height: 1.2,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            prize,
            style: _serif.copyWith(
              color: _ink,
              fontSize: size,
              height: .95,
              letterSpacing: -size * .01,
            ),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => MediaQuery.withNoTextScaling(
    child: Stack(
      children: [
        Positioned(
          left: 24,
          top: 56,
          child: Row(
            children: [
              SvgPicture.string(_logo, width: 38, excludeFromSemantics: true),
              const SizedBox(width: 11),
              const Image(
                image: _wordmark,
                width: 128,
                semanticLabel: 'ChessEver',
              ),
            ],
          ),
        ),
        Positioned(
          left: 24,
          top: 108,
          child: Semantics(
            header: true,
            child: Text.rich(
              const TextSpan(
                text: 'Bring friends,\n',
                children: [
                  TextSpan(
                    text: 'win up to a year\nof Premium.',
                    style: TextStyle(
                      color: ContestAd._lamp,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ],
              ),
              style: _serif.copyWith(
                color: Colors.white,
                fontSize: 56,
                height: .96,
                letterSpacing: -.56,
              ),
            ),
          ),
        ),
        Positioned(
          left: 24,
          top: 275,
          child: Text(
            'The five players who bring\nthe most by January 4 win.',
            style: _sans.copyWith(
              color: const Color(0xFFE3EEF4),
              fontSize: 16,
              height: 1.4,
            ),
          ),
        ),
        _prize('1st place', '1 year', top: 362, right: 158, size: 41),
        _prize('2nd', '9 months', top: 447, left: 166),
        _prize('3rd', '6 months', top: 525, right: 156),
        _prize('4th', '3 months', top: 603, left: 146),
        _prize('5th', '1 month', top: 681, right: 160),
        Positioned(
          left: 112,
          top: 757,
          child: Text(
            'You',
            style: _sans.copyWith(
              color: const Color(0xFF003E58),
              fontSize: 17,
              height: 1.2,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );
}

/// The contest page's rules, in the app: Apple asks for them here, with a
/// line that it is not involved (App Review Guideline 5.3.2).
const _rules = [
  (
    'The prizes',
    'Free Premium: 1 year for 1st place, 9 months for 2nd, 6 months for 3rd, '
        '3 months for 4th and 1 month for 5th. We check the results and name '
        'the winners on January 5.',
  ),
  (
    'Who counts',
    'New friends who confirm their account from December 24, 20:37 UTC to the '
        'end of January 4 UTC. Each counts once, and can take a few minutes '
        'to show.',
  ),
  (
    'Whose friend is it',
    'The last invite link your friend used in the 30 days before joining. '
        'With no link, the first email invitation.',
  ),
  ('If two players tie', 'Whoever got there first is ahead.'),
  (
    'Who runs it',
    'ChessEver runs this contest. Apple is not a sponsor and is not involved '
        'in any way.',
  ),
];

Future<void> _showRules(BuildContext context) {
  HapticFeedbackService.navigation();
  _track('Rules Opened');
  return showGlassModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    constraints: BoxConstraints(
      maxWidth: ResponsiveHelper.bottomSheetMaxWidth,
      maxHeight: MediaQuery.sizeOf(context).height * .85,
    ),
    builder: (context) => GlassSheet(
      radius: 20.br,
      tone: context.colors.surface,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20.sp,
          24.sp,
          20.sp,
          20.sp + MediaQuery.viewPaddingOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Contest rules',
                style: AppTypography.textXlBold.copyWith(
                  color: context.colors.textPrimary,
                ),
              ),
            ),
            for (final (title, text) in _rules) ...[
              SizedBox(height: 16.h),
              Text(
                title,
                style: AppTypography.textMdBold.copyWith(
                  color: context.colors.textPrimary,
                ),
              ),
              SizedBox(height: 2.h),
              Text(
                text,
                style: AppTypography.textSmRegular.copyWith(
                  color: context.colors.textSecondary,
                  height: 1.4,
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
