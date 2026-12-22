import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Shorebird patches are silent by default: `auto_update: true` in
/// `shorebird.yaml` downloads them at launch, [ShorebirdPatchGate] checks
/// again on resume, and the next cold start runs them.
///
/// Rows of `public.app_patch_policy` ask for more, for one store release
/// (`<versionName>+<buildNumber>`), a range of build numbers, or `*` (all),
/// on one platform or `all`. [selectPatchRule] picks the one that counts. A
/// missing, wrong or unreadable row always means silent.
/// See docs/ci/github-actions-release.md.
enum PatchMode {
  /// Beats every other row that matches: nothing is applied early.
  off,

  /// Downloaded in the background, run by the next cold start.
  silent,

  /// Also applied by itself once the app has left the screen.
  gentle,

  /// Also applied while the app is open, at a safe moment (Android).
  forced,
}

/// What the server asks of this phone.
@immutable
class PatchRule {
  const PatchRule({
    required this.mode,
    this.minPatch,
    this.deadline,
    this.message,
  });

  static const silent = PatchRule(mode: PatchMode.silent);

  final PatchMode mode;

  /// The lowest patch to run; null means the newest one this phone can get.
  final int? minPatch;

  /// From here on a live game no longer holds the patch back.
  final DateTime? deadline;

  /// Replaces the prompt's own words.
  final String? message;

  bool get acts => mode == PatchMode.gentle || mode == PatchMode.forced;

  bool isUrgent(DateTime now) {
    final at = deadline;
    return acts && at != null && !now.isBefore(at);
  }

  @override
  bool operator ==(Object other) =>
      other is PatchRule &&
      other.mode == mode &&
      other.minPatch == minPatch &&
      other.deadline == deadline &&
      other.message == message;

  @override
  int get hashCode => Object.hash(mode, minPatch, deadline, message);
}

/// How closely `release_version` names [release]: 3 exact, 2 a build range
/// (`4231-4260`, `4231-`, `-4260`), 1 every release (`*`), 0 not this one.
int patchScope(Object? pattern, String release) {
  if (pattern is! String) return 0;
  if (pattern == release) return 3;
  if (pattern == '*') return 1;
  final range = RegExp(r'^(\d*)-(\d*)$').firstMatch(pattern);
  final build = int.tryParse(release.split('+').last);
  if (range == null || build == null || pattern == '-') return 0;
  final low = range[1]!.isEmpty ? 0 : int.tryParse(range[1]!);
  final high = range[2]!.isEmpty ? build : int.tryParse(range[2]!);
  if (low == null || high == null) return 0;
  return build >= low && build <= high ? 2 : 0;
}

/// The rule for this phone. `off` beats everything; then the closest scope,
/// then a row for this platform over `all`, then the newest. The closest row
/// decides even when it is broken: it then means silent, never a wider rule.
PatchRule selectPatchRule(
  Iterable<Map<String, dynamic>> rows, {
  required String platform,
  required String release,
}) {
  Map<String, dynamic>? best;
  var bestRank = (0, 0, '');
  for (final row in rows) {
    final scope = patchScope(row['release_version'], release);
    final own = row['platform'] == platform;
    if (scope == 0 || !(own || row['platform'] == 'all')) continue;
    if (row['mode'] == 'off') return const PatchRule(mode: PatchMode.off);
    // Un-forced by the first version of the table: as if it were not there.
    if (row['mode'] == null && row['required_patch'] == null) continue;
    final rank = (scope, own ? 1 : 0, '${row['updated_at'] ?? ''}');
    final closer = rank.$1 != bestRank.$1
        ? rank.$1 > bestRank.$1
        : rank.$2 != bestRank.$2
        ? rank.$2 > bestRank.$2
        : rank.$3.compareTo(bestRank.$3) > 0;
    if (best == null || closer) {
      best = row;
      bestRank = rank;
    }
  }
  if (best == null) return PatchRule.silent;
  return _patchRuleFrom(best, exact: bestRank.$1 == 3);
}

