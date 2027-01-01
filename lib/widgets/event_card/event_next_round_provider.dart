import 'dart:async';

import 'package:chessever2/providers/app_resume_signal_provider.dart';
import 'package:chessever2/repository/supabase/round/round.dart';
import 'package:chessever2/repository/supabase/round/round_repository.dart';
import 'package:chessever2/repository/supabase/tour/tour_repository.dart';
import 'package:chessever2/screens/group_event/providers/live_group_broadcast_id_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// How long after its planned start a round nobody has played yet is still
/// the next one. Organizers run late (World Rapid 2026, round 5: 66 minutes);
/// a round that is never played is gone after this.
const Duration lateRoundGrace = Duration(hours: 6);

/// What stands in the countdown's place once the planned start has passed.
const String lateRoundLabel = 'starting soon';

class NextRoundInfo {
  final String name;

  /// Planned start, local time. In the past for a round that is late.
  final DateTime startsAt;

  const NextRoundInfo({required this.name, required this.startsAt});

  bool isLate(DateTime now) => !startsAt.isAfter(now);
}

bool _isOverdue(Round round, DateTime now) {
  final startsAt = round.startsAt;
  return startsAt != null &&
      !startsAt.isAfter(now) &&
      now.difference(startsAt) <= lateRoundGrace;
}

/// The next round of an event, from the [rounds] of all its sections: the
/// earliest planned one that has not begun and is at most [lateRoundGrace]
/// late, so a late round comes before every future one. On equal starts the
/// first in [rounds] wins.
///
/// [begunRoundIds] are the rounds with a move or a result in any game.
/// The website and the desktop app follow the same rule.
NextRoundInfo? pickNextRound(
  Iterable<Round> rounds, {
  required Set<String> begunRoundIds,
  required DateTime now,
}) {
  final best = _nextRound(rounds, begunRoundIds: begunRoundIds, now: now);
  return best == null
      ? null
      : NextRoundInfo(name: best.name, startsAt: best.startsAt!.toLocal());
}

Round? _nextRound(
  Iterable<Round> rounds, {
  required Set<String> begunRoundIds,
  required DateTime now,
}) {
  Round? best;
  for (final round in rounds) {
    final startsAt = round.startsAt;
    if (startsAt == null || begunRoundIds.contains(round.id)) continue;
    if (!startsAt.isAfter(now) && !_isOverdue(round, now)) continue;
    if (best == null || startsAt.isBefore(best.startsAt!)) best = round;
  }
  return best;
}

/// The rounds of [rounds] that [pickNextRound] must know to have begun: every
/// late one, and, once the event is under way, the one it would name. Rounds
/// are played before their planned start too: "Runda 8 in 1h" stood on an
/// event whose Runda 8 was a day old. Null when that cannot be read.
@visibleForTesting
Future<Set<String>?> begunBeforeNext(
  Iterable<Round> rounds, {
  required DateTime now,
  required Future<Set<String>> Function(List<String> roundIds) read,
}) async {
  final late = {
    for (final round in rounds)
      if (_isOverdue(round, now)) round.id,
  };
  final underWay = rounds.any(
    (round) => round.startsAt?.isAfter(now) == false,
  );
  final begun = <String>{}, asked = <String>{};
  for (var tries = 0; tries < 4; tries++) {
    final next = _nextRound(
      rounds,
      begunRoundIds: tries == 0 ? late : begun,
      now: now,
    );
    final ask = {
      ...late,
      if (underWay && next != null) next.id,
    }.difference(asked);
    if (ask.isEmpty) break;
    try {
      begun.addAll(await read(ask.toList(growable: false)));
    } catch (e) {
      debugPrint('[eventNextRoundProvider] begun rounds: $e');
      return null;
    }
    asked.addAll(ask);
  }
  return begun;
}

/// The round a line may name right now. Once its start has passed, an answer
/// from before the event was live is held back until the new one is there: it
/// may name the round that was just played.
NextRoundInfo? nextRoundToShow(AsyncValue<NextRoundInfo?> answer) {
  final round = answer.valueOrNull;
  if (round == null) return null;
  return answer.isReloading && round.isLate(DateTime.now()) ? null : round;
}

/// Resolves the next round ([pickNextRound]) across every tour that belongs to
/// the given group-broadcast event. Calendar/community events have no rounds
/// in our DB, so we skip the network call for those.
///
/// Two reads, and a third small one once the event is under way. An event in play shows LIVE instead, so
/// nothing is read for it, and the round is resolved again when play stops.
///
/// Kept alive on purpose: keeping the resolved round in cache across
/// scrolls prevents the card from flipping back to its loading/shimmer state
/// every time a card leaves and re-enters the viewport.
final eventNextRoundProvider = FutureProvider.autoDispose
    .family<NextRoundInfo?, String>((ref, eventId) async {
      ref.keepAlive();
      if (eventId.startsWith('cal_event_')) return null;

      final isLive = ref.watch(
        liveGroupBroadcastIdsProvider.select(
          (ids) => ids.valueOrNull?.contains(eventId) ?? false,
        ),
      );
      if (isLive) return null;

      NextRoundInfo? next;
      Timer? timer;
      var replaced = false;
      ref.onDispose(() {
        replaced = true;
        timer?.cancel();
      });
      // The round may have been played while the app was in the background.
      ref.listen(appResumedSignalProvider, (_, __) {
        if (next?.isLate(DateTime.now()) ?? false) ref.invalidateSelf();
      });

      try {
        final tourRepo = ref.read(tourRepositoryProvider);
        final roundRepo = ref.read(roundRepositoryProvider);
        final tours = await tourRepo.getTourByGroupId(eventId);
        if (tours.isEmpty) return null;

        final tourIds = tours.map((t) => t.id).toList(growable: false);
        final grouped = await roundRepo.getRoundsByTourIds(tourIds);
        final rounds = grouped.values.expand((rounds) => rounds).toList();

        final now = DateTime.now();
        final known = await begunBeforeNext(
          rounds,
          now: now,
          read: roundRepo.getBegunRoundIds,
        );
        // Unknown: name no late round rather than one already played.
        final begun =
            known ??
            {
              for (final round in rounds)
                if (_isOverdue(round, now)) round.id,
            };

        next = pickNextRound(rounds, begunRoundIds: begun, now: now);
      } catch (e) {
        debugPrint('[eventNextRoundProvider] $eventId: $e');
        return null;
      }

      final found = next;
      if (found != null && !replaced) {
        // The words change at the planned start, without a new read; a round
        // still not played at the end of its grace makes way for the next.
        void at(DateTime time, void Function() act) {
          final wait = time.difference(DateTime.now());
          timer = Timer(wait + const Duration(seconds: 1), act);
        }

        final graceEnds = found.startsAt.add(lateRoundGrace);
        if (found.isLate(DateTime.now())) {
          at(graceEnds, ref.invalidateSelf);
        } else {
          at(found.startsAt, () {
            at(graceEnds, ref.invalidateSelf);
            ref.notifyListeners();
          });
        }
      }
      return found;
    });
