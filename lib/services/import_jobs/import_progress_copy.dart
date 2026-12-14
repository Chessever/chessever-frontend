// Every import-progress string of the hub contract (sections 3.5, 5.4, 6.1
// and 13). No intl. No em or en dashes anywhere: the test checks. Strings
// that differ per app (`on this phone` / `on this computer`, the Build line)
// are parameters, never a platform branch.
//
// SHARED CORE, byte for byte in both apps. Edit it in the hub folder
// `contracts/import-progress-core/` first, then copy it verbatim to:
//   chessever-frontend:          lib/services/import_jobs/import_progress_copy.dart
//   chessever_frontend_desktop:  lib/desktop/services/import_jobs/import_progress_copy.dart
// and update `SHA256SUMS`.

import 'import_job_model.dart';

/// 12,345.
String importCount(int value) {
  final negative = value < 0;
  final digits = value.abs().toString();
  final out = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return negative ? '-$out' : out.toString();
}

/// "about 40 sec left", "about 3 min left", "about 1 hour left".
String importEtaText(Duration eta) {
  final seconds = eta.inSeconds;
  if (seconds < 60) {
    final rounded = ((seconds / 10).round() * 10).clamp(10, 50);
    return 'about $rounded sec left';
  }
  final minutes = (seconds / 60).round();
  if (minutes < 60) return 'about $minutes min left';
  final hours = (minutes / 60).round();
  return hours == 1 ? 'about 1 hour left' : 'about $hours hours left';
}

/// Countdown (contract 3.5): `m:ss` under 10 min, then `in 32 min`, then
/// `in about 2 h`.
String importCountdown(Duration left) {
  final s = left.inSeconds < 0 ? 0 : left.inSeconds;
  if (s < 600) {
    final m = s ~/ 60;
    final r = (s % 60).toString().padLeft(2, '0');
    return 'in $m:$r';
  }
  final minutes = (s / 60).round();
  if (minutes < 60) return 'in $minutes min';
  return 'in about ${(minutes / 60).round()} h';
}

/// Elapsed time in a phase, shown after 10 s (contract 3.4): "40 s", "3 min".
String? importElapsed(Duration elapsed) {
  final s = elapsed.inSeconds;
  if (s < 10) return null;
  if (s < 60) return '$s s';
  final minutes = s ~/ 60;
  if (minutes < 60) return '$minutes min';
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  return rest == 0 ? '$hours h' : '$hours h $rest min';
}

/// Task title: `Lichess · DrNykterstein`, `ChessEver database · Magnus
/// Carlsen`, the file name for a PGN.
String importTaskTitle(ImportTask task) {
  if (task.source == ImportSource.pgnFile) return task.label;
  return '${task.source.label} · ${task.label}';
}

/// Job title: `Your games` for the reader's own profile, `{Name}'s games`.
String importJobTitle(ImportJob job) {
  if (job.profileKind == ImportProfileKind.mine) return 'Your games';
  return '${importPossessive(job.profileName)} games';
}

String importPossessive(String name) {
  final clean = name.trim().isEmpty ? 'This player' : name.trim();
  return clean.endsWith('s') ? "$clean'" : "$clean's";
}

String _provider(ImportTask task) =>
    task.source == ImportSource.chessever ? 'ChessEver' : task.source.label;

/// A first download whose selection held no games (contract 6.4 item 3).
const String kImportNoGamesMatched = 'No games matched';

/// The Build line on desktop (the combined database).
const String kImportBuildLineDesktop = 'Combining sources';

/// The Build line on the phone (the opening tree).
const String kImportBuildLinePhone = 'Building the opening tree';

