import 'dart:async';

import 'package:chessever2/services/shorebird_patch_policy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

/// Shorebird's updater with patches on "disk" and on the "server".
class FakePatchUpdater implements ShorebirdUpdater {
  FakePatchUpdater({this.current = 0, this.next = 0, this.published = 0});

  int current;
  int next;

  /// The newest patch the server would hand out.
  int published;
  int updateCalls = 0;

  @override
  bool get isAvailable => true;

  @override
  Future<Patch?> readCurrentPatch() async =>
      current > 0 ? Patch(number: current) : null;

  @override
  Future<Patch?> readNextPatch() async => next > 0 ? Patch(number: next) : null;

  @override
  Future<UpdateStatus> checkForUpdate({UpdateTrack? track}) async =>
      published > next ? UpdateStatus.outdated : UpdateStatus.upToDate;

  @override
  Future<void> update({UpdateTrack? track}) async {
    updateCalls++;
    if (published <= next) {
      throw const UpdateException(
        message: 'no update',
        reason: UpdateFailureReason.noUpdate,
      );
    }
    next = published;
  }
}

/// A policy row the test changes, with a Realtime-like change stream.
class FakePatchPolicy implements AppPatchPolicySource {
  int? required;
  bool fail = false;
  int reads = 0;
  final _changes = StreamController<void>.broadcast();

  void change(int? value) {
    required = value;
    _changes.add(null);
  }

  @override
  Future<int?> requiredPatch({
    required String platform,
    required String releaseVersion,
  }) async {
    expect(platform, 'ios');
    expect(releaseVersion, '40.6.11+4176');
    reads++;
    if (fail) return null; // the real source fails open the same way
    return required;
  }

  @override
  Stream<void> changes({
    required String platform,
    required String releaseVersion,
  }) => _changes.stream;
}
