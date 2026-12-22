import 'dart:ffi';
import 'dart:io';

/// Ends the process at once with a normal exit code. `exit` runs native
/// destructors while Flutter's threads are still alive, which can crash on
/// the way out; `_exit` skips them, so nothing is reported as a crash.
void endProcess() {
  try {
    DynamicLibrary.process()
        .lookupFunction<Void Function(Int32), void Function(int)>('_exit')(0);
  } catch (_) {
    exit(0);
  }
}
