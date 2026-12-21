import 'dart:async';

import 'package:chessever2/main.dart' show registerStartupIntake;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final mode in [
    'stalled file',
    'failed file',
    'before frame',
    'waiting for resume',
    'normal',
  ]) {
    testWidgets('startup intake with $mode', (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      const host = SizedBox(key: Key('host'));
      await tester.pumpWidget(host);
      final calls = <String>[];
      final pending = Completer<void>();
      final cancel = registerStartupIntake(
        context: tester.element(find.byWidget(host)),
        attach: () => calls.add('attach'),
        links: () async => calls.add('links'),
        files: () async {
          calls.add('files');
          if (mode == 'stalled file') await pending.future;
          if (mode == 'failed file') {
            throw StateError('file service unavailable');
          }
        },
        attribution: () async => calls.add('attribution'),
      );
      final cancelled = mode == 'before frame' || mode == 'waiting for resume';
      if (mode == 'before frame') {
        cancel();
        await tester.pumpWidget(const SizedBox());
      } else {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.scheduleFrame();
        await tester.pump();
      }
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      final early = List.of(calls);
      if (mode == 'waiting for resume') {
        cancel();
        await tester.pumpWidget(const SizedBox());
      }
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();
      final beforeFile = List.of(calls);
      pending.complete();
      await tester.pump();
      cancel();
      expect(early, mode == 'before frame' ? isEmpty : ['attach', 'links']);
      expect(
        beforeFile,
        cancelled ? early : ['attach', 'links', 'files', 'attribution'],
      );
      expect(calls, beforeFile);
    });
  }
}
