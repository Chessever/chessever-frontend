import 'dart:convert';

import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:upgrader/upgrader.dart';

/// Store-version reminders only; independent of Shorebird patch downloads.
class PhoneUpdateReminder {
  PhoneUpdateReminder({
    DateTime Function()? now,
    Future<SharedPreferences?> Function()? preferences,
  }) : _now = now ?? DateTime.now,
       _preferences =
           preferences ?? SharedPreferencesService.instance.ensureInitialized;

  static const preferencesKey = 'phone_store_update_snooze_v1';
  static const cooldown = Duration(hours: 72);
  static const _storageTimeout = Duration(seconds: 3);
  final DateTime Function() _now;
  final Future<SharedPreferences?> Function() _preferences;
  DateTime? _deadline;

  /// The last saved or restored snooze, measured from the original tap.
  Duration? get remaining => _deadline?.difference(_now().toUtc());

  Future<SharedPreferences?> _loadPreferences() async {
    try {
      return await _preferences().timeout(_storageTimeout);
    } catch (_) {
      // Optional reminders need durable storage. Required updates do not.
      return null;
    }
  }

  Future<bool> snooze(String offeredVersion) async {
    if (Upgrader.parseVersion(offeredVersion, 'offeredVersion', false) ==
        null) {
      return false;
    }
    // Capture the click time, not the completion time of the preference write.
    final until = _now().toUtc().add(cooldown);
    final prefs = await _loadPreferences();
    if (prefs == null) return false;
    try {
      final saved = await prefs
          .setString(
            preferencesKey,
            jsonEncode({
              'version': offeredVersion,
              'until': until.microsecondsSinceEpoch,
            }),
          )
          .timeout(_storageTimeout);
      if (saved) _deadline = until;
      return saved;
    } catch (_) {
      return false;
    }
  }

  Future<bool> shouldOffer({
    required String? installedVersion,
    required String? offeredVersion,
    bool mandatory = false,
    bool manual = false,
  }) async {
    final installed = Upgrader.parseVersion(
      installedVersion,
      'installedVersion',
      false,
    );
    final offered = Upgrader.parseVersion(
      offeredVersion,
      'offeredVersion',
      false,
    );
    final prefs = await _loadPreferences();
    DateTime? until;
    final raw = prefs?.get(preferencesKey);
    if (raw != null) {
      try {
        final record = jsonDecode(raw as String) as Map<String, dynamic>;
        final target = Upgrader.parseVersion(
          record['version'] as String?,
          'snoozedVersion',
          false,
        );
        // A store redirect alone never retires a valid snooze.
        if (target != null && (installed == null || installed < target)) {
          until = DateTime.fromMicrosecondsSinceEpoch(
            record['until'] as int,
            isUtc: true,
          );
        }
      } catch (_) {
        // Invalid JSON, preference type or time. Retire only this record.
      }
      if (until == null) {
        try {
          await prefs!.remove(preferencesKey).timeout(_storageTimeout);
        } catch (_) {
          // Cleanup must never hold a mandatory offer hostage.
        }
      }
    }
    _deadline = until;
    if (installed == null || offered == null || offered <= installed) {
      return false;
    }
    if (mandatory || manual) return true;
    if (prefs == null) return false;
    // A newer optional release does NOT reset or bypass the user's 72 hours.
    // Once due, offer the latest checked version, not the old snoozed target.
    return until == null || !_now().toUtc().isBefore(until);
  }
}
