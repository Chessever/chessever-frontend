// The stable-ETA rule of the hub's import-progress contract (section 3.3).
//
// SHARED CORE, byte for byte in both apps. Edit it in the hub folder
// `contracts/import-progress-core/` first, then copy it verbatim to:
//   chessever-frontend:          lib/services/import_jobs/import_eta.dart
//   chessever_frontend_desktop:  lib/desktop/services/import_jobs/import_eta.dart
// and update `SHA256SUMS`. Pure Dart.

/// Rate sampler plus the stable-ETA rule. One per running task; samples are
/// never persisted.
///
/// An ETA is shown only when the step is determinate, there are at least 3
/// samples spanning at least 20 s in a 60 s window with positive progress,
/// the last 3 estimates agree within 25% (or within 30 s), and at least 15 s
/// remain. The shown value changes only when a new estimate differs by more
/// than 20% or every 10 s; two upward jumps of more than 50% hide it until
/// 30 s of agreement return.
class ImportEtaTracker {
  final List<({int atMs, int done})> _samples = [];
  final List<double> _estimates = [];
  int? _shownMs;
  int? _shownAtMs;
  int _upwardJumps = 0;
  int? _hiddenUntilMs;
  int? _lastTotal;

  void reset() {
    _samples.clear();
    _estimates.clear();
    _shownMs = null;
    _shownAtMs = null;
    _upwardJumps = 0;
    _hiddenUntilMs = null;
    _lastTotal = null;
  }

  /// Records [done] of [total] at [atMs] and returns the ETA to show, or null.
  /// A null [total] is an indeterminate step: never an ETA.
  Duration? add(int atMs, int done, int? total) {
    if (total == null || total <= 0) {
      reset();
      return null;
    }
    if (_lastTotal != null && _lastTotal != total) {
      // A new total is a new step.
      reset();
    }
    _lastTotal = total;
    if (_samples.isNotEmpty && done < _samples.last.done) reset();
    _samples.add((atMs: atMs, done: done));
    _samples.removeWhere((s) => atMs - s.atMs > 60000);
    if (_samples.length < 3) return _hide();
    final first = _samples.first;
    final last = _samples.last;
    final spanMs = last.atMs - first.atMs;
    final progressed = last.done - first.done;
    if (spanMs < 20000 || progressed <= 0) return _hide();
    final remaining = total - last.done;
    if (remaining <= 0) return _hide();
    final estimateMs = remaining * spanMs / progressed;
    _estimates.add(estimateMs);
    if (_estimates.length > 3) _estimates.removeAt(0);
    if (_estimates.length < 3) return _hide(keepEstimates: true);
    final lo = _estimates.reduce((a, b) => a < b ? a : b);
    final hi = _estimates.reduce((a, b) => a > b ? a : b);
    final agree = hi - lo <= 30000 || (lo > 0 && hi / lo <= 1.25);
    if (!agree) return _hide(keepEstimates: true);
    if (estimateMs < 15000) return _hide(keepEstimates: true);

    final shown = _shownMs;
    if (shown != null && estimateMs > shown * 1.5) {
      _upwardJumps += 1;
      if (_upwardJumps >= 2) {
        _hiddenUntilMs = atMs + 30000;
        _upwardJumps = 0;
        _shownMs = null;
        return null;
      }
    }
    final hiddenUntil = _hiddenUntilMs;
    if (hiddenUntil != null && atMs < hiddenUntil) return null;
    _hiddenUntilMs = null;

    if (shown == null ||
        (estimateMs - shown).abs() > shown * 0.2 ||
        atMs - (_shownAtMs ?? atMs) >= 10000) {
      _shownMs = estimateMs.round();
      _shownAtMs = atMs;
    }
    return Duration(milliseconds: _shownMs!);
  }

  Duration? _hide({bool keepEstimates = false}) {
    if (!keepEstimates) _estimates.clear();
    _shownMs = null;
    return null;
  }
}
