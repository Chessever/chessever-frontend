import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chessever2/services/restart_safety.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'dart:math' as math;

import 'package:chessever2/repository/gamebase/gamebase_repository.dart';
import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/providers/prep_downloaded_photo.dart';
import 'package:chessever2/services/background_grace.dart';
import 'package:chessever2/services/import_jobs/import_eta.dart';
import 'package:chessever2/services/import_jobs/import_job_model.dart';
import 'package:chessever2/services/import_jobs/import_jobs_provider.dart';
import 'package:chessever2/services/import_jobs/import_progress_copy.dart';
import 'package:chessever2/screens/my_prep/services/prep_analysis.dart';
import 'package:chessever2/screens/my_prep/services/prep_index.dart';
import 'package:chessever2/screens/my_prep/services/prep_repository.dart';
import 'package:chessever2/screens/my_prep/services/prep_watch.dart';
import 'package:chessever2/services/game_tree/game_tree_registry.dart';
import 'package:chessever2/services/game_tree/game_tree_service.dart';
import 'package:chessever2/services/game_tree/game_tree_store.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// How often the reader's own accounts are brought up to date: three times
/// a day, against the server's daily refresh for everyone else.
const Duration kPrepMineRefreshEvery = Duration(hours: 8);

/// How stale an opponent's or favorite's games may be before opening it
/// checks for new ones.
const Duration kPrepOthersRefreshEvery = Duration(hours: 24);

/// The first wait after a failed download. Each further failure in a row
/// waits four times longer, up to [kPrepRetryMax]: 2 min, 8 min, 32 min,
/// about 2 h, about 8.5 h, then a day.
const Duration kPrepRetryFirst = Duration(minutes: 2);

/// The longest wait between background tries. A failure that asking again
/// cannot fix (a missing account, a too-large selection) waits this long at
/// once, so it still recovers by itself once the cause goes away.
const Duration kPrepRetryMax = Duration(hours: 24);

/// How often the open app looks for refreshes that have come due. The look
/// itself is local; only a due account reaches the server.
const Duration kPrepFreshnessTick = Duration(minutes: 2);

/// How long a background refresh waits after [failures] downloads failed in
/// a row (1 for the first). [roll] in [0, 1) spreads it by ±20%, so phones
/// that failed together during an outage do not all come back together.
/// The server's [retryAfter] is a floor.
Duration prepRetryDelay(
  int failures, {
  bool permanent = false,
  Duration? retryAfter,
  double? roll,
}) {
  final steps = (failures < 1 ? 1 : failures) - 1;
  final base = permanent
      ? kPrepRetryMax
      : Duration(
          milliseconds: math
              .min(
                kPrepRetryFirst.inMilliseconds *
                    math.pow(4, math.min(steps, 8)),
                kPrepRetryMax.inMilliseconds.toDouble(),
              )
              .round(),
        );
  final spread = 0.8 + 0.4 * (roll ?? math.Random().nextDouble());
  final delay = Duration(
    milliseconds: math.min(
      (base.inMilliseconds * spread).round(),
      kPrepRetryMax.inMilliseconds,
    ),
  );
  return retryAfter != null && retryAfter > delay ? retryAfter : delay;
}

final prepRepositoryProvider = Provider<PrepRepository>((ref) {
  final repo = PrepRepository(ref.read(gamebaseRepositoryProvider));
  ref.onDispose(repo.dispose);
  return repo;
});

// ------------------------------------------------------------------ store

/// Every Prep profile on this device, persisted as one JSON file next to
/// the downloaded games.
final prepProfilesProvider =
    StateNotifierProvider<PrepProfilesNotifier, AsyncValue<List<PrepProfile>>>(
      (ref) => PrepProfilesNotifier(ref),
    );

final prepProfileProvider = Provider.autoDispose.family<PrepProfile?, String>((
  ref,
  id,
) {
  final profiles = ref.watch(prepProfilesProvider).valueOrNull;
  for (final p in profiles ?? const <PrepProfile>[]) {
    if (p.id == id) return p;
  }
  return null;
});

final prepProfilesOfKindProvider = Provider.autoDispose
    .family<List<PrepProfile>?, PrepKind>((ref, kind) {
      final profiles = ref.watch(prepProfilesProvider).valueOrNull;
      if (profiles == null) return null;
      return [
        for (final p in profiles)
          if (p.kind == kind) p,
      ];
    });

