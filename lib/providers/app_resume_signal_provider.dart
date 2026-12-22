import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Bumped once per app foreground-resume, after the first resumed frame
/// (see the LifecycleEventHandler wiring in main.dart).
///
/// Data owners that must catch up on server state that changed while the app
/// was backgrounded (event lists, live-id snapshots) listen to this signal
/// instead of each registering its own WidgetsBindingObserver.
final appResumedSignalProvider = StateProvider<int>((ref) => 0);

/// False from the moment the app is paused (background, screen off) until the
/// same point as [appResumedSignalProvider] after a return, just before it.
/// Polls and live streams that nobody can see stop while it is false.
/// Written by the LifecycleEventHandler wiring in main.dart.
final appInForegroundProvider = StateProvider<bool>((ref) => true);