PatchRule _patchRuleFrom(Map<String, dynamic> row, {required bool exact}) {
  final required = row['required_patch'];
  final mode = switch (row['mode']) {
    'gentle' => PatchMode.gentle,
    'forced' => PatchMode.forced,
    null when required != null => PatchMode.forced,
    _ => PatchMode.silent,
  };
  if (mode == PatchMode.silent) return PatchRule.silent;
  final patch = row['min_patch'] ?? required;
  // Patch numbers belong to one release, so a wider row cannot name one.
  if (patch != null && (patch is! int || patch < 1 || !exact)) {
    return PatchRule.silent;
  }
  final rawDeadline = row['deadline'];
  final deadline = rawDeadline is String
      ? DateTime.tryParse(rawDeadline)
      : null;
  if (rawDeadline != null && deadline == null) return PatchRule.silent;
  final message = row['message'];
  if (message != null && message is! String) return PatchRule.silent;
  final words = (message as String?)?.trim() ?? '';
  return PatchRule(
    mode: mode,
    minPatch: patch as int?,
    deadline: deadline,
    message: words.isEmpty ? null : words,
  );
}

/// Limits restarts nobody asked for, whatever the server says: one per patch
/// and [maxPerDay] a day. A prompt the reader answers has its own limit, so a
/// patch that never takes cannot nag for ever either.
@immutable
class PatchRestartLog {
  const PatchRestartLog({
    this.target = '',
    this.automatic = 0,
    this.prompted = 0,
    this.day = '',
    this.today = 0,
  });

  static const key = 'shorebird_restarts_v1';
  static const maxPerDay = 2;
  static const maxPrompts = 2;

  final String target;
  final int automatic;
  final int prompted;
  final String day;
  final int today;

  /// Unreadable text reads as an empty log.
  factory PatchRestartLog.parse(String? text) {
    final parts = (text ?? '').split('|');
    if (parts.length != 5) return const PatchRestartLog();
    return PatchRestartLog(
      target: parts[0],
      automatic: int.tryParse(parts[1]) ?? 1,
      prompted: int.tryParse(parts[2]) ?? maxPrompts,
      day: parts[3],
      today: int.tryParse(parts[4]) ?? maxPerDay,
    );
  }

  static String _day(DateTime now) =>
      now.toUtc().toIso8601String().substring(0, 10);

  bool allowsAutomatic(String to, DateTime now) =>
      !(target == to && automatic > 0) &&
      !(day == _day(now) && today >= maxPerDay);

  bool allowsPrompt(String to) => target != to || prompted < maxPrompts;

  PatchRestartLog record(String to, DateTime now, {required bool automatic}) {
    final same = target == to;
    final sameDay = day == _day(now);
    return PatchRestartLog(
      target: to,
      automatic: (same ? this.automatic : 0) + (automatic ? 1 : 0),
      prompted: (same ? prompted : 0) + (automatic ? 0 : 1),
      day: _day(now),
      today: (sameDay ? today : 0) + (automatic ? 1 : 0),
    );
  }

  @override
  String toString() => '$target|$automatic|$prompted|$day|$today';
}

enum PatchPolicyDecision {
  /// Nothing required, or this launch already runs the required patch.
  silent,

  /// A required patch is not downloaded yet: download it now.
  download,

  /// The required patch is on disk: a restart runs it.
  restart,
}

/// What to do for [requiredPatch] when this launch runs [currentPatch] and
/// [nextPatch] is the patch the next launch would run (0 or null: none). A
/// next patch below the running one means the running one was rolled back.
PatchPolicyDecision decidePatchPolicy({
  required int? requiredPatch,
  required int? currentPatch,
  required int? nextPatch,
}) {
  final required = requiredPatch ?? 0;
  if (required <= 0) return PatchPolicyDecision.silent;
  if ((currentPatch ?? 0) >= required) {
    return (nextPatch ?? 0) < currentPatch!
        ? PatchPolicyDecision.restart
        : PatchPolicyDecision.silent;
  }
  if ((nextPatch ?? 0) >= required) return PatchPolicyDecision.restart;
  return PatchPolicyDecision.download;
}

