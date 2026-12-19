import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'package:chessever2/utils/favorite_event_ids.dart';
import 'package:flutter/widgets.dart';

/// One per tournament route. A selection can resolve in multiple builds,
/// underneath another page, or be replaced before the next frame.
class TournamentDetailImpression {
  bool _sent = false;
  bool _scheduled = false;
  Map<String, Object>? _pending;

  void observe(
    BuildContext context, {
    required String? tournamentId,
    required String? tourId,
    required String tab,
  }) {
    if (_sent) return;
    _pending = null;
    if (tournamentId == null ||
        tournamentId.isEmpty ||
        tourId == null ||
        tourId.isEmpty ||
        ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    _pending = {
      'tournament_id': tournamentId,
      'tour_id': tourId,
      'initial_tab': tab,
    };
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      final properties = _pending;
      _pending = null;
      if (!context.mounted ||
          properties == null ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      _sent = true;
      Telemetry.log(TelemetryEvents.tournamentDetailViewed, properties);
    });
  }
}

/// The favorite provider also stores authors, collections and Smart Events.
/// Only a tournament membership transition belongs in this series. A synthetic
/// calendar alias may contain a name, so it is never sent as a public group ID.
void recordTournamentFollow({
  required String requestedId,
  required String storedId,
  required bool? before,
  required bool after,
  required bool adding,
}) {
  if (before == null ||
      before == after ||
      after != adding ||
      storedId.isEmpty ||
      isNonEventFavoriteId(requestedId) ||
      isNonEventFavoriteId(storedId)) {
    return;
  }
  Telemetry.log(TelemetryEvents.tournamentFollowChanged, {
    'is_favorited': after,
    'from_alias': isSyntheticFavoriteEventId(requestedId),
    if (!isSyntheticFavoriteEventId(storedId)) 'tournament_id': storedId,
  });
}
