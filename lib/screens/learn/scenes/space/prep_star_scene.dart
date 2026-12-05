import 'dart:math' as math;

import 'package:chessever2/screens/learn/scenes/space/space_scene_kit.dart';
import 'package:chessever2/screens/learn/stage/learn_stage.dart';
import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/my_prep_home_screen.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/my_prep/services/prep_watch.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_common.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_profile_card.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_watch_star.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/alert_dialog/alert_modal.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/popup_glass.dart';
import 'package:chessever2/widgets/segmented_switcher.dart';
import 'package:chessever2/widgets/star_notifications.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Prep's Profiles tab, the real rows: a tap on Hikaru Nakamura's star
/// brings up the real question ("Get notifications for this player?"),
/// Notify me fills the star and the real snack answers; a second tap on the
/// star turns it off again, so the loop ends where it began.
///
/// The profiles are real players on their real public accounts (Nakamura
/// and Caruana on Chess.com, Carlsen's DrNykterstein on Lichess), so the
/// star has new online games to watch and the snack is the one the lesson
/// promises. No rating, game count or photo is shown that the app would
/// have to download: the rows read "Ready to download" with initials.
class LearnPrepStarScene extends LearnLiveScene {
  LearnPrepStarScene();

  final LearnKeyRings _rings = LearnKeyRings();

  static const _star = 'star';
  static const _notify = 'notify';

  static PrepProfile _profile(
    String id,
    String name,
    String country,
    PrepSource source,
    String username, {
    bool watching = false,
  }) => PrepProfile(
    id: id,
    kind: PrepKind.opponent,
    name: name,
    createdAtMs: 0,
    watching: watching,
    accounts: [
      PrepAccount(
        source: source,
        username: username,
        displayName: name,
        title: 'GM',
        country: country,
      ),
    ],
  );

  static final PrepProfile nakamura = _profile(
    'learn-prep-nakamura',
    'Hikaru Nakamura',
    'USA',
    PrepSource.chesscom,
    'Hikaru',
  );
  static final PrepProfile nakamuraStarred = _profile(
    'learn-prep-nakamura-starred',
    'Hikaru Nakamura',
    'USA',
    PrepSource.chesscom,
    'Hikaru',
    watching: true,
  );
  static final List<PrepProfile> _others = [
    _profile(
      'learn-prep-carlsen',
      'Magnus Carlsen',
      'NOR',
      PrepSource.lichess,
      'DrNykterstein',
    ),
    _profile(
      'learn-prep-caruana',
      'Fabiano Caruana',
      'USA',
      PrepSource.chesscom,
      'FabianoCaruana',
    ),
  ];

  /// What the app's snack says once the profile is starred with Notify me
  /// ([togglePrepWatch]).
  static String get snack => prepCanWatch(nakamura)
      ? "We'll tell you when ${nakamura.name} plays new games."
      : "Starred. Add ${nakamura.name}'s Lichess or Chess.com and we'll "
            'tell you when they play new games.';

  // The beats, in loop phase.
  static const double tapStar = 0.13;
  static const double tapNotify = 0.34;
  static const double tapAgain = 0.8;

  /// The question springs up after the first tap and is gone the moment
  /// Notify me is let go (the app pops it with no exit motion).
  static double dialog(double t) {
    if (t < tapStar + 0.03 || t >= tapNotify + 0.05) return 0;
    return Curves.easeOutBack.transform(
      learnSpan(t, tapStar + 0.03, tapStar + 0.11, curve: Curves.linear),
    );
  }

  static bool starred(double t) => t >= tapNotify + 0.05 && t < tapAgain;

  static double toast(double t) =>
      learnSpan(t, 0.41, 0.45) * (1 - learnSpan(t, 0.72, 0.76));

  @override
  double canvasHeight(double width) => width * 0.75;

  @override
  Alignment get focus => Alignment.topCenter;

  @override
  double get stillAt => 0.56;

  @override
  List<Override> get overrides => [
    for (final p in [nakamura, nakamuraStarred, ..._others])
      prepProfileProvider(p.id).overrideWith((ref) => p),
    prepSyncProvider.overrideWith((ref) => PrepSyncController(ref)),
  ];

  @override
  Widget build(BuildContext context, LearnSceneDriver driver) =>
      _PrepStarStage(driver: driver, rings: _rings, others: _others);

  @override
  LearnHand hand(double t, LearnFinder find) {
    final ring = _rings.of(find);
    if (ring == null) return LearnHand.none;
    final star = find.rect(ring[_star]);
    if (star == null) return LearnHand.none;
    final notify = find.rect(ring[_notify])?.center ?? star.center;
    final shown =
        learnSpan(t, 0.03, 0.08) * (1 - learnSpan(t, 0.42, 0.48)) +
        learnSpan(t, 0.64, 0.7) * (1 - learnSpan(t, 0.86, 0.92));
    if (shown <= 0) return LearnHand.none;
    final at = t < 0.5
        ? learnPathAt(t, [(0.18, star.center), (0.29, notify)])
        : star.center;
    final presses = [tapStar, tapNotify, tapAgain];
    return LearnHand([
      LearnTouch(
        at: at,
        shown: shown,
        down: learnPressed(t, presses) ? 1 : 0,
        taps: learnTicks(t, presses),
      ),
    ]);
  }
}

