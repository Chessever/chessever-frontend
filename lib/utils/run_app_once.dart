import 'dart:async';

/// Starts the app exactly once, whichever of crash reporting's three
/// outcomes comes first.
///
/// Crash reporting runs the app through its `appRunner`, and the app must not
/// wait on it for ever, so a timeout and a failure start the app too. Before
/// this guard each of them called `runApp` on its own: on a slow phone the
/// timeout started the app, then the late `appRunner` called `runApp` again
/// and replaced the whole `ProviderScope`, startup state and all (BF-16).
///
/// [init] receives the app runner to hand to crash reporting. [runApp] is
/// called once, by whichever of the runner, the [timeout] or a failure of
/// [init] gets there first; [onTimeout] and [onError] only report.
Future<void> launchAppOnce({
  required Future<void> Function(FutureOr<void> Function() appRunner) init,
  required void Function() runApp,
  Duration timeout = const Duration(seconds: 5),
  void Function()? onTimeout,
  void Function(Object error)? onError,
}) async {
  var started = false;
  void startOnce() {
    if (started) return;
    started = true;
    runApp();
  }

  try {
    await init(startOnce).timeout(
      timeout,
      onTimeout: () {
        onTimeout?.call();
        startOnce();
      },
    );
  } catch (error) {
    onError?.call(error);
    startOnce();
  }
}
