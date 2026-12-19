import 'package:chessever2/services/analytics/paywall_funnel.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late PaywallFunnel funnel;
  const sheet = {'trigger': 'limit'};
  const monthly = {...sheet, 'plan': 'monthly'};
  const annual = {...sheet, 'plan': 'annual'};

  setUp(() => funnel = PaywallFunnel());

  test('a default plan can succeed without a selection', () {
    final view = funnel.attributes('paywall_shown', sheet);
    final attempt = funnel.attributes('paywall_purchase_started', annual);
    final success = funnel.attributes('paywall_purchase_succeeded', annual);
    expect(attempt['selected_before_attempt'], isFalse);
    expect(attempt['is_retry'], isFalse);
    expect(success['selection_count'], 0);
    expect(success['attempt_count'], 1);
    expect(success['paywall_view_number'], view['paywall_view_number']);
    expect(success['since_shown_ms'], greaterThanOrEqualTo(0));
    expect(funnel.attributes('paywall_purchase_succeeded', annual), isEmpty);
    expect(funnel.attributes('paywall_dismissed', sheet), isEmpty);
  });

  test('selection after a start does not rewrite that attempt', () {
    funnel.attributes('paywall_shown', sheet);
    funnel.attributes('paywall_purchase_started', annual);
    final selection = funnel.attributes('paywall_plan_selected', monthly);
    expect(selection['selection_number'], 1);
    expect(selection['selected_before_attempt'], isFalse);
    final retry = funnel.attributes('paywall_purchase_started', monthly);
    expect(retry['is_retry'], isTrue);
    expect(retry['selected_before_attempt'], isTrue);
    expect(retry['attempt_count'], 2);
    expect(funnel.attributes('paywall_purchase_succeeded', annual), isEmpty);
    final exit = funnel.attributes('paywall_dismissed', sheet);
    expect(exit['dismiss_stage'], 'after_attempt');
    expect(exit.containsKey('cancelled'), isFalse);
  });

  test('separates no selection, selection and new views', () {
    funnel.attributes('paywall_shown', sheet);
    final first = funnel.attributes('paywall_dismissed', sheet);
    expect(first['dismiss_stage'], 'before_selection');
    funnel.attributes('paywall_shown', sheet);
    funnel.attributes('paywall_plan_selected', annual);
    final second = funnel.attributes('paywall_dismissed', sheet);
    expect(second['dismiss_stage'], 'after_selection');
    expect(second['paywall_view_number'], isNot(first['paywall_view_number']));
    funnel.attributes('paywall_shown', sheet);
    final third = funnel.attributes('paywall_purchase_started', monthly);
    expect(third['selection_count'], 0);
    expect(third['attempt_count'], 1);
  });

  test('ignores unpaired steps, unrelated sources and revenue signals', () {
    expect(funnel.attributes('paywall_purchase_started', annual), isEmpty);
    expect(funnel.attributes('paywall_shown', {}), isEmpty);
    funnel.attributes('paywall_shown', sheet);
    expect(funnel.attributes('paywall_purchase_succeeded', annual), isEmpty);
    expect(funnel.attributes('Subscription Purchased', annual), isEmpty);
    expect(
      funnel.attributes('paywall_plan_selected', {'trigger': 'other'}),
      isEmpty,
    );
    final attempt = funnel.attributes('paywall_purchase_started', annual);
    expect(attempt['selection_count'], 0);
    funnel.reset();
    expect(funnel.attributes('paywall_purchase_succeeded', annual), isEmpty);
  });
}
