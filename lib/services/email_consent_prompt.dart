import 'dart:async';
import 'dart:convert';

import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';
import 'package:flutter/foundation.dart';

/// The calm moments on Home the emails may be offered at.
enum EmailPromptTrigger {
  /// Back on Home from an event, a player, a scorecard or the favorites.
  routeReturn(
    'route_return',
    minSessions: 2,
    afterLaunch: Duration(seconds: 15),
  ),

  /// Back on the Home tab, for those who never open a page.
  tabReturn('tab_return', minSessions: 3, afterLaunch: Duration(seconds: 30));

  const EmailPromptTrigger(
    this.id, {
    required this.minSessions,
    required this.afterLaunch,
  });

  /// Its name in analytics.
  final String id;
  final int minSessions;
  final Duration afterLaunch;
}

/// Why an account is never asked again on this phone.
enum EmailPromptResolution {
  answeredYes('answered_yes'),
  answeredNo('answered_no'),
  dismissed('dismissed'),
  serverKnown('server_known'),
  settingsTouched('settings_touched'),
  onboardingAnswered('onboarding_answered');

  const EmailPromptResolution(this.id);

  final String id;
}

typedef EmailPromptAccount = ({
  String id,
  bool guest,
  String? email,
  bool confirmed,
});

/// Offers the emails once to an account that never answered.
///
/// What was decided is kept on the phone for each account, so the server is
/// asked once at most. Closing the sheet is no answer: it is remembered here
/// and never sent.
class EmailConsentPrompt {
  EmailConsentPrompt({
    required this.storage,
    required this.account,
    required this.rpc,
    required this.sessions,
    required this.seenOnboarding,
    required this.signUpAnswerWaits,
    this.now = DateTime.now,
  });

  final AppDatabase Function() storage;
  final EmailPromptAccount? Function() account;
  final Future<Object?> Function(String name, [Map<String, dynamic>? params])
  rpc;

  /// How many times the app was opened, this one included.
  final Future<int> Function() sessions;
  final Future<bool> Function(String user) seenOnboarding;

  /// Whether the answer [user] gave at sign-up is still to be sent.
  final Future<bool> Function(String user) signUpAnswerWaits;
  final DateTime Function() now;

  static const _pendingKey = 'email_prompt_pending_v1';
  static String _stateKey(String user) => 'email_prompt_state_v1.$user';

  static const _readPatience = Duration(seconds: 4);
  static const _writePatience = Duration(seconds: 15);
  static const _backoff = Duration(hours: 24);

  /// Accounts settled, or asked about on the server, since the app started.
  final _checkedThisProcess = <String>{};
  bool _inFlight = false;
  Future<void> _tail = Future.value();

  /// Whether [offer] could still lead anywhere: free, for a page to ask on
  /// every return.
  bool get mayOffer => !_inFlight && _candidate() != null;

  EmailPromptAccount? _candidate() {
    final user = account();
    if (user == null || user.guest || !user.confirmed) return null;
    if (user.email?.trim().isEmpty ?? true) return null;
    return _checkedThisProcess.contains(user.id) ? null : user;
  }

  /// Asks through [show] when nothing speaks against it: true for yes, false
  /// for no, null when it was closed. [calm] is whether the screen is still
  /// free, read before the server is asked and again before the sheet opens.
  /// [onSaved] runs once the account has the answer. Never throws.
  Future<void> offer(
    EmailPromptTrigger trigger, {
    required bool Function() calm,
    required Future<bool?> Function() show,
    void Function(bool yes)? onSaved,
  }) async {
    if (_inFlight) return;
    _inFlight = true;
    try {
      final user = _candidate()?.id;
      if (user == null || !calm()) return;
      if (!await _undecided(user, trigger, calm)) return;
      if (account()?.id != user || !calm()) return;

      final event = {'surface': 'in_app_sheet', 'trigger': trigger.id};
      final answer = show();
      Telemetry.log(TelemetryEvents.emailChoicePromptShown, event);
      final yes = await answer;
      // A sign-out closes the sheet too, and that is nobody's choice.
      if (account()?.id != user) return;
      Telemetry.log(TelemetryEvents.emailChoiceResolved, {
        ...event,
        'choice': switch (yes) {
          true => 'yes',
          false => 'no',
          null => 'dismissed',
        },
      });
      await resolve(user, switch (yes) {
        true => EmailPromptResolution.answeredYes,
        false => EmailPromptResolution.answeredNo,
        null => EmailPromptResolution.dismissed,
      });
      if (yes == null) return;
      if (await _inTurn(() => _send(user, yes))) onSaved?.call(yes);
    } catch (error) {
      debugPrint('[EmailPrompt] Not offered: $error');
    } finally {
      _inFlight = false;
    }
  }

