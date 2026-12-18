import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Shorebird patches are silent by default: `auto_update: true` in
/// `shorebird.yaml` downloads them in the background and the next cold start
/// runs them. One server value makes a patch required instead:
/// `public.app_patch_policy.required_patch` for this phone's platform and
/// store release (`<versionName>+<buildNumber>`). Null, a missing row or an
/// unreadable table means silent. See docs/ci/github-actions-release.md.
enum PatchPolicyDecision {
  /// Nothing required, or this launch already runs the required patch.
  silent,

  /// A required patch is not downloaded yet: download it now.
  download,

  /// The required patch is on disk: a restart runs it.
  restart,
}

/// What to do for [requiredPatch] when this launch runs [currentPatch] and
/// [nextPatch] is the patch the next launch would run (0 or null: none).
PatchPolicyDecision decidePatchPolicy({
  required int? requiredPatch,
  required int? currentPatch,
  required int? nextPatch,
}) {
  final required = requiredPatch ?? 0;
  if (required <= 0) return PatchPolicyDecision.silent;
  if ((currentPatch ?? 0) >= required) return PatchPolicyDecision.silent;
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

/// Reads the required patch for one platform and release.
abstract interface class AppPatchPolicySource {
  /// Never throws: null when nothing is required or the read fails.
  Future<int?> requiredPatch({
    required String platform,
    required String releaseVersion,
  });

  /// Fires when the row may have changed while the app is open.
  Stream<void> changes({
    required String platform,
    required String releaseVersion,
  });
}

/// A fixed answer, for tests and builds without Supabase.
class FixedAppPatchPolicySource implements AppPatchPolicySource {
  const FixedAppPatchPolicySource([this.value]);

  final int? value;

  @override
  Future<int?> requiredPatch({
    required String platform,
    required String releaseVersion,
  }) async => value;

  @override
  Stream<void> changes({
    required String platform,
    required String releaseVersion,
  }) => const Stream<void>.empty();
}

/// `public.app_patch_policy` (migration 20261218120000), readable with the
/// public key, followed through Supabase Realtime.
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
  Future<int?> requiredPatch({
    required String platform,
    required String releaseVersion,
  }) async {
    final client = _client;
    if (client == null) return null;
    try {
      final row = await client
          .from(table)
          .select('required_patch')
          .eq('platform', platform)
          .eq('release_version', releaseVersion)
          .maybeSingle()
          .timeout(const Duration(seconds: 10));
      final value = row?['required_patch'];
      return value is int ? value : null;
    } catch (error) {
      // A build before the migration, offline, or a typo: stay silent.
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
    late final StreamController<void> controller;
    controller = StreamController<void>(
      onListen: () {
        try {
          channel = client.channel('app-patch-policy:$platform:$releaseVersion')
            ..onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: table,
              filter: PostgresChangeFilter(
                type: PostgresChangeFilterType.eq,
                column: 'release_version',
                value: releaseVersion,
              ),
              callback: (payload) {
                final row = payload.newRecord.isNotEmpty
                    ? payload.newRecord
                    : payload.oldRecord;
                final rowPlatform = row['platform'];
                if (rowPlatform == null || rowPlatform == platform) {
                  controller.add(null);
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
