import 'package:chessever2/services/deep_link_service.dart';
import 'package:chessever2/services/pending_patch.dart';
import 'package:chessever2/services/shorebird_patch_policy.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/patch_fakes.dart';

void main() {
  group('patchBeingReplaced (the store dialog waits for that patch)', () {
    Future<int?> replaced({int current = 0, int next = 0, int published = 0}) =>
        patchBeingReplaced(
          FakePatchUpdater(current: current, next: next, published: published),
        );

    test('downloaded but not started, or ready to download', () async {
      expect(await replaced(next: 1), 0);
      expect(await replaced(current: 2, next: 3), 2);
      expect(await replaced(current: 2, next: 2, published: 3), 2);
    });

    test('up to date, rolled back or unreadable holds nothing', () async {
      expect(await replaced(), isNull);
      expect(await replaced(current: 2, next: 2, published: 2), isNull);
      expect(await replaced(current: 2, next: 1, published: 1), isNull);
      expect(
        await patchBeingReplaced(FakePatchUpdater(next: 1)..failRead = true),
        isNull,
      );
    });
  });

  group('decidePatchPolicy', () {
    PatchPolicyDecision decide(int? required, int? current, int? next) =>
        decidePatchPolicy(
          requiredPatch: required,
          currentPatch: current,
          nextPatch: next,
        );

    test('nothing required is silent (the default)', () {
      expect(decide(null, null, null), PatchPolicyDecision.silent);
      expect(decide(null, 3, 5), PatchPolicyDecision.silent);
      expect(decide(0, 0, 0), PatchPolicyDecision.silent);
      expect(decide(-1, 0, 0), PatchPolicyDecision.silent);
    });

    test('a launch already on the required patch or later is silent', () {
      expect(decide(2, 2, 2), PatchPolicyDecision.silent);
      expect(decide(2, 3, 3), PatchPolicyDecision.silent);
      // A newer silent patch waiting on disk is still Shorebird's business.
      expect(decide(2, 2, 4), PatchPolicyDecision.silent);
    });

    test('a required patch on disk asks for a restart', () {
      expect(decide(2, 1, 2), PatchPolicyDecision.restart);
      expect(decide(2, null, 3), PatchPolicyDecision.restart);
    });

    test('a required patch not downloaded yet is downloaded', () {
      expect(decide(2, null, null), PatchPolicyDecision.download);
      expect(decide(3, 1, 2), PatchPolicyDecision.download);
    });
  });

  test('the release version is versionName+buildNumber', () {
    expect(shorebirdReleaseVersion('40.6.11', '4176'), '40.6.11+4176');
    expect(shorebirdReleaseVersion(' 40.6.11 ', '4176 '), '40.6.11+4176');
    expect(shorebirdReleaseVersion('40.6.11', ''), isNull);
    expect(shorebirdReleaseVersion(null, '4176'), isNull);
  });

  test('retries back off to ten minutes, never a hot loop', () {
    final delays = [for (var i = 0; i < 8; i++) patchRetryDelay(i)];
    expect(delays.first, const Duration(seconds: 15));
    for (var i = 1; i < delays.length; i++) {
      expect(delays[i], greaterThanOrEqualTo(delays[i - 1]));
    }
    expect(delays.last, const Duration(minutes: 10));
  });

  test('a fixed source answers its value and never changes', () async {
    const rule = PatchRule(mode: PatchMode.forced, minPatch: 4);
    const source = FixedAppPatchPolicySource(rule);
    expect(await source.rule(platform: 'ios', releaseVersion: '1.0.0+1'), rule);
    expect(
      await source.changes(platform: 'ios', releaseVersion: '1.0.0+1').isEmpty,
      isTrue,
    );
  });

  test('the bare restart URL is not a deep link; real links are', () {
    expect(isAppRestartLink(Uri.parse('com.chessever.app://')), isTrue);
    expect(isAppRestartLink(Uri.parse('com.chessever.app:///')), isTrue);
    expect(
      isAppRestartLink(Uri.parse('com.chessever.app://games/abc')),
      isFalse,
    );
    expect(
      isAppRestartLink(Uri.parse('com.chessever.app://?code=123')),
      isFalse,
    );
    expect(isAppRestartLink(Uri.parse('https://chessever.com/')), isFalse);
  });
}