/// The Shorebird release this binary belongs to, as `shorebird release`
/// names it: `40.6.11+4176`. Null when either part is missing.
String? shorebirdReleaseVersion(String? version, String? buildNumber) {
  final name = version?.trim() ?? '';
  final build = buildNumber?.trim() ?? '';
  if (name.isEmpty || build.isEmpty) return null;
  return '$name+$build';
}

/// Waits between attempts to get a required patch that is not downloadable
/// yet (still propagating, or the automatic updater holds the download).
/// Grows to ten minutes; never a hot loop.
Duration patchRetryDelay(int attempt) {
  const steps = [15, 30, 60, 120, 300];
  final seconds = attempt < steps.length ? steps[attempt] : 600;
  return Duration(seconds: seconds);
}

/// Reads the rule for one platform and release.
abstract interface class AppPatchPolicySource {
  /// Never throws: null when the read fails, [PatchRule.silent] when nothing
  /// is asked.
  Future<PatchRule?> rule({
    required String platform,
    required String releaseVersion,
  });

  /// Fires when a row may have changed while the app is open.
  Stream<void> changes({
    required String platform,
    required String releaseVersion,
  });
}

/// A fixed answer, for tests and builds without Supabase.
class FixedAppPatchPolicySource implements AppPatchPolicySource {
  const FixedAppPatchPolicySource([this.value = PatchRule.silent]);

  final PatchRule? value;

  @override
  Future<PatchRule?> rule({
    required String platform,
    required String releaseVersion,
  }) async => value;

  @override
  Stream<void> changes({
    required String platform,
    required String releaseVersion,
  }) => const Stream<void>.empty();
}

/// `public.app_patch_policy` (migrations 20261218120000 and 20261222180000),
/// readable with the public key, followed through Supabase Realtime. Reads
/// whole rows, so it works before the second migration too.
class SupabaseAppPatchPolicySource implements AppPatchPolicySource {
  const SupabaseAppPatchPolicySource();

  static const table = 'app_patch_policy';

  SupabaseClient? get _client {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<PatchRule?> rule({
    required String platform,
    required String releaseVersion,
  }) async {
    final client = _client;
    if (client == null) return null;
    try {
      final rows = await client
          .from(table)
          .select()
          .inFilter('platform', [platform, 'all'])
          .timeout(const Duration(seconds: 10));
      return selectPatchRule(rows, platform: platform, release: releaseVersion);
    } catch (error) {
      // Offline, or no such table: carry on as normal.
      if (kDebugMode) debugPrint('[PatchPolicy] read failed: $error');
      return null;
    }
  }

  @override
  Stream<void> changes({
    required String platform,
    required String releaseVersion,
  }) {
    final client = _client;
    if (client == null) return const Stream<void>.empty();
    RealtimeChannel? channel;
    Timer? spread;
    late final StreamController<void> controller;
    controller = StreamController<void>(
      onListen: () {
        try {
          channel = client.channel('app-patch-policy:$platform:$releaseVersion')
            ..onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: table,
              callback: (payload) {
                final row = payload.newRecord.isNotEmpty
                    ? payload.newRecord
                    : payload.oldRecord;
                final rowPlatform = row['platform'];
                if (rowPlatform == null ||
                    rowPlatform == platform ||
                    rowPlatform == 'all') {
                  // Every open phone hears this at once: spread the reads.
                  spread?.cancel();
                  spread = Timer(
                    Duration(milliseconds: Random().nextInt(15000)),
                    () => controller.add(null),
                  );
                }
              },
            )
            ..subscribe((status, _) {
              // Catch a change made while the channel was down.
              if (status == RealtimeSubscribeStatus.subscribed) {
                controller.add(null);
              }
            });
        } catch (error) {
          if (kDebugMode) debugPrint('[PatchPolicy] realtime failed: $error');
        }
      },
      onCancel: () async {
        spread?.cancel();
        final open = channel;
        channel = null;
        if (open != null) {
          try {
            await client.removeChannel(open);
          } catch (_) {}
        }
      },
    );
    return controller.stream;
  }
}
