import 'dart:async';

import 'package:chessever2/services/shorebird_patch_policy.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

/// Shorebird's updater with patches on "disk" and on the "server".
class FakePatchUpdater implements ShorebirdUpdater {
  FakePatchUpdater({this.current = 0, this.next = 0, this.published = 0});

  int current;
  int next;

  /// The newest patch the server would hand out.
  int published;
  int updateCalls = 0;
  final tracks = <String?>[];

  /// Set once the server has rolled the running patch back.
  int? rolledBackTo;
  int reads = 0;
  bool failRead = false;
  Completer<void>? download;
  Completer<void>? nextRead;

  @override
  bool get isAvailable => true;

  @override
  Future<Patch?> readCurrentPatch() async {
    reads++;
    if (failRead) throw StateError('engine unavailable');
    return current > 0 ? Patch(number: current) : null;
  }

  @override
  Future<Patch?> readNextPatch() async {
    reads++;
    if (nextRead != null) await nextRead!.future;
    return next > 0 ? Patch(number: next) : null;
  }

  @override
  Future<UpdateStatus> checkForUpdate({UpdateTrack? track}) async =>
      published > next ? UpdateStatus.outdated : UpdateStatus.upToDate;

  @override
  Future<void> update({UpdateTrack? track}) async {
    updateCalls++;
    tracks.add(track?.name);
    if (rolledBackTo case final back?) {
      next = back;
      return;
    }
    if (download != null) await download!.future;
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
  /// A patch forced past its deadline: the prompt shows on both platforms.
  int? required;

  /// Any other rule, over [required].
  PatchRule? next;
  bool fail = false;
  final requests = <(String, String)>[];
  int get checks => requests.length;
  bool failSubscription = false;
  int subscriptions = 0;
  Completer<int?>? pending;
  bool get listening => _changes.hasListener;
  int get reads => requests.length;
  final _changes = StreamController<void>.broadcast();

  static PatchRule _urgent(int? patch) => patch == null
      ? PatchRule.silent
      : PatchRule(
          mode: PatchMode.forced,
          minPatch: patch,
          deadline: DateTime.utc(2026),
        );

  void changeRule(PatchRule? value) {
    next = value;
    _changes.add(null);
  }

  void change(int? value) {
    required = value;
    _changes.add(null);
  }

  @override
  Future<PatchRule?> rule({
    required String platform,
    required String releaseVersion,
  }) async {
    requests.add((platform, releaseVersion));
    if (pending != null) return _urgent(await pending!.future);
    if (fail) return null; // the real source fails open the same way
    return next ?? _urgent(required);
  }

  @override
  Stream<void> changes({
    required String platform,
    required String releaseVersion,
  }) {
    subscriptions++;
    if (failSubscription) throw StateError('Realtime unavailable');
    return _changes.stream;
  }
}
