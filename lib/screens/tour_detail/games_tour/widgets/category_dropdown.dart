import 'package:chessever2/widgets/page_float.dart';
import 'package:chessever2/widgets/window_metrics_dismissal.dart';
import 'dart:async';
import 'dart:math' as math;
import 'package:collection/collection.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_category.dart';
import 'package:chessever2/screens/tour_detail/combined/combined_category_actions.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';
import 'package:chessever2/screens/library/widgets/library_context_menu.dart';
import 'package:chessever2/screens/library/widgets/menu_preview_surface.dart';
import 'package:chessever2/screens/tour_detail/games_tour/providers/games_tour_scroll_provider.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/round_space_shortcut.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/screens/tour_detail/what_to_watch/what_to_watch_provider.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/device_graphics_tier.dart';
import 'package:chessever2/widgets/glass_dropdown.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/tablet_safe_menu.dart';
import 'package:chessever2/utils/text_scale.dart';
import 'package:chessever2/widgets/skeleton_widget.dart';
import 'package:chessever2/widgets/space_shortcut_drafts.dart';
import 'package:clarity_flutter/clarity_flutter.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:motor/motor.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

/// Marks the dropdown's open and close path on the session recording, so a
/// report of "the chip ignores my taps" names the step that swallowed it.
/// Observability only: it must never stop the dropdown from working.
void _traceDropdown(String step) {
  try {
    Clarity.sendCustomEvent('category_dropdown_$step');
  } catch (_) {}
}

/// Scroll to a specific round from widget context (ensures correct ProviderScope)
void scrollToRoundFromTournamentContext(WidgetRef ref, String roundId) {
  final scopeId = ref.read(gamesTourScrollScopeProvider);
  final scrollNotifier = ref.read(gamesTourScrollProvider(scopeId).notifier);
  final controller = scrollNotifier.scrollController;

  // A filter over the boards (what to watch) that leaves none of this round
  // goes first, so there is a place to scroll to.
  pickRoundUnderWatch(ref.read, roundId);

  // Calculate the index using the app bar provider
  final itemIndex = ref
      .read(gamesAppBarProvider.notifier)
      .calculateRoundIndex(roundId);

  debugPrint(
    '🎯 Widget scroll - scopeId: $scopeId, roundId: $roundId, index: $itemIndex, attached: ${controller.isAttached}',
  );

  if (itemIndex < 0) {
    debugPrint('❌ Widget scroll - round not found in visible rounds');
    return;
  }

  // Mark that we're doing a programmatic scroll
  scrollNotifier.startProgrammaticScroll(targetRoundId: roundId);

  // Use post-frame callback to ensure the widget tree is ready
  WidgetsBinding.instance.addPostFrameCallback((_) {
    // Retry a few times in case controller isn't attached yet
    _attemptScroll(controller, scrollNotifier, itemIndex, roundId, 0);
  });
}

/// Attempt to scroll with retries
void _attemptScroll(
  ItemScrollController controller,
  dynamic scrollNotifier,
  int itemIndex,
  String roundId,
  int attempt,
) {
  const maxAttempts = 5;
  const retryDelay = Duration(milliseconds: 100);

  if (controller.isAttached) {
    try {
      controller.jumpTo(index: itemIndex, alignment: 0.0);
      debugPrint('✅ Widget scroll - jumpTo completed (attempt: $attempt)');
    } catch (e) {
      debugPrint('❌ Widget scroll - jumpTo failed: $e');
    }
    scrollNotifier.endProgrammaticScroll();
  } else if (attempt < maxAttempts) {
    debugPrint(
      '⏳ Widget scroll - controller not attached, retrying (attempt: ${attempt + 1})',
    );
    Future.delayed(retryDelay, () {
      _attemptScroll(
        controller,
        scrollNotifier,
        itemIndex,
        roundId,
        attempt + 1,
      );
    });
  } else {
    debugPrint('❌ Widget scroll - gave up after $maxAttempts attempts');
    scrollNotifier.endProgrammaticScroll();
  }
}

/// Only a real multi-category event repeats its own name across rows. On a
/// single-category event the chip is the only title in the app bar, so
/// stripping the parent would delete the event name from the screen entirely.
Map<String, String> _pickerLabels(
  List<TourModel> categories,
  List<TourModel> tours,
  String? groupName,
) => categoryPickerLabels(
  categories,
  groupName: tours.length > 1 ? groupName : null,
);

/// A beautiful stadium-chip style combo dropdown with glass morphism effects.
/// Single vertical ListView with expandable categories containing nested rounds.
/// Tapping a category or round immediately switches to it (no Save button).
class CategoryDropdown extends ConsumerWidget {
  const CategoryDropdown({super.key, this.constrainWidth = true, this.title});

  final bool constrainWidth;

  /// Shown on the chip in place of the category, on up to two lines: the
  /// event's name before it starts, when no category has a game to show. The
  /// menu is the same.
  final String? title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tourDetailAsync = ref.watch(tourDetailScreenProvider);
    final roundsAsync = ref.watch(gamesAppBarProvider);
    final groupName = ref.watch(
      selectedBroadcastModelProvider.select((broadcast) => broadcast?.name),
    );
    // Combined changes Games, Standings and Players. About and Bracket keep
    // naming the real category they describe, even while those are combined.
    final combinedSelected = ref.watch(combinedTabActiveProvider);

    // Two lines need the same room on a short screen, where 38.h shrinks.
    final height = title == null ? 38.h : math.max(38.h, 40.0);
    return SizedBox(
      height: context.textExtent(height),
      child: tourDetailAsync.when(
        data: (tourData) {
          if (tourData.tours.isEmpty) {
            return const SizedBox.shrink();
          }

          // An organizer's own Combined section stays out of the picker.
          final categories = visibleEventCategories(tourData.tours);

          // Find selected tour/category
          final selectedTour = categories.firstWhere(
            (t) => t.tour.id == tourData.aboutTourModel.id,
            orElse: () => categories.first,
          );

          // Get rounds data
          final rounds = roundsAsync.valueOrNull?.gamesAppBarModels ?? [];
          final selectedRoundId = roundsAsync.valueOrNull?.selectedId;
          final selectedRound = rounds.isNotEmpty && selectedRoundId != null
              ? rounds.firstWhere(
                  (r) => r.id == selectedRoundId,
                  orElse: () => rounds.first,
                )
              : null;

          return _CategoryDropdownContent(
            categories: categories,
            selectedCategory: selectedTour,
            rounds: rounds,
            selectedRound: selectedRound,
            labels: _pickerLabels(categories, tourData.tours, groupName),
            title: title,
            constrainWidth: constrainWidth,
            combinedSelected: combinedSelected,
            onCombinedSelected: () {
              final groupId = ref.read(combinedCategoryGroupIdProvider);
              if (groupId == null) return;
              // The chip outlives the dropdown, so the Premium gate and the
              // switch that follows it have a live context to land on.
              unawaited(
                openCombinedCategory(
                  context,
                  groupId: groupId,
                  returnTo: 'tournament_detail/games',
                ),
              );
            },
            onCategoryChanged: (category) {
              Telemetry.log(TelemetryEvents.listFilterChanged, {
                'list': 'event_games',
                'filter_key': 'category',
                'event_id': category.tour.id,
              });
              _leaveCombined(ref);
              ref
                  .read(tourDetailScreenProvider.notifier)
                  .updateSelection(category.tour.id);
            },
            onRoundChanged: (round) {
              Telemetry.log(TelemetryEvents.roundChanged, {
                'round_id': round.id,
                'round_status': round.roundStatus.name,
                'is_live_round': round.roundStatus == RoundStatus.live,
                'method': 'dropdown',
              });
              _leaveCombined(ref);
              // Select the round in the provider
              ref.read(gamesAppBarProvider.notifier).select(round);
              // Also trigger scroll directly from widget context (has correct scope)
              scrollToRoundFromTournamentContext(ref, round.id);
            },
          );
        },
        error: (e, _) => Center(
          child: Text(
            'Error',
            style: AppTypography.textXsRegular.copyWith(
              color: context.colors.textPrimaryMuted,
            ),
          ),
        ),
        loading: () => SkeletonWidget(
          child: _StadiumChipButton(
            label: 'Loading...',
            isOpen: false,
            onTap: () {},
            showChevron: false,
            constrainWidth: constrainWidth,
          ),
        ),
      ),
    );
  }

  /// Picking a real category or one of its rounds leaves Combined, on every
  /// tab: what the reader picked by hand stays picked on the next one too.
  void _leaveCombined(WidgetRef ref) {
    if (!ref.read(combinedCategorySelectedProvider)) return;
    final groupId = ref.read(combinedCategoryGroupIdProvider);
    if (groupId == null) return;
    unawaited(closeCombinedCategory(ref, groupId));
  }
}

