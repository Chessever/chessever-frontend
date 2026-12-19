/// Enriches the existing purchase-sheet events for Amplitude only. No
/// subscription state, customer identifiers, receipts or new revenue events.
/// Ordinals live in this process. Pair them with the SDK user and session.
class PaywallFunnel {
  int _nextView = 0;
  _Sheet? _sheet;

  void reset() => _sheet = null;

  Map<String, Object> attributes(
    String event,
    Map<String, dynamic> properties,
  ) {
    final trigger = properties['trigger'];
    if (event == 'paywall_shown') {
      if (trigger is! String || trigger.isEmpty) {
        reset();
        return const {};
      }
      _sheet = _Sheet(++_nextView, trigger);
      return {'paywall_view_number': _nextView};
    }

    final sheet = _sheet;
    // Only the sheet's own legacy events qualify. Never infer a sale from a
    // subscription state change (for example after restoring purchases).
    if (sheet == null || trigger != sheet.trigger) return const {};
    final attributes = <String, Object>{};
    switch (event) {
      case 'paywall_plan_selected':
        sheet.selections++;
        attributes['selection_number'] = sheet.selections;
      case 'paywall_purchase_started':
        sheet.attempts++;
        sheet.selectionsAtStart = sheet.selections;
        sheet.attemptPlan = properties['plan'];
        attributes['is_retry'] = sheet.attempts > 1;
      case 'paywall_purchase_succeeded':
        if (sheet.attempts == 0 || sheet.attemptPlan != properties['plan']) {
          return const {};
        }
        reset();
      case 'paywall_dismissed':
        attributes['dismiss_stage'] = sheet.attempts > 0
            ? 'after_attempt'
            : sheet.selections > 0
            ? 'after_selection'
            : 'before_selection';
        reset();
      default:
        return const {};
    }
    attributes['paywall_view_number'] = sheet.number;
    attributes['since_shown_ms'] = sheet.clock.elapsedMilliseconds;
    attributes['selection_count'] = sheet.selections;
    attributes['attempt_count'] = sheet.attempts;
    if (sheet.attempts > 0) {
      attributes['selected_before_attempt'] = sheet.selectionsAtStart > 0;
    }
    return attributes;
  }
}

class _Sheet {
  _Sheet(this.number, this.trigger);
  final int number;
  final String trigger;
  Object? attemptPlan;
  final clock = Stopwatch()..start();
  int attempts = 0;
  int selections = 0;
  int selectionsAtStart = 0;
}
