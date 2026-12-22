import 'dart:async';
import 'dart:io';

import 'package:chessever2/providers/app_resume_signal_provider.dart';
import 'package:chessever2/providers/live_refresh.dart';
import 'package:chessever2/repository/api_utils/api_exceptions.dart';
import 'package:chessever2/repository/supabase/game/game_repository.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/repository/supabase/round/round.dart';
import 'package:chessever2/repository/supabase/settings/settings.dart';
import 'package:chessever2/repository/supabase/settings/settings_repository.dart';
import 'package:chessever2/repository/supabase/tour/tour.dart';
import 'package:chessever2/utils/owned_stream.dart';
import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const liveIndicatorStaleAfter = Duration(hours: 2);
const _liveIndicatorRefreshInterval = Duration(minutes: 1);

/// How long the last answer stands while the server fails.
const _liveAnswerStandsFor = Duration(minutes: 10);

/// Shortest time between two server checks caused by the live rounds
/// changing. In a Swiss event rounds come and go every few seconds, and each
/// change cost every open app a call (14 a minute measured on the website
/// during a Titled Tuesday).
final liveIdsResolveGapProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 15),
);

final configuredLiveGroupBroadcastIdsProvider =
    AutoDisposeStreamProvider<List<String>>(
      (ref) => ownedStream(
        ref,
        watchLiveSettingIds(ref, (settings) => settings.liveGroupBroadcastIds),
      ),
    );

final _strictLiveGroupBroadcastResolverProvider =
    AutoDisposeProvider<_StrictLiveGroupBroadcastResolver>(
      (ref) => _StrictLiveGroupBroadcastResolver(
        gameRepository: ref.read(gameRepositoryProvider),
      ),
    );

/// The events in play, by the server's strict rule. Asked:
///
/// * once the live settings are known, and on return to the app;
/// * at once when the server's list of live events changes, and at most once
///   per [liveIdsResolveGapProvider] when only live rounds inside them do;
/// * a minute after the last answer, for the rule's activity cutoff.
///
/// One timer holds the next ask, and nothing is asked while the app is in the
/// background. When a call fails the last answer stands for
/// [_liveAnswerStandsFor], then nothing is called live, and the next call
/// waits longer each time, whatever changes meanwhile.
final liveGroupBroadcastIdsProvider = AutoDisposeStreamProvider<List<String>>((
  ref,
) {
  final resolver = ref.read(_strictLiveGroupBroadcastResolverProvider);
  final gap = ref.read(liveIdsResolveGapProvider);
  final controller = StreamController<List<String>>();
  final retry = LiveRetryGate();
  Settings? settings;
  var hasSettings = false;
  var foreground = ref.read(appInForegroundProvider);
  // The next settings row is resolved even if it changed nothing: the first
  // one, and the first after a return to the app.
  var recheck = true;
  // Bumped per call and on leaving the app; a call whose number is no longer
  // current (one frozen while the app was suspended) publishes nothing.
  var generation = 0;
  var asking = false;
  // What changed during a call: null nothing, zero ask again at once.
  Duration? askAfter;
  DateTime? askedAt;
  DateTime? answeredAt;
  Timer? next;
  List<String>? lastResolvedIds;

  bool answerIsOld() {
    final at = answeredAt;
    return at != null &&
        DateTime.now().difference(at).abs() >= _liveAnswerStandsFor;
  }

  void emit(List<String> ids) {
    if (controller.isClosed) return;
    final last = lastResolvedIds;
    if (last != null && setEquals(last.toSet(), ids.toSet())) return;
    lastResolvedIds = List<String>.unmodifiable(ids);
    controller.add(lastResolvedIds!);
  }

  late Future<void> Function() ask;

  void askIn(Duration wait) {
    next?.cancel();
    next = controller.isClosed || !foreground
        ? null
        : Timer(wait, () => unawaited(ask()));
  }

  ask = () async {
    next?.cancel();
    next = null;
    if (controller.isClosed || !foreground || !hasSettings) return;
    final mine = ++generation;
    asking = true;
    askAfter = null;
    askedAt = DateTime.now();
    try {
      final ids = await resolver
          .resolve(liveRoundIds: settings?.liveRoundIds ?? const <String>[])
          .timeout(kLiveReadTimeout);
      if (controller.isClosed || mine != generation) return;
      retry.reset();
      answeredAt = DateTime.now();
      emit(ids);
      askIn(askAfter ?? _liveIndicatorRefreshInterval);
    } catch (error, stackTrace) {
      if (controller.isClosed || mine != generation) return;
      _logStrictLiveResolveIssue('resolve live event IDs', error, stackTrace);
      final now = DateTime.now();
      retry.failed(now);
      if (answerIsOld()) emit(const <String>[]);
      final wait = retry.remaining(now);
      askIn(wait < gap ? gap : wait);
    } finally {
      if (mine == generation) asking = false;
    }
  };

  void changed({required bool atOnce}) {
    if (asking) {
      if (atOnce || askAfter == null) askAfter = atOnce ? Duration.zero : gap;
      return;
    }
    // After a failure the next ask is already set, later each time.
    if (retry.failing) return;
    final last = askedAt;
    final since = last == null ? gap : DateTime.now().difference(last);
    if (atOnce || since.isNegative || since >= gap) {
      unawaited(ask());
    } else {
      askIn(gap - since);
    }
  }

  // Unblock first-load callers immediately; strict IDs will stream in later.
  emit(const <String>[]);

  ref.listen<AsyncValue<Settings?>>(liveSettingsProvider, (_, value) {
    if (!value.hasValue || value.isLoading) return;
    final before = settings;
    final now = value.value;
    settings = now;
    hasSettings = true;
    bool same(List<String> Function(Settings) ids) => setEquals(
      (before == null ? const <String>[] : ids(before)).toSet(),
      (now == null ? const <String>[] : ids(now)).toSet(),
    );
    final sameEvents = same((s) => s.liveGroupBroadcastIds);
    if (recheck || !sameEvents) {
      recheck = false;
      changed(atOnce: true);
    } else if (!same((s) => s.liveRoundIds)) {
      changed(atOnce: false);
    }
  }, fireImmediately: true);

  // Leaving stops the timer and drops a call in flight. The settings stream
  // opens again on return and its first row asks; the timer is there for when
  // that stream cannot.
  ref.listen<bool>(appInForegroundProvider, (_, visible) {
    foreground = visible;
    next?.cancel();
    next = null;
    if (!visible) {
      generation++;
      asking = false;
      return;
    }
    recheck = true;
    retry.reset();
    askIn(
      answerIsOld()
          ? const Duration(seconds: 5)
          : _liveIndicatorRefreshInterval,
    );
  });

  ref.onDispose(() {
    next?.cancel();
    unawaited(controller.close());
  });

  return controller.stream;
});