class _CategoryDropdownContent extends HookConsumerWidget {
  final List<TourModel> categories;
  final TourModel selectedCategory;
  final List<GamesAppBarModel> rounds;
  final GamesAppBarModel? selectedRound;

  /// Each category's name in the menu, by tour id.
  final Map<String, String> labels;
  final String? title;
  final bool constrainWidth;

  /// The Games tab is showing every category at once.
  final bool combinedSelected;
  final VoidCallback onCombinedSelected;
  final ValueChanged<TourModel> onCategoryChanged;
  final ValueChanged<GamesAppBarModel> onRoundChanged;

  const _CategoryDropdownContent({
    required this.categories,
    required this.selectedCategory,
    required this.rounds,
    required this.selectedRound,
    required this.labels,
    required this.title,
    required this.constrainWidth,
    required this.combinedSelected,
    required this.onCombinedSelected,
    required this.onCategoryChanged,
    required this.onRoundChanged,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isOpen = useState(false);
    // The open panel's overlay entry. Only this widget inserts and removes
    // it, so the chip never waits on a listener to close it.
    final entry = useRef<_OpenPanel?>(null);
    final float = useRef<PageFloat?>(null);
    // Panels folding shut after a close: each takes itself away when its
    // fold is done, or with the chip if the chip leaves first.
    final folding = useRef<Set<_OpenPanel>>(<_OpenPanel>{});

    void release() {
      entry.value = null;
      float.value?.end();
      float.value = null;
      if (ResponsiveHelper.isTablet) {
        TabletPopupState.markClosed();
      }
    }

    void drop(_OpenPanel panel) {
      if (identical(entry.value, panel)) release();
      folding.value.remove(panel);
      panel.dispose();
    }

    // Leaving the screen with the panel open takes the panel (and any still
    // folding) with it, at once. It must not write [isOpen]: this element is
    // being unmounted.
    useEffect(
      () => () {
        final current = entry.value;
        if (current != null) drop(current);
        for (final panel in folding.value.toList()) {
          drop(panel);
        }
      },
      const [],
    );

    final hasMultipleOptions = categories.length > 1 || rounds.length > 1;

    /// Folds the panel shut into the chip; the chip turns closed at once and
    /// the page under the folding panel already takes taps. [instant] takes
    /// it away in this frame instead: a route is about to open (the paywall,
    /// a focus menu), and an overlay entry left folding would sit above it,
    /// or the window changed and the panel no longer hangs from the chip.
    void closeDropdown({bool instant = false}) {
      final current = entry.value;
      if (current != null) {
        release();
        if (instant) {
          drop(current);
        } else {
          folding.value.add(current);
          current.fold();
        }
      }
      if (isOpen.value) isOpen.value = false;
    }

    void openDropdown() {
      ref.read(tourDetailScreenProvider.notifier).checkCategoriesForPicker();
      if (!hasMultipleOptions || entry.value != null) return;
      // A panel still folding from the last close gives way to the new one.
      for (final panel in folding.value.toList()) {
        drop(panel);
      }

      HapticFeedbackService.selection();
      _traceDropdown('open_requested');
      // The panel goes in now, in the frame the chip turns open, not one
      // frame later: the chip is laid out, so it can be measured here.
      final panel = _showOverlay(
        context: context,
        close: closeDropdown,
        onFolded: (panel) => drop(panel),
        ref: ref,
      );
      if (panel != null) {
        entry.value = panel;
        float.value = PageFloat(
          context,
          onBack: closeDropdown,
          onLeft: () => closeDropdown(instant: true),
        );
        isOpen.value = true;
      }
    }

    return _StadiumChipButton(
      label:
          title ??
          (combinedSelected
              ? kCombinedCategoryLabel
              : labels[selectedCategory.tour.id] ?? selectedCategory.tour.name),
      twoLines: title != null,
      isOpen: isOpen.value,
      showChevron: hasMultipleOptions,
      constrainWidth: constrainWidth,
      onTap: () {
        if (isOpen.value) {
          _traceDropdown('closed_by_chip');
          closeDropdown();
        } else {
          openDropdown();
        }
      },
    );
  }

  /// Long-press on a round row: the row lifts into the shared focus menu to
  /// jump to that round or pin it into My Space.
  ///
  /// The menu is a route, and this dropdown is a bare overlay entry that the
  /// route would otherwise fight for the top of the stack, so the dropdown
  /// steps aside in the same frame the menu takes over. The row is measured
  /// before that, so the lifted copy still lands exactly where it was.
  void _showRoundMenu({
    required BuildContext chipContext,
    required BuildContext rowContext,
    required WidgetBuilder preview,
    required GamesAppBarModel round,
    required WidgetRef ref,
    required VoidCallback dismissDropdown,
  }) {
    final draft = currentEventRoundSpaceDraft(ref, round);
    if (draft == null) return;
    void goToRound() {
      HapticFeedbackService.selection();
      onRoundChanged(round);
    }

    final menu = showLibraryContextMenu(
      context: rowContext,
      previewBuilder: preview,
      onPreviewTap: goToRound,
      actions: [
        LibraryMenuAction(
          icon: Icons.arrow_outward_rounded,
          label: 'Go to round',
          onSelected: goToRound,
        ),
        labeledSpaceMenuAction(
          // The app-bar chip outlives the dropdown, so the confirmation snack
          // has a live messenger to land on.
          context: chipContext,
          ref: ref,
          draft: draft,
          addLabel: 'Add round to My Space',
          removeLabel: 'Remove round from My Space',
        ),
      ],
    );
    dismissDropdown();
    unawaited(menu);
  }

  /// Puts the open panel on the overlay under the chip, in this frame.
  /// Returns null when the chip cannot be measured (it is leaving).
  _OpenPanel? _showOverlay({
    required BuildContext context,
    required void Function({bool instant}) close,
    required ValueChanged<_OpenPanel> onFolded,
    required WidgetRef ref,
  }) {
    if (!context.mounted) {
      _traceDropdown('aborted_unmounted');
      return null;
    }
    final overlay = Overlay.of(context);
    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.hasSize) {
      _traceDropdown('aborted_no_box');
      return null;
    }

    // Track when opened for tablet phantom tap protection
    final openedAt = DateTime.now();
    if (ResponsiveHelper.isTablet) {
      TabletPopupState.markOpen();
    }

    final size = renderBox.size;
    final overlayBox = overlay.context.findRenderObject() as RenderBox;
    final offset = overlayBox.globalToLocal(
      renderBox.localToGlobal(Offset.zero),
    );
    final screenSize = MediaQuery.of(context).size;
    final availableHeight =
        (screenSize.height - offset.dy - size.height - 32.sp).clamp(
          0.0,
          double.infinity,
        );

    final closing = ValueNotifier<bool>(false);
    late final _OpenPanel panel;
    // The builder's own context is not used: `context` below stays the
    // chip's, which outlives the panel (the focus menu's snack lands there).
    final overlayEntry = OverlayEntry(
      builder: (_) => WindowMetricsDismissal(
        onChanged: () {
          _traceDropdown('closed_by_window_resize');
          close(instant: true);
        },
        child: _DropdownOverlay(
          closing: closing,
          onFolded: () => onFolded(panel),
          triggerSize: size,
          triggerOffset: offset,
          screenWidth: screenSize.width,
          availableHeight: availableHeight,
          categories: categories,
          labels: labels,
          openedAt: openedAt,
          onCategorySelect: (category) {
            HapticFeedbackService.selection();
            onCategoryChanged(category);
            // Close immediately after selection
            close();
          },
          onCategoryChange: (category) {
            // Select category WITHOUT closing dropdown (for expand arrow)
            HapticFeedbackService.selection();
            onCategoryChanged(category);
            // Don't close - let the dropdown stay open to show loaded rounds
          },
          onCombinedSelect: () {
            HapticFeedbackService.selection();
            // Close first, at once: a viewer without Premium gets the
            // paywall next, and it must not open underneath the dropdown
            // (a folding overlay entry would sit above the new route).
            close(instant: true);
            onCombinedSelected();
          },
          onRoundSelect: (round) {
            HapticFeedbackService.selection();
            onRoundChanged(round);
            // Close immediately after selection
            close();
          },
          onDismiss: () {
            _traceDropdown('closed_by_backdrop');
            close();
          },
          onRoundLongPress: (round, rowContext, preview) => _showRoundMenu(
            chipContext: context,
            rowContext: rowContext,
            preview: preview,
            round: round,
            ref: ref,
            dismissDropdown: () => close(instant: true),
          ),
        ),
      ),
    );
    panel = _OpenPanel(overlayEntry, closing);
    overlay.insert(overlayEntry);
    _traceDropdown('shown');
    return panel;
  }
}