/// The task's one line (contract 3.5). [nowMs] drives countdowns and
/// elapsed time; [eta] is appended when stable. [buildLine] is the app's
/// Build step wording; [playerName] names the profile in `noPlayerGames`.
String importTaskLine(
  ImportTask task, {
  required int nowMs,
  Duration? eta,
  bool building = false,
  double? buildFraction,
  String buildLine = kImportBuildLineDesktop,
  String? playerName,
}) {
  final counts = task.counts;
  String withEta(String line) =>
      eta == null ? line : '$line · ${importEtaText(eta)}';
  String withElapsed(String line) {
    final since = task.phaseStartedAtMs;
    if (since <= 0) return line;
    final elapsed = importElapsed(Duration(milliseconds: nowMs - since));
    return elapsed == null ? line : '$line · $elapsed';
  }

  switch (task.phase) {
    case ImportPhase.queued:
      return 'Waiting to start';
    case ImportPhase.fetching:
      switch (task.fetchStep) {
        case ImportFetchStep.serverQueue:
          final ahead = counts.queueAhead;
          return ahead == null || ahead <= 0
              ? withElapsed('Waiting for our server')
              : 'Waiting for our server · $ahead '
                    '${ahead == 1 ? 'download' : 'downloads'} ahead';
        case ImportFetchStep.gathering:
          final about = counts.expected;
          return withElapsed(
            about == null
                ? 'Gathering games on our server'
                : 'Gathering about ${importCount(about)} games on our server',
          );
        case ImportFetchStep.receiving:
          final total = counts.expected;
          if (counts.received > 0 &&
              total != null &&
              counts.expectedKind == ImportExpectedKind.exact) {
            return withEta(
              'Downloading · ${importCount(counts.received)} of '
              '${importCount(total)} games',
            );
          }
          if (counts.bytesReceived > 0) {
            final mb = counts.bytesReceived / (1024 * 1024);
            return 'Downloading · ${mb.toStringAsFixed(1)} MB';
          }
          return withElapsed('Downloading');
        case ImportFetchStep.serverPreparing:
        case null:
          final provider = _provider(task);
          final prepared = counts.prepared;
          final expected = counts.expected;
          if (prepared != null &&
              expected != null &&
              counts.expectedKind == ImportExpectedKind.exact) {
            return withEta(
              'Collecting games from $provider · ${importCount(prepared)} '
              'of ${importCount(expected)}',
            );
          }
          if (prepared != null && prepared > 0) {
            final months =
                counts.monthsDone != null && counts.monthsTotal != null
                ? ' · ${counts.monthsDone} of ${counts.monthsTotal} months'
                : '';
            return 'Collecting games from $provider · '
                '${importCount(prepared)} so far$months';
          }
          return withElapsed('Collecting games from $provider');
      }
    case ImportPhase.parsing:
      if (task.source == ImportSource.pgnFile) {
        final read = counts.readFraction;
        final found = counts.received;
        final head = found > 0
            ? 'Reading ${task.label} · ${importCount(found)} '
                  '${found == 1 ? 'game' : 'games'}'
            : 'Reading ${task.label}';
        if (read != null) {
          final percent = (read * 100).floor().clamp(0, 99);
          return '$head · $percent%';
        }
        return head;
      }
      final total = counts.expected;
      // Games read of the body's own count (3.2), never games committed.
      if (counts.received > 0 &&
          total != null &&
          counts.expectedKind == ImportExpectedKind.exact) {
        return withEta(
          'Saving · ${importCount(counts.received)} of '
          '${importCount(total)} games',
        );
      }
      if (total != null && counts.expectedKind == ImportExpectedKind.exact) {
        return withElapsed('Saving ${importCount(total)} games');
      }
      return withElapsed('Saving games');
    case ImportPhase.indexing:
      return _buildLine(buildLine, counts.indexFraction ?? buildFraction);
    case ImportPhase.analysing:
      return 'Working out stats';
    case ImportPhase.done:
      if (building) return _buildLine(buildLine, buildFraction);
      final added = counts.newGames;
      final total = counts.committed;
      if (task.reinstall || task.cursor.fields['firstDownload'] == true) {
        // A first download (or a reinstall) that found nothing: "No new
        // games" is a refresh's line only.
        if (total <= 0) return kImportNoGamesMatched;
        if (added != null && added == 0) return 'No new games';
        return '${importCount(total)} ${total == 1 ? 'game' : 'games'} ready';
      }
      if (added == null || added == 0) return 'No new games';
      return '${importCount(added)} new ${added == 1 ? 'game' : 'games'}';
    case ImportPhase.paused:
      final retry = task.nextTryAtMs;
      final countdown = retry == null
          ? null
          : importCountdown(Duration(milliseconds: retry - nowMs));
      switch (task.pauseReason) {
        case ImportPauseReason.offline:
          return 'Paused · no connection. Continues when you are back online.';
        case ImportPauseReason.appHidden:
          return 'Paused while ChessEver was in the background · continuing';
        case ImportPauseReason.rateLimited:
          return '${_provider(task)} asked us to slow down'
              '${countdown == null ? '' : ' · trying again $countdown'}';
        case ImportPauseReason.serverBusy:
          return 'Our server is busy'
              '${countdown == null ? '' : ' · trying again $countdown'}';
        case ImportPauseReason.retryWait:
          return "Couldn't reach ${_provider(task)}"
              '${countdown == null ? '' : ' · trying again $countdown'}'
              ' · try ${task.attempts} of $kImportMaxAttempts';
        case ImportPauseReason.quit:
          return 'Continuing where it stopped';
        case ImportPauseReason.otherTab:
          return 'Running in another ChessEver tab';
        case ImportPauseReason.background:
        case null:
          return 'Paused';
      }
    case ImportPhase.failed:
      final error = task.error;
      switch (error?.code) {
        case ImportErrorCode.notFound:
          return '${_provider(task)} has no account "${task.label}"';
        case ImportErrorCode.tooLarge:
          return 'Too many games for one download. Choose fewer time '
              'controls or a shorter period.';
        case ImportErrorCode.retriesExhausted:
          return "Couldn't finish after $kImportMaxAttempts tries";
        case ImportErrorCode.noSpace:
          return 'Not enough space on this device';
        case ImportErrorCode.unreadable:
          return '${task.label} has no games we can read';
        case ImportErrorCode.serverTimeout:
          return "Our server couldn't collect these games";
        case ImportErrorCode.noPlayerGames:
          final who = playerName?.trim();
          return who == null || who.isEmpty
              ? '${task.label} has no games by this player'
              : '${task.label} has no games by $who';
        case ImportErrorCode.needsPremium:
          return 'Downloading games needs Premium';
        case ImportErrorCode.unknown:
        case null:
          final message = error?.message.trim() ?? '';
          return message.isEmpty ? "Couldn't finish" : message;
      }
    case ImportPhase.cancelled:
      final kept = task.cursor.committed;
      return kept > 0
          ? 'Stopped · ${importCount(kept)} ${kept == 1 ? 'game' : 'games'} kept'
          : 'Stopped';
  }
}

