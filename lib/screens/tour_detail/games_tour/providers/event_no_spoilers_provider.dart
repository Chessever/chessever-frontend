import 'package:chessever2/repository/sqlite/app_database.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class EventNoSpoilersState {
  const EventNoSpoilersState({this.enabled = false, this.isLoading = true});

  final bool enabled;
  final bool isLoading;

  EventNoSpoilersState copyWith({bool? enabled, bool? isLoading}) {
    return EventNoSpoilersState(
      enabled: enabled ?? this.enabled,
      isLoading: isLoading ?? this.isLoading,
    );
  }
}

/// No Spoilers hides evaluation for every live-broadcast position, including
/// ongoing games. Archive games are outside the event-scoped preference.
bool shouldHideEventEvaluation({
  required bool isBroadcastGame,
  required EventNoSpoilersState spoilerState,
}) {
  return isBroadcastGame && (spoilerState.isLoading || spoilerState.enabled);
}

/// Which events hide their results, read from the phone in one go the first
/// time an event asks. Every event opened after that knows on its first frame.
class EventNoSpoilersFlags {
  EventNoSpoilersFlags(this._db);

  static const _prefix = 'event_no_spoilers_';

  final AppDatabase _db;
  Set<String>? _hidden;
  Future<void>? _reading;

  /// What was chosen since, which a read under way does not know.
  final Map<String, bool> _chosen = {};

  /// Null until the phone has been read.
  bool? operator [](String tourId) =>
      _chosen[tourId] ?? _hidden?.contains(tourId);

  Future<void> read() => _reading ??= _read();

  Future<void> _read() async {
    try {
      final hidden = <String>{};
      for (final key in await _db.getAllKeys()) {
        if (key.startsWith(_prefix) && await _db.getBool(key) == true) {
          hidden.add(key.substring(_prefix.length));
        }
      }
      _hidden = hidden;
    } catch (_) {
      _reading = null;
      rethrow;
    }
  }

  Future<void> choose(String tourId, bool enabled) {
    _chosen[tourId] = enabled;
    return _db.setBool('$_prefix$tourId', enabled);
  }
}

final eventNoSpoilersFlagsProvider = Provider<EventNoSpoilersFlags>(
  (ref) => EventNoSpoilersFlags(ref.watch(appDatabaseProvider)),
);

final eventNoSpoilersProvider = StateNotifierProvider.family<
  EventNoSpoilersController,
  EventNoSpoilersState,
  String
>((ref, tourId) => EventNoSpoilersController(ref: ref, tourId: tourId));

/// Whether [tourId] hides its results; also while the choice is being read, so
/// nothing flashes.
final eventHidesResultsProvider = Provider.autoDispose.family<bool, String>(
  (ref, tourId) => ref.watch(
    eventNoSpoilersProvider(
      tourId,
    ).select((state) => state.isLoading || state.enabled),
  ),
);

/// The tours whose results the reader asked to see all the same, on the event's
/// page they are on now.
final eventResultsShownProvider = StateProvider<Set<String>>((_) => const {});

/// Whether a page made of the results of these tours (their ids, joined by
/// commas) is covered. Null until the reader's choice has been read.
final eventResultsCoveredProvider = Provider.autoDispose
    .family<bool?, String>((ref, tourIds) {
      final shown = ref.watch(eventResultsShownProvider);
      final states = [
        for (final id in tourIds.split(','))
          if (id.isNotEmpty && !shown.contains(id))
            ref.watch(eventNoSpoilersProvider(id)),
      ];
      if (states.any((state) => state.enabled)) return true;
      return states.any((state) => state.isLoading) ? null : false;
    });

final eventNoSpoilersRevealedGamesProvider =
    StateNotifierProvider<EventNoSpoilersRevealedGamesController, Set<String>>(
      (ref) => EventNoSpoilersRevealedGamesController(),
    );

class EventNoSpoilersRevealedGamesController
    extends StateNotifier<Set<String>> {
  EventNoSpoilersRevealedGamesController() : super(<String>{});

  void reveal(String gameId) {
    if (gameId.isEmpty || state.contains(gameId)) return;
    state = {...state, gameId};
  }

  void hide(String gameId) {
    if (gameId.isEmpty || !state.contains(gameId)) return;
    state = state.where((id) => id != gameId).toSet();
  }
}

class EventNoSpoilersController extends StateNotifier<EventNoSpoilersState> {
  EventNoSpoilersController({required this.ref, required this.tourId})
    : super(const EventNoSpoilersState()) {
    load();
  }

  final Ref ref;
  final String tourId;
  bool _hasLocalOverride = false;

  Future<void> load() async {
    if (tourId.isEmpty) {
      state = const EventNoSpoilersState(enabled: false, isLoading: false);
      return;
    }

    try {
      final flags = ref.read(eventNoSpoilersFlagsProvider);
      // Nothing is awaited once they are read, so the first state holds them.
      if (flags[tourId] == null) await flags.read();
      if (_hasLocalOverride || !mounted) return;
      state = EventNoSpoilersState(
        enabled: flags[tourId] ?? false,
        isLoading: false,
      );
    } catch (_) {
      if (_hasLocalOverride || !mounted) return;
      state = const EventNoSpoilersState(enabled: false, isLoading: false);
    }
  }

  Future<void> setEnabled(bool enabled) async {
    _hasLocalOverride = true;
    if (enabled) {
      final shown = ref.read(eventResultsShownProvider.notifier);
      shown.state = {...shown.state}..remove(tourId);
    }
    state = state.copyWith(enabled: enabled, isLoading: false);
    if (tourId.isEmpty) return;

    try {
      await ref.read(eventNoSpoilersFlagsProvider).choose(tourId, enabled);
    } catch (_) {
      // Local preference persistence failure should not block the UI toggle.
    }
  }

  Future<void> toggle() => setEnabled(!state.enabled);
}