  /// The phone's own reasons first; the server only when none is left.
  Future<bool> _undecided(
    String user,
    EmailPromptTrigger trigger,
    bool Function() calm,
  ) async {
    if (await sessions() < trigger.minSessions) return false;
    if (!await seenOnboarding(user)) return false;
    if (await signUpAnswerWaits(user)) return false;
    if (await _isSettled(user)) return false;
    if (account()?.id != user || !calm()) return false;
    if (!_checkedThisProcess.add(user)) return false;
    final Object? choice;
    try {
      choice = await rpc('my_email_choice').timeout(_readPatience);
    } catch (_) {
      await _write(_stateKey(user), {
        'state': 'retry_after',
        'at': now().add(_backoff).millisecondsSinceEpoch,
      });
      return false;
    }
    if (choice == null) return true;
    await resolve(user, EmailPromptResolution.serverKnown);
    return false;
  }

  Future<bool> _isSettled(String user) async {
    final json = await storage().getString(_stateKey(user));
    if (json == null) return false;
    final state = jsonDecode(json) as Map<String, dynamic>;
    return state['state'] != 'retry_after' ||
        now().millisecondsSinceEpoch < (state['at'] as int);
  }

  /// [user] is never asked again on this phone.
  Future<void> resolve(String user, EmailPromptResolution reason) {
    _checkedThisProcess.add(user);
    return _write(_stateKey(user), {
      'state': 'resolved',
      'reason': reason.id,
      'at': now().millisecondsSinceEpoch,
    });
  }

  /// Sends an answer that could not be sent before, unless the account has
  /// made a choice since.
  Future<void> retry() => _inTurn(() async {
    final user = account()?.id;
    if (user == null) return false;
    final waiting = await _waiting();
    if (waiting == null || waiting.user != user) return false;
    if (await rpc('my_email_choice').timeout(_readPatience) != null) {
      await _forget(user);
      return false;
    }
    return _send(user, waiting.yes);
  });

  /// [user] chose in Settings since.
  Future<void> forget(String user) => _inTurn(() async {
    await _forget(user);
    return true;
  });

  /// Kept on the phone until the server has it, so a lost connection or a
  /// closed app does not lose it. Never sent for another account.
  Future<bool> _send(String user, bool yes) async {
    await _write(_pendingKey, {'user': user, 'yes': yes});
    if (account()?.id != user) return false;
    final saved = await rpc('set_my_email_choice', {
      'p_yes': yes,
      'p_source': 'in-app prompt',
    }).timeout(_writePatience);
    if (saved == null) return false;
    await _forget(user);
    return true;
  }

  Future<({String user, bool yes})?> _waiting() async {
    final json = await storage().getString(_pendingKey);
    if (json == null) return null;
    final waiting = jsonDecode(json) as Map<String, dynamic>;
    return (user: waiting['user'] as String, yes: waiting['yes'] as bool);
  }

  Future<void> _forget(String user) async {
    if ((await _waiting())?.user == user) await storage().remove(_pendingKey);
  }

  /// A phone that cannot keep it still holds back until the app closes.
  Future<void> _write(String key, Map<String, Object> value) async {
    try {
      await storage().setString(key, jsonEncode(value));
    } catch (error) {
      debugPrint('[EmailPrompt] Not kept: $error');
    }
  }

  /// One at a time; false when it failed.
  Future<bool> _inTurn(Future<bool> Function() work) {
    final done = _tail.then((_) => work()).catchError((Object error) {
      debugPrint('[EmailPrompt] Not sent yet: $error');
      return false;
    });
    _tail = done;
    return done;
  }
}
