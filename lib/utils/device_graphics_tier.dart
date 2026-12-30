import 'dart:io';

import 'package:flutter/foundation.dart';

/// Device graphics and memory capability tier used to tune GPU-heavy effects
/// (live backdrop blur, shadows, infinite cosmetic animations) and memory
/// caches (ImageCache, scroll cache extents) on budget Android hardware.
///
/// Detection is pure Dart and reads `/proc/meminfo` once on Android:
/// - [low]: Android devices with <= 4 GB RAM
/// - [mid]: Android devices with > 4 GB and <= 6 GB RAM
/// - [high]: Android devices with > 6 GB RAM, iOS, web, and other platforms
enum DeviceGraphicsTier {
  low,
  mid,
  high;

  static const int _fourGiBInKiB = 4 * 1024 * 1024;
  static const int _sixGiBInKiB = 6 * 1024 * 1024;

  static final RegExp _memTotalPattern = RegExp(
    r'^MemTotal:\s+(\d+)\s*kB',
    multiLine: true,
    caseSensitive: false,
  );

  static DeviceGraphicsTier? _cached;
  static DeviceGraphicsTier? _testOverride;

  /// Resolved tier for this process, cached after the first read.
  static DeviceGraphicsTier get current =>
      _testOverride ?? (_cached ??= _detect());

  /// Convenience check for budget Android devices (<= 4 GB RAM).
  static bool get isLow => current == DeviceGraphicsTier.low;

  /// Convenience check for mid-range Android devices (4-6 GB RAM).
  static bool get isMid => current == DeviceGraphicsTier.mid;

  /// Overrides the detected tier for tests. Pass `null` to clear the override
  /// and reset the cached value.
  @visibleForTesting
  static void setOverrideForTest(DeviceGraphicsTier? tier) {
    _testOverride = tier;
    if (tier == null) {
      _cached = null;
    }
  }

  /// Parses `/proc/meminfo` text and returns the corresponding Android tier,
  /// or `null` if `MemTotal` cannot be read.
  @visibleForTesting
  static DeviceGraphicsTier? parseMemInfo(String content) {
    final match = _memTotalPattern.firstMatch(content);
    if (match == null) return null;
    final totalKiB = int.tryParse(match.group(1)!);
    if (totalKiB == null || totalKiB <= 0) return null;
    return classifyAndroidRamKiB(totalKiB);
  }

  /// Classifies an Android device by its reported `MemTotal` in KiB.
  @visibleForTesting
  static DeviceGraphicsTier classifyAndroidRamKiB(int totalKiB) {
    if (totalKiB <= _fourGiBInKiB) return DeviceGraphicsTier.low;
    if (totalKiB <= _sixGiBInKiB) return DeviceGraphicsTier.mid;
    return DeviceGraphicsTier.high;
  }

  static DeviceGraphicsTier _detect() {
    if (kIsWeb || !Platform.isAndroid) {
      return DeviceGraphicsTier.high;
    }
    try {
      final content = File('/proc/meminfo').readAsStringSync();
      return parseMemInfo(content) ?? DeviceGraphicsTier.high;
    } catch (_) {
      return DeviceGraphicsTier.high;
    }
  }
}
