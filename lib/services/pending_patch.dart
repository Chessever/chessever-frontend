import 'package:shorebird_code_push/shorebird_code_push.dart';

/// When a newer patch is downloaded or can be downloaded right now: the number
/// of the patch this launch runs (0 for none), which it will replace. Null when
/// none is on its way, it was marked bad, or Shorebird cannot say.
Future<int?> patchBeingReplaced(
  ShorebirdUpdater updater, {
  String? track,
}) async {
  const readTimeout = Duration(seconds: 5);
  try {
    if (!updater.isAvailable) return null;
    final current =
        (await updater.readCurrentPatch().timeout(readTimeout))?.number ?? 0;
    Future<bool> downloaded() async =>
        ((await updater.readNextPatch().timeout(readTimeout))?.number ?? 0) >
        current;
    if (await downloaded()) return current;
    final status = await updater
        .checkForUpdate(track: track == null ? null : UpdateTrack(track))
        .timeout(const Duration(seconds: 10));
    return switch (status) {
      UpdateStatus.outdated => current,
      // Finished downloading in between; a rollback also says this.
      UpdateStatus.restartRequired => await downloaded() ? current : null,
      _ => null,
    };
  } catch (_) {
    return null;
  }
}
