import 'dart:async';
import 'dart:io' as io;
import 'dart:math' as math;

import 'package:chessever2/screens/feed/race/race_sfx.dart';
import 'package:chessever2/utils/audio_player_service.dart';
import 'package:flutter_soloud/flutter_soloud.dart' show SoundHandle;
import 'package:flutter_test/flutter_test.dart';

/// Records what [RaceSfx] asks of the audio engine. Loop starts land at once
/// unless [holdStarts] is set, in which case each waits for [land].
class _Recorder implements RaceSfxOutput {
  final List<({SfxType type, double speed})> plays = [];
  final List<SoundHandle> started = [];
  final Set<SoundHandle> stopped = {};
  final Set<SoundHandle> dead = {};
  final List<({SoundHandle voice, double? volume, double? speed})> fades = [];
  final List<Completer<SoundHandle?>> _held = [];

  /// Misuse seen from inside callbacks (asserted by [expectClean]).
  final List<String> violations = [];
  int startCalls = 0;
  int warmUps = 0;
  bool holdStarts = false;
  int _nextId = 1;

  /// Loop voices started and not asked to stop (nor dropped by the engine).
  List<SoundHandle> get live =>
      started.where((v) => !stopped.contains(v) && !dead.contains(v)).toList();

  List<SfxType> get played => plays.map((p) => p.type).toList();

  void expectClean() => expect(violations, isEmpty);

  /// Lets every held loop start land.
  void land() {
    for (final start in _held) {
      start.complete(_newVoice());
    }
    _held.clear();
  }

  SoundHandle _newVoice() {
    final voice = SoundHandle(_nextId++);
    started.add(voice);
    return voice;
  }

  @override
  Future<void> warmUp() async => warmUps++;

  @override
  void play(SfxType type, {required double volume, required double speed}) =>
      plays.add((type: type, speed: speed));

  @override
  Future<SoundHandle?> startLoop(
    SfxType type, {
    required double volume,
    required double speed,
  }) {
    if (type != SfxType.raceTensionLoop) violations.add('looped $type');
    startCalls++;
    if (holdStarts) {
      final start = Completer<SoundHandle?>();
      _held.add(start);
      return start.future;
    }
    return Future.value(_newVoice());
  }

  @override
  void fadeLoop(
    SoundHandle voice, {
    double? volume,
    double? speed,
    required Duration over,
  }) {
    if (stopped.contains(voice)) violations.add('faded stopped $voice');
    fades.add((voice: voice, volume: volume, speed: speed));
  }

  @override
  void stopLoop(SoundHandle voice, {required Duration fade}) =>
      stopped.add(voice);

  @override
  bool isAlive(SoundHandle voice) =>
      started.contains(voice) &&
      !stopped.contains(voice) &&
      !dead.contains(voice);
}

void main() {
  late _Recorder out;
  late int now;
  late RaceSfx sfx;

  RaceSfx make({bool boardSound = true}) =>
      RaceSfx.forTesting(sink: out, boardSound: boardSound, nowMs: () => now);

  setUp(() {
    out = _Recorder();
    now = 1000;
    sfx = make();
  });

  tearDown(() => out.expectClean());

  /// Advances both the fake clock and the test's timers.

  group('assets', () {
    final race = SfxType.values.where((t) => t.isRace).toList();

    test('every race sound has its own race_*.mp3, and nothing else does', () {
      expect(race, hasLength(10));
      expect(AudioPlayerService.raceAssetPaths.keys.toSet(), race.toSet());
      final paths = AudioPlayerService.raceAssetPaths.values.toSet();
      expect(paths, hasLength(race.length), reason: 'one file per sound');
      for (final entry in AudioPlayerService.raceAssetPaths.entries) {
        final path = entry.value;
        expect(path, matches(RegExp(r'^assets/sfx/race_[a-z_]+\.mp3$')));
        final file = io.File(path);
        expect(file.existsSync(), isTrue, reason: path);
        final size = file.lengthSync();
        // Short, levelled stingers (the 3.2 s loop is the largest).
        expect(size, inInclusiveRange(2 * 1024, 120 * 1024), reason: path);
      }
      final onDisk = io.Directory('assets/sfx')
          .listSync()
          .map((f) => 'assets/sfx/${f.uri.pathSegments.last}')
          .where((p) => p.startsWith('assets/sfx/race_'))
          .toSet();
      expect(onDisk, paths, reason: 'no stray or missing race files');
    });

    test('race sounds sit between the swipe and the classification sounds', () {
      for (final type in race) {
        expect(type.isOnDemand, isTrue, reason: '$type');
        expect(type.isClassification, isFalse, reason: '$type');
        expect(type.index, greaterThan(SfxType.feedSwipe.index));
        expect(type.index, lessThan(SfxType.nagBrilliant.index));
        expect(AudioPlayerService.gainFor(type), 1.0, reason: '$type');
        // Never loaded with the classification set.
        expect(AudioPlayerService.onDemandAssetPaths, isNot(contains(type)));
      }
      for (final type in SfxType.values.take(7)) {
        expect(type.isOnDemand, isFalse, reason: '$type');
        expect(type.isRace, isFalse, reason: '$type');
      }
      expect(SfxType.feedSwipe.isRace, isFalse);
      final classification = SfxType.values.where((t) => t.isClassification);
      expect(classification, hasLength(9));
      for (final type in classification) {
        expect(type.name, startsWith('nag'));
        expect(type.isRace, isFalse);
        expect(AudioPlayerService.onDemandAssetPaths, contains(type));
      }
    });
  });

  group('stingers', () {
    test('streaks escalate: layered at 3, a step higher per solve, capped', () {
      double speedFor(int streak) {
        now += 1000;
        sfx.correct(streak: streak);
        return out.plays.last.speed;
      }

      for (final streak in [0, 1, 2]) {
        expect(speedFor(streak), 1.0);
        expect(out.plays.last.type, SfxType.raceCorrect);
      }
      final semitone = math.pow(2, 1 / 12);
      expect(speedFor(3), 1.0);
      expect(out.plays.last.type, SfxType.raceCorrectStreak);
      expect(speedFor(4), closeTo(math.pow(semitone, 2), 1e-9));
      expect(speedFor(5), closeTo(math.pow(semitone, 4), 1e-9));
      expect(speedFor(6), closeTo(math.pow(semitone, 5), 1e-9));
      expect(speedFor(20), closeTo(math.pow(semitone, 5), 1e-9));
    });

    test('countdown: 3 and 2 alike, 1 a semitone up, echoes play once', () {
      sfx.countdownBeat(3);
      sfx.countdownBeat(3); // a rebuild raising it again
      now += 1000;
      sfx.countdownBeat(2);
      now += 1000;
      sfx.countdownBeat(1);
      sfx.countdownBeat(0); // "0" is go()
      expect(out.played, List.filled(3, SfxType.raceCountdownBeat));
      expect(out.plays[0].speed, 1.0);
      expect(out.plays[1].speed, 1.0);
      expect(out.plays[2].speed, closeTo(math.pow(2, 1 / 12), 1e-9));
    });

    test('warmUp loads on demand and is safe to repeat', () async {
      expect(out.warmUps, 0, reason: 'nothing loads before a race');
      await sfx.warmUp();
      await sfx.warmUp();
      expect(out.warmUps, 2);
    });
  });
}
