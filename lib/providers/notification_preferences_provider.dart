import 'dart:async';
import 'dart:convert';
import '../services/watch_companion_service.dart';

import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_state_provider.dart';

class NotificationPreferences {
  final bool favoriteEventAlerts;
  final bool favoritePlayerAlerts;
  final bool favoritePlayerNewsAlerts;
  final bool headsUpAlerts;
  final bool dailyDigest;
  final bool callToActionAlerts;
  final bool bookUpdateAlerts;
  final bool repertoireAlerts;
  // Favourite Players time-control filters (opt-out — default true)
  final bool fpClassical;
  final bool fpRapid;
  final bool fpBlitz;
  // Starred Events time-control filters (opt-out — default true)
  final bool seClassical;
  final bool seRapid;
  final bool seBlitz;
  // Configurable heads-up lead time: 10 or 30 minutes before round start
  final int headsUpLeadMinutes;

  const NotificationPreferences({
    required this.favoriteEventAlerts,
    required this.favoritePlayerAlerts,
    this.favoritePlayerNewsAlerts = true,
    required this.headsUpAlerts,
    required this.dailyDigest,
    required this.callToActionAlerts,
    required this.bookUpdateAlerts,
    this.repertoireAlerts = true,
    required this.fpClassical,
    required this.fpRapid,
    required this.fpBlitz,
    required this.seClassical,
    required this.seRapid,
    required this.seBlitz,
    required this.headsUpLeadMinutes,
  });

  NotificationPreferences copyWith({
    bool? favoriteEventAlerts,
    bool? favoritePlayerAlerts,
    bool? favoritePlayerNewsAlerts,
    bool? headsUpAlerts,
    bool? dailyDigest,
    bool? callToActionAlerts,
    bool? bookUpdateAlerts,
    bool? repertoireAlerts,
    bool? fpClassical,
    bool? fpRapid,
    bool? fpBlitz,
    bool? seClassical,
    bool? seRapid,
    bool? seBlitz,
    int? headsUpLeadMinutes,
  }) {
    return NotificationPreferences(
      favoriteEventAlerts: favoriteEventAlerts ?? this.favoriteEventAlerts,
      favoritePlayerAlerts: favoritePlayerAlerts ?? this.favoritePlayerAlerts,
      favoritePlayerNewsAlerts:
          favoritePlayerNewsAlerts ?? this.favoritePlayerNewsAlerts,
      headsUpAlerts: headsUpAlerts ?? this.headsUpAlerts,
      dailyDigest: dailyDigest ?? this.dailyDigest,
      callToActionAlerts: callToActionAlerts ?? this.callToActionAlerts,
      bookUpdateAlerts: bookUpdateAlerts ?? this.bookUpdateAlerts,
      repertoireAlerts: repertoireAlerts ?? this.repertoireAlerts,
      fpClassical: fpClassical ?? this.fpClassical,
      fpRapid: fpRapid ?? this.fpRapid,
      fpBlitz: fpBlitz ?? this.fpBlitz,
      seClassical: seClassical ?? this.seClassical,
      seRapid: seRapid ?? this.seRapid,
      seBlitz: seBlitz ?? this.seBlitz,
      headsUpLeadMinutes: headsUpLeadMinutes ?? this.headsUpLeadMinutes,
    );
  }

  static const defaults = NotificationPreferences(
    favoriteEventAlerts: true,
    favoritePlayerAlerts: true,
    favoritePlayerNewsAlerts: true,
    headsUpAlerts: false,
    dailyDigest: false,
    callToActionAlerts: true,
    bookUpdateAlerts: true,
    repertoireAlerts: true,
    fpClassical: true,
    fpRapid: true,
    // Blitz notifications are OFF by default — users opt in manually.
    fpBlitz: false,
    seClassical: true,
    seRapid: true,
    seBlitz: false,
    headsUpLeadMinutes: 30,
  );
}

final notificationPreferencesClientProvider = Provider<SupabaseClient>(
  (ref) => Supabase.instance.client,
);

final notificationPreferencesProvider =
    AsyncNotifierProvider<
      NotificationPreferencesNotifier,
      NotificationPreferences
    >(NotificationPreferencesNotifier.new);

