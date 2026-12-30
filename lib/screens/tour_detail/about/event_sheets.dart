import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/screens/collections/collection_bindings.dart';
import 'package:chessever2/screens/head_to_head/head_to_head_event.dart'
    show pointsText;
import 'package:chessever2/screens/head_to_head/player_ground.dart'
    show watchGround;
import 'package:chessever2/screens/tour_detail/about/event_days.dart';
import 'package:chessever2/screens/tour_detail/about/event_pieces.dart';
import 'package:chessever2/screens/tour_detail/about/event_plan.dart';
import 'package:chessever2/screens/tour_detail/about/event_words.dart';
import 'package:chessever2/screens/tour_detail/about/knockout_story.dart';
import 'package:chessever2/screens/tour_detail/bracket/models/knockout_bracket.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/location_service_provider.dart';
import 'package:chessever2/utils/url_launcher_provider.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:chessever2/widgets/popup_glass.dart';
import 'package:chessever2/widgets/smooth_bottom_sheet.dart';
import 'package:chessever2/utils/event_location.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// A sheet that grows with what is in it, up to most of the screen.
class EventSheet extends StatelessWidget {
  const EventSheet({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * .82,
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      child: PopupGlass(
        borderRadius: BorderRadius.circular(22),
        tone: context.colors.surface,
        child: ListView(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          children: children,
        ),
      ),
    ),
  );
}

/// The facts of an event: its picture, when, where and how it is played.
Future<void> showEventDetails(
  BuildContext context, {
  required Tour tour,
  required int players,
  EventPlan? plan,
}) => showGlassModalBottomSheet<void>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (_) => EventDetails(tour: tour, players: players, plan: plan),
);

class EventDetails extends ConsumerWidget {
  const EventDetails({
    super.key,
    required this.tour,
    required this.players,
    this.plan,
  });

  final Tour tour;
  final int players;
  final EventPlan? plan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final detail = ref.watch(tourDetailScreenProvider).valueOrNull;
    final about = detail?.aboutTourModel;
    final place = tour.info.location?.trim() ?? '';
    final places = ref.read(locationServiceProvider);
    final online = places.isOnlinePlatform(place);
    final country = eventLocationCountryCode(place) ?? '';
    final website = tour.info.website?.trim() ?? '';
    final standings = tour.info.standings?.trim() ?? '';
    // Said only where it is true: the games come from Lichess.
    final lichess =
        ref.watch(selectedBroadcastWriterBrandProvider) == 'Lichess' &&
        about != null &&
        !about.isNotFromLichess &&
        about.tourUrl.trim().isNotEmpty;

    Widget row(String label, Widget value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 104,
            child: Text(
              label,
              style: AppTypography.textSmRegular.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ),
          Expanded(child: value),
        ],
      ),
    );
    Widget words(String text) => Text(
      text,
      style: AppTypography.textSmMedium.copyWith(color: colors.textPrimary),
    );
    Widget link(String text, String url) => Semantics(
      link: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => ref.read(urlLauncherProvider).launchCustomUrl(url),
        child: Text(
          text,
          style: AppTypography.textSmMedium.copyWith(color: colors.accentText),
        ),
      ),
    );

    return EventSheet(
      children: [
        AspectRatio(
          aspectRatio: 2,
          child: EventPicture(
            url: tour.image ?? '',
            name: tour.name,
            place: online ? places.prettifyPlatformName(place) : place,
            country: country,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Without a picture the name already stands in its place.
              if (tour.image case final image? when image.isNotEmpty) ...[
                Text(
                  tour.name,
                  style: AppTypography.textLgBold.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
              ],
              row('Players', words(players > 0 ? '$players' : 'Not known yet')),
              // The stages say more than the feed's own "Knockout".
              if (plan != null && plan!.stages.length > 1
                      ? plan!.summary
                      : tour.info.format?.trim() ?? ''
                  case final format when format.isNotEmpty)
                row('Format', words(format)),
              if (clockInWords(tour.info.tc) case final clock
                  when clock.isNotEmpty)
                row('Time control', words(clock)),
              if (tour.dateRangeFormatted case final dates
                  when dates.isNotEmpty)
                row('Dates', words(dates)),
              if (place.isNotEmpty)
                row(
                  online ? 'Online' : 'Place',
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (country.isNotEmpty) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: FederationFlag(
                            federation: country,
                            width: 18,
                            height: 13,
                          ),
                        ),
                        const SizedBox(width: 7),
                      ],
                      Expanded(
                        child: words(
                          online ? places.prettifyPlatformName(place) : place,
                        ),
                      ),
                    ],
                  ),
                ),
              if (website.isNotEmpty)
                row(
                  'Website',
                  link(switch (about?.extractDomain() ?? '') {
                    '' => 'Open',
                    final domain => domain,
                  }, website),
                ),
              if (standings.isNotEmpty)
                row('Results', link('Official standings', standings)),
              if (lichess) row('Games from', link('Lichess', about.tourUrl)),
              CollectionBooksSection(
                anchors: collectionAnchorsForEvent(
                  broadcast: ref.watch(selectedBroadcastModelProvider),
                  tours: [
                    for (final model in detail?.tours ?? const <TourModel>[])
                      model.tour,
                  ],
                ),
                titleStyle: AppTypography.textSmRegular.copyWith(
                  color: colors.textSecondary,
                ),
                topGap: 16,
                titleGap: 8,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Everybody who lost their match in one stage, the highest rated first. A
/// tap gives back the match.
Future<KnockoutDuel?> showWhoWentOut(
  BuildContext context, {
  required String stage,
  required List<KnockoutDuel> duels,
  required String Function(BracketParticipant player) nameOf,
}) {
  final sorted = [...duels]
    ..sort((a, b) => (b.loser!.rating ?? 0).compareTo(a.loser!.rating ?? 0));
  return showGlassModalBottomSheet<KnockoutDuel>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (context) => EventSheet(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
          child: Text(
            '${capital(countText(sorted.length))} went out in '
            '${stageInWords(stage)}',
            style: AppTypography.textLgBold.copyWith(
              color: context.colors.textPrimary,
            ),
          ),
        ),
        for (final duel in sorted)
          _OutRow(
            duel: duel,
            winner: nameOf(duel.winner!),
            onTap: () => Navigator.of(context).pop(duel),
          ),
        const SizedBox(height: 14),
      ],
    ),
  );
}

class _OutRow extends ConsumerWidget {
  const _OutRow({
    required this.duel,
    required this.winner,
    required this.onTap,
  });

  final KnockoutDuel duel;
  final String winner;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final out = cardOfParticipant(duel.loser!);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
        child: Row(
          children: [
            ClipOval(
              child: SizedBox.square(
                dimension: 42,
                child: FaceSquare(
                  player: out,
                  ground: watchGround(ref, out, whole: false),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    out.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.textSmBold.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                  Row(
                    children: [
                      if (out.federation.trim().isNotEmpty) ...[
                        FederationFlag(
                          federation: out.federation,
                          width: 16,
                          height: 12,
                        ),
                        const SizedBox(width: 6),
                      ],
                      Text(
                        out.rating > 0 ? '${out.rating}' : '',
                        style: AppTypography.textXsMedium.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  'lost to $winner',
                  style: AppTypography.textXsMedium.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                Text(
                  '${pointsText(duel.pointsOf(duel.loser!))}–'
                  '${pointsText(duel.pointsOf(duel.winner!))}',
                  style: AppTypography.textSmBold.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
