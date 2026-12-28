import 'package:chessever2/repository/gamebase/player_biography.dart';
import 'package:chessever2/screens/player_profile/tabs/memorial_player_about_tab.dart'
    show formatMemorialProfileDate, memorialExpandedTitle;
import 'package:chessever2/screens/player_profile/widgets/player_about_story.dart';
import 'package:chessever2/screens/player_profile/widgets/trophy_shelf/trophy_shelf.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/scroll_to_top_bus.dart';
import 'package:flutter/material.dart';

/// A current player's About page: the Memorial page's design without a death
/// date. Ratings, online accounts and statistics stay on Overview.
class PlayerBiographyTab extends StatefulWidget {
  const PlayerBiographyTab({
    super.key,
    required this.biography,
    this.title,
    this.fideId,
  });

  final PlayerBiography biography;
  final String? title;
  final int? fideId;

  @override
  State<PlayerBiographyTab> createState() => _PlayerBiographyTabState();
}

class _PlayerBiographyTabState extends State<PlayerBiographyTab>
    with AutomaticKeepAliveClientMixin, ScrollToTopListenerMixin {
  final ScrollController _scrollController = ScrollController();

  @override
  bool get wantKeepAlive => true;

  @override
  void onScrollToTopRequested() {
    animateScrollControllerToTop(_scrollController);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  List<PlayerAboutFact> get _facts {
    final biography = widget.biography;
    final titleYear = biography.titleYear;
    return [
      if (biography.birthDate case final born?)
        (
          label: 'Born',
          value: formatMemorialProfileDate(born),
          detail: biography.about.birthPlace,
        ),
      if (widget.title?.trim().isNotEmpty == true)
        (
          label: 'Chess title',
          value: memorialExpandedTitle(widget.title),
          detail: titleYear == null ? null : 'Since $titleYear',
        ),
      if (biography.peakRating case final peak?)
        (
          label: 'Peak classical',
          value: '$peak',
          detail: switch (biography.peakMonth) {
            final month? => formatMemorialProfileDate(month),
            null => null,
          },
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final about = widget.biography.about;
    final facts = _facts;
    return SingleChildScrollView(
      controller: _scrollController,
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      padding: EdgeInsets.fromLTRB(
        ResponsiveHelper.adaptive(phone: 20.sp, tablet: 32.sp),
        16.h,
        ResponsiveHelper.adaptive(phone: 20.sp, tablet: 32.sp),
        16.h + MediaQuery.viewPaddingOf(context).bottom,
      ),
      child: Column(
        children: [
          if (facts.isNotEmpty) ...[
            PlayerAboutFacts(facts: facts),
            SizedBox(height: 14.h),
          ],
          if ((widget.fideId ?? 0) > 0)
            PlayerTrophyShelfCard(
              fideId: widget.fideId!,
              padding: EdgeInsets.only(bottom: 14.h),
            ),
          PlayerAboutStory(
            summary: about.summary,
            highlights: about.achievements,
          ),
          if (about.sources.isNotEmpty) ...[
            SizedBox(height: 14.h),
            PlayerAboutSources(sources: about.sources),
          ],
        ],
      ),
    );
  }
}