/// An open category panel: its overlay entry and the switch that folds it.
class _OpenPanel {
  _OpenPanel(this.entry, this._closing);

  final OverlayEntry entry;
  final ValueNotifier<bool> _closing;
  bool _disposed = false;

  /// Folds the panel shut; it is dropped once the fold is done.
  void fold() {
    if (!_disposed) _closing.value = true;
  }

  /// Takes the panel away now. Removing during a frame defers the overlay's
  /// rebuild to the end of it, so this is safe from a dispose too.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    entry.remove();
    entry.dispose();
    _closing.dispose();
  }
}

/// Stadium-shaped chip button that triggers the dropdown
class _StadiumChipButton extends HookWidget {
  final String label;
  final bool isOpen;
  final bool showChevron;
  final bool constrainWidth;

  /// The label wraps onto a second line instead of scrolling past.
  final bool twoLines;
  final VoidCallback onTap;

  const _StadiumChipButton({
    required this.label,
    required this.isOpen,
    required this.onTap,
    this.showChevron = true,
    this.constrainWidth = true,
    this.twoLines = false,
  });

  @override
  Widget build(BuildContext context) {
    final shimmerController = useAnimationController(
      duration: const Duration(milliseconds: 3000),
    );
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final animateShimmer =
        !isOpen && !disableAnimations && !DeviceGraphicsTier.isLow;

    useEffect(() {
      if (animateShimmer) {
        shimmerController.repeat();
      } else {
        shimmerController.stop();
      }
      return null;
    }, [animateShimmer]);

    final labelStyle = AppTypography.textXsMedium.copyWith(
      color: isOpen ? context.colors.accentText : context.colors.textPrimary,
      letterSpacing: 0.3,
    );
    final chipBg = Color.alphaBlend(
      isOpen
          ? kPrimaryColor.withValues(alpha: 0.15)
          : context.colors.textPrimary.withValues(alpha: 0.06),
      context.colors.background,
    );

    // The shimmer never rests while the menu is closed, so it must cost a
    // repaint and nothing else: the painter listens to the controller itself
    // (no widget rebuild per tick, which used to rebuild the label and
    // re-measure its text every frame), and the boundary keeps the tick from
    // re-recording the app bar around the chip.
    final button = RepaintBoundary(
      child: CustomPaint(
        painter: animateShimmer
            ? _FluidShimmerPainter(
                progress: shimmerController,
                shimmerColor: kPrimaryColor.withValues(alpha: 0.4),
                borderRadius: 12.br,
              )
            : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.symmetric(
            horizontal: 12.sp,
            vertical: twoLines ? 2.sp : 8.sp,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12.br),
            color: isOpen
                ? kPrimaryColor.withValues(alpha: 0.15)
                : context.colors.textPrimary.withValues(alpha: 0.06),
            border: Border.all(
              color: isOpen
                  ? context.colors.accentText.withValues(alpha: 0.4)
                  : context.colors.textPrimary.withValues(alpha: 0.12),
              width: 1.0,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: twoLines
                    ? Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: labelStyle.copyWith(height: 1.25),
                      )
                    : _MarqueeText(
                        text: label,
                        style: labelStyle,
                        continuous: false, // Single cycle for chip button
                        fadeColor: chipBg,
                      ),
              ),
              if (showChevron) ...[
                SizedBox(width: 6.sp),
                AnimatedRotation(
                  turns: isOpen ? 0.5 : 0,
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeOutCubic,
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    color: isOpen
                        ? context.colors.accentText
                        : context.colors.textPrimary.withValues(alpha: 0.7),
                    size: 18.ic,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    // Chip width - wider now that the search icon no longer sits in the app
    // bar, giving the event name more room to breathe.
    final chipMaxWidth = ResponsiveHelper.isTablet ? 480.0 : 260.w;

    return GestureDetector(
      onTap: onTap,
      child: constrainWidth
          ? ConstrainedBox(
              constraints: BoxConstraints(maxWidth: chipMaxWidth),
              child: button,
            )
          : button,
    );
  }
}

class _FluidShimmerPainter extends CustomPainter {
  final Animation<double> progress;
  final Color shimmerColor;
  final double borderRadius;

  _FluidShimmerPainter({
    required this.progress,
    required this.shimmerColor,
    required this.borderRadius,
  }) : super(repaint: progress);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(0, 0, size.width, size.height);
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(borderRadius));

    final sweepAngle = progress.value * 2 * math.pi;

    final gradient = SweepGradient(
      center: Alignment.center,
      startAngle: sweepAngle,
      endAngle: sweepAngle + math.pi * 0.5,
      colors: [
        shimmerColor.withValues(alpha: 0),
        shimmerColor,
        shimmerColor.withValues(alpha: 0),
      ],
      stops: const [0.0, 0.5, 1.0],
    );

    final paint = Paint()
      ..shader = gradient.createShader(rect)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.0);

    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(_FluidShimmerPainter oldDelegate) {
    // Ticks arrive through the repaint listenable, not through a new painter.
    return progress != oldDelegate.progress ||
        shimmerColor != oldDelegate.shimmerColor ||
        borderRadius != oldDelegate.borderRadius;
  }
}

/// Auto-scrolling text widget for long text that doesn't fit.
/// - Forward scroll only (no ping-pong)
/// - Single cycle when [continuous] is false
/// - Continuous forward cycles when [continuous] is true (for open menus)
class _MarqueeText extends HookWidget {
  final String text;
  final TextStyle style;
  final bool continuous;
  final Color? fadeColor;

  const _MarqueeText({
    required this.text,
    required this.style,
    this.continuous = false,
    this.fadeColor,
  });

