import 'package:chessever2/services/analytics/analytics_service.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';

enum OnboardingStep {
  welcome,
  country,
  players,
  notifications,
  email,
  account,
}

enum OnboardingPath { welcomeSignIn, accountSignIn, guest, signedIn }

enum OnboardingFailure { guestSignIn, markSeen, favoritesFlush, markCompleted }

/// One instance belongs to one onboarding PageView. No names, search strings,
/// preferences, or account IDs are kept. Only an explicit handoff can claim
/// Home, and a replacement flow invalidates the previous handoff.
class OnboardingTelemetry {
  static OnboardingTelemetry? _pending;
  static int _nextFlow = 0;
  final int _flow = ++_nextFlow;
  final _elapsed = Stopwatch();
  OnboardingStep? _last;
  OnboardingPath? _path;
  int? _handoffEpoch;
  int _selected = 0;
  bool _emailAsked = false;

  void start({int selected = 0}) {
    if (_last != null) return;
    _pending = null;
    _elapsed.start();
    viewed(OnboardingStep.welcome, selected: selected);
  }

  Map<String, Object> get _context => {
    'flow_number': _flow,
    'step': ?_last?.name,
    'path': ?_path?.name,
    'selected_count': _selected,
    'elapsed_ms': _elapsed.elapsedMilliseconds,
  };

  void viewed(OnboardingStep step, {required int selected}) {
    final previous = _last;
    if (previous == step) return;
    if (identical(_pending, this)) _pending = null;
    _path = null;
    _last = step;
    _selected = selected;
    Telemetry.log(TelemetryEvents.onboardingStepViewed, {
      ..._context,
      'step_number': step.index + 1,
      'previous_step': ?previous?.name,
      'direction': previous == null
          ? 'initial'
          : step.index > previous.index
          ? 'forward'
          : 'back',
    });
    if (step == OnboardingStep.email && !_emailAsked) {
      _emailAsked = true;
      Telemetry.log(TelemetryEvents.emailChoicePromptShown, _emailStep);
    }
  }

  static const _emailStep = {
    'surface': 'onboarding',
    'trigger': 'onboarding_step',
  };

  /// Onboarding ended with [yes], or null when the email step was passed
  /// without an answer. An answer changed on the way back counts once, as it
  /// ended.
  void emailResolved(bool? yes) {
    if (!_emailAsked) return;
    _emailAsked = false;
    Telemetry.log(TelemetryEvents.emailChoiceResolved, {
      ..._emailStep,
      'choice': switch (yes) {
        true => 'yes',
        false => 'no',
        null => 'dismissed',
      },
    });
  }

  void choose(OnboardingPath path, {required int selected}) {
    if (identical(_pending, this) && _path == path) return;
    _selected = selected;
    _path = path;
    _handoffEpoch = AnalyticsService.instance.identityEpoch;
    _pending = this;
    Telemetry.log(TelemetryEvents.onboardingPathChosen, _context);
  }

  /// The account page can be replaced by auth. Waiting for Home's first frame
  /// keeps that path separate from both a tap and the legacy completion helper.
  static void homeReached() {
    final journey = _pending;
    if (journey == null) return;
    _pending = null;
    journey._elapsed.stop();
    if (journey._handoffEpoch != AnalyticsService.instance.identityEpoch) {
      return;
    }
    Telemetry.log(TelemetryEvents.onboardingHomeReached, journey._context);
  }

  void failed(OnboardingFailure failure) {
    if (failure == OnboardingFailure.guestSignIn && identical(_pending, this)) {
      _pending = null;
    }
    Telemetry.log(TelemetryEvents.onboardingStepFailed, {
      ..._context,
      'reason': failure.name,
    });
  }
}