class _PrepStarStage extends StatefulWidget {
  const _PrepStarStage({
    required this.driver,
    required this.rings,
    required this.others,
  });

  final LearnSceneDriver driver;
  final LearnKeyRings rings;
  final List<PrepProfile> others;

  @override
  State<_PrepStarStage> createState() => _PrepStarStageState();
}

class _PrepStarStageState extends State<_PrepStarStage> {
  final LearnKeyRing _ring = LearnKeyRing();
  late final LearnFollow _dialog = LearnFollow(
    widget.driver.t,
    LearnPrepStarScene.dialog,
  );
  late final LearnFollow _toast = LearnFollow(
    widget.driver.t,
    LearnPrepStarScene.toast,
  );
  final ValueNotifier<bool> _starred = ValueNotifier(false);
  final ValueNotifier<String?> _pressed = ValueNotifier(null);

  @override
  void initState() {
    super.initState();
    widget.rings.add(_ring);
    widget.driver.t.addListener(_beat);
    _beat();
  }

  void _beat() {
    final t = widget.driver.t.value;
    _starred.value = LearnPrepStarScene.starred(t);
    final p = LearnPrepStarScene.tapNotify;
    _pressed.value = t >= p && t < p + 0.05
        ? SmoothConfirmCard.confirmButton
        : null;
  }

  @override
  void dispose() {
    widget.driver.t.removeListener(_beat);
    widget.rings.remove(_ring);
    _dialog.dispose();
    _toast.dispose();
    _starred.dispose();
    _pressed.dispose();
    super.dispose();
  }

  Widget _row(PrepProfile profile, Widget action) => Padding(
    padding: EdgeInsets.symmetric(
      horizontal: ResponsiveHelper.adaptive(phone: 16.w, tablet: 24.w),
    ),
    // The Profiles tab's row: one rule under each profile, the card ending
    // in its sources' chevron and its star.
    child: DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.colors.divider)),
      ),
      child: PrepProfileCard(
        profile: profile,
        action: action,
        expanded: false,
        onExpand: () {},
        onTap: () {},
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final profile = LearnPrepStarScene.nakamura;
    final width = MediaQuery.sizeOf(context).width;
    final snackWidth = width < 560 ? null : math.min(520.0, width - 96);
    return PopupGlassNoFrost(
      child: ColoredBox(
        key: _ring.root,
        color: context.colors.background,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // A larger text size grows the rows past the frame; the page
            // just runs on below it, as the real list would.
            SingleChildScrollView(
              primary: false,
              physics: const NeverScrollableScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(height: 12.h),
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: ResponsiveHelper.adaptive(
                        phone: 20.sp,
                        tablet: 32.sp,
                      ),
                    ),
                    child: SegmentedSwitcher(
                      height: prepSegmentHeight(context),
                      options: MyPrepHomeScreen.tabs,
                      initialSelection: MyPrepHomeScreen.profilesTab,
                      currentSelection: MyPrepHomeScreen.profilesTab,
                      onSelectionChanged: (_) {},
                    ),
                  ),
                  SizedBox(height: 8.h),
                  _row(
                    profile,
                    KeyedSubtree(
                      key: _ring[LearnPrepStarScene._star],
                      child: ValueListenableBuilder<bool>(
                        valueListenable: _starred,
                        builder: (context, on, _) => PrepWatchStar(
                          profileId: on
                              ? LearnPrepStarScene.nakamuraStarred.id
                              : profile.id,
                        ),
                      ),
                    ),
                  ),
                  for (final p in widget.others)
                    _row(p, PrepWatchStar(profileId: p.id)),
                ],
              ),
            ),
            // The snack, where the app floats it.
            Positioned(
              left: snackWidth == null ? 12.sp : (width - snackWidth) / 2,
              right: snackWidth == null ? 12.sp : (width - snackWidth) / 2,
              bottom: 12.sp,
              child: ValueListenableBuilder<double>(
                valueListenable: _toast,
                builder: (context, shown, child) => shown <= 0
                    ? const SizedBox.shrink()
                    : Opacity(
                        opacity: shown,
                        child: Transform.translate(
                          offset: Offset(0, 12 * (1 - shown)),
                          child: child,
                        ),
                      ),
                // Mounted afresh each loop; its drain empties while shown.
                child: AppSnackCapsule(
                  message: LearnPrepStarScene.snack,
                  life: kLearnLoop * (0.76 - 0.41),
                ),
              ),
            ),
            // The question, opening as the app's dialog does.
            Positioned.fill(
              child: ValueListenableBuilder<double>(
                valueListenable: _dialog,
                builder: (context, progress, child) => progress <= 0
                    ? const SizedBox.shrink()
                    : SmoothAlertFrame(progress: progress, child: child!),
                child: SmoothConfirmCard(
                  title:
                      'Get notifications for this '
                      '${StarNotificationSubject.player.name}?',
                  confirmText: 'Notify me',
                  cancelText: 'Just star',
                  onConfirm: () {},
                  onCancel: () {},
                  pressed: _pressed,
                  confirmKey: _ring[LearnPrepStarScene._notify],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