  @override
  Widget build(BuildContext context) {
    final scrollController = useScrollController();
    final hasCompletedCycle = useRef(false);
    final isDisposed = useRef(false);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    // Cleanup on dispose
    useEffect(() {
      return () {
        isDisposed.value = true;
      };
    }, []);

    // Reset cycle flag when text changes or continuous mode changes
    useEffect(() {
      hasCompletedCycle.value = false;
      if (scrollController.hasClients) {
        scrollController.jumpTo(0);
      }
      return null;
    }, [text, continuous]);

    // Calculate scroll duration based on distance - consistent speed
    Duration getScrollDuration(double distance) {
      // Speed: ~20 pixels per second (very slow, readable)
      const pixelsPerSecond = 20.0;
      final seconds = (distance / pixelsPerSecond).clamp(3.0, 15.0);
      return Duration(milliseconds: (seconds * 1000).round());
    }

    // Animation function - forward only, smooth and slow
    void runAnimation() async {
      if (isDisposed.value) return;
      if (!scrollController.hasClients) return;

      final maxScroll = scrollController.position.maxScrollExtent;
      if (maxScroll <= 0) return;

      // For non-continuous: only run once
      if (!continuous && hasCompletedCycle.value) return;

      // Initial delay - let user see the start
      await Future.delayed(const Duration(seconds: 2));
      if (isDisposed.value || !scrollController.hasClients) return;

      if (continuous) {
        // Continuous mode: loop forever (forward only)
        while (!isDisposed.value && scrollController.hasClients) {
          final currentMax = scrollController.position.maxScrollExtent;
          if (currentMax <= 0) break;

          // Slow, smooth scroll forward - speed based on distance
          try {
            await scrollController.animateTo(
              currentMax,
              duration: getScrollDuration(currentMax),
              curve: Curves.easeInOut,
            );
          } catch (_) {
            break;
          }

          if (isDisposed.value || !scrollController.hasClients) break;

          // Pause at end to read
          await Future.delayed(const Duration(seconds: 2));
          if (isDisposed.value || !scrollController.hasClients) break;

          // Reset to start
          scrollController.jumpTo(0);

          // Pause before next cycle
          await Future.delayed(const Duration(seconds: 1));
        }
      } else {
        // Single cycle mode - same slow timing
        final currentMax = scrollController.position.maxScrollExtent;
        if (currentMax > 0) {
          try {
            // Slow, smooth scroll forward - speed based on distance
            await scrollController.animateTo(
              currentMax,
              duration: getScrollDuration(currentMax),
              curve: Curves.easeInOut,
            );

            if (isDisposed.value || !scrollController.hasClients) return;

            // Pause at end to read
            await Future.delayed(const Duration(seconds: 2));
            if (isDisposed.value || !scrollController.hasClients) return;

            // Reset to start
            scrollController.jumpTo(0);

            hasCompletedCycle.value = true;
          } catch (_) {
            // Animation interrupted
          }
        }
      }
    }

    // Start animation after layout
    useEffect(() {
      if (disableAnimations) return null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (isDisposed.value) return;
        if (!scrollController.hasClients) return;

        final maxScroll = scrollController.position.maxScrollExtent;
        if (maxScroll > 0) {
          runAnimation();
        }
      });
      return null;
    }, [text, continuous, disableAnimations]);

