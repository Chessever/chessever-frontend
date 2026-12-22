import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef _Named = Pointer<Void> Function(Pointer<Utf8>);
typedef _Send = Pointer<Void> Function(Pointer<Void>, Pointer<Void>);

/// Whether an iPhone is locked: `UIApplication.isProtectedDataAvailable`
/// turns false about ten seconds after a lock with a passcode. When it cannot
/// be read, the answer is yes, which only makes a patch wait. Android returns
/// to an app that ended behind the lock screen, so there it is always no.
bool deviceLocked() {
  if (!Platform.isIOS) return false;
  try {
    final process = DynamicLibrary.process();
    final classNamed = process.lookupFunction<_Named, _Named>('objc_getClass');
    final selector = process.lookupFunction<_Named, _Named>('sel_registerName');
    final send = process.lookupFunction<_Send, _Send>('objc_msgSend');
    final ask = process
        .lookupFunction<
          Bool Function(Pointer<Void>, Pointer<Void>),
          bool Function(Pointer<Void>, Pointer<Void>)
        >('objc_msgSend');
    return using((arena) {
      Pointer<Void> named(_Named find, String name) =>
          find(name.toNativeUtf8(allocator: arena));
      final app = send(
        named(classNamed, 'UIApplication'),
        named(selector, 'sharedApplication'),
      );
      if (app == nullptr) return true;
      return !ask(app, named(selector, 'isProtectedDataAvailable'));
    });
  } catch (_) {
    return true;
  }
}