/// The second line, once a server step has run 60 s (contract 3.5).
String? importTaskSecondLine(ImportTask task, {required int nowMs}) {
  if (task.phase != ImportPhase.fetching) return null;
  final step = task.fetchStep;
  if (step == ImportFetchStep.receiving || step == null) return null;
  if (task.phaseStartedAtMs <= 0 || nowMs - task.phaseStartedAtMs < 60000) {
    return null;
  }
  return 'This runs on our server. You can leave, it keeps going.';
}

String _buildLine(String line, double? fraction) {
  if (fraction == null) return line;
  final percent = (fraction * 100).floor().clamp(0, 99);
  return '$line · $percent%';
}

/// The one action that fits a task's state (contract 5.2).
enum ImportTaskAction {
  stop,
  tryNow,
  tryAgain,
  downloadTheRest,
  downloadOptions,
  seePremium,
  none,
}

ImportTaskAction importTaskAction(ImportTask task) {
  switch (task.phase) {
    case ImportPhase.queued:
    case ImportPhase.fetching:
    case ImportPhase.parsing:
      return ImportTaskAction.stop;
    case ImportPhase.indexing:
    case ImportPhase.analysing:
    case ImportPhase.done:
      return ImportTaskAction.none;
    case ImportPhase.paused:
      return task.pauseReason == ImportPauseReason.otherTab
          ? ImportTaskAction.none
          : ImportTaskAction.tryNow;
    case ImportPhase.failed:
      if (task.source == ImportSource.pgnFile) return ImportTaskAction.none;
      return switch (task.error?.code) {
        ImportErrorCode.tooLarge => ImportTaskAction.downloadOptions,
        ImportErrorCode.needsPremium => ImportTaskAction.seePremium,
        _ => ImportTaskAction.tryAgain,
      };
    case ImportPhase.cancelled:
      return task.source == ImportSource.pgnFile
          ? ImportTaskAction.none
          : ImportTaskAction.downloadTheRest;
  }
}