    return LayoutBuilder(
      builder: (context, constraints) {
        // Measure if text overflows
        final textPainter = TextPainter(
          text: TextSpan(text: text, style: style),
          maxLines: 1,
          textDirection: TextDirection.ltr,
          textScaler: context.textScaler,
        )..layout();

        final needsScroll = textPainter.width > constraints.maxWidth;
        textPainter.dispose();

        if (!needsScroll || disableAnimations) {
          // Text fits or reduced motion is active: show normally with ellipsis.
          return Text(
            text,
            style: style,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          );
        }

        // Text overflows: use solid-background LinearGradient edge overlays
        // instead of ShaderMask to avoid offscreen saveLayer allocations.
        final edgeColor = fadeColor ?? context.colors.surface;
        final fadeWidth = math.max(8.0, math.min(14.0, constraints.maxWidth * 0.08));
        return Stack(
          children: [
            SingleChildScrollView(
              controller: scrollController,
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              child: Padding(
                padding: EdgeInsets.only(left: 2.sp, right: 6.sp),
                child: Text(text, style: style, maxLines: 1),
              ),
            ),
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: fadeWidth,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [edgeColor, edgeColor.withValues(alpha: 0)],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              width: fadeWidth,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [edgeColor.withValues(alpha: 0), edgeColor],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Pulsing live indicator dot
class _LiveDot extends HookWidget {
  @override
  Widget build(BuildContext context) {
    final controller = useAnimationController(
      duration: const Duration(milliseconds: 1200),
    );
    final staticDot =
        MediaQuery.disableAnimationsOf(context) || DeviceGraphicsTier.isLow;

    useEffect(() {
      if (!staticDot) {
        controller.repeat();
      } else {
        controller.stop();
      }
      return controller.stop;
    }, [controller, staticDot]);

    if (staticDot) {
      return Container(
        width: 8.sp,
        height: 8.sp,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: context.colors.accentText,
        ),
      );
    }

    // Own layer: the pulse repaints an 8 px dot, not the chip or row around it.
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, child) {
          return Container(
            width: 8.sp,
            height: 8.sp,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: context.colors.accentText.withValues(
                alpha: 1 - controller.value * 0.3,
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The floating dropdown overlay
class _DropdownOverlay extends ConsumerWidget {
  /// Turns true to fold the panel shut; [onFolded] once it has.
  final ValueListenable<bool> closing;
  final VoidCallback onFolded;
  final Size triggerSize;
  final Offset triggerOffset;
  final double screenWidth;
  final double availableHeight;
  final List<TourModel> categories;
  final Map<String, String> labels;
  final DateTime openedAt;
  final ValueChanged<TourModel> onCategorySelect;
  final ValueChanged<TourModel> onCategoryChange; // Select without closing
  final VoidCallback onCombinedSelect;
  final ValueChanged<GamesAppBarModel> onRoundSelect;
  final VoidCallback onDismiss;
  final _RoundLongPress? onRoundLongPress;

  const _DropdownOverlay({
    required this.closing,
    required this.onFolded,
    required this.triggerSize,
    required this.triggerOffset,
    required this.screenWidth,
    required this.availableHeight,
    required this.categories,
    required this.labels,
    required this.openedAt,
    required this.onCategorySelect,
    required this.onCategoryChange,
    required this.onCombinedSelect,
    required this.onRoundSelect,
    required this.onDismiss,
    this.onRoundLongPress,
  });

  /// Check if enough time has passed to allow dismissal (tablet phantom tap protection)
  bool _canDismiss() {
    if (!ResponsiveHelper.isTablet) return true;
    const minOpenDuration = Duration(milliseconds: 600);
    final elapsed = DateTime.now().difference(openedAt);
    return elapsed >= minOpenDuration;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Watch providers directly to get live data when category changes. Only
    // the selected category's id: the rest of the event's data refreshing
    // while the panel is open must not rebuild it.
    final selectedTourId = ref.watch(
      tourDetailScreenProvider.select(
        (async) => async.valueOrNull?.aboutTourModel.id,
      ),
    );
    // A category added, renamed or removed meanwhile shows in the open panel.
    ref.watch(
      tourDetailScreenProvider.select(
        (async) => async.valueOrNull?.tours
            .map((model) => '${model.tour.id}\n${model.tour.name}')
            .join('\n'),
      ),
    );
    final tours = ref.read(tourDetailScreenProvider).valueOrNull?.tours ?? [];
    final categories = tours.isEmpty
        ? this.categories
        : visibleEventCategories(tours);
    final labels = tours.isEmpty
        ? this.labels
        : _pickerLabels(
            categories,
            tours,
            ref.watch(selectedBroadcastModelProvider.select((b) => b?.name)),
          );
    final roundsAsync = ref.watch(gamesAppBarProvider);

    final selectedCategory = selectedTourId != null
        ? (categories.firstWhere(
            (t) => t.tour.id == selectedTourId,
            orElse: () => categories.first,
          ))
        : categories.first;

    final rounds = roundsAsync.valueOrNull?.gamesAppBarModels ?? [];
    final selectedRoundId = roundsAsync.valueOrNull?.selectedId;
    final selectedRound = rounds.isNotEmpty && selectedRoundId != null
        ? rounds.firstWhere(
            (r) => r.id == selectedRoundId,
            orElse: () => rounds.first,
          )
        : null;

    // Combined, read live like the rest: it turns on after a purchase made
    // from this very dropdown.
    final combinedCategories = ref.watch(combinedCategoriesProvider);
    final combinedSelected = ref.watch(combinedTabActiveProvider);
    final combinedLocked = !ref.watch(combinedCategoryEntitledProvider);

    // Wider dropdown for better readability - use available horizontal space
    final minWidth = ResponsiveHelper.isTablet ? 400.0 : 300.w;
    final maxWidth = ResponsiveHelper.isTablet ? 600.0 : 400.w;
    final dropdownWidth = (screenWidth - 32.w).clamp(minWidth, maxWidth);
    final leftOffset = (screenWidth - dropdownWidth) / 2;

    return GlassPopoverLayer(
      left: leftOffset,
      top: triggerOffset.dy + triggerSize.height + 8.sp,
      closing: closing,
      onClosed: onFolded,
      // The chip stays lit, readable as what the panel hangs from.
      hole: RRect.fromRectAndRadius(
        triggerOffset & triggerSize,
        Radius.circular(12.br),
      ),
      onDismiss: () {
        // Tablet phantom tap protection - ignore taps that come too soon after opening
        if (!_canDismiss()) {
          debugPrint(
            '🛡️ CATEGORY DROPDOWN: dismiss blocked - opened too recently',
          );
          return;
        }
        onDismiss();
      },
      child: Material(
        type: MaterialType.transparency,
        child: GlassPopoverPanel(
          width: dropdownWidth,
          constraints: BoxConstraints(
            maxHeight: availableHeight.clamp(100.0, 350.0),
          ),
          borderRadius: BorderRadius.circular(16.br),
          child: _DropdownContent(
            categories: categories,
            labels: labels,
            selectedCategory: selectedCategory,
            rounds: rounds,
            selectedRound: selectedRound,
            combinedCount: combinedCategories.canCombine
                ? combinedCategories.items.length
                : 0,
            combinedSelected: combinedSelected,
            combinedLocked: combinedLocked,
            onCategorySelect: onCategorySelect,
            onCategoryChange: onCategoryChange,
            onCombinedSelect: onCombinedSelect,
            onRoundSelect: onRoundSelect,
            onRoundLongPress: onRoundLongPress,
          ),
        ),
      ),
    );
  }
}

/// Dropdown content with expandable categories and draggable droplet selector
class _DropdownContent extends StatefulWidget {
  final List<TourModel> categories;
  final Map<String, String> labels;
  final TourModel selectedCategory;
  final List<GamesAppBarModel> rounds;
  final GamesAppBarModel? selectedRound;

  /// How many categories Combined merges; 0 leaves the row out.
  final int combinedCount;
  final bool combinedSelected;

  /// Combined is Premium: a viewer without it sees the row with a lock.
  final bool combinedLocked;
  final ValueChanged<TourModel> onCategorySelect;
  final ValueChanged<TourModel>
  onCategoryChange; // Select without closing dropdown
  final VoidCallback onCombinedSelect;
  final ValueChanged<GamesAppBarModel> onRoundSelect;
  final _RoundLongPress? onRoundLongPress;

  const _DropdownContent({
    required this.categories,
    required this.labels,
    required this.selectedCategory,
    required this.rounds,
    required this.selectedRound,
    required this.combinedCount,
    required this.combinedSelected,
    required this.combinedLocked,
    required this.onCategorySelect,
    required this.onCategoryChange,
    required this.onCombinedSelect,
    required this.onRoundSelect,
    this.onRoundLongPress,
  });

  @override
  State<_DropdownContent> createState() => _DropdownContentState();
}

class _DropdownContentState extends State<_DropdownContent> {
  // Track which category is expanded (only one at a time)
  String? _expandedCategoryId;

  // Scroll controller for the list
  final ScrollController _scrollController = ScrollController();

  // For droplet selection - track which item is selected
  int _selectedFlatIndex = 0;
  double _targetY = 0.0;
  bool _isDragging = false;
  bool _pointerStartedOnSelector = false;
  Offset? _dragStartPosition;

  // Flag to prevent selection when arrow is tapped
  bool _arrowWasTapped = false;

  // Item measurements - smaller, more compact
  double _categoryItemHeight = 44.0;
  double _roundItemHeight = 40.0;
  final Map<int, GlobalKey> _itemKeys = {};

  // Flat list of all visible items for droplet tracking
  List<_DropdownItem> _flatItems = [];

  @override
  void didUpdateWidget(covariant _DropdownContent oldWidget) {
    super.didUpdateWidget(oldWidget);

    final categoriesChanged = !const ListEquality().equals(
      oldWidget.categories.map((c) => c.tour.id).toList(),
      widget.categories.map((c) => c.tour.id).toList(),
    );
    final roundsChanged = !const ListEquality().equals(
      oldWidget.rounds.map((r) => r.id).toList(),
      widget.rounds.map((r) => r.id).toList(),
    );
    final selectionChanged =
        oldWidget.selectedRound?.id != widget.selectedRound?.id ||
        oldWidget.selectedCategory.tour.id != widget.selectedCategory.tour.id ||
        oldWidget.combinedSelected != widget.combinedSelected ||
        oldWidget.combinedCount != widget.combinedCount;

    if (categoriesChanged || roundsChanged || selectionChanged) {
      _buildFlatItems();
      _findSelectedIndex();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _measureItems();
        _scrollToSelected();
      });
    }
  }

  @override
  void initState() {
    super.initState();
    // Start with all categories collapsed
    // When user expands a category that matches games listview selection,
    // the indicator will move to the correct round
    _expandedCategoryId = null;
    _buildFlatItems();
    _findSelectedIndex();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureItems();
      _scrollToSelected();
    });
  }

  void _buildFlatItems() {
    _flatItems = [];
    final hasMultipleCategories = widget.categories.length > 1;

    if (hasMultipleCategories) {
      // Combined leads the list: it is every category below it at once.
      if (widget.combinedCount > 0) {
        _flatItems.add(
          _DropdownItem(type: _ItemType.category, isCombined: true),
        );
      }
      for (final category in widget.categories) {
        _flatItems.add(
          _DropdownItem(type: _ItemType.category, category: category),
        );

        // Add rounds if this category is expanded AND is the currently selected one
        // (rounds are loaded based on the selected tour)
        // When user expands a non-selected category, it triggers selection which
        // causes widget to rebuild with new selectedCategory and rounds
        final isSelectedCategory =
            category.tour.id == widget.selectedCategory.tour.id;
        final isExpanded = _expandedCategoryId == category.tour.id;

        if (isExpanded && isSelectedCategory) {
          for (final round in widget.rounds) {
            _flatItems.add(
              _DropdownItem(
                type: _ItemType.round,
                round: round,
                parentCategoryId: category.tour.id,
              ),
            );
          }
        }
      }
    } else {
      // Only one category - show rounds directly
      for (final round in widget.rounds) {
        _flatItems.add(_DropdownItem(type: _ItemType.round, round: round));
      }
    }
  }

  void _findSelectedIndex() {
    final hasMultipleCategories = widget.categories.length > 1;

    if (hasMultipleCategories) {
      // Combined is what the Games tab shows, whichever category is unfolded
      // underneath it.
      if (widget.combinedSelected) {
        final combinedIndex = _flatItems.indexWhere((item) => item.isCombined);
        if (combinedIndex >= 0) {
          _selectedFlatIndex = combinedIndex;
          _updateTargetY();
          return;
        }
      }

      // When category is expanded, prioritize finding the selected round
      // This syncs the indicator with the games listview scroll position
      final isSelectedCategoryExpanded =
          _expandedCategoryId == widget.selectedCategory.tour.id;

      if (isSelectedCategoryExpanded && widget.selectedRound != null) {
        // Try to find the selected round first
        final roundIndex = _flatItems.indexWhere(
          (item) =>
              item.type == _ItemType.round &&
              item.round?.id == widget.selectedRound?.id,
        );
        if (roundIndex >= 0) {
          _selectedFlatIndex = roundIndex;
          _updateTargetY();
          return;
        }
      }

      // Fall back to selecting the category
      _selectedFlatIndex = _flatItems.indexWhere(
        (item) =>
            item.type == _ItemType.category &&
            item.category?.tour.id == widget.selectedCategory.tour.id,
      );
    } else {
      // Find the selected round
      _selectedFlatIndex = _flatItems.indexWhere(
        (item) =>
            item.type == _ItemType.round &&
            item.round?.id == widget.selectedRound?.id,
      );
    }

    if (_selectedFlatIndex < 0) _selectedFlatIndex = 0;
    _updateTargetY();
  }

  void _measureItems() {
    double? measuredCategoryHeight;
    double? measuredRoundHeight;

    for (int i = 0; i < _flatItems.length; i++) {
      final key = _itemKeys[i];
      final context = key?.currentContext;
      if (context == null) continue;

      final box = context.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) continue;

      if (_flatItems[i].type == _ItemType.category &&
          measuredCategoryHeight == null) {
        measuredCategoryHeight = box.size.height;
      } else if (_flatItems[i].type == _ItemType.round &&
          measuredRoundHeight == null) {
        measuredRoundHeight = box.size.height;
      }

      if (measuredCategoryHeight != null && measuredRoundHeight != null) break;
    }

    if (measuredCategoryHeight != null) {
      _categoryItemHeight = measuredCategoryHeight;
    }
    if (measuredRoundHeight != null) {
      _roundItemHeight = measuredRoundHeight;
    }
    _updateTargetY();
  }

  void _updateTargetY() {
    double y = 0;
    for (int i = 0; i < _selectedFlatIndex && i < _flatItems.length; i++) {
      y += _flatItems[i].type == _ItemType.category
          ? _categoryItemHeight
          : _roundItemHeight;
    }
    setState(() {
      _targetY = y;
    });
  }

  void _scrollToSelected() {
    if (!_scrollController.hasClients) return;

    final viewportHeight = _scrollController.position.viewportDimension;
    final maxScroll = _scrollController.position.maxScrollExtent;

    final selectedHeight =
        _flatItems.isNotEmpty && _selectedFlatIndex < _flatItems.length
        ? (_flatItems[_selectedFlatIndex].type == _ItemType.category
              ? _categoryItemHeight
              : _roundItemHeight)
        : _categoryItemHeight;

    final itemCenter = _targetY + (selectedHeight / 2);
    final targetScroll = itemCenter - (viewportHeight / 2);
    final clampedScroll = targetScroll.clamp(0.0, maxScroll);

    _scrollController.jumpTo(clampedScroll);
  }

  void _toggleExpand(String categoryId) {
    HapticFeedbackService.light();

    final isCurrentlyExpanded = _expandedCategoryId == categoryId;
    final isSelectedCategory = categoryId == widget.selectedCategory.tour.id;

    if (isCurrentlyExpanded) {
      // Collapsing - just collapse, no selection change
      setState(() {
        _expandedCategoryId = null;
        _buildFlatItems();
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _measureItems();
      });
    } else {
      // Expanding
      if (isSelectedCategory) {
        // Expanding the already-selected category - just expand and show rounds
        setState(() {
          _expandedCategoryId = categoryId;
          _buildFlatItems();
          _findSelectedIndex();
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _measureItems();
          _scrollToSelected();
        });
      } else {
        // Expanding a NON-selected category - select it first (loads rounds), keep dropdown open
        setState(() {
          _expandedCategoryId = categoryId;
        });
        // Find the category and trigger selection without closing
        final category = widget.categories.firstWhere(
          (c) => c.tour.id == categoryId,
          orElse: () => widget.selectedCategory,
        );
        widget.onCategoryChange(category);
        // The widget will rebuild with new rounds after selection
      }
    }
  }

  double _getItemHeight(int index) {
    if (index < 0 || index >= _flatItems.length) return _categoryItemHeight;
    return _flatItems[index].type == _ItemType.category
        ? _categoryItemHeight
        : _roundItemHeight;
  }

  double _getYForIndex(int index) {
    double y = 0;
    for (int i = 0; i < index && i < _flatItems.length; i++) {
      y += _getItemHeight(i);
    }
    return y;
  }

  int _getIndexFromY(double y) {
    double accum = 0;
    for (int i = 0; i < _flatItems.length; i++) {
      final h = _getItemHeight(i);
      if (y < accum + h) return i;
      accum += h;
    }
    return _flatItems.length - 1;
  }

  bool _isOnSelector(Offset globalPosition) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return false;

    final localPos = box.globalToLocal(globalPosition);
    final scrollOffset = _scrollController.hasClients
        ? _scrollController.offset
        : 0.0;

    final selectorVisualTop =
        _targetY - scrollOffset + 6.sp; // Account for padding
    final selectorHeight = _getItemHeight(_selectedFlatIndex);
    final selectorVisualBottom = selectorVisualTop + selectorHeight;

    const tolerance = 12.0;
    return localPos.dy >= (selectorVisualTop - tolerance) &&
        localPos.dy <= (selectorVisualBottom + tolerance);
  }

  void _handlePointerDown(PointerDownEvent event) {
    _dragStartPosition = event.position;
    _pointerStartedOnSelector = _isOnSelector(event.position);
    // Wait for a small move before entering drag mode to avoid treating taps
    // (e.g., on the expand arrow) as selections.
    _isDragging = false;
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (_dragStartPosition == null) return;

    // Only enter drag mode after a slight movement when the pointer started on the selector
    if (_pointerStartedOnSelector && !_isDragging) {
      final delta = (event.position - _dragStartPosition!).distance;
      const dragStartThreshold = 6.0;
      if (delta >= dragStartThreshold) {
        HapticFeedbackService.heavy();
        if (mounted) setState(() => _isDragging = true);
      }
    }

    if (_isDragging) {
      _updateIndexFromPosition(event.position);
      _handleEdgeScroll(event.position);
    }
  }

  void _handlePointerUp(PointerUpEvent event) {
    // Skip selection if arrow was tapped
    if (_arrowWasTapped) {
      _arrowWasTapped = false;
      if (mounted) setState(() => _isDragging = false);
      _dragStartPosition = null;
      _pointerStartedOnSelector = false;
      return;
    }

    if (_isDragging) {
      HapticFeedbackService.medium();
      // Select the item at current index
      if (_selectedFlatIndex >= 0 && _selectedFlatIndex < _flatItems.length) {
        final item = _flatItems[_selectedFlatIndex];
        if (item.isCombined) {
          widget.onCombinedSelect();
        } else if (item.type == _ItemType.category && item.category != null) {
          widget.onCategorySelect(item.category!);
        } else if (item.type == _ItemType.round && item.round != null) {
          // Select the parent category ONLY if it's different from current
          if (item.parentCategoryId != null &&
              item.parentCategoryId != widget.selectedCategory.tour.id) {
            final parentCategory = widget.categories.firstWhere(
              (c) => c.tour.id == item.parentCategoryId,
              orElse: () => widget.selectedCategory,
            );
            widget.onCategorySelect(parentCategory);
          }
          widget.onRoundSelect(item.round!);
        }
      }
    }
    if (mounted) setState(() => _isDragging = false);
    _dragStartPosition = null;
    _pointerStartedOnSelector = false;
  }

  // Called by arrow button to prevent selection
  void _onArrowTapped() {
    _arrowWasTapped = true;
  }

  void _handlePointerCancel(PointerCancelEvent event) {
    if (mounted) setState(() => _isDragging = false);
    _dragStartPosition = null;
    _pointerStartedOnSelector = false;
  }

  void _updateIndexFromPosition(Offset globalPosition) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return;

    final localPos = box.globalToLocal(globalPosition);
    final scrollOffset = _scrollController.hasClients
        ? _scrollController.offset
        : 0.0;

    final adjustedY = localPos.dy + scrollOffset - 6.sp; // Account for padding
    final newIndex = _getIndexFromY(adjustedY).clamp(0, _flatItems.length - 1);

    if (newIndex != _selectedFlatIndex) {
      HapticFeedbackService.selection();
      setState(() {
        _selectedFlatIndex = newIndex;
        _targetY = _getYForIndex(newIndex);
      });
    }
  }

  void _handleEdgeScroll(Offset globalPosition) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !_scrollController.hasClients) return;

