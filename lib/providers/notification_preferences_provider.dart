import 'dart:async';
import 'dart:convert';
import '../services/watch_companion_service.dart';

import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:chessever2/utils/favorite_alerts.dart';
import 'package:chessever2/utils/unsaved_columns.dart';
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
  // Heads-up lead time: 5, 10 or 30 minutes before round start
  final int headsUpLeadMinutes;
  // Favourite Players: the result, each game, and their own reminder. A null
  // reminder follows the older heads-up switch, which also covers events.
  final bool fpResult;
  final bool fpEveryGame;
  final int? fpReminderMinutes;
  // What every starred event sends. Null until the reader has chosen: start
  // and result, and the older heads-up switch for the reminder.
  final bool? seStart;
  final bool? seResult;
  final int? seReminderMinutes;

  /// Whether the account can keep those three. Until the database has them
  /// starred events are only all on or all off.
  final bool eventChoices;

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
    this.fpResult = true,
    this.fpEveryGame = false,
    this.fpReminderMinutes,
    this.seStart,
    this.seResult,
    this.seReminderMinutes,
    this.eventChoices = false,
  });

  int get _headsUp => headsUpAlerts ? headsUpLeadMinutes : 0;

  /// What every favorite player without a choice of its own sends.
  PlayerAlerts get playerAlerts => PlayerAlerts(
    classical: fpClassical,
    rapid: fpRapid,
    blitz: fpBlitz,
    result: fpResult,
    news: favoritePlayerNewsAlerts,
    everyGame: fpEveryGame,
    reminder: fpReminderMinutes ?? _headsUp,
  );

  /// What every starred event without a choice of its own sends.
  EventAlerts get eventAlerts => EventAlerts(
    start: seStart ?? true,
    result: seResult ?? true,
    reminder: seReminderMinutes ?? _headsUp,
  );

  /// Whether the reader still has to say what starred events send: the first
  /// "Notify me" asks, once per account.
  bool get asksEventChoices => eventChoices && seStart == null;

  /// Whether starred events of [timeControl] send anything. The website and
  /// older builds still switch these; an event's own choice stands above it.
  bool eventSpeedOn(String? timeControl) =>
      switch (timeControl?.trim().toLowerCase()) {
        'blitz' => seBlitz,
        'rapid' => seRapid,
        'classical' || 'standard' => seClassical,
        _ => true,
      };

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
    bool? fpResult,
    bool? fpEveryGame,
    int? fpReminderMinutes,
    bool? seStart,
    bool? seResult,
    int? seReminderMinutes,
    bool? eventChoices,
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
      fpResult: fpResult ?? this.fpResult,
      fpEveryGame: fpEveryGame ?? this.fpEveryGame,
      fpReminderMinutes: fpReminderMinutes ?? this.fpReminderMinutes,
      seStart: seStart ?? this.seStart,
      seResult: seResult ?? this.seResult,
      seReminderMinutes: seReminderMinutes ?? this.seReminderMinutes,
      eventChoices: eventChoices ?? this.eventChoices,
    );
  }

  /// These, with what [before] had in the confirmed [columns].
  NotificationPreferences _withColumns(
    NotificationPreferences before,
    List<String> columns,
  ) {
    T was<T>(String column, T old, T now) =>
        columns.contains(column) ? old : now;
    return NotificationPreferences(
      favoriteEventAlerts: favoriteEventAlerts,
      favoritePlayerAlerts: favoritePlayerAlerts,
      favoritePlayerNewsAlerts: was(
        'favorite_player_news_alerts',
        before.favoritePlayerNewsAlerts,
        favoritePlayerNewsAlerts,
      ),
      headsUpAlerts: headsUpAlerts,
      dailyDigest: dailyDigest,
      callToActionAlerts: callToActionAlerts,
      bookUpdateAlerts: bookUpdateAlerts,
      repertoireAlerts: was(
        'repertoire_alerts',
        before.repertoireAlerts,
        repertoireAlerts,
      ),
      fpClassical: was('fp_classical', before.fpClassical, fpClassical),
      fpRapid: was('fp_rapid', before.fpRapid, fpRapid),
      fpBlitz: was('fp_blitz', before.fpBlitz, fpBlitz),
      seClassical: seClassical,
      seRapid: seRapid,
      seBlitz: seBlitz,
      headsUpLeadMinutes: headsUpLeadMinutes,
      fpResult: was('fp_result', before.fpResult, fpResult),
      fpEveryGame: was('fp_every_game', before.fpEveryGame, fpEveryGame),
      fpReminderMinutes: was(
        'fp_reminder_minutes',
        before.fpReminderMinutes,
        fpReminderMinutes,
      ),
      seStart: was('se_start', before.seStart, seStart),
      seResult: was('se_result', before.seResult, seResult),
      seReminderMinutes: was(
        'se_reminder_minutes',
        before.seReminderMinutes,
        seReminderMinutes,
      ),
      eventChoices: eventChoices,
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
    fpBlitz: true,
    seClassical: true,
    seRapid: true,
    seBlitz: true,
    headsUpLeadMinutes: 30,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NotificationPreferences &&
          favoriteEventAlerts == other.favoriteEventAlerts &&
          favoritePlayerAlerts == other.favoritePlayerAlerts &&
          favoritePlayerNewsAlerts == other.favoritePlayerNewsAlerts &&
          headsUpAlerts == other.headsUpAlerts &&
          dailyDigest == other.dailyDigest &&
          callToActionAlerts == other.callToActionAlerts &&
          bookUpdateAlerts == other.bookUpdateAlerts &&
          repertoireAlerts == other.repertoireAlerts &&
          fpClassical == other.fpClassical &&
          fpRapid == other.fpRapid &&
          fpBlitz == other.fpBlitz &&
          seClassical == other.seClassical &&
          seRapid == other.seRapid &&
          seBlitz == other.seBlitz &&
          headsUpLeadMinutes == other.headsUpLeadMinutes &&
          fpResult == other.fpResult &&
          fpEveryGame == other.fpEveryGame &&
          fpReminderMinutes == other.fpReminderMinutes &&
          seStart == other.seStart &&
          seResult == other.seResult &&
          seReminderMinutes == other.seReminderMinutes &&
          eventChoices == other.eventChoices;

  @override
  int get hashCode => Object.hashAll([
    favoriteEventAlerts,
    favoritePlayerAlerts,
    favoritePlayerNewsAlerts,
    headsUpAlerts,
    dailyDigest,
    callToActionAlerts,
    bookUpdateAlerts,
    repertoireAlerts,
    fpClassical,
    fpRapid,
    fpBlitz,
    seClassical,
    seRapid,
    seBlitz,
    headsUpLeadMinutes,
    fpResult,
    fpEveryGame,
    fpReminderMinutes,
    seStart,
    seResult,
    seReminderMinutes,
    eventChoices,
  ]);
}

final notificationPreferencesClientProvider = Provider<SupabaseClient>(
  (ref) => Supabase.instance.client,
);

final notificationPreferencesCacheProvider = Provider<AppDatabase>(
  (ref) => AppDatabase.instance,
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
  Future<void> _eventWrites = Future.value();
  int _eventChanges = 0;

  /// What the account has for starred events while a change is on its way.
  NotificationPreferences? _eventsBefore;
  late final _unsaved = UnsavedColumns(
    'notifications',
    () => ref.read(notificationPreferencesCacheProvider),
  );

  /// The account whose row is known to exist. Without it a save first makes
  /// sure of one with the app's defaults: the table's own differ.
  String? _rowOwner;

  /// The account whose choices the state shows, read from the server or this
  /// phone's cache. While it is not the reader, the state is only defaults.
  String? _knownOwner;

  /// Counts the reads after a return to the app: only the latest one counts.
  int _refreshes = 0;

  /// Counts the reader's changes, and those the account has not answered yet.
  /// What was read around one may be older than it.
  int _changes = 0;
  int _saving = 0;

  /// Whether a return to the app still has its read to do, after the saves.
  bool _refreshOwed = false;

  @override
  Future<NotificationPreferences> build() async {
    // Rebuild on account replacement so an older account's in-flight fetch
    // cannot become the new account's displayed preference.
    ref.watch(currentUserProvider.select((user) => user?.id));
    WidgetsBinding.instance.addObserver(this);
    ref.onDispose(() {
      _refreshes++;
      _refreshOwed = false;
      WidgetsBinding.instance.removeObserver(this);
    });
    final userId = _currentUserId();
    if (userId == null) return NotificationPreferences.defaults;
    try {
      final prefs = await _load(userId);
      _knownOwner = userId;
      unawaited(_cachePreferences(prefs, userId));
      _sendUnsaved(userId);
      return prefs;
    } catch (e, st) {
      debugPrint('[NotificationPreferences] Error: $e');
      debugPrintStack(stackTrace: st);
      return await _getCachedPreferences(userId);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refreshSilently());
  }

  /// Reads the account's choices again, because another device may have
  /// changed them. What is shown stays until they differ, and when the
  /// account cannot be read.
  Future<void> _refreshSilently() async {
    final owner = _currentUserId();
    if (owner == null) return;
    // Nothing is shown yet: start that read over.
    if (state.isLoading) return ref.invalidateSelf();
    if (_saving > 0) {
      _refreshOwed = true;
      return;
    }
    final refresh = ++_refreshes;
    final changes = _changes;
    try {
      final next = await _load(owner);
      if (refresh != _refreshes || _currentUserId() != owner) return;
      // The reader changed something meanwhile, and this may be from before.
      if (changes != _changes) return await _refreshSilently();
      if (state.valueOrNull != next || _knownOwner != owner) {
        _knownOwner = owner;
        state = AsyncData(next);
        unawaited(_cachePreferences(next, owner));
      }
      _sendUnsaved(owner);
    } catch (e) {
      debugPrint('[NotificationPreferences] Not reloaded: $e');
    }
  }

  /// Runs [save] for a change the state shows.
  Future<void> _whileSaving(Future<void> Function() save) async {
    _changes++;
    _saving++;
    try {
      await save();
    } finally {
      if (--_saving == 0 && _refreshOwed) {
        _refreshOwed = false;
        unawaited(_refreshSilently());
      }
    }
  }

  /// Sends what an earlier save could not.
  void _sendUnsaved(String userId) {
    if (_unsaved.allSaved(userId)) return;
    unawaited(
      _whileSaving(() => _save(userId, const {})).catchError((Object e) {
        debugPrint('[NotificationPreferences] Unsaved change not sent: $e');
      }),
    );
  }

  String? _currentUserId() => ref.read(currentUserProvider)?.id;

  /// The account's choices, with those not sent yet over them.
  Future<NotificationPreferences> _load(String userId) async {
    final row = await _read(userId);
    if (row != null) _rowOwner = userId;
    // With no row every choice is a default, but for one not sent yet.
    final response = await _unsaved.over(userId, row ?? const {});
    return NotificationPreferences(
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
      fpResult:
          response['fp_result'] as bool? ??
          NotificationPreferences.defaults.fpResult,
      fpEveryGame:
          response['fp_every_game'] as bool? ??
          NotificationPreferences.defaults.fpEveryGame,
      fpReminderMinutes: response['fp_reminder_minutes'] as int?,
      seStart: response['se_start'] as bool?,
      seResult: response['se_result'] as bool?,
      seReminderMinutes: response['se_reminder_minutes'] as int?,
      eventChoices: _hasEventChoices,
    );
  }

  // ---------------------------------------------------------------------------
  // Setters — parent toggles
  // ---------------------------------------------------------------------------

  /// Turning favourite-player alerts on brings back every kind of game when
  /// none was left, because a yes that sends nothing is no yes.
  Future<void> setFavoritePlayerAlerts(bool value) async {
    final prefs = state.valueOrNull;
    final none =
        prefs != null && !prefs.fpClassical && !prefs.fpRapid && !prefs.fpBlitz;
    await _updatePreferences(
      (prefs) => value && none
          ? prefs.copyWith(
              favoritePlayerAlerts: true,
              fpClassical: true,
              fpRapid: true,
              fpBlitz: true,
            )
          : prefs.copyWith(favoritePlayerAlerts: value),
      [
        'favorite_player_alerts',
        if (value && none) ...const ['fp_classical', 'fp_rapid', 'fp_blitz'],
      ],
    );
  }

  /// The same for starred-event alerts.
  Future<void> setFavoriteEventAlerts(bool value) async {
    final prefs = state.valueOrNull;
    final none =
        prefs != null && !prefs.seClassical && !prefs.seRapid && !prefs.seBlitz;
    await _updatePreferences(
      (prefs) => value && none
          ? prefs.copyWith(
              favoriteEventAlerts: true,
              seClassical: true,
              seRapid: true,
              seBlitz: true,
            )
          : prefs.copyWith(favoriteEventAlerts: value),
      [
        'favorite_event_alerts',
        if (value && none) ...const ['se_classical', 'se_rapid', 'se_blitz'],
      ],
    );
  }

  /// "Use for all players": what every favorite without its own choice sends.
  /// Fails when the account did not take it, so that nobody's own choice is
  /// cleared for one that was not saved.
  Future<void> setPlayerAlerts(PlayerAlerts alerts) => _updatePreferences(
    (prefs) => prefs.copyWith(
      fpClassical: alerts.classical,
      fpRapid: alerts.rapid,
      fpBlitz: alerts.blitz,
      favoritePlayerNewsAlerts: alerts.news,
      fpResult: alerts.result,
      fpEveryGame: alerts.everyGame,
      fpReminderMinutes: alerts.reminder,
    ),
    const [
      'fp_classical',
      'fp_rapid',
      'fp_blitz',
      'favorite_player_news_alerts',
      'fp_result',
      'fp_every_game',
      'fp_reminder_minutes',
    ],
    confirmed: true,
  );

  /// What every starred event without a choice of its own sends. Shown at
  /// once and saved in the order of the taps. Fails when the account did not
  /// take it, so that no event's own choice is cleared for one not saved.
  Future<void> setEventAlerts(EventAlerts alerts) {
    final owner = _currentUserId();
    if (owner == null) {
      return Future.error(StateError('Sign in to change event alerts'));
    }
    const columns = ['se_start', 'se_result', 'se_reminder_minutes'];
    NotificationPreferences chosen(NotificationPreferences prefs) =>
        prefs.copyWith(
          seStart: alerts.start,
          seResult: alerts.result,
          seReminderMinutes: alerts.reminder,
        );
    final shown = state.valueOrNull ?? NotificationPreferences.defaults;
    _eventsBefore ??= shown;
    final change = ++_eventChanges;
    state = AsyncData(chosen(shown));
    final earlier = _eventWrites.catchError((Object _) {});
    final write = _whileSaving(
      () => earlier.then((_) async {
        if (_currentUserId() != owner) return;
        try {
          await _updatePreferences(
            // A later tap is already shown: this one is only sent.
            (prefs) => prefs,
            columns,
            confirmed: true,
            values: _columns(chosen(shown)),
          );
          _eventsBefore = chosen(shown);
        } catch (_) {
          if (change == _eventChanges && _currentUserId() == owner) {
            final latest = state.valueOrNull ?? shown;
            state = AsyncData(latest._withColumns(_eventsBefore!, columns));
          }
          rethrow;
        } finally {
          if (change == _eventChanges) _eventsBefore = null;
        }
      }),
    );
    _eventWrites = write;
    return write;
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
        const ['favorite_player_news_alerts'],
        confirmed: true,
      );
    });
    _newsWrites = next;
    return next;
  }

  Future<void> setHeadsUpAlerts(bool value) async {
    await _updatePreferences(
      (prefs) => prefs.copyWith(headsUpAlerts: value),
      const ['heads_up_alerts'],
    );
  }

  Future<void> setDailyDigest(bool value) async {
    await _updatePreferences(
      (prefs) => prefs.copyWith(dailyDigest: value),
      const ['daily_digest'],
    );
  }

  Future<void> setCallToActionAlerts(bool value) async {
    await _updatePreferences(
      (prefs) => prefs.copyWith(callToActionAlerts: value),
      const ['call_to_action_alerts'],
    );
  }

  Future<void> setBookUpdateAlerts(bool value) async {
    await _updatePreferences(
      (prefs) => prefs.copyWith(bookUpdateAlerts: value),
      const ['book_update_alerts'],
    );
  }

  /// One account setting shared by every registered device. Only this
  /// column is written, so the repertoire star writing it cannot
  /// overwrite game or event choices made elsewhere.
  Future<void> setRepertoireAlerts(bool value) async {
    await _updatePreferences(
      (prefs) => prefs.copyWith(repertoireAlerts: value),
      const ['repertoire_alerts'],
      confirmed: true,
    );
  }

  // ---------------------------------------------------------------------------
  // Setters — Favourite Players time-control sub-filters
  // ---------------------------------------------------------------------------

  Future<void> setFpClassical(bool value) async {
    await _updatePreferences(
      (prefs) => prefs.copyWith(fpClassical: value),
      const ['fp_classical'],
    );
  }

  Future<void> setFpRapid(bool value) async {
    await _updatePreferences((prefs) => prefs.copyWith(fpRapid: value), const [
      'fp_rapid',
    ]);
  }

  Future<void> setFpBlitz(bool value) async {
    await _updatePreferences((prefs) => prefs.copyWith(fpBlitz: value), const [
      'fp_blitz',
    ]);
  }

  // ---------------------------------------------------------------------------
  // Setters — Starred Events time-control sub-filters
  // ---------------------------------------------------------------------------

  Future<void> setSeClassical(bool value) async {
    await _updatePreferences(
      (prefs) => prefs.copyWith(seClassical: value),
      const ['se_classical'],
    );
  }

  Future<void> setSeRapid(bool value) async {
    await _updatePreferences((prefs) => prefs.copyWith(seRapid: value), const [
      'se_rapid',
    ]);
  }

  Future<void> setSeBlitz(bool value) async {
    await _updatePreferences((prefs) => prefs.copyWith(seBlitz: value), const [
      'se_blitz',
    ]);
  }

  // ---------------------------------------------------------------------------
  // Setter — heads-up lead time
  // ---------------------------------------------------------------------------

  /// [value] must be either 10 or 30.
  Future<void> setHeadsUpLeadMinutes(int value) async {
    assert(value == 10 || value == 30, 'headsUpLeadMinutes must be 10 or 30');
    await _updatePreferences(
      (prefs) => prefs.copyWith(headsUpLeadMinutes: value),
      const ['heads_up_lead_minutes'],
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
        fpResult: current.fpResult,
        fpEveryGame: current.fpEveryGame,
        fpReminderMinutes: current.fpReminderMinutes,
        seStart: current.seStart,
        seResult: current.seResult,
        seReminderMinutes: current.seReminderMinutes,
        eventChoices: current.eventChoices,
      ),
      const [
        'favorite_event_alerts',
        'favorite_player_alerts',
        'favorite_player_news_alerts',
        'heads_up_alerts',
        'daily_digest',
        'call_to_action_alerts',
        'book_update_alerts',
        'repertoire_alerts',
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Internal helpers
  // ---------------------------------------------------------------------------

  /// Shows [update] and saves the [columns] the reader changed, those alone:
  /// the rest of the state may be defaults, or older than what another device
  /// (or the repertoire star) wrote ([UnsavedColumns]).
  ///
  /// A [confirmed] setting is cached only once the account has it, goes back
  /// when the save fails, and reports that failure. [values] are sent in
  /// place of the state's, for a change the state already shows.
  Future<void> _updatePreferences(
    NotificationPreferences Function(NotificationPreferences) update,
    List<String> columns, {
    bool confirmed = false,
    Map<String, Object?>? values,
  }) async {
    final current = state.valueOrNull ?? NotificationPreferences.defaults;
    final updated = update(current);
    state = AsyncValue.data(updated);

    final userId = _currentUserId();
    if (userId == null) return;
    // Never a cache made of defaults: the next failed load would take it for
    // the reader's own choices.
    final known = _knownOwner == userId;
    if (known && !confirmed) unawaited(_cachePreferences(updated, userId));

    final all = values ?? _columns(updated);
    final changes = {
      for (final column in columns) column: all[column],
      ..._legacyFilters(updated, columns, userId),
    };
    try {
      await _whileSaving(() async {
        if (!confirmed) return _save(userId, changes);
        await _write(userId, changes);
        await _unsaved.saved(userId, changes);
      });
      if (known && _currentUserId() == userId) {
        unawaited(_cachePreferences(state.valueOrNull ?? updated, userId));
      }
      if (!confirmed) WatchCompanionService.instance.scheduleSync();
    } catch (e, st) {
      if (confirmed) {
        if (_currentUserId() == userId) {
          final latest = state.valueOrNull ?? current;
          state = AsyncData(latest._withColumns(current, columns));
        }
        rethrow;
      }
      debugPrint('[NotificationPreferences] Update failed: $e');
      debugPrintStack(stackTrace: st);
    }
  }

  Future<void> _save(String userId, Map<String, Object?> changes) =>
      _unsaved.save(
        userId,
        changes,
        isCurrent: () => _currentUserId() == userId,
        read: () => _read(userId, retry: false),
        write: (columns) => _write(userId, columns),
        onReplaced: ref.invalidateSelf,
      );

  /// Whether the database had the columns for starred events when last asked.
  bool _hasEventChoices = false;

  Future<Map<String, dynamic>?> _read(
    String userId, {
    bool retry = true,
  }) async {
    try {
      final row = await _select(
        userId,
        ',se_start,se_result,se_reminder_minutes',
        retry: retry,
      );
      _hasEventChoices = true;
      return row;
    } on PostgrestException catch (error) {
      // No such column: this app came before them. The client keeps the
      // server's code only in the message of a single row's error.
      if (error.code != '42703' && !error.message.contains('"42703"')) rethrow;
      _hasEventChoices = false;
      return _select(userId, '', retry: retry);
    }
  }

  Future<Map<String, dynamic>?> _select(
    String userId,
    String more, {
    required bool retry,
  }) {
    final query = _supabase
        .from('user_notification_preferences')
        .select(
          'favorite_event_alerts,favorite_player_alerts,favorite_player_news_alerts,heads_up_alerts,'
          'daily_digest,call_to_action_alerts,'
          'book_update_alerts,repertoire_alerts,'
          'fp_classical,fp_rapid,fp_blitz,'
          'se_classical,se_rapid,se_blitz,'
          'notify_classical,notify_rapid,notify_blitz,'
          'heads_up_lead_minutes,'
          'fp_result,fp_every_game,fp_reminder_minutes,updated_at$more',
        )
        .eq('user_id', userId)
        .maybeSingle();
    return retry ? query : query.retry(enabled: false);
  }

  Future<void> _write(String userId, Map<String, Object?> columns) async {
    final table = _supabase.from('user_notification_preferences');
    if (_rowOwner != userId) {
      const defaults = NotificationPreferences.defaults;
      await table.upsert(
        {
          'user_id': userId,
          for (final MapEntry(:key, :value) in _columns(defaults).entries)
            // Left empty: not chosen yet, or not in the database yet.
            if (!_eventColumns.contains(key)) key: value,
          'notify_classical': defaults.fpClassical && defaults.seClassical,
          'notify_rapid': defaults.fpRapid && defaults.seRapid,
          'notify_blitz': defaults.fpBlitz && defaults.seBlitz,
        },
        onConflict: 'user_id',
        ignoreDuplicates: true,
      );
      _rowOwner = userId;
    }
    await table.upsert({'user_id': userId, ...columns}, onConflict: 'user_id');
  }

  static const _eventColumns = {'se_start', 'se_result', 'se_reminder_minutes'};

  /// Every column by its choice; a save sends only those it names.
  Map<String, Object?> _columns(NotificationPreferences prefs) => {
    'favorite_event_alerts': prefs.favoriteEventAlerts,
    'favorite_player_alerts': prefs.favoritePlayerAlerts,
    'favorite_player_news_alerts': prefs.favoritePlayerNewsAlerts,
    'heads_up_alerts': prefs.headsUpAlerts,
    'daily_digest': prefs.dailyDigest,
    'call_to_action_alerts': prefs.callToActionAlerts,
    'book_update_alerts': prefs.bookUpdateAlerts,
    'repertoire_alerts': prefs.repertoireAlerts,
    'fp_classical': prefs.fpClassical,
    'fp_rapid': prefs.fpRapid,
    'fp_blitz': prefs.fpBlitz,
    'se_classical': prefs.seClassical,
    'se_rapid': prefs.seRapid,
    'se_blitz': prefs.seBlitz,
    'heads_up_lead_minutes': prefs.headsUpLeadMinutes,
    'fp_result': prefs.fpResult,
    'fp_every_game': prefs.fpEveryGame,
    'fp_reminder_minutes': prefs.fpReminderMinutes,
    'se_start': prefs.seStart,
    'se_result': prefs.seResult,
    'se_reminder_minutes': prefs.seReminderMinutes,
  };

  /// The legacy shared filters, kept for older dispatchers and builds, of the
  /// time controls in [columns]. They cannot represent the split FP/SE model,
  /// so they are the most restrictive union, which never lets a blocked time
  /// control through. While the other half is only a default, a filter can be
  /// switched off but not on.
  Map<String, Object?> _legacyFilters(
    NotificationPreferences prefs,
    List<String> columns,
    String userId,
  ) {
    final union = {
      'classical': prefs.fpClassical && prefs.seClassical,
      'rapid': prefs.fpRapid && prefs.seRapid,
      'blitz': prefs.fpBlitz && prefs.seBlitz,
    };
    return {
      for (final MapEntry(key: control, value: on) in union.entries)
        if ((columns.contains('fp_$control') ||
                columns.contains('se_$control')) &&
            (!on || _knownOwner == userId))
          'notify_$control': on,
    };
  }

  Future<void> _cachePreferences(
    NotificationPreferences prefs,
    String userId,
  ) async {
    try {
      final db = ref.read(notificationPreferencesCacheProvider);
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
        'fpResult': prefs.fpResult,
        'fpEveryGame': prefs.fpEveryGame,
        'fpReminderMinutes': prefs.fpReminderMinutes,
        'seStart': prefs.seStart,
        'seResult': prefs.seResult,
        'seReminderMinutes': prefs.seReminderMinutes,
        'eventChoices': prefs.eventChoices,
      });
      await db.setString('${_cacheKey}_$userId', json);
    } catch (e) {
      debugPrint('[NotificationPreferences] Error caching: $e');
    }
  }

  Future<NotificationPreferences> _getCachedPreferences(String userId) async {
    try {
      final db = ref.read(notificationPreferencesCacheProvider);
      final json = await db.getString('${_cacheKey}_$userId');
      if (json == null) {
        return NotificationPreferences.defaults;
      }

      final map = jsonDecode(json) as Map<String, dynamic>;
      _knownOwner = userId;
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
        fpResult:
            map['fpResult'] as bool? ??
            NotificationPreferences.defaults.fpResult,
        fpEveryGame:
            map['fpEveryGame'] as bool? ??
            NotificationPreferences.defaults.fpEveryGame,
        fpReminderMinutes: map['fpReminderMinutes'] as int?,
        seStart: map['seStart'] as bool?,
        seResult: map['seResult'] as bool?,
        seReminderMinutes: map['seReminderMinutes'] as int?,
        eventChoices: map['eventChoices'] == true,
      );
    } catch (e) {
      debugPrint('[NotificationPreferences] Error reading cache: $e');
      return NotificationPreferences.defaults;
    }
  }
}