class _StrictLiveGroupBroadcastResolver {
  const _StrictLiveGroupBroadcastResolver({required this.gameRepository});

  final GameRepository gameRepository;

  Future<List<String>> resolve({required List<String> liveRoundIds}) async {
    return gameRepository.getStrictLiveGroupBroadcastIds(
      liveRoundIds: liveRoundIds,
      staleAfterSeconds: liveIndicatorStaleAfter.inSeconds,
    );
  }
}

/// Whether [error] is an expected connectivity hiccup (offline / timeout)
/// rather than a genuine defect.
///
/// Connectivity errors are an expected, gracefully-handled state (the resolver
/// preserves its last good live list), so they are logged tersely and without
/// a stack trace; everything else keeps the full diagnostic.
@visibleForTesting
bool isExpectedLiveResolveError(Object error) {
  return error is NetworkException ||
      error is SocketException ||
      error is TimeoutException;
}

void _logStrictLiveResolveIssue(
  String label,
  Object error,
  StackTrace stackTrace,
) {
  if (isExpectedLiveResolveError(error)) {
    debugPrint(
      '[StrictLiveEvents] $label unavailable (offline/transient): $error',
    );
    return;
  }
  debugPrint('[StrictLiveEvents] Failed to $label: $error\n$stackTrace');
}

@visibleForTesting
bool matchesConfiguredLiveGroup(
  GroupBroadcast broadcast,
  Iterable<String> configuredLiveEntries,
) {
  return configuredLiveEntries.contains(broadcast.id) ||
      configuredLiveEntries.contains(broadcast.name);
}

@visibleForTesting
bool isFreshLiveRoundActivity({
  required DateTime? activityAt,
  required DateTime now,
  Duration staleAfter = liveIndicatorStaleAfter,
}) {
  if (activityAt == null) {
    return false;
  }

  return !now.isAfter(activityAt.add(staleAfter));
}

@visibleForTesting
List<String> computeStrictLiveGroupBroadcastIds({
  required List<GroupBroadcast> broadcasts,
  required Iterable<String> configuredLiveEntries,
  required Map<String, List<Tour>> toursByGroupBroadcastId,
  required List<Round> liveRounds,
  required Map<String, DateTime> latestMoveTimesByRoundId,
  DateTime? now,
  Duration staleAfter = liveIndicatorStaleAfter,
}) {
  if (broadcasts.isEmpty || liveRounds.isEmpty) {
    return const <String>[];
  }

  final effectiveNow = now ?? DateTime.now();
  final tourIdToGroupBroadcastId = <String, String>{};
  for (final entry in toursByGroupBroadcastId.entries) {
    for (final tour in entry.value) {
      tourIdToGroupBroadcastId[tour.id] = entry.key;
    }
  }

  final liveRoundsByGroupBroadcastId = <String, List<Round>>{};
  for (final round in liveRounds) {
    final groupBroadcastId = tourIdToGroupBroadcastId[round.tourId];
    if (groupBroadcastId == null) {
      continue;
    }
    liveRoundsByGroupBroadcastId
        .putIfAbsent(groupBroadcastId, () => <Round>[])
        .add(round);
  }

  final strictLiveIds = <String>[];
  for (final broadcast in broadcasts) {
    if (!matchesConfiguredLiveGroup(broadcast, configuredLiveEntries)) {
      continue;
    }

    final rounds = liveRoundsByGroupBroadcastId[broadcast.id];
    if (rounds == null || rounds.isEmpty) {
      continue;
    }

    final hasFreshActivity = rounds.any((round) {
      final activityAt = latestMoveTimesByRoundId[round.id] ?? round.startsAt;
      return isFreshLiveRoundActivity(
        activityAt: activityAt,
        now: effectiveNow,
        staleAfter: staleAfter,
      );
    });

    if (hasFreshActivity) {
      strictLiveIds.add(broadcast.id);
    }
  }

  return List<String>.unmodifiable(strictLiveIds);
}
