import 'dart:async';
import 'dart:math' as math;

import 'package:chessever2/repository/supabase/player_trophies/player_trophies.dart';
import 'package:chessever2/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever2/screens/player_profile/utils/twic_event_navigation.dart';
import 'package:chessever2/screens/player_profile/widgets/trophy_shelf/trophy_lottie.dart';
import 'package:chessever2/screens/player_profile/widgets/trophy_shelf/trophy_plank.dart';
import 'package:chessever2/screens/webview/app_webview_screen.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/main_button.dart';
import 'package:flutter/material.dart';
import 'package:heroine/heroine.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lottie/lottie.dart';
import 'package:motor/motor.dart';

/// Opens the large trophy view with a Heroine flight from the tapped shelf
/// item and a light haptic. The detail plays "celebrate" once, turns under a
/// sideways drag and springs back to the front on release.
Future<void> showTrophyDetail(
  BuildContext context, {
  required PlayerTrophy trophy,
  required String heroTag,
  required String from,
}) {
  final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  HapticFeedbackService.light();
  Telemetry.log(TelemetryEvents.trophyOpened, {
    'kind': trophy.kind.name,
    'tier': trophy.tier.name,
    'place': trophy.place ?? 0,
    'featured': trophy.featured,
    'has_event': trophy.canOpenEvent,
    'from': from,
  });
  return Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: false,
      barrierColor: context.colors.scrim.withValues(alpha: 0.55),
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      transitionDuration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 260),
      reverseTransitionDuration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 220),
      pageBuilder: (routeContext, animation, secondaryAnimation) =>
          TrophyDetailOverlay(trophy: trophy, heroTag: heroTag),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        if (reduceMotion) return child;
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(opacity: curved, child: child);
      },
    ),
  );
}

class TrophyDetailOverlay extends ConsumerStatefulWidget {
  const TrophyDetailOverlay({
    super.key,
    required this.trophy,
    required this.heroTag,
  });

  final PlayerTrophy trophy;
  final String heroTag;

  @override
  ConsumerState<TrophyDetailOverlay> createState() =>
      _TrophyDetailOverlayState();
}