String importTaskActionLabel(ImportTaskAction action) => switch (action) {
  ImportTaskAction.stop => 'Stop',
  ImportTaskAction.tryNow => 'Try now',
  ImportTaskAction.tryAgain => 'Try again',
  ImportTaskAction.downloadTheRest => 'Download the rest',
  ImportTaskAction.downloadOptions => 'Download options',
  ImportTaskAction.seePremium => 'See Premium',
  ImportTaskAction.none => '',
};

/// The job's one line (contract 3.5), for the activity row and cards.
String importJobLine(
  ImportJob job, {
  required int nowMs,
  Duration? eta,
  String buildLine = kImportBuildLineDesktop,
}) {
  final tasks = job.tasks;
  final ready = tasks.where((t) => t.phase == ImportPhase.done).length;
  int totalGames() => tasks.fold<int>(0, (sum, t) => sum + t.counts.committed);
  switch (job.state) {
    case ImportJobState.running:
      final running = tasks.where((t) => t.phase.isRunning).toList();
      if (running.isEmpty) {
        return _buildLine(buildLine, job.buildFraction);
      }
      if (running.length == 1 && tasks.length == 1) {
        return importTaskLine(
          running.first,
          nowMs: nowMs,
          eta: eta,
          buildLine: buildLine,
        );
      }
      if (running.length == 1) {
        final line = importTaskLine(
          running.first,
          nowMs: nowMs,
          eta: eta,
          buildLine: buildLine,
        );
        return '$ready of ${tasks.length} ready · $line';
      }
      final soFar = tasks.fold<int>(
        0,
        (sum, t) =>
            sum +
            (t.counts.committed > 0
                ? t.counts.committed
                : (t.counts.received > 0
                      ? t.counts.received
                      : (t.counts.prepared ?? 0))),
      );
      return 'Downloading ${tasks.length} sources · $ready of '
          '${tasks.length} ready'
          '${soFar > 0 ? ' · ${importCount(soFar)} games so far' : ''}';
    case ImportJobState.paused:
      ImportTask? soonest;
      for (final t in tasks) {
        if (t.phase != ImportPhase.paused) continue;
        if (soonest == null) {
          soonest = t;
          continue;
        }
        final a = t.nextTryAtMs;
        final b = soonest.nextTryAtMs;
        if (a != null && (b == null || a < b)) soonest = t;
      }
      final retry = soonest?.nextTryAtMs;
      if (retry != null) {
        return 'Paused · trying again '
            '${importCountdown(Duration(milliseconds: retry - nowMs))}';
      }
      return importTaskLine(soonest!, nowMs: nowMs, buildLine: buildLine);
    case ImportJobState.done:
      final total = totalGames();
      if (job.kind == ImportJobKind.refresh) {
        final added = tasks.fold<int>(
          0,
          (sum, t) => sum + (t.counts.newGames ?? 0),
        );
        return added == 0
            ? 'No new games'
            : '${importCount(added)} new ${added == 1 ? 'game' : 'games'}';
      }
      if (total <= 0) return kImportNoGamesMatched;
      return 'Ready · ${importCount(total)} ${total == 1 ? 'game' : 'games'}';
    case ImportJobState.partial:
      final failed = tasks.firstWhere((t) => t.phase == ImportPhase.failed);
      return '$ready of ${tasks.length} sources ready · '
          "${_provider(failed)} didn't finish";
    case ImportJobState.failed:
      return 'Download stopped · see why';
    case ImportJobState.cancelled:
      return 'Stopped';
  }
}

/// Toast (contract 5.4).
String importToastText(ImportJob job) {
  final who = job.profileKind == ImportProfileKind.mine
      ? 'Your'
      : importPossessive(job.profileName);
  return switch (job.state) {
    ImportJobState.done => '$who games are ready',
    ImportJobState.partial => "Some of $who games didn't download",
    _ => '$who download stopped',
  };
}

