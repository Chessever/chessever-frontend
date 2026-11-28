import 'package:chessever2/providers/board_engine_lines_visibility_provider.dart';
import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:chessever2/revenue_cat_service/subscribe_state.dart';
import 'package:chessever2/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever2/screens/settings/widgets/engine_settings_body.dart';
import 'package:chessever2/services/rewarded_premium/rewarded_access_provider.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _Sub extends StateNotifier<SubscriptionState>
    implements SubscriptionNotifier {
  _Sub() : super(SubscriptionState(isSubscribed: false, isLoading: false));
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Reward extends RewardedAccessNotifier {
  int attempts = 0;
  @override
  Future<bool> unlock(BuildContext context) async {
    attempts++;
    state = const RewardedAccessState(remaining: Duration(minutes: 10));
    return true;
  }
}

class _Lines extends BoardEngineLinesVisibleNotifier {
  @override
  Future<bool> build() async => true;
}

class _Settings extends EngineSettingsNotifierNew {
  @override
  Future<EngineSettings> build() async => const EngineSettings();
  @override
  Future<void> setEngineSource(EngineSource source) async {
    state = AsyncData(state.requireValue.withSelectedSource(source));
  }
}

void main() {
  testWidgets('Settings saves Toby for a free reader without a popup', (
    tester,
  ) async {
    final reward = _Reward();
    final container = ProviderContainer(
      overrides: [
        boardEngineLinesVisibleProvider.overrideWith(_Lines.new),
        engineSettingsProviderNew.overrideWith(_Settings.new),
        rewardedAdsAvailableProvider.overrideWithValue(true),
        subscriptionProvider.overrideWith((ref) => _Sub()),
        rewardedAccessProvider.overrideWith((ref) => reward),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: ThemeData.dark().copyWith(extensions: const [AppColors.dark]),
          home: Builder(
            builder: (context) {
              ResponsiveHelper.init(context);
              return Scaffold(
                body: SingleChildScrollView(
                  child: EngineSettingsBody(trackPersist: (_) {}),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('engine-source-toby')));
    await tester.pumpAndSettle();
    expect(find.text('Watch ad'), findsNothing);
    expect(reward.attempts, 0);
    expect(
      container.read(engineSettingsProviderNew).requireValue.engineSource,
      EngineSource.toby,
    );
    // The saved choice shows as chosen, even with no Premium.
    expect(container.read(boardTobyLockedProvider(true)), isTrue);
  });
}
