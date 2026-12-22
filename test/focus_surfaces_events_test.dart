import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/screens/group_event/model/about_tour_model.dart';
import 'package:chessever2/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever2/screens/my_space/models/space_shortcut.dart';
import 'package:chessever2/screens/my_space/navigation/space_shortcut_navigator.dart';
import 'package:chessever2/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever2/screens/tour_detail/games_tour/utils/round_space_shortcut.dart';
import 'package:chessever2/screens/tour_detail/team_tour/team_space_shortcut.dart';
import 'package:chessever2/widgets/event_card/event_context_menu.dart';
import 'package:flutter_test/flutter_test.dart';

GroupEventCardModel _broadcastEvent() {
  final start = DateTime(2026, 8, 1);
  final end = DateTime(2026, 8, 9);
  return GroupEventCardModel(
    id: 'group-1',
    title: 'Sinquefield Cup 2026',
    dates: 'Aug 1 - 9, 2026',
    maxAvgElo: 2760,
    timeUntilStart: '',
    tourEventCategory: TourEventCategory.completed,
    timeControl: '90+30',
    startDate: start,
    endDate: end,
  );
}

const _about = AboutTourModel(
  id: 'tour-1',
  slug: 'sinquefield-cup-2026',
  name: 'Sinquefield Cup 2026',
  description: '',
  imageUrl: '',
  players: [],
  timeControl: '90+30',
  date: 'Aug 1 - 9, 2026',
  location: 'Saint Louis',
  websiteUrl: '',
  standingsUrl: '',
  tourUrl: '',
  groupBroadcastId: 'group-1',
);

final _round = GamesAppBarModel(
  id: 'round-5',
  name: 'Round 5',
  startsAt: DateTime(2026, 8, 5, 19),
  roundStatus: RoundStatus.completed,
  sourceRoundIds: const ['round-5'],
);

void main() {
  group('round pins', () {
    test('round draft carries what the round opener needs', () {
      final draft = roundSpaceDraft(
        round: _round,
        tourId: 'tour-1',
        groupBroadcastId: 'group-1',
        eventName: 'Sinquefield Cup 2026',
      )!;
      expect(draft.kind, SpaceShortcutKind.round);
      expect(draft.targetId, 'round-5');
      expect(draft.title, 'Round 5');
      expect(draft.subtitle, 'Sinquefield Cup 2026');
      expect(draft.params, {
        'tourId': 'tour-1',
        'groupBroadcastId': 'group-1',
        'eventName': 'Sinquefield Cup 2026',
      });
    });

    test('a synthetic knockout stage keeps its real rounds alongside', () {
      final stage = GamesAppBarModel(
        id: 'knockout-stage-tour-1-final',
        name: 'Final',
        startsAt: null,
        roundStatus: RoundStatus.completed,
        sourceRoundIds: const ['r-a', 'r-b'],
      );
      final draft = roundSpaceDraft(round: stage, tourId: 'tour-1')!;
      expect(draft.targetId, 'knockout-stage-tour-1-final');
      expect(draft.params['tourId'], 'tour-1');
      expect(draft.params['sourceRoundIds'], ['r-a', 'r-b']);
    });

    test('no pin for gamebase-only events or rounds with nowhere to open', () {
      expect(
        roundSpaceDraft(round: _round, tourId: 'gamebase::Tata Steel 2024'),
        isNull,
      );
      expect(roundSpaceDraft(round: _round, tourId: null), isNull);
    });
  });

  group('event pins and team menus', () {
    test('the event 3-dot pin dedupes with the card, keeps the category', () {
      final broadcast = GroupBroadcast(
        id: 'group-1',
        createdAt: DateTime(2026, 7, 1),
        name: 'Sinquefield Cup 2026',
        search: const [],
      );
      final draft = tournamentEventSpaceDraft(
        broadcast: broadcast,
        about: _about,
      )!;
      expect(draft.key, eventSpaceDraft(_broadcastEvent()).key);
      expect(draft.params['tourId'], 'tour-1');
    });

    test('no round pin inside a gamebase-only virtual event', () {
      expect(
        roundSpaceDraft(
          round: _round,
          tourId: 'gamebase::Tata Steel 2024',
          groupBroadcastId: 'gamebase::Tata Steel 2024',
        ),
        isNull,
      );
    });

    // Nothing pins a team any more, but older builds stored team pins as
    // this team page link, and those pins keep opening the team scorecard.
    test('an older team pin still opens its team scorecard', () {
      final url = teamPageShareUrl(about: _about, teamName: 'Norway')!;
      expect(
        url,
        'https://chessever.com/broadcast/sinquefield-cup-2026/tour-1'
        '/team/Norway',
      );
      final uri = Uri.parse(url);
      expect(isRoutableSpaceLink(uri), isTrue);
      final target = spaceBroadcastLinkTarget(uri)!;
      expect(target.eventId, 'tour-1');
      expect(target.teamName, 'Norway');
      expect(target.playerFideId, isNull);
    });
  });
}
