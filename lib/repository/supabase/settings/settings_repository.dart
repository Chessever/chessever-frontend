import 'dart:async';

import 'package:chessever2/providers/live_refresh.dart';
import 'package:chessever2/repository/supabase/base_repository.dart';
import 'package:chessever2/repository/supabase/settings/settings.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

// providers.dart
final settingsRepositoryProvider = AutoDisposeProvider<SettingsRepository>(
  (ref) => SettingsRepository(),
);

/// The `settings` row, live. One Realtime channel and one read serve every
/// list of live ids below; it reopens by itself after a failure and is closed
/// while the app is in the background ([keepLiveStream]).
final liveSettingsProvider = AutoDisposeStreamProvider<Settings?>(
  (ref) => keepLiveStream(
    ref,
    ref.read(settingsRepositoryProvider).subscribeToSettings,
  ),
);

/// One id list of [liveSettingsProvider]'s row. The server rewrites the row
/// every few seconds during live rounds, often with the same ids in another
/// order; only a real change is passed on.
Stream<List<String>> watchLiveSettingIds(
  Ref ref,
  List<String> Function(Settings settings) pick,
) {
  final controller = StreamController<List<String>>();
  ref.listen<AsyncValue<Settings?>>(liveSettingsProvider, (_, next) {
    if (next.hasValue) {
      final settings = next.value;
      controller.add(settings == null ? const <String>[] : pick(settings));
    } else if (next.hasError) {
      controller.addError(next.error!, next.stackTrace);
    }
  }, fireImmediately: true);
  ref.onDispose(() => unawaited(controller.close()));
  return controller.stream.distinct(_sameStringSet);
}

class SettingsRepository extends BaseRepository {
  Stream<Settings?> subscribeToSettings() => supabase
      .from('settings')
      .stream(primaryKey: ['id'])
      .map((data) => data.isEmpty ? null : Settings.fromJson(data.first));
}

bool _sameStringSet(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  final aSet = a.toSet();
  if (aSet.length != b.toSet().length) return false;
  return b.every(aSet.contains);
}