class _TrophyDetailOverlayState extends ConsumerState<TrophyDetailOverlay>
    with TickerProviderStateMixin {
  LottieComposition? _composition;
  TrophyMarkers? _markers;
  AnimationController? _lottieController;
  SingleMotionController? _turnController;
  bool _started = false;
  bool _reduceMotion = false;
  bool _failed = false;
  bool _celebrated = false;
  bool _celebrating = false;
  bool _dragging = false;
  bool _introTurnPlayed = false;
  bool _opening = false;
  int _celebrateRun = 0;
  bool _barrierReady = false;
  Timer? _barrierTimer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _barrierTimer = Timer(const Duration(milliseconds: 350), () {
      if (mounted) setState(() => _barrierReady = true);
    });
    _turnController = SingleMotionController(
      vsync: this,
      motion: const CupertinoMotion.bouncy(),
      initialValue: 0.5,
    )..addListener(_syncTurn);
    final trophy = widget.trophy;
    final cached = TrophyLottieCache.peek(trophy);
    if (cached != null) _applyComposition(cached);
    () async {
      await for (final art in TrophyLottieCache.artFor(trophy)) {
        if (!mounted) return;
        if (identical(art, _composition) && art != null) continue;
        setState(() {
          if (art != null) {
            _applyComposition(art);
          } else if (_composition == null) {
            _failed = true;
          }
        });
      }
    }();
  }

  void _applyComposition(LottieComposition composition) {
    _composition = composition;
    _markers = TrophyMarkers.fromComposition(composition);
    _lottieController ??= AnimationController(vsync: this);
    _lottieController!.duration = composition.duration;
    if (_celebrating) {
      // A remote composition replaced the bundled one mid-celebration. Stop
      // the old run and settle on the new art instead of celebrating twice.
      _celebrateRun++;
      _lottieController!.stop();
      _celebrating = false;
    }
    if (_dragging) {
      _syncTurn();
    } else {
      _lottieController!.value = _markers!.restProgress;
    }
    if (!_celebrated) {
      _celebrated = true;
      if (!_reduceMotion && !_dragging) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _playCelebrate();
        });
      }
    }
  }

  void _syncTurn() {
    final markers = _markers;
    final controller = _lottieController;
    final turn = _turnController;
    if (markers == null || controller == null || turn == null) return;
    final t = turn.value.clamp(0.0, 1.0);
    controller.value =
        markers.turnStart + (markers.turnEnd - markers.turnStart) * t;
  }

  void _playCelebrate() {
    final composition = _composition;
    final markers = _markers;
    final controller = _lottieController;
    if (composition == null ||
        markers == null ||
        controller == null ||
        _reduceMotion ||
        _celebrating ||
        _dragging) {
      return;
    }
    _celebrating = true;
    final run = ++_celebrateRun;
    controller.stop();
    controller.value = markers.celebrateStart;
    controller
        .animateTo(
          markers.celebrateEnd,
          duration: TrophyMarkers.segmentDuration(
            composition,
            markers.celebrateStart,
            markers.celebrateEnd,
          ),
          curve: Curves.easeInOut,
        )
        .whenCompleteOrCancel(() {
          if (run != _celebrateRun) return;
          _celebrating = false;
          if (mounted && !_dragging) {
            _syncTurn();
            _playIntroTurn();
          }
        });
  }

  /// A short automatic quarter turn and back, so it is obvious the trophy can
  /// be turned. Skipped under reduced motion and never repeated.
  void _playIntroTurn() {
    if (_reduceMotion || _dragging || _introTurnPlayed) return;
    final turn = _turnController;
    if (turn == null) return;
    _introTurnPlayed = true;
    () async {
      try {
        await turn.animateTo(0.75).orCancel;
        if (!mounted || _dragging || _reduceMotion) return;
        await turn.animateTo(0.5).orCancel;
      } on TickerCanceled {
        // A drag took over or the detail closed mid-turn.
      }
    }();
  }

  void _onDragStart(DragStartDetails _) {
    _celebrateRun++;
    _lottieController?.stop();
    _celebrating = false;
    _turnController?.stop(canceled: true);
    _dragging = true;
  }

  /// The handle promises it: a pull down closes the sheet.
  void _onPullEnd(DragEndDetails details) {
    if ((details.primaryVelocity ?? 0) > 250) {
      unawaited(Navigator.of(context).maybePop());
    }
  }

  double _dragSpan(BuildContext context) =>
      math.max(140.0, MediaQuery.sizeOf(context).width * 0.55);

  void _onDragUpdate(DragUpdateDetails details) {
    final turn = _turnController;
    if (turn == null) return;
    final delta = (details.primaryDelta ?? 0) / _dragSpan(context);
    turn.value = (turn.value + delta).clamp(0.0, 1.0);
    _syncTurn();
  }

  void _onDragEnd([DragEndDetails? details]) {
    _dragging = false;
    final turn = _turnController;
    if (turn == null) return;
    if (_reduceMotion) {
      turn.value = 0.5;
      _syncTurn();
      return;
    }
    final velocity = (details?.primaryVelocity ?? 0) / _dragSpan(context);
    turn.animateTo(0.5, withVelocity: velocity.clamp(-4.0, 4.0));
  }

  @override
  void dispose() {
    _barrierTimer?.cancel();
    _lottieController?.dispose();
    _turnController?.dispose();
    super.dispose();
  }

  Widget _buildArt(double width, double height) {
    final composition = _composition;
    final controller = _lottieController;
    if (composition != null && controller != null) {
      return TrophyLottieFrame(
        composition: composition,
        progress: controller,
        width: width,
        height: height,
      );
    }
    if (_failed) {
      return TrophyArtFallback(
        trophy: widget.trophy,
        width: width,
        height: height,
      );
    }
    return SizedBox(width: width, height: height);
  }

  Widget _buildStage(BuildContext context, double artWidth, double artHeight) {
    const groundHeight = 20.0;
    final overlap = artHeight * TrophyPlankPainter.artBaseInsetFraction;
    final groundWidth = artWidth * 0.82;
    final shadowColor = Colors.black.withValues(
      alpha: context.isLightTheme ? 0.28 : 0.55,
    );
    return SizedBox(
      width: artWidth,
      height: artHeight + groundHeight - overlap,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.bottomCenter,
        children: [
          Positioned(
            bottom: 0,
            child: CustomPaint(
              size: Size(groundWidth, groundHeight),
              painter: TrophyPlankPainter(isLight: context.isLightTheme),
            ),
          ),
          Positioned(
            bottom: groundHeight - 9,
            child: IgnorePointer(
              child: Container(
                width: artWidth * 0.56,
                height: 10,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.all(
                    Radius.elliptical(artWidth * 0.28, 5),
                  ),
                  gradient: RadialGradient(
                    colors: [shadowColor, shadowColor.withValues(alpha: 0)],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            bottom: groundHeight - overlap,
            child: Heroine(
              tag: widget.heroTag,
              motion: _reduceMotion
                  ? const Motion.none()
                  : const CupertinoMotion.bouncy(),
              flightShuttleBuilder: const FadeShuttleBuilder(),
              child: _buildArt(artWidth, artHeight),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _handleOpenEvent(BuildContext context) async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      await _openEvent(context);
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _openEvent(BuildContext context) async {
    final trophy = widget.trophy;
    final event = trophy.event;
    final target = event.hasBroadcastOrTour
        ? (event.broadcastId != null ? 'broadcast' : 'tour')
        : 'url';
    Telemetry.log(TelemetryEvents.trophyEventOpened, {
      'kind': trophy.kind.name,
      'tier': trophy.tier.name,
      'target': target,
    });
    if (event.hasBroadcastOrTour) {
      await openProfileEvent(
        context: context,
        ref: ref,
        dataSource: PlayerProfileDataSource.supabase,
        tourId: event.tourId ?? event.broadcastId ?? '',
        eventName: trophy.title,
        canonicalBroadcastId: event.broadcastId,
        sectionTourId: event.tourId,
      );
      return;
    }
    final url = event.url;
    if (url == null) return;
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return;
    if (!context.mounted) return;
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => AppWebViewScreen(url: uri)));
  }

  @override
  Widget build(BuildContext context) {
    final trophy = widget.trophy;
    final screen = MediaQuery.sizeOf(context);
    final artWidth = ResponsiveHelper.adaptive(
      phone: math.min(220.w, 230.0),
      tablet: 260.0,
    );
    final artHeight = artWidth * 280 / 240;
    final dateText = trophy.eventDate == null
        ? null
        : DateFormat('MMM d, yyyy').format(trophy.eventDate!);
    final metaParts = <String>[
      if (dateText != null) dateText,
      if (trophy.score != null) 'Score ${trophy.score}',
      if (trophy.players != null)
        '${trophy.players} ${trophy.players == 1 ? 'player' : 'players'}',
    ];
    final section = trophy.section;

    return PopScope(
      canPop: _barrierReady,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        extendBody: true,
        body: Material(
          type: MaterialType.transparency,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: ResponsiveHelper.bottomSheetMaxWidth,
                maxHeight: screen.height * 0.9,
              ),
              child: GestureDetector(
                onVerticalDragEnd: _onPullEnd,
                child: Container(
                  decoration: BoxDecoration(
                    color: context.colors.surface,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(22.br),
                    ),
                    border: Border(
                      top: BorderSide(
                        color: context.colors.divider.withValues(alpha: 0.7),
                        width: 1,
                      ),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: context.colors.shadow.withValues(
                          alpha: context.isLightTheme ? 0.18 : 0.45,
                        ),
                        blurRadius: 28,
                        offset: const Offset(0, -8),
                      ),
                    ],
                  ),
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      20.sp,
                      10.sp,
                      20.sp,
                      20.sp + MediaQuery.viewPaddingOf(context).bottom,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        SizedBox(
                          height: math.max(44.0, 36.h),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Container(
                                width: 40.w,
                                height: 4.h,
                                decoration: BoxDecoration(
                                  color: context.colors.divider,
                                  borderRadius: BorderRadius.circular(2.br),
                                ),
                              ),
                              Align(
                                alignment: Alignment.centerRight,
                                child: IconButton(
                                  onPressed: () => Navigator.of(context).pop(),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 44,
                                    minHeight: 44,
                                  ),
                                  iconSize: 22.ic,
                                  icon: const Icon(Icons.close_rounded),
                                  tooltip: 'Close',
                                  color: context.colors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onHorizontalDragStart: _onDragStart,
                          onHorizontalDragUpdate: _onDragUpdate,
                          onHorizontalDragEnd: _onDragEnd,
                          onHorizontalDragCancel: () => _onDragEnd(),
                          child: Semantics(
                            image: true,
                            label: '${trophy.placeLabel}, ${trophy.title}',
                            hint: 'Swipe sideways to turn',
                            excludeSemantics: true,
                            child: _buildStage(context, artWidth, artHeight),
                          ),
                        ),
                        SizedBox(height: 10.h),
                        Builder(
                          builder: (context) {
                            final tierStyle = TrophyTierStyle.of(
                              trophy.tier,
                              isLight: context.isLightTheme,
                            );
                            return Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: 10.w,
                                vertical: 4.h,
                              ),
                              decoration: BoxDecoration(
                                color: tierStyle.badgeFill,
                                borderRadius: BorderRadius.circular(6.br),
                                border: Border.all(
                                  color: tierStyle.badgeBorder,
                                  width: 0.9,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    trophy.kind == PlayerTrophyKind.cup
                                        ? Icons.emoji_events_rounded
                                        : Icons.military_tech_rounded,
                                    size: 14.ic,
                                    color: tierStyle.inkColor,
                                  ),
                                  SizedBox(width: 5.w),
                                  Text(
                                    trophy.detailBadgeLabel,
                                    textAlign: TextAlign.center,
                                    style: AppTypography.textXsBold.copyWith(
                                      color: tierStyle.inkColor,
                                      letterSpacing: 0.2,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                        SizedBox(height: 10.h),
                        Text(
                          trophy.title,
                          textAlign: TextAlign.center,
                          style: AppTypography.textLgBold.copyWith(
                            color: context.colors.textPrimary,
                          ),
                        ),
                        if (section != null) ...[
                          SizedBox(height: 4.h),
                          Text(
                            section,
                            textAlign: TextAlign.center,
                            style: AppTypography.textSmRegular.copyWith(
                              color: context.colors.textSecondary,
                            ),
                          ),
                        ],
                        if (metaParts.isNotEmpty) ...[
                          SizedBox(height: 10.h),
                          Text(
                            metaParts.join(' · '),
                            textAlign: TextAlign.center,
                            style: AppTypography.textSmRegular.copyWith(
                              color: context.colors.textSecondary,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                        if (trophy.canOpenEvent) ...[
                          SizedBox(height: 18.h),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton(
                              onPressed: _opening
                                  ? null
                                  : () => _handleOpenEvent(context),
                              style: mainButtonStyle(context),
                              child: const Text('Open event'),
                            ),
                          ),
                        ],
                      ],
                    ),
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
