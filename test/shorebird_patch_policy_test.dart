import 'package:chessever2/services/deep_link_service.dart';
import 'package:chessever2/services/shorebird_patch_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
