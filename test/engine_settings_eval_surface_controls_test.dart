import 'package:chessever2/providers/engine_settings_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('default line count is three and explicit five is retained', () {
    expect(const EngineSettings().multiPvForStockfish(), 3);
    expect(
      const EngineSettings(principalVariationIndex: 4).multiPvForStockfish(),
      5,
    );
  });

  test(
    'device-local edit retains both mode, custom bars, and pinned two lines',
    () {
      const legacyCloudDefaults = EngineSettings();
      final local = <String, dynamic>{
        'boardEngineSetupCustomized': true,
        'pinnedDefaultStockfishCount': true,
        'showBothEngines': true,
        'showTobyGaugeInBoth': true,
        'independentGaugeControls': true,
        'showEngineGaugeOnBoard': false,
        'tobyLineCountOverride': 3,
      };
      final restored = applyDeviceLocalEngineSettings(
        legacyCloudDefaults,
        local,
      );
      expect(restored.matchesLegacyBoardDefaults, isFalse);
      expect(restored.wantsBothEngines, isTrue);
      expect(restored.shouldShowEngineGaugeOnBoard, isFalse);
      expect(restored.showTobyGaugeInBoth, isTrue);
      expect(restored.multiPvForStockfish(), 2);
      expect(restored.syncedPrincipalVariationIndex, 2);
      expect(restored.tobyLineCount, 3);
      final newerCloudChoice = applyDeviceLocalEngineSettings(
        const EngineSettings(principalVariationIndex: 4),
        local,
      );
      expect(newerCloudChoice.multiPvForStockfish(), 5);
      expect(newerCloudChoice.syncedPrincipalVariationIndex, 4);
    },
  );

  test('explicitly reselected defaults are not treated as untouched', () {
    final restored = applyDeviceLocalEngineSettings(const EngineSettings(), {
      'boardEngineSetupCustomized': true,
    });
    expect(restored.matchesLegacyBoardDefaults, isFalse);
    expect(restored.multiPvForStockfish(), 3);
    expect(restored.wantsBothEngines, isFalse);
  });

  test(
    'local evaluation controls reload without overwriting the account master',
    () {
      final choice = const EngineSettings(
        showEngineGauge: false,
      ).withGaugeVisibility(board: true);
      final reloaded = applyDeviceLocalEngineSettings(
        const EngineSettings(showEngineGauge: false),
        {
          'independentGaugeControls': choice.independentGaugeControls,
          'showEngineGaugeOnBoard': choice.showEngineGaugeOnBoard,
          'showEngineGaugeInGrid': choice.showEngineGaugeInGrid,
        },
      );
      expect(reloaded.showEngineGauge, isFalse);
      expect(reloaded.shouldShowEngineGaugeOnBoard, isTrue);
      expect(reloaded.shouldShowEngineGaugeInGrid, isFalse);
    },
  );

  test(
    'Both inherits legacy values then restores its separate preferences',
    () {
      const legacy = EngineSettings(
        principalVariationIndex: 4,
        searchTimeIndex: 3,
        showDepthOverlay: false,
      );
      final changed = legacy.copyWith(principalVariationIndex: 1);
      expect(changed.tobyLineCount, 5);
      expect(changed.multiPvForStockfish(), 2);
      final restored = applyDeviceLocalEngineSettings(changed, {
        'showBothEngines': true,
        'showTobyGaugeInBoth': true,
        'showTobyLines': false,
        'tobyLineCountOverride': 4,
        'bothEngineArrows': 'toby',
      });
      expect(restored.tobyLineCount, 4);
      expect(restored.showTobyLines, isFalse);
      expect(restored.showTobyGaugeInBoth, isTrue);
      expect(restored.multiPvForStockfish(), 2);
      expect(restored.bothEngineArrows, BothEngineArrows.toby);
      expect(restored.searchTimeIndex, 3);
      expect(restored.showDepthOverlay, isFalse);
    },
  );
}
