import 'package:chessever2/screens/collections/event_view_shell.dart';
import 'package:chessever2/screens/rankings/federations_view.dart';
import 'package:chessever2/screens/rankings/memorial_view.dart';
import 'package:chessever2/screens/rankings/ranked_players_view.dart';
import 'package:chessever2/screens/rankings/time_machine_view.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:flutter/material.dart';

/// Discovery › Rankings: the website's four rankings pages as tabs. Players
/// by FIDE rating, the federations, every list since 1971, and the Memorial.
class RankingsScreen extends StatefulWidget {
  const RankingsScreen({super.key});

  static Future<void> open(BuildContext context) {
    HapticFeedbackService.cardTap();
    return Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const RankingsScreen()));
  }

  @override
  State<RankingsScreen> createState() => _RankingsScreenState();
}

class _RankingsScreenState extends State<RankingsScreen> {
  static const _timeMachine = 2;
  int _tab = 0;
  String _search = '';

  @override
  Widget build(BuildContext context) {
    String searchOn(int tab) => tab == _tab ? _search : '';
    return EventViewShell(
      title: 'Rankings',
      tabs: const ['Players', 'Countries', 'Time Machine', 'Memorial'],
      dotScope: 'rankings.tab',
      onTabChanged: (tab) => setState(() => _tab = tab),
      search: EventViewSearch(
        // The Time Machine finds its players itself.
        tabs: const {0, 1, 3},
        hintText: switch (_tab) {
          1 => 'Country or code',
          3 => 'Name, country or rating',
          _ => 'Name or FIDE ID',
        },
        onQuery: (query) => setState(() => _search = query),
      ),
      pageBuilder: (context, index) => switch (index) {
        0 => RankedPlayersView(search: searchOn(0)),
        1 => FederationsView(search: searchOn(1)),
        _timeMachine => TimeMachineView(visible: _tab == _timeMachine),
        _ => MemorialView(search: searchOn(3)),
      },
    );
  }
}