    final localPos = box.globalToLocal(globalPosition);
    final listHeight = box.size.height;
    final maxScroll = _scrollController.position.maxScrollExtent;

    const edgeThreshold = 60.0;
    const scrollSpeed = 10.0;

    if (localPos.dy < edgeThreshold && _scrollController.offset > 0) {
      final intensity = 1.0 - (localPos.dy / edgeThreshold);
      final scrollAmount = scrollSpeed * intensity;
      final newScroll = (_scrollController.offset - scrollAmount).clamp(
        0.0,
        maxScroll,
      );
      _scrollController.jumpTo(newScroll);
      _updateIndexFromPosition(globalPosition);
    } else if (localPos.dy > listHeight - edgeThreshold &&
        _scrollController.offset < maxScroll) {
      final intensity = 1.0 - ((listHeight - localPos.dy) / edgeThreshold);
      final scrollAmount = scrollSpeed * intensity;
      final newScroll = (_scrollController.offset + scrollAmount).clamp(
        0.0,
        maxScroll,
      );
      _scrollController.jumpTo(newScroll);
      _updateIndexFromPosition(globalPosition);
    }
  }

  void _animateToIndex(int index) {
    if (index == _selectedFlatIndex && !_isDragging) return;
    setState(() {
      _selectedFlatIndex = index;
      _targetY = _getYForIndex(index);
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasMultipleCategories = widget.categories.length > 1;

    return Listener(
      onPointerDown: _handlePointerDown,
      onPointerMove: _handlePointerMove,
      onPointerUp: _handlePointerUp,
      onPointerCancel: _handlePointerCancel,
      child: Stack(
        children: [
          // Scrollable list - shrinkWrap to fit content
          ScrollConfiguration(
            behavior: ScrollConfiguration.of(
              context,
            ).copyWith(scrollbars: false),
            child: ListView.builder(
              controller: _scrollController,
              physics: _isDragging
                  ? const NeverScrollableScrollPhysics()
                  : null,
              shrinkWrap: true,
              padding: EdgeInsets.symmetric(vertical: 6.sp),
              itemCount: _flatItems.length,
              itemBuilder: (context, index) {
                final item = _flatItems[index];
                final isSelected = index == _selectedFlatIndex;

                // Create key for measurement
                _itemKeys[index] ??= GlobalKey();

                if (item.isCombined) {
                  return KeyedSubtree(
                    key: _itemKeys[index],
                    child: _CombinedRow(
                      categoryCount: widget.combinedCount,
                      isSelected: isSelected,
                      isLocked: widget.combinedLocked,
                      // Keeps the row exactly as tall as the category rows
                      // under it, which the droplet's arithmetic assumes.
                      reserveArrowSlot: widget.rounds.isNotEmpty,
                      onTap: () {
                        // A locked row opens the paywall; the droplet stays
                        // on what is actually shown until Premium is active.
                        if (!widget.combinedLocked) _animateToIndex(index);
                        widget.onCombinedSelect();
                      },
                    ),
                  );
                }

                if (item.type == _ItemType.category) {
                  final category = item.category!;
                  final isExpanded = _expandedCategoryId == category.tour.id;
                  final hasRounds = widget.rounds.isNotEmpty;

                  return KeyedSubtree(
                    key: _itemKeys[index],
                    child: _CategoryRow(
                      category: category,
                      label:
                          widget.labels[category.tour.id] ?? category.tour.name,
                      isSelected: isSelected,
                      isExpanded: isExpanded,
                      hasRounds: hasRounds,
                      onTap: () {
                        _animateToIndex(index);
                        // Switch to this category
                        widget.onCategorySelect(category);
                      },
                      onToggleExpand: () {
                        // ONLY expand/collapse, don't select category
                        _toggleExpand(category.tour.id);
                      },
                      onArrowTapped: _onArrowTapped,
                    ),
                  );
                } else {
                  final round = item.round!;
                  final isNested = hasMultipleCategories;
                  final parentCategoryId = item.parentCategoryId;

                  return KeyedSubtree(
                    key: _itemKeys[index],
                    child: _RoundRow(
                      round: round,
                      isSelected: isSelected,
                      isNested: isNested,
                      onLongPress: widget.onRoundLongPress == null
                          ? null
                          : (rowContext, preview) {
                              // A finger already dragging the droplet is
                              // choosing a row, not asking for its menu.
                              if (_isDragging) return;
                              widget.onRoundLongPress!(
                                round,
                                rowContext,
                                preview,
                              );
                            },
                      onTap: () {
                        _animateToIndex(index);
                        // Select the parent category ONLY if it's different from current
                        // This prevents unnecessary tour reload which loses round selection
                        if (parentCategoryId != null &&
                            parentCategoryId !=
                                widget.selectedCategory.tour.id) {
                          final parentCategory = widget.categories.firstWhere(
                            (c) => c.tour.id == parentCategoryId,
                            orElse: () => widget.selectedCategory,
                          );
                          // When switching categories, we need to select both category AND round
                          // The round selection is passed via userSelectedRoundProvider so it persists
                          widget.onCategorySelect(parentCategory);
                        }
                        // Select the round (this also sets userSelectedRoundProvider for sticky selection)
                        widget.onRoundSelect(round);
                      },
                    ),
                  );
                }
              },
            ),
          ),

          // Floating droplet selector
          Positioned.fill(
            child: ClipRect(
              child: IgnorePointer(
                child: ListenableBuilder(
                  listenable: _scrollController,
                  builder: (context, _) {
                    final scrollOffset = _scrollController.hasClients
                        ? _scrollController.offset
                        : 0.0;
                    final selectorHeight = _getItemHeight(_selectedFlatIndex);
                    // Keep indicator centered within the row regardless of item height
                    final indicatorInset = 2.sp;
                    final indicatorHeight =
                        (selectorHeight - indicatorInset * 2).clamp(
                          0.0,
                          double.infinity,
                        );

                    return SingleMotionBuilder(
                      motion: _isDragging
                          ? CupertinoMotion.snappy()
                          : CupertinoMotion.bouncy(),
                      value: _targetY - scrollOffset + 6.sp + indicatorInset,
                      // Account for list padding and center the indicator vertically
                      builder: (context, animatedY, _) {
                        return CustomPaint(
                          painter: _DropletSelectionPainter(
                            y: animatedY,
                            height: indicatorHeight,
                            morphProgress: _isDragging ? 0.5 : 0.0,
                            isDragging: _isDragging,
                            baseColor: context.colors.accentText,
                            horizontalMargin: 8.sp,
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum _ItemType { category, round }

class _DropdownItem {
  final _ItemType type;
  final TourModel? category;
  final GamesAppBarModel? round;
  final String? parentCategoryId;

  /// The synthetic Combined row. It is laid out as a category row (same
  /// height, same tap target) but stands for no single tour.
  final bool isCombined;

  _DropdownItem({
    required this.type,
    this.category,
    this.round,
    this.parentCategoryId,
    this.isCombined = false,
  });
}

/// The Combined row: every category of the event in one Games list.
class _CombinedRow extends StatelessWidget {
  final int categoryCount;
  final bool isSelected;
  final bool isLocked;
  final bool reserveArrowSlot;
  final VoidCallback onTap;

  const _CombinedRow({
    required this.categoryCount,
    required this.isSelected,
    required this.isLocked,
    required this.reserveArrowSlot,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final ink = isSelected
        ? context.colors.accentText
        : context.colors.textPrimary;
    // The category rows end in an expand arrow of this footprint.
    final arrowSlot = 20.ic + 12.sp;

    return Semantics(
      button: true,
      selected: isSelected,
      label: isLocked
          ? '$kCombinedCategoryLabel, all $categoryCount categories, '
                'Premium'
          : '$kCombinedCategoryLabel, all $categoryCount categories',
      // One node for the whole row; it still has to be activatable.
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 14.sp, vertical: 10.sp),
          color: Colors.transparent,
          child: Row(
            children: [
              CustomPaint(
                size: Size.square(16.ic),
                painter: _ConfluencePainter(color: ink),
              ),
              SizedBox(width: 8.sp),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    text: kCombinedCategoryLabel,
                    children: [
                      TextSpan(
                        text: '   all $categoryCount',
                        style: AppTypography.textXsRegular.copyWith(
                          color: context.textInk(0.55),
                        ),
                      ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.textSmMedium.copyWith(
                    color: ink,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
              if (reserveArrowSlot) ...[
                SizedBox(width: 8.sp),
                SizedBox(
                  width: arrowSlot,
                  height: arrowSlot,
                  child: isLocked
                      ? Icon(
                          Icons.lock_outline_rounded,
                          size: 16.ic,
                          color: context.textInk(0.55),
                        )
                      : null,
                ),
              ] else if (isLocked) ...[
                SizedBox(width: 8.sp),
                Icon(
                  Icons.lock_outline_rounded,
                  size: 16.ic,
                  color: context.textInk(0.55),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Three lanes running into one: the mark for the Combined category.
class _ConfluencePainter extends CustomPainter {
  const _ConfluencePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.1
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final left = w * 0.09;
    final join = w * 0.56;
    final right = w * 0.91;
    final middle = h * 0.5;
    final spread = h * 0.31;

    final path = Path()
      // Middle lane, straight through to the single outlet.
      ..moveTo(left, middle)
      ..lineTo(right, middle)
      // Upper lane bends down into it.
      ..moveTo(left, middle - spread)
      ..cubicTo(w * 0.34, middle - spread, w * 0.34, middle, join, middle)
      // Lower lane bends up into it.
      ..moveTo(left, middle + spread)
      ..cubicTo(w * 0.34, middle + spread, w * 0.34, middle, join, middle);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_ConfluencePainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Category row with expand/collapse arrow
class _CategoryRow extends StatelessWidget {
  final TourModel category;
  final String label;
  final bool isSelected;
  final bool isExpanded;
  final bool hasRounds;
  final VoidCallback onTap;
  final VoidCallback onToggleExpand;
  final VoidCallback onArrowTapped;

  const _CategoryRow({
    required this.category,
    required this.label,
    required this.isSelected,
    required this.isExpanded,
    required this.hasRounds,
    required this.onTap,
    required this.onToggleExpand,
    required this.onArrowTapped,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 14.sp, vertical: 10.sp),
      color: Colors.transparent,
      child: Row(
        children: [
          // Tappable area for category selection (live dot + name)
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: Row(
                children: [
                  // Live indicator
                  if (category.roundStatus == RoundStatus.live) ...[
                    _LiveDot(),
                    SizedBox(width: 8.sp),
                  ],
                  // Category name
                  Expanded(
                    child: _MarqueeText(
                      text: label,
                      style: AppTypography.textSmMedium.copyWith(
                        color: isSelected
                            ? context.colors.accentText
                            : context.colors.textPrimary,
                        fontWeight: isSelected
                            ? FontWeight.w600
                            : FontWeight.w500,
                      ),
                      continuous: true, // Continuous in open dropdown
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Expand/collapse arrow - SEPARATE tap target
          if (hasRounds) ...[
            SizedBox(width: 8.sp),
            GestureDetector(
              onTapDown: (_) => onArrowTapped(),
              onTap: onToggleExpand,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: EdgeInsets.all(6.sp),
                child: AnimatedRotation(
                  turns: isExpanded ? -0.5 : 0,
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 20.ic,
                    color: isExpanded
                        ? context.colors.textPrimary
                        : context.textInk(0.5),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Round row (can be nested under a category)
class _RoundRow extends StatelessWidget {
  final GamesAppBarModel round;
  final bool isSelected;
  final bool isNested;
  final VoidCallback onTap;

  /// Receives the row's own context (the rect the focus menu lifts) and a
  /// builder for its lifted copy.
  final void Function(BuildContext rowContext, WidgetBuilder preview)?
  onLongPress;

  const _RoundRow({
    required this.round,
    required this.isSelected,
    required this.isNested,
    required this.onTap,
    this.onLongPress,
  });

  /// The row as it lifts into the focus menu: the same row, fully entered
  /// (the dropdown's own animation is gone by then), on the dropdown's
  /// surface so it reads the same over the menu scrim in both themes.
  Widget _buildMenuCopy(BuildContext context) {
    return MenuPreviewSurface(
      color: context.colors.surface,
      outset: EdgeInsets.zero,
      borderRadius: BorderRadius.circular(12.br),
      child: _RoundRow(
        round: round,
        isSelected: isSelected,
        isNested: isNested,
        onTap: () {},
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onLongPress == null
          ? null
          : () => onLongPress!(context, _buildMenuCopy),
      child: Container(
        padding: EdgeInsets.only(
          left: isNested ? 28.sp : 14.sp,
          right: 14.sp,
          top: 8.sp,
          bottom: 8.sp,
        ),
        color: Colors.transparent,
        child: Row(
          children: [
            // Live indicator
            if (round.roundStatus == RoundStatus.live) ...[
              _LiveDot(),
              SizedBox(width: 8.sp),
            ],
            // Round name
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _MarqueeText(
                    text: round.name,
                    style: AppTypography.textSmRegular.copyWith(
                      color: isSelected
                          ? context.colors.accentText
                          : context.colors.textPrimary.withValues(alpha: 0.85),
                      fontWeight: isSelected
                          ? FontWeight.w500
                          : FontWeight.w400,
                    ),
                    continuous: true, // Continuous in open dropdown
                  ),
                  if (round.formattedRoundDateTime.isNotEmpty)
                    Text(
                      round.formattedRoundDateTime,
                      style: AppTypography.textXxsRegular.copyWith(
                        color: isSelected
                            // 0.7 of the paper ink drops to 3.5:1
                            // at 10sp; light keeps it solid.
                            ? (context.isLightTheme
                                  ? context.colors.accentText
                                  : context.colors.accentText.withValues(
                                      alpha: 0.7,
                                    ))
                            : context.textInk(0.5),
                        fontSize: 10.sp,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

typedef _RoundLongPress =
    void Function(
      GamesAppBarModel round,
      BuildContext rowContext,
      WidgetBuilder preview,
    );

/// Water droplet selection indicator painter
class _DropletSelectionPainter extends CustomPainter {
  final double y;
  final double height;
  final double morphProgress;
  final bool isDragging;
  final Color baseColor;
  final double horizontalMargin;

  _DropletSelectionPainter({
    required this.y,
    required this.height,
    required this.morphProgress,
    required this.isDragging,
    required this.baseColor,
    required this.horizontalMargin,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width - (horizontalMargin * 2);
    final h = height;
    final x = horizontalMargin;
    final baseRadius = 12.0;

    // Calculate morph distortion for organic feel
    final distortionEnvelope = math.sin(morphProgress * math.pi);
    final distortion = distortionEnvelope * 0.5;
    final maxBulge = math.min(w, h) * 0.05;
    final bulge = distortion * maxBulge;

    final phaseOffset = morphProgress * math.pi * 2.5;

    final path = Path();
    final r = baseRadius.clamp(0.0, math.min(w, h) / 2);

    if (bulge.abs() < 0.5) {
      path.addRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r)),
      );
    } else {
      final topBulge = bulge * math.sin(phaseOffset) * 0.7;
      final rightBulge = bulge * math.sin(phaseOffset + math.pi * 0.5) * 0.5;
      final bottomBulge = bulge * math.sin(phaseOffset + math.pi) * 0.8;
      final leftBulge = bulge * math.sin(phaseOffset + math.pi * 1.5) * 0.5;
      final cornerExpand = bulge * 0.4 * math.cos(phaseOffset * 0.8);

      path.moveTo(x + r + cornerExpand, y);
      path.quadraticBezierTo(
        x + w / 2,
        y - topBulge,
        x + w - r - cornerExpand,
        y,
      );

      final trCornerOffset = cornerExpand * 0.7;
      path.quadraticBezierTo(
        x + w + trCornerOffset,
        y - trCornerOffset,
        x + w,
        y + r + cornerExpand,
      );

      path.quadraticBezierTo(
        x + w + rightBulge,
        y + h / 2,
        x + w,
        y + h - r - cornerExpand,
      );

      final brCornerOffset = cornerExpand * 0.7;
      path.quadraticBezierTo(
        x + w + brCornerOffset,
        y + h + brCornerOffset,
        x + w - r - cornerExpand,
        y + h,
      );

      path.quadraticBezierTo(
        x + w / 2,
        y + h + bottomBulge,
        x + r + cornerExpand,
        y + h,
      );

      final blCornerOffset = cornerExpand * 0.7;
      path.quadraticBezierTo(
        x - blCornerOffset,
        y + h + blCornerOffset,
        x,
        y + h - r - cornerExpand,
      );

      path.quadraticBezierTo(x - leftBulge, y + h / 2, x, y + r + cornerExpand);

      final tlCornerOffset = cornerExpand * 0.7;
      path.quadraticBezierTo(
        x - tlCornerOffset,
        y - tlCornerOffset,
        x + r + cornerExpand,
        y,
      );

      path.close();
    }

    // Fill
    final fillPaint = Paint()
      ..color = baseColor.withValues(alpha: isDragging ? 0.18 : 0.10)
      ..style = PaintingStyle.fill;
    canvas.drawPath(path, fillPaint);

    // Border
    final borderPaint = Paint()
      ..color = baseColor.withValues(alpha: isDragging ? 0.45 : 0.30)
      ..style = PaintingStyle.stroke
      ..strokeWidth = isDragging ? 1.5 : 1.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, borderPaint);
  }

  @override
  bool shouldRepaint(_DropletSelectionPainter oldDelegate) {
    return y != oldDelegate.y ||
        height != oldDelegate.height ||
        morphProgress != oldDelegate.morphProgress ||
        isDragging != oldDelegate.isDragging ||
        baseColor != oldDelegate.baseColor;
  }
}