String importToastAction(ImportJob job) =>
    job.state == ImportJobState.done ? 'Open' : 'See why';

/// Where the games now are, in the notice body (contract 6.1).
const String kImportDeviceDesktop = 'computer';
const String kImportDevicePhone = 'phone';

/// Notification (contract 6.1). [device] is `computer` or `phone`.
({String title, String body}) importNoticeText(
  ImportJob job, {
  required int nowMs,
  String device = kImportDeviceDesktop,
}) {
  final ready = job.tasks.where((t) => t.phase == ImportPhase.done).toList();
  final failed = job.tasks.where((t) => t.phase == ImportPhase.failed).toList();
  switch (job.state) {
    case ImportJobState.done:
      final total = ready.fold<int>(0, (sum, t) => sum + t.counts.committed);
      final from = ready.length == 1 ? ' from ${_provider(ready.first)}' : '';
      if (total <= 0) {
        return (
          title: importJobTitle(job),
          body: 'No games matched your download options.',
        );
      }
      return (
        title: job.profileKind == ImportProfileKind.mine
            ? 'Your games are ready'
            : '${importPossessive(job.profileName)} games are ready',
        body:
            '${importCount(total)} ${total == 1 ? 'game' : 'games'}$from '
            '${total == 1 ? 'is' : 'are'} on this $device.',
      );
    case ImportJobState.partial:
      return (
        title: "Some games didn't download",
        body:
            '${ready.map(_provider).join(' and ')} '
            '${ready.length == 1 ? 'is' : 'are'} ready. '
            "${failed.map(_provider).join(' and ')} didn't finish.",
      );
    default:
      final first = failed.isEmpty ? null : failed.first;
      return (
        title: "That download didn't finish",
        body: first == null
            ? 'Open ChessEver to see why.'
            : importTaskLine(first, nowMs: nowMs),
      );
  }
}

// ---- Before-download preview (contract 13) --------------------------------

/// `About 1,842 games available · since 2009` (Lichess, Chess.com: an
/// estimate) or `912 games available` (ChessEver: exact).
String? importPreviewHeadline(
  int? games, {
  required bool estimate,
  int? sinceYear,
}) {
  if (games == null || games <= 0) return null;
  final noun = games == 1 ? 'game' : 'games';
  final count = importCount(games);
  final head = estimate
      ? 'About $count $noun available'
      : '$count $noun available';
  return sinceYear == null ? head : '$head · since $sinceYear';
}

/// `Blitz 1,041 · Classical 412 · Rapid 389`: the three largest, most first.
String? importPreviewBreakdown(List<(String, int)> byTimeControl) {
  final rows = [...byTimeControl]..sort((a, b) => b.$2.compareTo(a.$2));
  if (rows.length < 2) return null;
  return rows.take(3).map((r) => '${r.$1} ${importCount(r.$2)}').join(' · ');
}

/// `Peak 2851 in blitz`.
String importPreviewPeak(int rating, String timeControl) =>
    'Peak $rating in ${timeControl.toLowerCase()}';

/// `Peak rating 2851`: the highest rating carried into a stored game when
/// the time control is not known (ChessEver's `peakGameRating`).
String importPreviewPeakRating(int rating) => 'Peak rating $rating';

/// `Most played: Ruy Lopez 180 · Sicilian Defense 120`.
String? importPreviewOpenings(List<(String, int)> openings) {
  if (openings.isEmpty) return null;
  return 'Most played: '
      '${openings.take(2).map((o) => '${o.$1} ${importCount(o.$2)}').join(' · ')}';
}

/// `~1,842` for the header cell over `Available`.
String importPreviewStat(int games, {required bool estimate}) =>
    estimate ? '~${importCount(games)}' : importCount(games);

/// `Lichess · @drnykterstein · ~12,000 games` for a known account that is
/// not connected yet; without a count, `Lichess · @drnykterstein`.
String importKnownAccountLine(String platform, String handle, {int? games}) {
  final clean = handle.trim().replaceFirst(RegExp(r'^@+'), '');
  final head = '$platform · @$clean';
  if (games == null || games <= 0) return head;
  return '$head · ~${importCount(games)} ${games == 1 ? 'game' : 'games'}';
}
