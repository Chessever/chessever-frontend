import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:chessever2/screens/feed/news/feed_news.dart';
import 'package:chessever2/screens/for_you/discovery/providers/discovery_hub_provider.dart';
import 'package:chessever2/screens/for_you/discovery/providers/discovery_providers.dart';
import 'package:chessever2/screens/for_you/discovery/providers/reports_provider.dart';
import 'package:chessever2/screens/for_you/discovery/widgets/discovery_hub.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/ink_fab.dart' show InkFabStack;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Priority, SchedulerBinding;
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Discovery shows what each of its sections has inside ([DiscoveryHub]).
/// Each destination owns its loading, empty and retry states, and stays
/// available if its preview fails.
enum DiscoverySection { tiles, likes, news, reports, miniatures }

class DiscoveryView extends ConsumerStatefulWidget {
  const DiscoveryView({super.key, this.scrollController});
  final ScrollController? scrollController;

  @override
  ConsumerState<DiscoveryView> createState() => _DiscoveryViewState();
}

class _DiscoveryViewState extends ConsumerState<DiscoveryView>
    with WidgetsBindingObserver {
  DateTime _readAt = DateTime.now();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Read without listening: warm one page, but allow its cache to expire
    // while Discovery is mounted. Reports reuses this same in-flight read.
    // It waits for the page to finish sliding in.
    unawaited(
      SchedulerBinding.instance.scheduleTask(() {
        if (mounted) ref.read(reportsFirstPageProvider);
      }, Priority.idle),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// The tiles name today's story and today's games, and Discovery can stay
  /// mounted for days: back in the app after a while, they are picked anew.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !mounted) return;
    if (DateTime.now().difference(_readAt) < kDiscoveryHubMaxAge) return;
    _refresh();
  }

  void _refresh() {
    _readAt = DateTime.now();
    refreshDiscovery(ref);
    refreshDiscoveryHub(ref);
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      color: context.colors.textPrimary,
      backgroundColor: context.colors.surface,
      onRefresh: () async {
        ref.invalidate(discoveryAnalyzedGamesProvider);
        ref.invalidate(discoveryReviewCurveProvider);
        _refresh();
        // The spinner stays for the first tile; the others follow in place.
        try {
          await ref.read(feedNewsProvider.future);
        } catch (_) {
          // Each tile shows its own state.
        }
      },
      child: ListView(
        controller: widget.scrollController,
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        // The home dock floats over the page's foot ([MediaQuery.paddingOf]
        // is its slot), Home's Search button over it: the last row ends
        // clear of both ([InkFabStack.reach] holds the home indicator's
        // inset, the dock's share of the slot comes on top).
        padding: EdgeInsets.only(
          bottom:
              24.sp +
              InkFabStack.reach(context) +
              math.max(
                0.0,
                MediaQuery.paddingOf(context).bottom -
                    MediaQuery.viewPaddingOf(context).bottom,
              ),
        ),
        children: [
          Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: ResponsiveHelper.contentMaxWidth,
              ),
              child: const DiscoveryHub(),
            ),
          ),
        ],
      ),
    );
  }
}
