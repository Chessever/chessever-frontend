import '../../../providers/local_game_videos_provider.dart';
import '../../../utils/analysis_video_order.dart';
import '../../../utils/youtube_video.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'video_repository.dart';
import 'video_stream.dart';
import 'video_country_preference.dart';
import 'video_metadata_cache.dart';

typedef SaveVideoLanguage = Future<void> Function(String language);

/// Route-owned. No player or timer is created for adjacent game pages.
class EventVideoSession extends ChangeNotifier {
  EventVideoSession({
    required this.repository,
    this.rememberedLanguage,
    this.saveLanguage,
    this.preferredCountry,
    this.savedCountry,
    this.saveCountry,
    this.visible = true,
    this.saveVisibility,
  }) {
    final source = repository;
    if (source is EventVideoMetadataCache) {
      source.addListener(_onMetadataChanged);
    } else if (source != null) {
      _refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
        // A reader who hid the stream gains nothing from fresh metadata until
        // they show it again. Events with no stream yet keep polling so the
        // camera button can appear when one goes live.
        if (hasVideo && !visible) return;
        refresh();
      });
    }
  }
  final EventVideoRepository? repository;
  final SaveVideoLanguage? saveLanguage;
  String? rememberedLanguage;
  String? preferredCountry;
  String? savedCountry;
  final SaveVideoLanguage? saveCountry;
  final Future<void> Function(bool visible)? saveVisibility;
  String? get effectiveCountry =>
      normalizeVideoCountry(savedCountry) ??
      normalizeVideoCountry(preferredCountry);
  bool _selectionLocked = false;
  String? _orderingCountry;
  String? _orderingCountrymen;

  void setPreferredCountry(String? country) {
    final normalized = normalizeVideoCountry(country);
    if (preferredCountry == normalized) return;
    preferredCountry = normalized;
    if (!_selectionLocked && !_selections.containsKey(tourId)) {
      _orderingCountry = effectiveCountry;
      _orderingCountrymen = normalizeVideoCountry(preferredCountry);
      _broadcastStreams = prioritizeVideoCountry(
        _broadcastStreams,
        _orderingCountry,
        countrymen: _orderingCountrymen,
      );
      _orderSources();
    }
    if (!_selectionLocked &&
        !_selections.containsKey(tourId) &&
        streams.isNotEmpty) {
      final next = streams.first;
      if (selected?.identity != next.identity) {
        selected = next;
        stopPlayback(notify: false);
        playRequested = _shouldAutoplay(next);
      }
    }
    notifyListeners();
  }

  String gameId = '', tourId = '', roundId = '';
  bool preferAnalysis = false;
  List<EventVideoStream> _analysisStreams = const [];
  List<EventVideoStream> _broadcastStreams = const [];
  List<EventVideoStream> streams = const [];
  EventVideoStream? selected;
  bool visible;
  bool playing = false, foreground = true;

  bool flagsVisible = false;

  /// Last mute state reported by the embedded provider player. Carried into
  /// every later embed document, so switching streams never resets mute. Only
  /// the next document consumes it, so reporting it never rebuilds the mounted
  /// platform view.
  bool muted = false;
  bool expanded = false;
  bool failed = false;
  int playerRevision = 0;
  bool playRequested = false;

  /// Monotonic nudge counted when a same-event game change keeps the running
  /// stream. The player re-asserts playback after the page swap reattaches the
  /// native view; it never reloads the document.
  int playNudge = 0;
  Timer? _refreshTimer;
  bool _disposed = false;
  int _scopeRevision = 0;
  final Set<int> _pending = {};
  final Map<String, EventVideoStream> _ranking = {};
  final Map<String, String> _selections = {};
  VoidCallback? _releaseMetadata;
  ResolvedEventVideos? _lastMetadata;

  void _onMetadataChanged() {
    if (_disposed || !foreground || _pending.contains(_scopeRevision)) return;
    final source = repository;
    if (source is! EventVideoMetadataCache) return;
    final result = source.peek(EventVideoKey(tourId: tourId, roundId: roundId));
    if (result == null || identical(result, _lastMetadata)) return;
    _applyMetadata(result, preserveSelection: false);
    notifyListeners();
  }

  bool get hasVideo => selected != null;
  bool get showVideo => hasVideo && visible;
  bool isActive(String id) => gameId == id;

  bool _shouldAutoplay(EventVideoStream? stream) =>
      visible &&
      foreground &&
      stream != null &&
      !stream.isAnalysis &&
      stream.source.platform == VideoPlatform.youtube;

  /// Selected-chip dismissals, not camera toggles or metadata changes.
  int get chipDismissals => _chipDismissals;
  int _chipDismissals = 0;

  /// A second tap on a chip just switched to (double tap, or impatience while
  /// the new player loads) must not read as "hide".
  static const _chipSwitchSettle = Duration(milliseconds: 600);
  DateTime? _chipSwitchedAt;

  void activateStream(String id) {
    if (_disposed) return;
    final analysis = streams
        .where((s) => s.id == id && s.isAnalysis)
        .firstOrNull;
    if (analysis != null) {
      select(id);
      return;
    }
    if (showVideo && selected?.id == id) {
      final switchedAt = _chipSwitchedAt;
      if (switchedAt != null &&
          DateTime.now().difference(switchedAt) < _chipSwitchSettle) {
        return;
      }
      _chipDismissals++;
      // Keep the exact selection, mute/language/country and visibility storage.
      toggle();
    } else {
      if (showVideo) _chipSwitchedAt = DateTime.now();
      select(id);
    }
  }

  void _orderSources() {
    // Videos the reader added lead the row, newest first (the order they
    // arrive in), right after "Add Analysis": they added it to watch it. It
    // looks like every other video; only its place says it is theirs.
    final added = [
      for (final stream in _analysisStreams)
        if (isLocalGameVideoId(stream.id)) stream,
    ];
    final analysis =
        [
          for (final stream in _analysisStreams)
            if (!isLocalGameVideoId(stream.id)) stream,
        ]..sort(
          (a, b) => compareAnalysisVideoRanks(
            a.analysisRank,
            b.analysisRank,
            rememberedLanguage,
          ),
        );
    streams = [
      ...added,
      ...(preferAnalysis
          ? [...analysis, ..._broadcastStreams]
          : [..._broadcastStreams, ...analysis]),
    ];
  }

  /// When the game's live broadcasts fold into one "+N" mark beside its
  /// analysis videos: an hour after the game ended. Null never folds them.
  DateTime? _stackFrom;
  bool _stackDue = false;
  Timer? _stackTimer;
  bool _broadcastsExpanded = false;

  /// A finished game's broadcasts are history once analysis exists: they sit
  /// behind one mark, analysis first. With no analysis, or one broadcast,
  /// the row stays as it is so the place never looks empty.
  bool get stacksBroadcasts =>
      _stackDue &&
      preferAnalysis &&
      _analysisStreams.isNotEmpty &&
      _broadcastStreams.length >= 2;

  /// The reader opened the stack for this game.
  bool get broadcastsExpanded => _broadcastsExpanded;

  List<EventVideoStream> get broadcastStreams => _broadcastStreams;

  void setBroadcastStackFrom(DateTime? at) {
    if (at == _stackFrom) return;
    _stackFrom = at;
    _stackTimer?.cancel();
    _stackTimer = null;
    final wait = at?.difference(DateTime.now());
    final due = wait != null && wait <= Duration.zero;
    if (wait != null && !due) {
      // The board does not rebuild on its own when the hour passes.
      _stackTimer = Timer(wait, () {
        if (_disposed || _stackFrom != at) return;
        _stackDue = true;
        notifyListeners();
      });
    }
    if (due == _stackDue) return;
    _stackDue = due;
    notifyListeners();
  }

  void setBroadcastsExpanded(bool value) {
    if (_disposed || _broadcastsExpanded == value) return;
    _broadcastsExpanded = value;
    notifyListeners();
  }

  void setCompleted(bool value) {
    if (preferAnalysis == value) return;
    preferAnalysis = value;
    _orderSources();
    notifyListeners();
  }

  void setAnalysisStreams(List<EventVideoStream> values) {
    String signature(Iterable<EventVideoStream> list) => list
        .map(
          (s) =>
              '${s.identity}:${s.authorAvatarUrl}:${s.analysisRank}:${s.pending}',
        )
        .join('|');
    if (signature(values) == signature(_analysisStreams)) return;
    _analysisStreams = values;
    _orderSources();
    final previous = selected;
    selected =
        preferAnalysis &&
            !_selectionLocked &&
            !playing &&
            !(previous?.isAnalysis == true && playRequested)
        ? streams.firstOrNull
        : streams.where((s) => s.identity == previous?.identity).firstOrNull ??
              streams.firstOrNull;
    if (selected?.identity != previous?.identity) {
      stopPlayback(notify: false);
      final next = selected;
      if (next?.isAnalysis == true) {
        final options = YoutubeVideo.parse(next!.source.url.toString());
        playRequested = options.autoplay && foreground && visible;
        muted = options.muted;
      }
    }
    if (selected != null) revealFlags(notify: false);
    notifyListeners();
  }

  /// Tours that belong to the same event as [tourId]: its categories (Group
  /// A-D, Open/Women). A list can hold games of several of them at once (the
  /// Combined category), and moving from one to the next is browsing the
  /// event, not opening another one.
  Set<String> get eventTourIds => _eventTourIds;
  Set<String> _eventTourIds = const <String>{};

  /// Whether a page showing a game of [id] belongs to the event being watched.
  bool isEventTour(String id) => id == tourId || _eventTourIds.contains(id);

  void openGame({
    required String gameId,
    required String tourId,
    required String roundId,
    Set<String> eventTourIds = const <String>{},
  }) {
    if (this.gameId == gameId &&
        this.tourId == tourId &&
        this.roundId == roundId) {
      // The event's categories can load after the first game opened.
      if (!setEquals(_eventTourIds, eventTourIds)) {
        _eventTourIds = eventTourIds;
        notifyListeners();
      }
      return;
    }
    if (this.gameId != gameId) {
      _broadcastsExpanded = false;
      _analysisStreams = const [];
      streams = _broadcastStreams;
      if (selected?.isAnalysis == true) {
        stopPlayback(notify: false);
        selected = streams.firstOrNull;
      }
    }
    // A sibling category of the same event keeps the stream, like another
    // round does. Both sides must agree, so a stale set never joins two
    // unrelated events.
    final sameEvent =
        this.tourId == tourId ||
        (_eventTourIds.contains(tourId) && eventTourIds.contains(this.tourId));
    final newEvent = !sameEvent;
    final newScope =
        newEvent || this.tourId != tourId || this.roundId != roundId;
    _eventTourIds = eventTourIds;
    if (newEvent) {
      _selectionLocked = false;
      _orderingCountry = effectiveCountry;
      _orderingCountrymen = normalizeVideoCountry(preferredCountry);
      stopPlayback(notify: false);
      streams = const [];
      _broadcastStreams = const [];
      selected = null;
      // Same-event rounds retain the existing player.
      flagsVisible = false;
    }
    this.gameId = gameId;
    this.tourId = tourId;
    this.roundId = roundId;
    if (newScope) {
      _scopeRevision++;
      _ranking.clear();
      _lastMetadata = null;
      _releaseMetadata?.call();
      // Seed synchronously before the host paints its first board frame.
      // The app/list preloader owns this cache, so opening a board does not
      // start over with an empty video action while an HTTP request completes.
      final source = repository;
      final cached = source is EventVideoMetadataCache
          ? source.peek(EventVideoKey(tourId: tourId, roundId: roundId))
          : null;
      if (cached != null) _applyMetadata(cached, preserveSelection: true);
      _releaseMetadata = source is EventVideoMetadataCache && tourId.isNotEmpty
          ? source.retain(EventVideoKey(tourId: tourId, roundId: roundId))
          : null;
      // Resolve the new scope's flags without ever dropping a
      // stream that is already running in this event.
      unawaited(refresh(preserveSelection: true));
    }
    // Browsing the event's games — swipe or the top dropdown, same round or
    // another one — must not interrupt the stream. The page swap can reattach
    // the native view; ask the player to re-assert playback once it settles.
    if (!newEvent && selected != null && (playing || playRequested)) {
      playNudge++;
    }
    notifyListeners();
  }

  /// Moves on from a stream the round now open does not have, to that round's
  /// first one, playing if the last one was. The board never asks for this:
  /// browsing games keeps whatever runs.
  void leaveUnlistedStream() {
    final previous = selected;
    if (_disposed ||
        previous == null ||
        streams.isEmpty ||
        streams.any((stream) => stream.id == previous.id)) {
      return;
    }
    final resume = playing || playRequested;
    selected = streams.first;
    stopPlayback(notify: false);
    playRequested = resume && foreground && visible;
    revealFlags(notify: false);
    notifyListeners();
  }

  Future<void> refresh({bool preserveSelection = false}) async {
    final revision = _scopeRevision;
    if (_disposed ||
        !foreground ||
        repository == null ||
        tourId.isEmpty ||
        !_pending.add(revision)) {
      return;
    }
    try {
      final result = await repository!.fetch(tourId: tourId, roundId: roundId);
      if (_disposed || revision != _scopeRevision) return;
      _applyMetadata(result, preserveSelection: preserveSelection);
      notifyListeners();
    } catch (error) {
      if (_disposed || revision != _scopeRevision) return;
      failed = true;
      if (!preserveSelection &&
          error is VideoMetadataException &&
          error.permanent) {
        _broadcastStreams = const [];
        streams = _analysisStreams;
        selected = streams.firstOrNull;
        stopPlayback(notify: false);
      }
      notifyListeners();
    } finally {
      _pending.remove(revision);
    }
  }

  void _applyMetadata(
    ResolvedEventVideos result, {
    required bool preserveSelection,
  }) {
    _lastMetadata = result;
    final ranked = result.streams
        .where((s) => s.supportsPlatform(VideoClientPlatform.mobile))
        .map((s) => s.withRanking(_ranking.putIfAbsent(s.identity, () => s)))
        .toList();
    _broadcastStreams = prioritizeVideoCountry(
      ranked,
      _orderingCountry,
      countrymen: _orderingCountrymen,
    );
    _orderSources();
    EventVideoStream? find(bool Function(EventVideoStream) predicate) {
      for (final stream in streams) {
        if (predicate(stream)) return stream;
      }
      return null;
    }

    final previous = selected;
    final match = find((s) => s.id == (previous?.id ?? _selections[tourId]));
    if (preserveSelection && previous != null) {
      // Browsing the event's games or rounds (swipe or the top dropdown)
      // never drops a running stream, even when the resolved scope does not
      // list it. Only a new event resets playback; the provider itself shows
      // offline/error states if the stream dies.
      selected = match ?? previous;
    } else {
      selected = match ?? (streams.isEmpty ? null : streams.first);
      if (previous?.identity != selected?.identity) {
        stopPlayback(notify: false);
        // Start the first broadcast. An automatic replacement for a stream
        // that disappeared during a refresh waits for the viewer.
        if (previous == null) playRequested = _shouldAutoplay(selected);
        if (selected != null) revealFlags(notify: false);
      }
    }
    failed = false;
    if (previous == null && selected != null) revealFlags(notify: false);
  }

  void select(String id) {
    final matches = streams.where((s) => s.id == id);
    if (matches.isEmpty) return;
    _selectionLocked = true;
    final next = matches.first;
    if (selected?.identity != next.identity) {
      final continuePlaying = playing;
      selected = next;
      playing = false;
      playRequested = continuePlaying || _shouldAutoplay(next);
      playerRevision++;
    }
    if (next.isAnalysis) {
      playerRevision++;
      final options = YoutubeVideo.parse(next.source.url.toString());
      muted = options.muted;
      playRequested = true;
      revealFlags(notify: false);
      notifyListeners();
      return;
    }
    _selections[tourId] = id;
    rememberedLanguage = next.languageKey;
    final country = normalizeVideoCountry(next.flagCode);
    if (country != null) {
      savedCountry = country;
      final persist = saveCountry;
      if (persist != null) {
        unawaited(persist(country).catchError((Object _) {}));
      }
    }

    final save = saveLanguage;
    if (save != null) {
      unawaited(save(next.languageKey).catchError((Object _) {}));
    }
    revealFlags(notify: false);
    notifyListeners();
  }

  void reportPlayback(bool value, int revision) {
    if (_disposed || revision != playerRevision) return;
    if (playing && !value) playRequested = false;
    playing = value && foreground && showVideo;
    if (playing) _selectionLocked = true;
    // No rebuild: provider state events must not recreate platform views.
  }

  void reportMuted(bool value, int revision) {
    if (_disposed || revision != playerRevision) return;
    muted = value;
    // No rebuild: the next embed document consumes this on load.
  }

  void toggle() {
    visible = !visible;
    final save = saveVisibility;
    if (save != null) {
      unawaited(save(visible).catchError((Object _) {}));
    }
    stopPlayback(notify: false);
    if (visible) {
      playRequested = _shouldAutoplay(selected);
      revealFlags(notify: false);
    }
    notifyListeners();
  }

  void stopPlayback({bool notify = true}) {
    playing = false;
    playRequested = false;
    playerRevision++;
    expanded = false;
    _held = false;
    _resumeOnReturn = false;
    if (notify && !_disposed) notifyListeners();
  }

  /// True when the stream was playing at the moment the board left the
  /// screen, so returning keeps it going instead of dropping the viewer back
  /// to paused.
  bool _resumeOnReturn = false;

  /// The document stays loaded, paused and muted in place, while another page
  /// covers the board. False again as soon as anything replaces the document.
  bool get held => _held;
  bool _held = false;

  /// [hold] leaves the document loaded while the board is out of sight, so
  /// coming back needs no reload. Without it the document is cleared, and a
  /// return loads it again at the provider's live edge.
  void setForeground(
    bool value, {
    bool resumeAfterBackground = false,
    bool hold = false,
  }) {
    if (_disposed || foreground == value) return;
    foreground = value;
    if (!value) {
      // Capture the live state before the document is held or cleared. A
      // stream still starting up counts as playing for the page that covers it.
      final resume = playing || (hold && playRequested);
      if (hold) {
        playing = false;
        playRequested = false;
        _held = true;
      } else {
        stopPlayback(notify: false);
      }
      _resumeOnReturn = resume;
    } else {
      final resume = resumeAfterBackground && _resumeOnReturn && showVideo;
      _resumeOnReturn = false;
      if (_held) {
        _held = false;
      } else {
        // Suspending cleared the native document. Returning must issue a fresh
        // revision even when the same stream and player widget stayed mounted.
        stopPlayback(notify: false);
      }
      playRequested = resume;
      unawaited(refresh());
    }
    notifyListeners();
  }

  /// The player could not hold the document of [revision], or could not wake
  /// it: replace it, still knowing whether the stream was playing.
  void replaceDocument(int revision) {
    if (_disposed || revision != playerRevision) return;
    final request = playRequested, resume = _resumeOnReturn;
    stopPlayback(notify: false);
    playRequested = request;
    _resumeOnReturn = resume;
    notifyListeners();
  }

  void setExpanded(bool value) {
    if (!value) stopPlayback(notify: false);
    expanded = value;
    notifyListeners();
  }

  void revealFlags({bool notify = true}) {
    if (!showVideo || !foreground) return;
    flagsVisible = true;
    if (notify) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    final source = repository;
    if (source is EventVideoMetadataCache) {
      source.removeListener(_onMetadataChanged);
    }
    _releaseMetadata?.call();
    _refreshTimer?.cancel();
    _stackTimer?.cancel();
    repository?.close();
    super.dispose();
  }
}