class PrepProfilesNotifier
    extends StateNotifier<AsyncValue<List<PrepProfile>>> {
  PrepProfilesNotifier(this._ref) : super(const AsyncValue.loading()) {
    unawaited(_load());
  }

  final Ref _ref;
  Future<void> _writing = Future.value();
  final Map<String, Completer<void>> _sourceMaintenance = {};

  /// Server writes for stars, one at a time and in order.
  Future<void> _watchWriting = Future.value();

  /// Profiles whose star came off (or which were removed) while the server
  /// could not be told. Saved with the profiles and retried at the next
  /// launch, so an unstarred player never keeps notifying.
  final Set<String> _unwatchPending = {};

  /// Starred profiles the server has taken. Profiles are also rebuilt on
  /// the reader's other devices, so a star the server took and no longer
  /// holds was taken off on another device, and comes off here too. Saved
  /// with the profiles.
  final Set<String> _watchAcked = {};

  @visibleForTesting
  Future<void> debugDrainWrites() => _writing;

  /// Reads of the server's stars under way (launch, a push).
  Future<void> _watchReading = Future.value();

  @visibleForTesting
  Future<void> debugDrainWatches() async {
    await _watchReading;
    await _watchWriting;
    await _writing;
  }

  List<PrepProfile> get _profiles => state.valueOrNull ?? const [];

  Future<File> _file() async =>
      File('${(await PrepRepository.prepDirectory()).path}/profiles.json');

  Future<void> _load() async {
    try {
      final file = await _file();
      if (!await file.exists()) {
        state = const AsyncValue.data([]);
        return;
      }
      final json = jsonDecode(await file.readAsString());
      if (json is Map && json['unwatch'] is List) {
        _unwatchPending.addAll((json['unwatch'] as List).whereType<String>());
      }
      if (json is Map && json['watched'] is List) {
        _watchAcked.addAll((json['watched'] as List).whereType<String>());
      }
      state = AsyncValue.data([
        if (json is Map && json['profiles'] is List)
          for (final raw in json['profiles'] as List)
            ?PrepProfile.fromJson(raw),
      ]);
      _watchReading = _reconcileWatches();
    } catch (error, stack) {
      debugPrint('[MyPrep] profiles failed to load: $error');
      state = AsyncValue.error(error, stack);
    }
  }

  void _set(List<PrepProfile> profiles) {
    final before = _profiles;
    state = AsyncValue.data(List.unmodifiable(profiles));
    _mirrorWatches(before, profiles);
    _persist(profiles);
  }

  void _persist(List<PrepProfile> profiles) {
    final unwatch = _unwatchPending.toList();
    final watched = _watchAcked.toList();
    // Serialized so an older snapshot can never land after a newer one.
    _writing = _writing.then((_) async {
      try {
        final file = await _file();
        final temp = File('${file.path}.tmp');
        await temp.writeAsString(
          jsonEncode({
            'version': 1,
            'profiles': [for (final p in profiles) p.toJson()],
            if (unwatch.isNotEmpty) 'unwatch': unwatch,
            if (watched.isNotEmpty) 'watched': watched,
          }),
          flush: true,
        );
        await temp.rename(file.path);
      } catch (error) {
        debugPrint('[MyPrep] profiles failed to save: $error');
      }
    });
  }

  // ---------------------------------------------------------------- stars

  /// Changes the star and its alert choice together. Only Notify me mirrors
  /// a watch to the server; a quiet star still survives a restart.
  void setStar(
    String profileId, {
    required bool starred,
    bool alerts = false,
  }) => edit(
    profileId,
    (p) => p.copyWith(
      watching: starred && alerts,
      starredWithoutAlerts: starred && !alerts,
    ),
  );

  void setWatching(String profileId, bool watching) =>
      setStar(profileId, starred: watching, alerts: watching);

  /// A push arrived for [profileId], which this device holds without its
  /// star. An unstar the server has not heard is told again, so the pushes
  /// stop. Otherwise the server decides: still starred there, another of
  /// the reader's devices starred it and the star shows here too; not
  /// starred there, the push was an old one. A profile this device does
  /// not hold is left alone: only the reader stops it, with [stopWatch].
  void settleWatch(String profileId) {
    final profile = byId(profileId);
    if (profile == null || prepWatchSignature(profile) != null) return;
    if (_unwatchPending.contains(profileId) || !prepCanWatch(profile)) {
      _queueUnwatch(profileId);
      return;
    }
    _watchReading = () async {
      final onServer = await _ref.read(prepWatchRemoteProvider).watched();
      if (!mounted || onServer == null || !onServer.containsKey(profileId)) {
        return;
      }
      final now = byId(profileId);
      if (now == null || now.watching || _unwatchPending.contains(profileId)) {
        return;
      }
      setWatching(profileId, true);
    }();
  }

  /// The reader stopped the alerts of [profileId], a profile this device
  /// does not hold, from its push.
  void stopWatch(String profileId) => _queueUnwatch(profileId);

  /// Tells the server about every star that changed between [before] and
  /// [after]: a new or edited starred profile is written again, one that
  /// lost its star, its online accounts or its place is cleared.
  void _mirrorWatches(List<PrepProfile> before, List<PrepProfile> after) {
    final was = <String, String>{
      for (final p in before)
        if (prepWatchSignature(p) case final signature?) p.id: signature,
    };
    final watched = <String>{};
    for (final p in after) {
      final signature = prepWatchSignature(p);
      if (signature == null) continue;
      watched.add(p.id);
      if (signature != was[p.id]) _queueWatch(p.id);
    }
    for (final id in was.keys) {
      if (!watched.contains(id)) _queueUnwatch(id);
    }
  }

  /// Once per launch: retries the unstars that did not reach the server,
  /// takes the stars the reader changed on another device, and writes every
  /// star again, which also carries today's UTC offset.
  Future<void> _reconcileWatches() async {
    for (final id in _unwatchPending.toList()) {
      _queueUnwatch(id);
    }
    // As they stood before the read: a star the reader touches while it is
    // under way is theirs, and the read is already older than it.
    final starred = {
      for (final p in _profiles)
        if (p.watching) p.id,
    };
    final quiet = {
      for (final p in _profiles)
        if (p.starredWithoutAlerts) p.id,
    };
    final acked = {..._watchAcked};
    final onServer = await _ref.read(prepWatchRemoteProvider).watched();
    if (!mounted) return;
    if (onServer != null) {
      var changed = false;
      final next = [
        for (final p in _profiles)
          if (_unwatchPending.contains(p.id) ||
              !prepCanWatch(p) ||
              p.starredWithoutAlerts != quiet.contains(p.id))
            p
          else if (p.watching &&
              starred.contains(p.id) &&
              acked.contains(p.id) &&
              !onServer.containsKey(p.id))
            // Unstarred on another device.
            () {
              changed = true;
              _watchAcked.remove(p.id);
              return p.copyWith(watching: false);
            }()
          else if (!p.watching &&
              !starred.contains(p.id) &&
              onServer.containsKey(p.id))
            // Starred on another device.
            () {
              changed = true;
              _watchAcked.add(p.id);
              return p.copyWith(watching: true, starredWithoutAlerts: false);
            }()
          else
            p,
      ];
      if (changed) {
        // The server already holds these: nothing is written for a star
        // it has, nor cleared for one it dropped.
        state = AsyncValue.data(List.unmodifiable(next));
        _persist(next);
      }
    }
    // A star set while the read was under way was written when it was set.
    for (final p in _profiles) {
      if (starred.contains(p.id) && prepWatchSignature(p) != null) {
        _queueWatch(p.id);
      }
    }
  }

  void _queueWatch(String profileId) {
    if (_unwatchPending.remove(profileId)) _persist(_profiles);
    _watchWriting = _watchWriting.then((_) async {
      if (!mounted) return;
      // The newest copy: it may have changed while earlier writes ran.
      final profile = byId(profileId);
      if (profile == null || prepWatchSignature(profile) == null) return;
      // A failure is retried by the next launch's reconcile.
      final done = await _ref.read(prepWatchRemoteProvider).watch(profile);
      if (done && mounted && _watchAcked.add(profileId)) _persist(_profiles);
    });
  }

  void _queueUnwatch(String profileId) {
    final pending = _unwatchPending.add(profileId);
    if (_watchAcked.remove(profileId) || pending) _persist(_profiles);
    _watchWriting = _watchWriting.then((_) async {
      if (!mounted) return;
      final profile = byId(profileId);
      if (profile != null && prepWatchSignature(profile) != null) {
        // Starred again since: the watch queued with it wins.
        if (_unwatchPending.remove(profileId)) _persist(_profiles);
        return;
      }
      final done = await _ref.read(prepWatchRemoteProvider).unwatch(profileId);
      if (done && mounted && _unwatchPending.remove(profileId)) {
        _persist(_profiles);
      }
    });
  }

  PrepProfile? byId(String id) {
    for (final p in _profiles) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// The profile already holding [account], if any (one account belongs to
  /// one profile, so its stored games are never shared).
  PrepProfile? owning(PrepSource source, String username) {
    final key = '${source.name}:${username.trim().toLowerCase()}';
    for (final p in _profiles) {
      if (p.accounts.any((a) => a.key == key)) return p;
    }
    return null;
  }

  PrepProfile create({
    required PrepKind kind,
    required String name,
    required List<PrepAccount> accounts,
    String? favoriteId,
    String? fideIdentity,
  }) {
    if (!state.hasValue) {
      throw const PrepException('Wait for your saved profiles to load.');
    }
    for (final account in accounts) {
      if (owning(account.source, account.externalId ?? account.username) !=
          null) {
        throw const PrepException(
          'This source is already attached to another profile.',
        );
      }
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final profile = PrepProfile(
      id: '${kind.name}-$now-${_profiles.length}',
      kind: kind,
      name: name.trim(),
      createdAtMs: now,
      accounts: accounts,
      favoriteId: favoriteId,
      fideIdentity: fideIdentity,
    );
    _set([profile, ..._profiles]);
    // Every caller is a reader's own add (cloud sync rebuilds through
    // `restore`, not here).
    Telemetry.log(TelemetryEvents.prepProfileCreated, {
      'profile_kind': kind.name,
      'sources': [for (final account in accounts) account.source.name],
      'sources_count': accounts.length,
      'from_favorite': favoriteId != null,
    });
    return profile;
  }

  void update(PrepProfile profile) {
    _set([for (final p in _profiles) p.id == profile.id ? profile : p]);
  }

  /// Puts [profile], made on another of the reader's devices, on this one,
  /// without its games, and returns the profile now holding its sources.
  ///
  /// It keeps its id, so its My Space card and its star go on meaning the
  /// same profile. The reader has one profile of their own, though: when
  /// this device already has it, the sources it lacks join it instead.
  /// Null when nothing was added: it is held already, has no sources, or
  /// its sources belong to profiles here.
  PrepProfile? restore(PrepProfile profile) {
    if (!state.hasValue || byId(profile.id) != null) return null;
    final free = [
      for (final account in profile.accounts)
        if (owning(account.source, account.externalId ?? account.username) ==
            null)
          account,
    ];
    if (free.isEmpty) return null;
    final own = profile.kind == PrepKind.mine
        ? _profiles.where((p) => p.kind == PrepKind.mine).firstOrNull
        : null;
    if (own != null) {
      var joined = false;
      for (final account in free) {
        try {
          attach(own.id, [account]);
          joined = true;
        } on PrepException {
          // A second database player, or another person's: left out.
        }
      }
      return joined ? byId(own.id) : null;
    }
    if (free.length != profile.accounts.length) return null;
    _set([..._profiles, profile]);
    return profile;
  }

  /// Attachment invariants live here as well as in the picker: async lookups
  /// and multiple routes must never share one source file between profiles.
  void attach(String profileId, Iterable<PrepAccount> accounts) {
    final current = byId(profileId);
    if (current == null) throw const PrepException('This profile was removed.');
    final incoming = accounts.toList();
    final known = {for (final account in current.accounts) account.key};
    var hasDatabase = current.databaseAccount != null;
    for (final account in incoming) {
      if (!known.add(account.key)) {
        throw const PrepException('This source is already attached.');
      }
      final owner = owning(
        account.source,
        account.externalId ?? account.username,
      );
      if (owner != null && owner.id != profileId) {
        throw PrepException('This source is already in ${owner.name}.');
      }
      if (account.source == PrepSource.chessever) {
        if (hasDatabase) {
          throw const PrepException(
            'Detach the current ChessEver source first.',
          );
        }
        if (current.fideId != null && current.fideId != account.fideId) {
          throw PrepException(
            'This profile belongs to FIDE ${current.fideId}. Choose that player.',
          );
        }
        hasDatabase = true;
      }
    }
    update(current.copyWith(accounts: [...current.accounts, ...incoming]));
    // Every caller is the reader adding (or swapping in) a source.
    for (final account in incoming) {
      Telemetry.log(TelemetryEvents.chessAccountLinked, {
        'provider': account.source.name,
        'profile_kind': current.kind.name,
        // A Prep source, not the account's own linked handles (those log
        // from ChessAccountsService with no `flow`).
        'flow': 'prep_source',
        'result': 'attached',
      });
    }
  }

  /// Applies [change] to the newest stored copy of [profileId], so a sync
  /// finishing late cannot undo an edit made while it ran.
  void edit(String profileId, PrepProfile Function(PrepProfile) change) {
    final current = byId(profileId);
    if (current != null) update(change(current));
  }

  PrepAccount? _attached(String profileId, String key) =>
      byId(profileId)?.accounts.where((a) => a.key == key).firstOrNull;

  PrepAccount? saveDownloadOptions(
    String profileId,
    PrepAccount account,
    PrepDownloadPreferences options,
  ) {
    final live = _attached(profileId, account.key);
    if (live == null ||
        _sourceMaintenance.containsKey(account.key) ||
        (account.lastSyncAtMs != null && live.lastSyncAtMs == null)) {
      return null;
    }
    final next = live.copyWith(preferences: options);
    edit(profileId, (p) => p.replaceAccount(next));
    return next;
  }

  /// Removes local games and both derived indexes without releasing ownership.
  Future<bool> deleteDownload(String profileId, PrepAccount account) async {
    final live = _attached(profileId, account.key);
    if (live == null ||
        live.lastSyncAtMs == null ||
        live.source == PrepSource.manual ||
        _sourceMaintenance.containsKey(account.key)) {
      return false;
    }
    final sync = _ref.read(prepSyncProvider.notifier);
    final repo = _ref.read(prepRepositoryProvider);
    final done = Completer<void>();
    _sourceMaintenance[account.key] = done;
    try {
      await sync.cancelAndWait(live);
      if (!mounted || _attached(profileId, live.key) == null) return false;
      await PrepIndex.deleteDownload(repo, profileId, live);
      if (mounted) {
        edit(profileId, (p) {
          final current = p.accounts
              .where((a) => a.key == live.key)
              .firstOrNull;
          return current == null
              ? p
              : p.replaceAccount(current.copyWith(clearDownload: true));
        });
        await _writing;
        // The games are gone, and with them the device's copy of the
        // player's photo.
        await prepReleaseDownloadedPhotos([live], kept: _profiles);
      }
      return true;
    } finally {
      _sourceMaintenance.remove(account.key);
      done.complete();
      // The stores may have closed even on failure; reload from disk.
      if (mounted) {
        final container = _ref.container;
        container.invalidate(
          prepSourceAnalysisProvider((profileId: profileId, accountKey: null)),
        );
        container.invalidate(
          prepSourceAnalysisProvider((
            profileId: profileId,
            accountKey: account.key,
          )),
        );
      }
    }
  }

  Future<void> delete(String profileId) async {
    var profile = byId(profileId);
    while (profile != null) {
      final pending = [
        for (final account in profile.accounts)
          if (_sourceMaintenance[account.key] case final operation?)
            operation.future,
      ];
      if (pending.isEmpty) break;
      await Future.wait(pending);
      if (!mounted) return;
      profile = byId(profileId);
    }
    if (profile == null) return;
    _set([
      for (final p in _profiles)
        if (p.id != profileId) p,
    ]);
    _ref.read(importJobsProvider.notifier).forget(profileId);
    final kept = _profiles;
    for (final account in profile.accounts) {
      await _ref.read(prepSyncProvider.notifier).cancelAndWait(account);
      await GameTreeService.cancel(PrepIndex.accountScope(profileId, account));
    }
    await GameTreeService.cancel(profileId);
    await PrepIndex.forget(profileId, accounts: profile.accounts);
    await PrepIndex.clearExclusions(profileId);
    final repo = _ref.read(prepRepositoryProvider);
    for (final account in profile.accounts) {
      await repo.deleteGames(account);
    }
    await prepReleaseDownloadedPhotos(profile.accounts, kept: kept);
  }

  Future<void> removeAccount(String profileId, PrepAccount account) async {
    for (
      var pending = _sourceMaintenance[account.key];
      pending != null;
      pending = _sourceMaintenance[account.key]
    ) {
      await pending.future;
      if (!mounted) return;
    }
    final attached = _attached(profileId, account.key);
    if (attached == null) return;
    final sync = _ref.read(prepSyncProvider.notifier);
    final repo = _ref.read(prepRepositoryProvider);
    final done = Completer<void>();
    _sourceMaintenance[account.key] = done;
    try {
      await sync.cancelAndWait(account);
      await GameTreeService.cancel(PrepIndex.accountScope(profileId, account));
      await GameTreeService.cancel(profileId);
      // Keep ownership until the account file is no longer being touched.
      await PrepIndex.forget(profileId, accounts: [account], profileToo: false);
      await repo.deleteGames(account);
      if (mounted) {
        edit(
          profileId,
          (p) => p.copyWith(
            accounts: [
              for (final a in p.accounts)
                if (a.key != account.key) a,
            ],
          ),
        );
        await prepReleaseDownloadedPhotos([attached], kept: _profiles);
      }
    } finally {
      _sourceMaintenance.remove(account.key);
      done.complete();
    }
  }
}

// ------------------------------------------------------------------ sync

/// What one account's download is doing right now.
@immutable
class PrepSyncStatus {
  const PrepSyncStatus({
    required this.message,
    this.cancel,
    this.stage,
    this.preparedGames,
    this.expectedGames,
    this.fraction,
  });

  /// The one-line progress text, with the server's counts and an estimated
  /// time left whenever the download itself measured a rate to estimate
  /// from. Never a fabricated percentage.
  final String message;
  final CancelToken? cancel;
  final PrepSyncStage? stage;
  final int? preparedGames;
  final int? expectedGames;

  /// How far preparation has come, only while the server reported both
  /// counts and prepared is still behind expected. Null when no honest
  /// fraction exists yet (the bar hides rather than guesses).
  final double? fraction;
}

/// [n] with thousands separators, for progress counts.
String prepProgressCount(int n) {
  final digits = n.abs().toString();
  final out = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return out.toString();
}

/// Time left at [gamesPerSecond] measured from this download's own polls,
/// or null when no rate has been measured yet or the total is unknown.
Duration? prepEtaEstimate({
  required int preparedGames,
  required int? expectedGames,
  required double? gamesPerSecond,
}) {
  if (expectedGames == null || preparedGames >= expectedGames) return null;
  if (gamesPerSecond == null || gamesPerSecond <= 0) return null;
  return Duration(
    seconds: ((expectedGames - preparedGames) / gamesPerSecond).round(),
  );
}

/// An estimate in the reader's units: "about 40 sec left", "about 2 min
/// left", "about 1 hour left".
String prepEtaText(Duration eta) {
  final seconds = eta.inSeconds;
  if (seconds < 90) {
    final rounded = ((seconds + 4) ~/ 5) * 5;
    return 'about ${rounded < 5 ? 5 : rounded} sec left';
  }
  if (seconds < 3600) {
    final minutes = ((seconds + 30) ~/ 60).clamp(1, 59);
    return 'about $minutes min left';
  }
  final hours = ((seconds + 1800) ~/ 3600).clamp(1, 8760);
  return 'about $hours hour${hours == 1 ? '' : 's'} left';
}

/// The progress line for one repository report, in the shared import
/// copy (`import_progress_copy.dart`). [eta] is a settled estimate;
/// [gamesPerSecond] a measured rate to estimate from, for callers that have
/// one.
String prepSyncProgressMessage({
  required PrepSource source,
  required PrepSyncProgress progress,
  double? gamesPerSecond,
  Duration? eta,
}) {
  final prepared = progress.preparedGames;
  // A total the count has already passed is no total.
  final expected = prepSyncExpectedAhead(progress);
  final task = ImportTask(
    id: '',
    source: importSourceOf(source),
    accountKey: '',
    label: '',
    phase: progress.stage == PrepSyncStage.saving
        ? ImportPhase.parsing
        : ImportPhase.fetching,
    fetchStep: prepSyncFetchStep(source, progress),
    counts: ImportCounts(
      received: progress.receivedGames ?? 0,
      prepared: prepared,
      expected: expected,
      expectedKind: expected == null
          ? ImportExpectedKind.unknown
          : progress.expectedIsEstimate
          ? ImportExpectedKind.about
          : ImportExpectedKind.exact,
      monthsDone: progress.monthsDone,
      monthsTotal: progress.monthsTotal,
      queueAhead: progress.queueAhead,
    ),
  );
  final estimate =
      eta ??
      (prepared == null
          ? null
          : prepEtaEstimate(
              preparedGames: prepared,
              expectedGames: expected,
              gamesPerSecond: gamesPerSecond,
            ));
  return importTaskLine(
    task,
    nowMs: 0,
    eta: estimate,
    buildLine: kImportBuildLinePhone,
  );
}

/// The server's expected total while the prepared count is still behind
/// it; null once passed (the server's estimate fell short) or unknown.
int? prepSyncExpectedAhead(PrepSyncProgress progress) {
  final expected = progress.expectedGames;
  final prepared = progress.preparedGames;
  if (expected == null) return null;
  return prepared != null && prepared >= expected ? null : expected;
}

/// The fetch step a report is in: the server's queue, its collecting, a
/// ChessEver export being gathered, or the body arriving on this device.
ImportFetchStep prepSyncFetchStep(
  PrepSource source,
  PrepSyncProgress progress,
) {
  if (source == PrepSource.chessever) return ImportFetchStep.gathering;
  if (progress.stage == PrepSyncStage.downloading ||
      progress.stage == PrepSyncStage.saving) {
    return ImportFetchStep.receiving;
  }
  return progress.queued
      ? ImportFetchStep.serverQueue
      : ImportFetchStep.serverPreparing;
}

/// Whether a download's answer says the server is still collecting the
/// games: never a failure, so never shown as one (contract 3.6).
bool prepSyncStillPreparing(String? message) =>
    message?.startsWith('Still preparing on our server') ?? false;

/// The line for a download the server is still preparing after the longest
/// wait worth polling through. It keeps going on the server; the pending
/// download on the account resumes it here.
String prepSyncWaitingMessage({
  required int? preparedGames,
  required int? expectedGames,
}) {
  if (preparedGames == null) {
    return 'Still preparing on our server · it keeps going while you are away';
  }
  if (expectedGames == null || preparedGames >= expectedGames) {
    return 'Still preparing on our server · '
        '${prepProgressCount(preparedGames)} so far';
  }
  return 'Still preparing on our server · '
      '${prepProgressCount(preparedGames)} of about '
      '${prepProgressCount(expectedGames)}';
}

/// Running downloads by account key.
final prepSyncProvider =
    StateNotifierProvider<PrepSyncController, Map<String, PrepSyncStatus>>(
      (ref) => PrepSyncController(ref),
    );

class PrepSyncController extends StateNotifier<Map<String, PrepSyncStatus>> {
  PrepSyncController(this._ref) : super(const {}) {
    _graceExpiring;
    _removeBusyCheck = RestartSafety.instance.addCheck(
      () => state.isNotEmpty || _jobs.state.any((j) => j.building),
    );
    _lifecycle = AppLifecycleListener(
      onHide: () {
        _hides++;
        // iOS suspends the app within seconds: let go of the leases, so the
        // server's push takes over from its next run (contract 6.2).
        if (defaultTargetPlatform == TargetPlatform.iOS) {
          final remote = _ref.read(prepDownloadRemoteProvider);
          for (final (profile, account) in _leases.values) {
            unawaited(remote.heartbeat(profile, account, release: true));
          }
          // The time iOS lends a leaving app: the batch in flight commits,
          // the cursor is written, and work that ends inside it notifies.
          if (state.isNotEmpty || _jobs.state.any((j) => j.building)) {
            unawaited(BackgroundGrace.instance.begin());
          }
        }
      },
      onResume: () {
        unawaited(BackgroundGrace.instance.end());
        final resumed = _resumed;
        _resumed = null;
        resumed?.complete();
      },
    );
  }

  final Ref _ref;
  late final AppLifecycleListener _lifecycle;
  late final void Function() _removeBusyCheck;

  /// iOS is ending the grace: every job's state is written now.
  late final StreamSubscription<void> _graceExpiring = BackgroundGrace
      .instance
      .expiring
      .listen((_) => _jobs.flushNow());

  /// Ends the background grace once nothing is left to do in it.
  void releaseGraceIfIdle() {
    if (!BackgroundGrace.instance.held) return;
    if (state.isNotEmpty || _jobs.state.any((j) => j.building)) return;
    unawaited(BackgroundGrace.instance.end());
  }

  /// How many times the app has left the screen. A download that fails
  /// after this moved was most likely cut off by the system, not refused.
  int _hides = 0;
  Completer<void>? _resumed;

  final Map<String, Completer<void>> _running = {};

  ImportJobsNotifier get _jobs => _ref.read(importJobsProvider.notifier);

  /// Downloads this device is doing for a server row, by account key.
  final Map<String, (PrepProfile, PrepAccount)> _leases = {};

  /// Background refreshes waiting their turn, as (profile id, account key).
  /// They run one at a time, so a launch with many stale accounts sends
  /// one download after another instead of all of them at once.
  final List<(String, String)> _queue = [];
  bool _draining = false;

  @override
  void dispose() {
    _removeBusyCheck();
    unawaited(_graceExpiring.cancel());
    _lifecycle.dispose();
    final resumed = _resumed;
    _resumed = null;
    resumed?.complete();
    super.dispose();
  }

  Future<void> cancelAndWait(PrepAccount account) async {
    cancel(account);
    await _running[account.key]?.future;
  }

  bool isSyncing(PrepAccount account) => state.containsKey(account.key);

  /// Asks for [accountKey]'s games again now, past any wait: the job's
  /// retry timer, or the reader's Try now ([reader]).
  Future<String?> retry(
    String profileId,
    String accountKey, {
    bool reader = false,
  }) async {
    final live = _ref
        .read(prepProfilesProvider.notifier)
        ._attached(profileId, accountKey);
    if (live == null) return null;
    return syncAccount(
      profileId,
      live,
      force: live.pendingForceRefresh,
      background: !reader,
    );
  }

  /// Downloads new games for one account. Returns the error text, or null.
  ///
  /// Every failure pushes the account's next background try out along
  /// [prepRetryDelay]; a success resets it. A [background] refresh was not
  /// asked for by the reader, so its failure is never shown on the account:
  /// the games already downloaded stay as they were.
  ///
  /// Leaving the app mid-download pauses it instead of failing it: the
  /// system cuts the connection off in the background, so a failure that
  /// follows a trip away waits for the app to come back and continues from
  /// there. The returned future completes with the resumed download.
  Future<String?> syncAccount(
    String profileId,
    PrepAccount account, {
    bool force = false,
    bool reinstall = false,
    bool background = false,
  }) async {
    final profiles = _ref.read(prepProfilesProvider.notifier);
    final profile = profiles.byId(profileId);
    final live = profiles._attached(profileId, account.key);
    if (profile == null || live == null || live.source == PrepSource.manual) {
      return null;
    }
    if (profiles._sourceMaintenance.containsKey(account.key)) {
      return background ? null : 'This source is being updated. Try again.';
    }
    // Push refreshes can bypass the usual freshness cadence, but cannot
    // download a source that never synced or that the reader deleted. A
    // pending download the reader asked for is the exception: resuming it
    // is exactly what a background attempt is for.
    if (background &&
        live.lastSyncAtMs == null &&
        live.pendingDownloadAtMs == null) {
      return null;
    }
    if (live.downloadDeleted && (!force || !account.downloadDeleted)) {
      return null;
    }
    if (account.lastSyncAtMs != null && live.lastSyncAtMs == null) {
      return background ? null : 'The download was deleted. Try again.';
    }
    if (isSyncing(account)) return null;
    final jobs = _jobs;
    // The reader's downloads, the pending ones resumed after a restart and
    // any source of a running job report to a job; quiet refreshes of games
    // already held do not (contract 1: invisible jobs).
    final tracked =
        !background ||
        live.hasPendingDownload ||
        jobs.tracks(profileId, account.key);
    account = live;
    // A download of games this device does not hold yet (first download,
    // reinstall, changed scope) is the reader's pending download: stamped
    // on the account now, it survives the app being killed and resumes on
    // the next launch. Routine refreshes of games already held need no
    // stamp. Online accounts are also registered with the server, which
    // pushes when the snapshot lands while the app is away.
    final needsGames =
        reinstall ||
        account.syncedScope != account.downloadScope(DateTime.now());
    final remote = _ref.read(prepDownloadRemoteProvider);
    if (!background && needsGames) {
      final stamp = DateTime.now().millisecondsSinceEpoch;
      profiles.edit(profileId, (p) {
        final current = p.accounts
            .where((a) => a.key == account.key)
            .firstOrNull;
        if (current == null || current.hasPendingDownload) return p;
        return p.replaceAccount(
          current.copyWith(
            pendingDownloadAtMs: stamp,
            pendingForceRefresh: force,
          ),
        );
      });
      if (account.source.online) {
        unawaited(remote.register(profile, account));
      }
    }
    final done = Completer<void>();
    _running[account.key] = done;
    if (needsGames && account.source.online) {
      _leases[account.key] = (profile, account);
    }
    final cancel = CancelToken();
    // This download's own polls: an estimate of time left is shown only
    // once it has settled (contract 3.3), never one that jumps.
    final eta = ImportEtaTracker();

    void report(PrepSyncProgress progress) {
      if (!mounted) return;
      final prepared = progress.preparedGames;
      final expected = prepSyncExpectedAhead(progress);
      Duration? left;
      final months = progress.monthsTotal != null;
      if (progress.stage == PrepSyncStage.preparing &&
          (months ||
              (prepared != null &&
                  expected != null &&
                  !progress.expectedIsEstimate))) {
        // The step's own fraction feeds the estimate (contract 3.3).
        left = eta.add(
          DateTime.now().millisecondsSinceEpoch,
          months ? progress.monthsDone! : prepared!,
          months ? progress.monthsTotal! : expected!,
        );
      } else if (progress.stage != PrepSyncStage.preparing) {
        eta.reset();
      }
      final message = prepSyncProgressMessage(
        source: account.source,
        progress: progress,
        eta: left,
      );
      if (_leases.containsKey(account.key)) {
        unawaited(
          remote.heartbeat(
            profile,
            account,
            stage: progress.stage.name,
            games: prepared,
          ),
        );
      }
      if (tracked) {
        jobs.taskProgress(
          profileId,
          account.key,
          fetchStep: prepSyncFetchStep(account.source, progress),
          parsing: progress.stage == PrepSyncStage.saving,
          received: progress.receivedGames,
          prepared: prepared,
          expected: expected,
          expectedIsEstimate: progress.expectedIsEstimate,
          monthsDone: progress.monthsDone,
          monthsTotal: progress.monthsTotal,
          queueAhead: progress.queueAhead,
        );
      }
      state = {
        ...state,
        account.key: PrepSyncStatus(
          message: message,
          cancel: cancel,
          stage: progress.stage,
          preparedGames: prepared,
          expectedGames: expected,
          fraction: progress.monthsTotal != null
              ? progress.monthsDone! / progress.monthsTotal!
              : prepared != null &&
                    expected != null &&
                    !progress.expectedIsEstimate &&
                    expected > 0 &&
                    prepared < expected
              ? prepared / expected
              : null,
        ),
      };
    }

    void reportMessage(String message) {
      if (!mounted) return;
      state = {
        ...state,
        account.key: PrepSyncStatus(message: message, cancel: cancel),
      };
    }

    reportMessage(
      prepSyncProgressMessage(
        source: account.source,
        progress: const PrepSyncProgress(PrepSyncStage.checking),
      ),
    );
    if (tracked) {
      jobs.taskStarted(
        profile,
        account,
        kind: needsGames ? ImportJobKind.download : ImportJobKind.refresh,
      );
    }
    var refresh = force;
    // `Games Imported` for downloads the reader asked for; quiet background
    // refreshes are not their action.
    final clock = Stopwatch()..start();
    final wasSynced = account.lastSyncAtMs != null;
    void logImport(String result, {int? games}) {
      if (background) return;
      Telemetry.log(TelemetryEvents.gamesImported, {
        'import_source': account.source.name,
        'profile_kind': profile.kind.name,
        'result': result,
        'is_refresh': wasSynced,
        'games_count_bucket': ?(games == null
            ? null
            : TelemetryValues.countBucket(games)),
        'duration_ms': clock.elapsedMilliseconds,
      });
    }

    // Where a download cut off by a kill, a hide or a lost connection picks
    // up (contract 4.3): its job task's cursor, for the same selection.
    PrepStreamResume? resumeFrom() {
      final task = tracked ? jobs.task(profileId, account.key) : null;
      final cursor = task?.cursor;
      final mode = cursor?.fields['mode'];
      if (task == null ||
          mode is! String ||
          task.scopeKey != account.preferences.scopeKey(DateTime.now())) {
        return null;
      }
      return PrepStreamResume(
        mode: mode,
        etag: cursor!.etag,
        consumed: cursor.gamesConsumed,
      );
    }

    // Each committed batch moves the cursor; games written straight into the
    // account's file show in the library as they land (contract 5.3), at
    // most every 5 s so the opening index is not rebuilt per batch.
    var shownAtMs = 0;
    void batch(PrepStreamCommit commit) {
      if (!mounted) return;
      if (tracked && !commit.last) {
        jobs.taskBatch(
          profileId,
          account.key,
          mode: commit.mode,
          etag: commit.etag,
          consumed: commit.consumed,
          committed: commit.committed,
          total: commit.total,
        );
      }
      if (commit.last || commit.mode == PrepStreamCommit.staged) return;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (shownAtMs != 0 && now - shownAtMs < 5000) return;
      shownAtMs = now;
      profiles.edit(profileId, (p) {
        final live = p.accounts.where((a) => a.key == account.key).firstOrNull;
        if (live == null || live.gameCount == commit.committed) return p;
        return p.replaceAccount(live.copyWith(gameCount: commit.committed));
      });
    }

    try {
      while (true) {
        final hides = _hides;
        try {
          final synced = await _ref
              .read(prepRepositoryProvider)
              .sync(
                account,
                forceRefresh: refresh,
                frequent: profile.kind == PrepKind.mine,
                onProgress: report,
                cancelToken: cancel,
                reinstall: reinstall,
                resume: resumeFrom(),
                onBatch: batch,
              );
          profiles.edit(profileId, (p) {
            final live = p.accounts
                .where((a) => a.key == account.key)
                .firstOrNull;
            if (live == null) return p;
            // Keep any download options changed while this ran; the next
            // sync notices the new scope and replaces the games.
            return p.replaceAccount(
              live.copyWith(
                lastSyncAtMs: synced.lastSyncAtMs,
                syncedScope: live.preferences == account.preferences
                    ? synced.syncedScope
                    : 'stale',
                gameCount: synced.gameCount,
                downloadDeleted: false,
                clearError: true,
                clearRetry: true,
                clearPendingDownload: true,
              ),
            );
          });
          if (needsGames && account.source.online) {
            unawaited(
              remote
                  .finish(
                    profile,
                    account,
                    status: 'done',
                    gameCount: synced.gameCount,
                  )
                  .then((closed) {
                    // Already claimed by the server: its push is on the
                    // way, so this device posts none of its own (6.4).
                    if (closed == false && mounted) {
                      _jobs.serverWillPush(profileId);
                    }
                  }),
            );
          }
          if (tracked) {
            jobs.taskCommitted(
              profileId,
              account.key,
              committed: synced.gameCount,
              newGames: needsGames
                  ? synced.gameCount
                  : math.max(0, synced.gameCount - account.gameCount),
              sinceMs: synced.lastSyncAtMs,
            );
          }
          logImport('success', games: synced.gameCount);
          return null;
        } on PrepPreparingTimeoutException catch (waiting) {
          if (cancel.isCancelled) return null;
          // Not a failure: the server keeps preparing and the pending
          // download resumes the wait shortly (see resumePendingDownloads).
          _waitForServer(profileId, account);
          // Still collecting, never a failure (contract 3.6): the task stays
          // in Collect with the count it reached, and asks again shortly.
          if (tracked) {
            jobs.taskProgress(
              profileId,
              account.key,
              fetchStep: ImportFetchStep.serverPreparing,
              prepared: waiting.preparedGames,
              expected: waiting.expectedGames,
            );
          }
          logImport('waiting');
          return prepSyncWaitingMessage(
            preparedGames: waiting.preparedGames,
            expectedGames: waiting.expectedGames,
          );
        } catch (error) {
          if (cancel.isCancelled ||
              (error is DioException && CancelToken.isCancel(error))) {
            return null;
          }
          final failure = _failureOf(error);
          if (_hides != hides && !failure.permanent && mounted) {
            reportMessage('Paused · continues when you are back');
            if (tracked) {
              jobs.taskPaused(
                profileId,
                account.key,
                ImportPauseReason.appHidden,
              );
            }
            if (!await _untilResumed(cancel)) return null;
            if (!_stillAttached(profileId, account)) return null;
            // The server kept preparing while the app was away; asking for
            // a fresh job again would only restart it.
            refresh = false;
            reportMessage(
              prepSyncProgressMessage(
                source: account.source,
                progress: const PrepSyncProgress(PrepSyncStage.checking),
              ),
            );
            if (tracked) {
              jobs.taskProgress(
                profileId,
                account.key,
                fetchStep: account.source == PrepSource.chessever
                    ? ImportFetchStep.gathering
                    : ImportFetchStep.serverPreparing,
              );
            }
            continue;
          }
          if (failure.permanent) {
            // Asking again cannot help until the account or the scope
            // changes: the pending download ends here, and so does its
            // server row. A later explicit download stamps a fresh one.
            profiles.edit(profileId, (p) {
              final current = p.accounts
                  .where((a) => a.key == account.key)
                  .firstOrNull;
              if (current == null || !current.hasPendingDownload) return p;
              return p.replaceAccount(
                current.copyWith(clearPendingDownload: true),
              );
            });
            if (needsGames && account.source.online) {
              unawaited(remote.finish(profile, account, status: 'failed'));
            }
          }
          logImport(failure.permanent ? 'failed_permanent' : 'failed');
          _fail(
            profileId,
            account,
            failure.message,
            background: background,
            permanent: failure.permanent,
            retryAfter: failure.retryAfter,
          );
          if (tracked) {
            if (failure.permanent) {
              jobs.taskFailed(
                profileId,
                account.key,
                ImportTaskError(
                  code: failure.status == 404
                      ? ImportErrorCode.notFound
                      : failure.status == 413
                      ? ImportErrorCode.tooLarge
                      : ImportErrorCode.unknown,
                  message: failure.message,
                ),
              );
            } else {
              final retryAfter = failure.retryAfter;
              jobs.taskPaused(
                profileId,
                account.key,
                failure.offline
                    ? ImportPauseReason.offline
                    : failure.rateLimited
                    ? ImportPauseReason.rateLimited
                    : (failure.status ?? 0) >= 500
                    ? ImportPauseReason.serverBusy
                    : ImportPauseReason.retryWait,
                nextTryAtMs: retryAfter == null
                    ? null
                    : DateTime.now().add(retryAfter).millisecondsSinceEpoch,
                failedAttempt: true,
              );
            }
          }
          return failure.message;
        }
      }
    } finally {
      if (mounted) state = {...state}..remove(account.key);
      _leases.remove(account.key);
      _running.remove(account.key);
      // Let the frame finish (the job's own build may start from this end).
      scheduleMicrotask(releaseGraceIfIdle);
      done.complete();
    }
  }

  /// Parks a download the server is still preparing: no error, no failed
  /// attempt counted. Its next try waits one freshness tick, so a launch
  /// with many waiting accounts polls the server gently instead of all at
  /// once, and the reader tapping again bypasses the wait.
  void _waitForServer(String profileId, PrepAccount account) {
    final retryAt = DateTime.now()
        .add(kPrepFreshnessTick)
        .millisecondsSinceEpoch;
    _parkPending(profileId, account, retryAt);
  }

  void _parkPending(String profileId, PrepAccount account, int retryAtMs) {
    _ref.read(prepProfilesProvider.notifier).edit(profileId, (p) {
      final live = p.accounts.where((a) => a.key == account.key).firstOrNull;
      if (live == null) return p;
      return p.replaceAccount(live.copyWith(retryAtMs: retryAtMs));
    });
  }

  /// What a failed download tells the reader, and whether it may pass:
  /// [offline] when no answer came at all, [rateLimited] when the provider
  /// asked to be left alone for a while.
  ({
    String message,
    bool permanent,
    Duration? retryAfter,
    bool offline,
    bool rateLimited,
    int? status,
  })
  _failureOf(Object error) {
    const generic = 'Could not download games. Try again.';
    if (error is DioException) {
      final code = error.response?.statusCode;
      return (
        offline: code == null,
        rateLimited: code == 429,
        status: code,
        // No answer at all is the connection being gone: a pending
        // download keeps trying on its own when the reader is back.
        message: code == null
            ? 'No connection. It keeps trying when you are back online.'
            : generic,
        // A refused request stays refused; a timeout, a dropped connection
        // or a server error may pass.
        permanent:
            code != null &&
            code >= 400 &&
            code < 500 &&
            code != 408 &&
            code != 429,
        retryAfter: code == 429
            ? prepRetryAfter(error.response?.headers)
            : null,
      );
    }
    if (error is PrepException) {
      return (
        message: error.message,
        permanent: error.permanent,
        retryAfter: error.retryAfter,
        offline: error.offline,
        rateLimited: error.rateLimited,
        status: error.status,
      );
    }
    if (error is SocketException) {
      return (
        message: 'No connection. It keeps trying when you are back online.',
        permanent: false,
        retryAfter: null,
        offline: true,
        rateLimited: false,
        status: null,
      );
    }
    debugPrint('[MyPrep] sync failed: $error');
    return (
      message: generic,
      permanent: false,
      retryAfter: null,
      offline: false,
      rateLimited: false,
      status: null,
    );
  }

  /// Waits until the app is on screen again. False when the download was
  /// canceled meanwhile, or the controller went away.
  Future<bool> _untilResumed(CancelToken cancel) async {
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      final resumed = _resumed ??= Completer<void>();
      await Future.any([resumed.future, cancel.whenCancel]);
    }
    return mounted && !cancel.isCancelled;
  }

  bool _stillAttached(String profileId, PrepAccount account) =>
      _ref
          .read(prepProfilesProvider.notifier)
          .byId(profileId)
          ?.accounts
          .any((a) => a.key == account.key) ??
      false;

  /// Records a failed attempt and returns when the next one is due.
  int _fail(
    String profileId,
    PrepAccount account,
    String message, {
    required bool background,
    bool permanent = false,
    Duration? retryAfter,
  }) {
    if (background) debugPrint('[MyPrep] background refresh failed: $message');
    final now = DateTime.now().millisecondsSinceEpoch;
    var retryAt =
        now +
        prepRetryDelay(
          account.failedAttempts + 1,
          permanent: permanent,
          retryAfter: retryAfter,
        ).inMilliseconds;
    _ref.read(prepProfilesProvider.notifier).edit(profileId, (p) {
      // Detached while it ran: nothing to record.
      final live = p.accounts.where((a) => a.key == account.key).firstOrNull;
      if (live == null) return p;
      final failures = live.failedAttempts + 1;
      retryAt =
          now +
          prepRetryDelay(
            failures,
            permanent: permanent,
            retryAfter: retryAfter,
          ).inMilliseconds;
      return p.replaceAccount(
        live.copyWith(
          error: background ? null : message,
          failedAttempts: failures,
          retryAtMs: retryAt,
        ),
      );
    });
    return retryAt;
  }

  /// Syncs every account of a profile at once. The server serializes
  /// provider preparation anyway, but starting them together queues each
  /// job up front instead of discovering the queue one account at a time,
  /// and each download reports and saves as its own snapshot lands.
  /// Returns the first error, in account order.
  Future<String?> syncProfile(String profileId, {bool force = false}) async {
    final profile = _ref.read(prepProfilesProvider.notifier).byId(profileId);
    if (profile == null) return null;
    // A download the reader deleted comes back only from its own source
    // (its dialog, its refresh); a whole-profile refresh leaves it.
    final accounts = [
      for (final account in profile.accounts)
        if (!account.downloadDeleted) account,
    ];
    final errors = await Future.wait([
      for (final account in accounts)
        syncAccount(profileId, account, force: force),
    ]);
    for (final error in errors) {
      if (error != null) return error;
    }
    return null;
  }

  /// Resumes downloads the reader asked for that this device does not hold
  /// yet: a first download interrupted by leaving or killing the app, one
  /// the server is still preparing, one that failed while offline. Runs at
  /// launch, on returning to the app and on the freshness tick, quietly in
  /// the background after each account's own retry wait. A stopped or
  /// permanently refused download has no pending mark and is left alone.
  void resumePendingDownloads() {
    final profiles = _ref.read(prepProfilesProvider).valueOrNull;
    if (profiles == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final maintenance = _ref
        .read(prepProfilesProvider.notifier)
        ._sourceMaintenance;
    for (final profile in profiles) {
      for (final account in profile.accounts) {
        final retryAt = account.retryAtMs;
        if (account.source == PrepSource.manual ||
            !account.hasPendingDownload ||
            account.downloadDeleted ||
            isSyncing(account) ||
            maintenance.containsKey(account.key) ||
            (retryAt != null && now < retryAt)) {
          continue;
        }
        unawaited(
          syncAccount(
            profile.id,
            account,
            force: account.pendingForceRefresh,
            background: true,
          ),
        );
      }
    }
  }

  /// Resumes [profileId]'s pending downloads now, whatever their backoff:
  /// a "ready" push was tapped (contract 6.4), so the snapshot is waiting.
  void resumeProfile(String profileId) {
    final profile = _ref.read(prepProfilesProvider.notifier).byId(profileId);
    if (profile == null) return;
    for (final account in profile.accounts) {
      if (account.source == PrepSource.manual ||
          !account.hasPendingDownload ||
          account.downloadDeleted ||
          isSyncing(account)) {
        continue;
      }
      unawaited(
        syncAccount(
          profileId,
          account,
          force: account.pendingForceRefresh,
          background: true,
        ),
      );
    }
  }

  /// Brings stale profiles up to date in the background: the reader's own
  /// accounts every [kPrepMineRefreshEvery], the rest daily. They download
  /// [_backgroundSyncs] at a time. A failed one waits out its [PrepAccount.retryAtMs]
  /// first; an account still carrying an earlier failure is tried as well,
  /// so a success clears it.
  void refreshStale(Iterable<PrepProfile> profiles) {
    final now = DateTime.now();
    for (final profile in profiles) {
      for (final account in profile.accounts) {
        final entry = (profile.id, account.key);
        if (!_due(profile, account, now) ||
            isSyncing(account) ||
            _queue.contains(entry)) {
          continue;
        }
        _queue.add(entry);
      }
    }
    unawaited(_drain());
  }

  /// Whether a background refresh should fetch [account] at [now].
  static bool _due(PrepProfile profile, PrepAccount account, DateTime now) {
    if (account.source == PrepSource.manual) return false;
    final last = account.lastSyncAtMs;
    // Connecting fetches metadata only. The first download is explicit,
    // as on desktop; freshness applies once the reader has downloaded.
    if (last == null) return false;
    final at = now.millisecondsSinceEpoch;
    if (account.retryAtMs case final retryAt? when at < retryAt) return false;
    final every = profile.kind == PrepKind.mine
        ? kPrepMineRefreshEvery
        : kPrepOthersRefreshEvery;
    return at - last >= every.inMilliseconds ||
        account.syncedScope != account.downloadScope(now);
  }

  /// How many background refreshes run at once. The server prepares one
  /// provider download at a time either way; three wide enough that a
  /// launch with many stale accounts queues them all up front, without
  /// three large PGN writes landing on the device in the same moment.
  static const _backgroundSyncs = 3;

  Future<void> _drain() async {
    if (_draining) return;
    _draining = true;
    try {
      await Future.wait([
        for (var i = 0; i < _backgroundSyncs; i++) _drainWorker(),
      ]);
    } finally {
      _draining = false;
    }
  }

  Future<void> _drainWorker() async {
    while (mounted && _queue.isNotEmpty) {
      final (profileId, key) = _queue.removeAt(0);
      final profile = _ref.read(prepProfilesProvider.notifier).byId(profileId);
      final account = profile?.accounts.where((a) => a.key == key).firstOrNull;
      // Looked at again: since it was queued it may have been refreshed
      // by the reader, detached, or failed.
      if (profile == null ||
          account == null ||
          !_due(profile, account, DateTime.now())) {
        continue;
      }
      await syncAccount(profileId, account, background: true);
    }
  }

  void cancel(PrepAccount account) {
    state[account.key]?.cancel?.cancel('Canceled by the reader');
    // Stopped means stopped: a pending download cleared here does not
    // resume on the next launch, and its server row is closed so no
    // "ready" push follows a download the reader called off. The server
    // snapshot itself keeps preparing (there is no cancel there), so
    // downloading again later starts from the warm cache.
    final profiles = _ref.read(prepProfilesProvider).valueOrNull;
    if (profiles == null) return;
    final notifier = _ref.read(prepProfilesProvider.notifier);
    for (final profile in profiles) {
      final live = profile.accounts
          .where((a) => a.key == account.key)
          .firstOrNull;
      if (live == null) continue;
      _jobs.taskCancelled(profile.id, account.key);
      if (!live.hasPendingDownload) continue;
      notifier.edit(
        profile.id,
        (p) => p.replaceAccount(live.copyWith(clearPendingDownload: true)),
      );
      if (live.source.online) {
        unawaited(
          _ref
              .read(prepDownloadRemoteProvider)
              .finish(profile, live, status: 'cancelled'),
        );
      }
    }
  }
}

// ------------------------------------------------------------------ freshness

/// Keeps prepared players' games current while the app runs, as desktop
/// does: a little after launch, whenever the app comes back to the
/// foreground, and every [kPrepFreshnessTick] while it stays open, stale
/// accounts fetch only their new games (yours every [kPrepMineRefreshEvery],
/// opponents every [kPrepOthersRefreshEvery]). The tick is what lets a
/// failed refresh recover on its own once its wait is over. Watch it from
/// the home shell.
final prepKeepFreshProvider = Provider<void>((ref) {
  var launched = false;
  void check() {
    // Never from the background: the system would cut the download off.
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
    final profiles = ref.read(prepProfilesProvider).valueOrNull;
    if (profiles == null || profiles.isEmpty) return;
    final sync = ref.read(prepSyncProvider.notifier);
    // Downloads the reader asked for and this device does not hold yet
    // resume first, whatever kind of profile they belong to.
    sync.resumePendingDownloads();
    sync.refreshStale(profiles.where((p) => p.kind != PrepKind.favorite));
  }

  Timer? tick;
  // Not on the first frame: launch has enough to do already.
  final launch = Timer(const Duration(seconds: 10), () {
    launched = true;
    check();
    tick = Timer.periodic(kPrepFreshnessTick, (_) => check());
  });
  final lifecycle = AppLifecycleListener(
    onResume: () {
      if (launched) check();
    },
  );
  ref.onDispose(() {
    launch.cancel();
    tick?.cancel();
    lifecycle.dispose();
  });
});

// ------------------------------------------------------------------ analysis

/// What a profile's analysis depends on: its accounts' stored games.
String _analysisKey(PrepProfile profile) => [
  profile.aliases.toList()..sort(),
  profile.fideId,
  for (final a in profile.accounts) '${a.key}@${a.lastSyncAtMs}#${a.gameCount}',
].join(',');

final prepDeletionRevisionProvider = StateProvider.family<int, String>(
  (ref, _) => 0,
);

/// The games list, stats and opening tree for one profile, refreshed
/// whenever one of its accounts finishes a sync.
///
/// The heavy part lives in the profile's SQLite index: the first open of a
/// large account indexes it once, in the background, and every later sync
/// adds only its new games. The games list read from the index is light
/// (no PGN, no moves); PGNs are read from their files when a card shows.
final prepAnalysisProvider = FutureProvider.autoDispose
    .family<PrepAnalysis, String>((ref, profileId) async {
      return ref.watch(
        prepSourceAnalysisProvider((
          profileId: profileId,
          accountKey: null,
        )).future,
      );
    });

/// A source selection reads its own index, rather than filtering Combined.
/// Combined may deduplicate a game also present in an imported PGN; that game
/// must still appear when the reader selects the original source itself.
final prepSourceAnalysisProvider = FutureProvider.autoDispose
    .family<PrepAnalysis, ({String profileId, String? accountKey})>((
      ref,
      selection,
    ) async {
      final profileId = selection.profileId;
      ref.watch(prepDeletionRevisionProvider(profileId));
      final key = ref.watch(
        prepProfileProvider(
          profileId,
        ).select((p) => p == null ? null : _analysisKey(p)),
      );
      final profile = ref.read(prepProfileProvider(profileId));
      if (profile == null || key == null) return PrepAnalysis.empty(profileId);
      final account = profile.accounts
          .where((a) => a.key == selection.accountKey)
          .firstOrNull;
      if (selection.accountKey != null && account == null) {
        return PrepAnalysis.empty(profileId);
      }
      final scope = account == null
          ? profileId
          : PrepIndex.accountScope(profileId, account);
      final status = ref.read(gameTreeStatusProvider.notifier);
      final repo = ref.read(prepRepositoryProvider);
      // Register lifecycle callbacks before the first await. A reader can
      // leave during indexing; that must not register callbacks on a dead Ref.
      final link = ref.keepAlive();
      Timer? cacheTimer;
      var disposed = false;
      ref.onDispose(() {
        disposed = true;
        cacheTimer?.cancel();
      });
      try {
        GameTreeStore store;
        try {
          void progress(double fraction) => status.set(
            scope,
            GameTreeStatus(phase: GameTreePhase.indexing, fraction: fraction),
          );
          store = account == null
              ? await PrepIndex.ensureProfile(
                  repo,
                  profile,
                  onProgress: progress,
                )
              : await PrepIndex.ensureAccount(
                  repo,
                  profile,
                  account,
                  onProgress: progress,
                );
        } on GameTreeCanceled {
          // Stopped from the tree button: show what is indexed so far; the
          // next open picks up where it stopped.
          final partial = GameTreeRegistry.storeFor(scope);
          if (partial == null) rethrow;
          store = partial;
        } finally {
          status.clear(scope);
        }
        final rows = await store.loadGames();
        final analysis = PrepAnalysis(
          profileId: scope,
          store: store,
          shared: store.sharedGames,
          games: List.unmodifiable([
            for (var i = 0; i < rows.length; i++)
              PrepGame.fromIndex(rows[i], i),
          ]),
        );
        if (!disposed) {
          cacheTimer = Timer(const Duration(minutes: 3), link.close);
        }
        return analysis;
      } catch (_) {
        link.close();
        rethrow;
      }
    });