class NotificationPreferencesNotifier
    extends AsyncNotifier<NotificationPreferences>
    with WidgetsBindingObserver {
  static const String _cacheKey = 'cached_notification_preferences';

  SupabaseClient get _supabase =>
      ref.read(notificationPreferencesClientProvider);
  Future<void> _newsWrites = Future.value();
  @override
  Future<NotificationPreferences> build() async {
    // Rebuild on account replacement so an older account's in-flight fetch
    // cannot become the new account's displayed preference.
    ref.watch(currentUserProvider.select((user) => user?.id));
    WidgetsBinding.instance.addObserver(this);
    ref.onDispose(() => WidgetsBinding.instance.removeObserver(this));
    return _fetchPreferences();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ref.invalidateSelf();
  }

  String? _currentUserId() => ref.read(currentUserProvider)?.id;

  Future<NotificationPreferences> _fetchPreferences() async {
    final userId = _currentUserId();
    if (userId == null) {
      return NotificationPreferences.defaults;
    }

    try {
      final response = await _supabase
          .from('user_notification_preferences')
          .select(
            'favorite_event_alerts,favorite_player_alerts,favorite_player_news_alerts,heads_up_alerts,'
            'daily_digest,call_to_action_alerts,'
            'book_update_alerts,repertoire_alerts,'
            'fp_classical,fp_rapid,fp_blitz,'
            'se_classical,se_rapid,se_blitz,'
            'heads_up_lead_minutes',
          )
          .eq('user_id', userId)
          .maybeSingle();

      if (response == null) {
        return NotificationPreferences.defaults;
      }

      final prefs = NotificationPreferences(
        favoriteEventAlerts:
            response['favorite_event_alerts'] as bool? ??
            NotificationPreferences.defaults.favoriteEventAlerts,
        favoritePlayerAlerts:
            response['favorite_player_alerts'] as bool? ??
            NotificationPreferences.defaults.favoritePlayerAlerts,
        favoritePlayerNewsAlerts:
            response['favorite_player_news_alerts'] as bool? ??
            NotificationPreferences.defaults.favoritePlayerNewsAlerts,
        headsUpAlerts:
            response['heads_up_alerts'] as bool? ??
            NotificationPreferences.defaults.headsUpAlerts,
        dailyDigest:
            response['daily_digest'] as bool? ??
            NotificationPreferences.defaults.dailyDigest,
        callToActionAlerts:
            response['call_to_action_alerts'] as bool? ??
            NotificationPreferences.defaults.callToActionAlerts,
        bookUpdateAlerts:
            response['book_update_alerts'] as bool? ??
            NotificationPreferences.defaults.bookUpdateAlerts,
        repertoireAlerts:
            response['repertoire_alerts'] as bool? ??
            NotificationPreferences.defaults.repertoireAlerts,
        fpClassical:
            response['fp_classical'] as bool? ??
            NotificationPreferences.defaults.fpClassical,
        fpRapid:
            response['fp_rapid'] as bool? ??
            NotificationPreferences.defaults.fpRapid,
        fpBlitz:
            response['fp_blitz'] as bool? ??
            NotificationPreferences.defaults.fpBlitz,
        seClassical:
            response['se_classical'] as bool? ??
            NotificationPreferences.defaults.seClassical,
        seRapid:
            response['se_rapid'] as bool? ??
            NotificationPreferences.defaults.seRapid,
        seBlitz:
            response['se_blitz'] as bool? ??
            NotificationPreferences.defaults.seBlitz,
        headsUpLeadMinutes:
            response['heads_up_lead_minutes'] as int? ??
            NotificationPreferences.defaults.headsUpLeadMinutes,
      );

      unawaited(_cachePreferences(prefs, userId));
      return prefs;
    } catch (e, st) {
      debugPrint('[NotificationPreferences] Error: $e');
      debugPrintStack(stackTrace: st);
      return await _getCachedPreferences(userId);
    }
  }

  // ---------------------------------------------------------------------------
  // Setters — parent toggles
  // ---------------------------------------------------------------------------

  /// Enables favourite-player alerts and auto-resets all three sub-filters to
  /// true (matching the "all selected" initial state shown in the UI).
  /// Disabling only silences the parent; sub-filter choices are preserved.
  Future<void> setFavoritePlayerAlerts(bool value) async {
    await _updatePreferences((prefs) {
      if (value) {
        return prefs.copyWith(
          favoritePlayerAlerts: true,
          fpClassical: true,
          fpRapid: true,
          // Blitz stays off on parent re-enable — manual opt-in only.
          fpBlitz: false,
        );
      }
      return prefs.copyWith(favoritePlayerAlerts: false);
    });
  }

  /// Enables starred-event alerts and auto-resets all three sub-filters to
  /// true.  Disabling preserves sub-filter choices.
  Future<void> setFavoriteEventAlerts(bool value) async {
    await _updatePreferences((prefs) {
      if (value) {
        return prefs.copyWith(
          favoriteEventAlerts: true,
          seClassical: true,
          seRapid: true,
          // Blitz stays off on parent re-enable — manual opt-in only.
          seBlitz: false,
        );
      }
      return prefs.copyWith(favoriteEventAlerts: false);
    });
  }

  /// One account setting shared by every registered device. Only this column
  /// is written, so changing News cannot overwrite game/event choices.
  Future<void> setFavoritePlayerNewsAlerts(bool value) {
    final owner = _currentUserId();
    if (owner == null) {
      return Future.error(StateError('Sign in to change News alerts'));
    }
    final next = _newsWrites.catchError((Object _) {}).then((_) async {
      if (_currentUserId() != owner) return;
      await _updatePreferences(
        (prefs) => prefs.copyWith(favoritePlayerNewsAlerts: value),
        newsOnly: true,
      );
    });
    _newsWrites = next;
    return next;
  }

  Future<void> setHeadsUpAlerts(bool value) async {
    await _updatePreferences((prefs) => prefs.copyWith(headsUpAlerts: value));
  }

  Future<void> setDailyDigest(bool value) async {
    await _updatePreferences((prefs) => prefs.copyWith(dailyDigest: value));
  }

  Future<void> setCallToActionAlerts(bool value) async {
    await _updatePreferences(
      (prefs) => prefs.copyWith(callToActionAlerts: value),
    );
  }

  Future<void> setBookUpdateAlerts(bool value) async {
    await _updatePreferences(
      (prefs) => prefs.copyWith(bookUpdateAlerts: value),
    );
  }

  /// One account setting shared by every registered device. Only this
  /// column is written, so the repertoire star writing it cannot
  /// overwrite game or event choices made elsewhere.
  Future<void> setRepertoireAlerts(bool value) async {
    await _updatePreferences(
      (prefs) => prefs.copyWith(repertoireAlerts: value),
      repertoireOnly: true,
    );
  }

  // ---------------------------------------------------------------------------
  // Setters — Favourite Players time-control sub-filters
  // ---------------------------------------------------------------------------

  Future<void> setFpClassical(bool value) async {
    await _updatePreferences((prefs) => prefs.copyWith(fpClassical: value));
  }

  Future<void> setFpRapid(bool value) async {
    await _updatePreferences((prefs) => prefs.copyWith(fpRapid: value));
  }

  Future<void> setFpBlitz(bool value) async {
    await _updatePreferences((prefs) => prefs.copyWith(fpBlitz: value));
  }

  // ---------------------------------------------------------------------------
  // Setters — Starred Events time-control sub-filters
  // ---------------------------------------------------------------------------

  Future<void> setSeClassical(bool value) async {
    await _updatePreferences((prefs) => prefs.copyWith(seClassical: value));
  }

  Future<void> setSeRapid(bool value) async {
    await _updatePreferences((prefs) => prefs.copyWith(seRapid: value));
  }

  Future<void> setSeBlitz(bool value) async {
    await _updatePreferences((prefs) => prefs.copyWith(seBlitz: value));
  }

  // ---------------------------------------------------------------------------
  // Setter — heads-up lead time
  // ---------------------------------------------------------------------------

  /// [value] must be either 10 or 30.
  Future<void> setHeadsUpLeadMinutes(int value) async {
    assert(value == 10 || value == 30, 'headsUpLeadMinutes must be 10 or 30');
    await _updatePreferences(
      (prefs) => prefs.copyWith(headsUpLeadMinutes: value),
    );
  }

  Future<void> disableAll() async {
    await _updatePreferences(
      (current) => NotificationPreferences(
        favoriteEventAlerts: false,
        favoritePlayerAlerts: false,
        favoritePlayerNewsAlerts: false,
        headsUpAlerts: false,
        dailyDigest: false,
        callToActionAlerts: false,
        bookUpdateAlerts: false,
        repertoireAlerts: false,
        // Time-control filters remain as-is — disableAll only silences alerts,
        // not the user's personal filter preferences.
        fpClassical: current.fpClassical,
        fpRapid: current.fpRapid,
        fpBlitz: current.fpBlitz,
        seClassical: current.seClassical,
        seRapid: current.seRapid,
        seBlitz: current.seBlitz,
        headsUpLeadMinutes: current.headsUpLeadMinutes,
      ),
      includeNews: true,
    );
  }

  // ---------------------------------------------------------------------------
  // Internal helpers
  // ---------------------------------------------------------------------------

  Future<void> _updatePreferences(
    NotificationPreferences Function(NotificationPreferences) update, {
    bool newsOnly = false,
    bool repertoireOnly = false,
    bool includeNews = false,
  }) async {
    final current = state.valueOrNull ?? NotificationPreferences.defaults;
    final updated = update(current);
    state = AsyncValue.data(updated);

    final userId = _currentUserId();
    if (userId == null) return;
    // Preserve existing game/event offline caching. News is cached only after
    // a successful account save, so a failed toggle is never shown as synced.
    if (!newsOnly && !repertoireOnly) {
      unawaited(_cachePreferences(updated, userId));
    }

    try {
      await _supabase.from('user_notification_preferences').upsert({
        'user_id': userId,
        if (newsOnly)
          'favorite_player_news_alerts': updated.favoritePlayerNewsAlerts,
        if (repertoireOnly) 'repertoire_alerts': updated.repertoireAlerts,
        if (!newsOnly && !repertoireOnly) ...{
          'favorite_event_alerts': updated.favoriteEventAlerts,
          'favorite_player_alerts': updated.favoritePlayerAlerts,
          'heads_up_alerts': updated.headsUpAlerts,
          'daily_digest': updated.dailyDigest,
          'call_to_action_alerts': updated.callToActionAlerts,
          'book_update_alerts': updated.bookUpdateAlerts,
          // Same guard as News below: an unrelated save must not undo a
          // repertoire switch another device (or the star) just wrote.
          if (includeNews ||
              updated.repertoireAlerts != current.repertoireAlerts)
            'repertoire_alerts': updated.repertoireAlerts,
          'fp_classical': updated.fpClassical,
          'fp_rapid': updated.fpRapid,
          'fp_blitz': updated.fpBlitz,
          'se_classical': updated.seClassical,
          'se_rapid': updated.seRapid,
          'se_blitz': updated.seBlitz,
          // Legacy shared filters are retained for older dispatchers/builds.
          // They cannot represent the split FP/SE model, so keep them as the
          // most restrictive union to avoid sending a blocked time control.
          'notify_classical': updated.fpClassical && updated.seClassical,
          'notify_rapid': updated.fpRapid && updated.seRapid,
          'notify_blitz': updated.fpBlitz && updated.seBlitz,
          'heads_up_lead_minutes': updated.headsUpLeadMinutes,
          // Unrelated saves must not overwrite a newer News choice on another device.
          if (includeNews ||
              updated.favoritePlayerNewsAlerts !=
                  current.favoritePlayerNewsAlerts)
            'favorite_player_news_alerts': updated.favoritePlayerNewsAlerts,
        },
      }, onConflict: 'user_id');
      if (_currentUserId() == userId) {
        unawaited(_cachePreferences(state.valueOrNull ?? updated, userId));
      }
      if (!newsOnly && !repertoireOnly) {
        WatchCompanionService.instance.scheduleSync();
      }
    } catch (e, st) {
      if (newsOnly || repertoireOnly) {
        if (_currentUserId() == userId) {
          final latest = state.valueOrNull ?? current;
          state = AsyncData(
            latest.copyWith(
              favoritePlayerNewsAlerts: current.favoritePlayerNewsAlerts,
              repertoireAlerts: current.repertoireAlerts,
            ),
          );
        }
        rethrow;
      }
      debugPrint('[NotificationPreferences] Update failed: $e');
      debugPrintStack(stackTrace: st);
    }
  }

  Future<void> _cachePreferences(
    NotificationPreferences prefs,
    String userId,
  ) async {
    try {
      final db = AppDatabase.instance;
      final json = jsonEncode({
        'favoriteEventAlerts': prefs.favoriteEventAlerts,
        'favoritePlayerAlerts': prefs.favoritePlayerAlerts,
        'favoritePlayerNewsAlerts': prefs.favoritePlayerNewsAlerts,
        'headsUpAlerts': prefs.headsUpAlerts,
        'dailyDigest': prefs.dailyDigest,
        'callToActionAlerts': prefs.callToActionAlerts,
        'bookUpdateAlerts': prefs.bookUpdateAlerts,
        'repertoireAlerts': prefs.repertoireAlerts,
        'fpClassical': prefs.fpClassical,
        'fpRapid': prefs.fpRapid,
        'fpBlitz': prefs.fpBlitz,
        'seClassical': prefs.seClassical,
        'seRapid': prefs.seRapid,
        'seBlitz': prefs.seBlitz,
        'headsUpLeadMinutes': prefs.headsUpLeadMinutes,
      });
      await db.setString('${_cacheKey}_$userId', json);
    } catch (e) {
      debugPrint('[NotificationPreferences] Error caching: $e');
    }
  }

  Future<NotificationPreferences> _getCachedPreferences(String userId) async {
    try {
      final db = AppDatabase.instance;
      final json = await db.getString('${_cacheKey}_$userId');
      if (json == null) {
        return NotificationPreferences.defaults;
      }

      final map = jsonDecode(json) as Map<String, dynamic>;
      return NotificationPreferences(
        favoriteEventAlerts:
            map['favoriteEventAlerts'] as bool? ??
            NotificationPreferences.defaults.favoriteEventAlerts,
        favoritePlayerAlerts:
            map['favoritePlayerAlerts'] as bool? ??
            NotificationPreferences.defaults.favoritePlayerAlerts,
        favoritePlayerNewsAlerts:
            map['favoritePlayerNewsAlerts'] as bool? ??
            NotificationPreferences.defaults.favoritePlayerNewsAlerts,
        headsUpAlerts:
            map['headsUpAlerts'] as bool? ??
            NotificationPreferences.defaults.headsUpAlerts,
        dailyDigest:
            map['dailyDigest'] as bool? ??
            NotificationPreferences.defaults.dailyDigest,
        callToActionAlerts:
            map['callToActionAlerts'] as bool? ??
            NotificationPreferences.defaults.callToActionAlerts,
        bookUpdateAlerts:
            map['bookUpdateAlerts'] as bool? ??
            NotificationPreferences.defaults.bookUpdateAlerts,
        repertoireAlerts:
            map['repertoireAlerts'] as bool? ??
            NotificationPreferences.defaults.repertoireAlerts,
        // New category-specific filters — fall back to legacy shared keys if
        // the cache was written by an older build that used notifyClassical etc.
        fpClassical:
            (map['fpClassical'] ?? map['notifyClassical']) as bool? ??
            NotificationPreferences.defaults.fpClassical,
        fpRapid:
            (map['fpRapid'] ?? map['notifyRapid']) as bool? ??
            NotificationPreferences.defaults.fpRapid,
        fpBlitz:
            (map['fpBlitz'] ?? map['notifyBlitz']) as bool? ??
            NotificationPreferences.defaults.fpBlitz,
        seClassical:
            (map['seClassical'] ?? map['notifyClassical']) as bool? ??
            NotificationPreferences.defaults.seClassical,
        seRapid:
            (map['seRapid'] ?? map['notifyRapid']) as bool? ??
            NotificationPreferences.defaults.seRapid,
        seBlitz:
            (map['seBlitz'] ?? map['notifyBlitz']) as bool? ??
            NotificationPreferences.defaults.seBlitz,
        headsUpLeadMinutes:
            map['headsUpLeadMinutes'] as int? ??
            NotificationPreferences.defaults.headsUpLeadMinutes,
      );
    } catch (e) {
      debugPrint('[NotificationPreferences] Error reading cache: $e');
      return NotificationPreferences.defaults;
    }
  }
}
