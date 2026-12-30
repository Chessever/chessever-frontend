import 'package:hooks_riverpod/hooks_riverpod.dart';
import '../../../repository/gamebase/gamebase_repository.dart';
import '../../../providers/game_video_sources_provider.dart';
import '../../../providers/local_game_videos_provider.dart';
import '../../../widgets/app_snack.dart';
import 'dart:math' as math;
import 'package:country_flags/country_flags.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/tablet_safe_menu.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:chessever2/repository/local_storage/local_storage_repository.dart'
    show SharedPreferencesService;
import 'package:chessever2/services/pip_service.dart';
import 'video_metadata_cache.dart';
import 'video_player.dart';
import 'video_repository.dart';
import 'video_session.dart';
import 'video_stream.dart';

class EventVideoScope extends InheritedNotifier<EventVideoSession> {
  const EventVideoScope({
    super.key,
    required EventVideoSession session,
    required this.player,
    this.onVideoInteraction,
    required super.child,
  }) : super(notifier: session);
  final EventVideoPlayer? player;
  final VoidCallback? onVideoInteraction;
  EventVideoSession get session => notifier!;

  /// Rebuilds the caller on every session change (flags, metadata
  /// polls, foreground flips). Only the video's own small widgets use this;
  /// the board reads [EventVideoLayoutScope] instead.
  static EventVideoScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EventVideoScope>();

  /// The session for callbacks, without subscribing the caller to it.
  static EventVideoSession? sessionOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<EventVideoScope>()?.session;
}

/// The only session facts the board layout reacts to.
///
/// Game pages carry the board, notation and explorer, and three of them are
/// alive at once. Depending on the session itself rebuilt all three on every
/// metadata poll, flag selection and route change, even with video hidden. This
/// snapshot compares by value, so those events rebuild nothing on the board,
/// and an event without streams (or with video hidden) never changes it.
@immutable
class EventVideoLayout {
  const EventVideoLayout({
    required this.hasVideo,
    required this.visible,
    required this.gameId,
    required this.tourId,
    this.eventTourIds = const <String>{},
  });

  factory EventVideoLayout.of(EventVideoSession session) {
    final hasVideo = session.hasVideo;
    final showVideo = session.showVideo;
    return EventVideoLayout(
      hasVideo: hasVideo,
      visible: hasVideo && session.visible,
      // Irrelevant facts are blanked so they cannot trigger a rebuild.
      gameId: hasVideo ? session.gameId : '',
      tourId: showVideo ? session.tourId : '',
      eventTourIds: showVideo ? session.eventTourIds : const <String>{},
    );
  }

  final bool hasVideo, visible;
  final String gameId, tourId;

  /// The other categories of the event being watched. Their pages use the
  /// watch layout too, so a list spanning several categories (Combined) does
  /// not swap layouts between neighbouring games.
  final Set<String> eventTourIds;

  bool get showVideo => hasVideo && visible;
  bool isActive(String id) => hasVideo && gameId == id;

  /// Whether pages of [tourId] use the watch layout.
  bool watches(String tourId) =>
      showVideo && (this.tourId == tourId || eventTourIds.contains(tourId));

  @override
  bool operator ==(Object other) =>
      other is EventVideoLayout &&
      other.hasVideo == hasVideo &&
      other.visible == visible &&
      other.gameId == gameId &&
      other.tourId == tourId &&
      setEquals(other.eventTourIds, eventTourIds);

  @override
  int get hashCode => Object.hash(
    hasVideo,
    visible,
    gameId,
    tourId,
    Object.hashAllUnordered(eventTourIds),
  );
}

class EventVideoLayoutScope extends InheritedWidget {
  const EventVideoLayoutScope({
    super.key,
    required this.layout,
    required super.child,
  });
  final EventVideoLayout layout;

  static EventVideoLayout? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<EventVideoLayoutScope>()
      ?.layout;

  /// For callbacks: reads the snapshot without subscribing the caller.
  static EventVideoLayout? read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<EventVideoLayoutScope>()?.layout;

  @override
  bool updateShouldNotify(EventVideoLayoutScope oldWidget) =>
      layout != oldWidget.layout;
}

class EventVideoHost extends StatefulWidget {
  const EventVideoHost({
    super.key,
    required this.gameId,
    required this.tourId,
    required this.roundId,
    this.eventTourIds = const <String>{},
    this.analysisStreams = const [],
    this.completed = false,
    this.broadcastStackFrom,
    required this.child,
    this.session,
    this.player,
    this.pageObserver,
    this.preferredCountry,
    this.onVideoInteraction,
    this.metadata,
    this.configuration,
    this.covered = false,
    this.onHidden,
  });
  final String gameId, tourId, roundId;

  /// Tours of the event [tourId] belongs to, itself included. Empty when the
  /// game stands alone.
  final Set<String> eventTourIds;
  final List<EventVideoStream> analysisStreams;
  final bool completed;

  /// When the broadcasts fold behind one mark ([broadcastStackTime]).
  final DateTime? broadcastStackFrom;
  final String? preferredCountry;
  final VoidCallback? onVideoInteraction;
  final Widget child;

  final EventVideoMetadataCache? metadata;
  final EventVideoConfiguration? configuration;

  /// The page has put something else in the player's place: silent in place,
  /// as under another page.
  final bool covered;

  /// Set by a page that shows the stream only when asked (the event's Games
  /// tab), and called when the reader hides it from the flags. [child] is then
  /// a panel inside the page: it starts shown, never reads or stores the
  /// board's own Show/Hide Video, and fullscreen lies over the whole page.
  final VoidCallback? onHidden;

  /// Injectable ownership boundary for tests; otherwise uses app-owned metadata.
  final EventVideoSession? session;
  final EventVideoPlayer? player;
  final RouteObserver<PageRoute<dynamic>>? pageObserver;
  @override
  State<EventVideoHost> createState() => EventVideoHostState();
}

class EventVideoHostState extends State<EventVideoHost>
    with WidgetsBindingObserver, RouteAware {
  late final EventVideoSession session;
  EventVideoPlayer? _player;
  bool _routeVisible = true;
  PageRoute<dynamic>? _route;

  bool get _isPanel => widget.onHidden != null;

  /// A panel's way over the whole page. Always up; empty but for fullscreen.
  final _pageOverlay = OverlayPortalController()..show();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route == _route) return;
    widget.pageObserver?.unsubscribe(this);
    _route = route is PageRoute<dynamic> ? route : null;
    if (_route != null) widget.pageObserver?.subscribe(this, _route!);
  }

  // Popup menus and sheets leave the video visible and must not clear it.
  @override
  void didPushNext() => setRouteVisible(false);

  @override
  void didPopNext() => setRouteVisible(true);
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    PipService.instance.addListener(_onPipModeChanged);
    final config = widget.configuration;
    final prefs = SharedPreferencesService.instance.prefsOrNull;
    session =
        widget.session ??
        EventVideoSession(
          repository: widget.metadata,
          savedCountry: prefs?.getString('ce-video-country.v1'),
          visible: _isPanel || (prefs?.getBool('ce-video-visible.v1') ?? true),
          rememberedLanguage: prefs?.getString('ce-video-language.v1'),
          saveVisibility: _isPanel
              ? null
              : (visible) async {
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.setBool('ce-video-visible.v1', visible);
                },
          saveCountry: (country) async {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString('ce-video-country.v1', country);
          },
          saveLanguage: (language) async {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString('ce-video-language.v1', language);
          },
        );
    _player =
        widget.player ??
        (config == null ? null : NativeEventVideoPlayer(config.embedOrigin));
    session.addListener(_synchronize);
    session.setPreferredCountry(widget.preferredCountry);
    // Preferences are initialized during startup; optional storage failures
    // must not postpone stream availability until after the first frame.
    _open();
    session.setCompleted(widget.completed);
    session.setAnalysisStreams(widget.analysisStreams);
    session.setBroadcastStackFrom(widget.broadcastStackFrom);
  }

  void _open() => session.openGame(
    gameId: widget.gameId,
    tourId: widget.tourId,
    roundId: widget.roundId,
    eventTourIds: widget.eventTourIds,
  );
  void _synchronize() {
    _player?.synchronize(session);
    if (!session.visible) widget.onHidden?.call();
  }

  /// Back-press layering: a provider fullscreen overlay consumes the press
  /// before the expanded viewer, the game switcher, or the route itself.
  /// Returns true when an open fullscreen was asked to close.
  bool closeFullscreenIfOpen() {
    if (_player?.fullscreenView == null) return false;
    _player!.closeFullscreen();
    return true;
  }

  @override
  void didUpdateWidget(covariant EventVideoHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    session.setPreferredCountry(widget.preferredCountry);
    _open();
    if (oldWidget.covered != widget.covered) _syncCover();
    session.setCompleted(widget.completed);
    session.setAnalysisStreams(widget.analysisStreams);
    session.setBroadcastStackFrom(widget.broadcastStackFrom);
    if (_isPanel) session.leaveUnlistedStream();
    if (oldWidget.pageObserver != widget.pageObserver) {
      oldWidget.pageObserver?.unsubscribe(this);
      if (_route != null) widget.pageObserver?.subscribe(this, _route!);
    }
  }

  /// `inactive` is a focus loss, not leaving the app: the Android
  /// notification shade, iOS Control Center, a permission dialog. The stream
  /// keeps playing under it, as in the YouTube app. Clearing the document
  /// there turned a peek at the shade into a black player.
  ///
  /// Android picture-in-picture is the exception: the activity stays paused
  /// (`inactive`) for the whole PiP session while the native PiP board covers
  /// the player, so a hidden stream would keep playing its sound. On iOS the
  /// PiP board is a separate window that can stay open over the resumed app,
  /// and leaving the app reports `hidden`/`paused`, so PiP says nothing there.
  bool _appOnScreen(AppLifecycleState? state) =>
      !(defaultTargetPlatform == TargetPlatform.android &&
          PipService.instance.isInPip) &&
      (state == null ||
          state == AppLifecycleState.resumed ||
          state == AppLifecycleState.inactive);

  void _syncForeground(AppLifecycleState? state) => session.setForeground(
    _routeVisible && !widget.covered && _appOnScreen(state),
    // App background/return continues a stream that was live. A return passes
    // through `inactive` before `resumed`, so the flag must hold there too.
    resumeAfterBackground: true,
  );

  void _onPipModeChanged(bool _) {
    if (!mounted) return;
    _syncForeground(WidgetsBinding.instance.lifecycleState);
  }

  /// Another page covers the board, or left it: the stream goes silent in
  /// place and carries on as the reader left it.
  void setRouteVisible(bool value) {
    _routeVisible = value;
    _syncCover();
  }

  void _syncCover() => session.setForeground(
    _routeVisible &&
        !widget.covered &&
        _appOnScreen(WidgetsBinding.instance.lifecycleState),
    resumeAfterBackground: true,
    hold: true,
  );

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      _syncForeground(state);
  @override
  void dispose() {
    PipService.instance.removeListener(_onPipModeChanged);
    widget.pageObserver?.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    session.removeListener(_synchronize);
    _player?.dispose();
    session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => EventVideoScope(
    session: session,
    player: _player,
    onVideoInteraction: widget.onVideoInteraction,
    child: ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        Widget frame(Widget? fullscreen) => _isPanel
            ? OverlayPortal(
                controller: _pageOverlay,
                overlayChildBuilder: (_) =>
                    fullscreen ?? const SizedBox.shrink(),
                child: widget.child,
              )
            : Stack(
                fit: StackFit.expand,
                children: [
                  widget.child,
                  if (session.expanded && session.showVideo)
                    const Positioned.fill(child: _ExpandedEventVideo()),
                  if (fullscreen != null) Positioned.fill(child: fullscreen),
                ],
              );
        final player = _player;
        return EventVideoLayoutScope(
          layout: EventVideoLayout.of(session),
          child: player == null
              ? frame(null)
              : ListenableBuilder(
                  listenable: player,
                  builder: (context, _) => frame(
                    player.fullscreenView == null
                        ? null
                        : _FullscreenVideoOverlay(player: player),
                  ),
                ),
        );
      },
    ),
  );
}

/// Provider-native fullscreen (Android custom view) above the whole route.
/// Back exits fullscreen first; the route's own back handling must consult
/// [EventVideoHostState.closeFullscreenIfOpen] before popping.
class _FullscreenVideoOverlay extends StatelessWidget {
  const _FullscreenVideoOverlay({required this.player});
  final EventVideoPlayer player;
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) player.closeFullscreen();
    },
    child: LayoutBuilder(
      builder: (context, constraints) => RotatedBox(
        key: const ValueKey('native_video_landscape'),
        quarterTurns: constraints.maxHeight > constraints.maxWidth ? 1 : 0,
        child: Material(
          color: Colors.black,
          child: Stack(
            fit: StackFit.expand,
            children: [
              player.fullscreenView ?? const SizedBox.shrink(),
              // A Flutter-side exit: the provider's own chrome may be hidden and
              // back is not obvious, so fullscreen always has a visible way out.
              Positioned(
                top: 8,
                right: 8,
                child: SafeArea(
                  child: IconButton(
                    key: const ValueKey('video_exit_fullscreen'),
                    tooltip: 'Exit fullscreen',
                    onPressed: player.closeFullscreen,
                    icon: const Icon(
                      Icons.fullscreen_exit,
                      color: Colors.white,
                      size: 28,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class EventVideoFlags extends StatefulWidget {
  const EventVideoFlags({super.key, this.leading});

  /// The "Add Analysis" chip: the list's first item, so it scrolls away with
  /// the flags like any one of them.
  final Widget? leading;

  @override
  State<EventVideoFlags> createState() => _EventVideoFlagsState();
}

class _EventVideoFlagsState extends State<EventVideoFlags> {
  final _scroll = ScrollController();

  /// The video the reader added last, which leads the list
  /// ([EventVideoSession]): a new one is scrolled into view beside the
  /// "Add Analysis" chip, where the reader just was.
  String? _newestAdded;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _revealNewestAdded(List<EventVideoStream?> entries) {
    final first = entries.firstOrNull;
    final newest = first != null && isLocalGameVideoId(first.id)
        ? first.id
        : null;
    final previous = _newestAdded;
    _newestAdded = newest;
    if (newest == null || newest == previous) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || _scroll.offset <= 0) return;
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final session = EventVideoScope.maybeOf(context)!.session;
    // Null marks the stack that holds a finished game's live broadcasts.
    final List<EventVideoStream?> entries;
    if (session.stacksBroadcasts) {
      final broadcasts = session.broadcastStreams.toSet();
      entries = [
        ...session.streams.where((s) => !broadcasts.contains(s)),
        null,
        if (session.broadcastsExpanded) ...session.broadcastStreams,
      ];
    } else {
      entries = session.streams;
    }
    _revealNewestAdded(entries);
    final leading = widget.leading;
    final lead = leading == null ? 0 : 1;
    return SizedBox(
      key: const ValueKey('event_video_flags'),
      height: EventVideoFlagSlot.heightFor(context),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        controller: _scroll,
        padding: const EdgeInsetsDirectional.only(start: 8, end: 8),
        itemCount: entries.length + lead,
        separatorBuilder: (_, __) => const SizedBox(width: 4),
        itemBuilder: (context, index) {
          if (leading != null && index == 0) return leading;
          final stream = entries[index - lead];
          if (stream == null) return _BroadcastStack(session: session);
          final selected = session.selected?.id == stream.id;
          // A video the reader added (on this device, or waiting for
          // review) reads exactly like every other one.
          final label = '${stream.displayName} · ${stream.source.providerName}';
          return Semantics(
            selected: selected,
            button: true,
            label: '${stream.languageLabel}: $label',
            hint: selected ? 'Hide video' : 'Switch stream',
            child: Tooltip(
              message: label,
              child: Builder(
                builder: (chip) => InkWell(
                  key: ValueKey('video_stream_${stream.id}'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => session.activateStream(stream.id),
                  onLongPress: stream.authorId == null
                      ? null
                      : () async {
                          // The chip's own box: [context] here is the list's.
                          final box = chip.findRenderObject() as RenderBox?;
                          final overlayBox =
                              Navigator.of(
                                    context,
                                  ).overlay!.context.findRenderObject()
                                  as RenderBox;
                          final at = box == null || !box.attached
                              ? Offset.zero
                              : overlayBox.globalToLocal(
                                  box.localToGlobal(Offset.zero),
                                );
                          // The one glass popup menu, at the chip's corner.
                          final chosen = await showTabletSafeMenu<bool>(
                            context: context,
                            position: RelativeRect.fromRect(
                              at & const Size(1, 1),
                              Offset.zero & overlayBox.size,
                            ),
                            items: [
                              PopupMenuItem(
                                value: true,
                                child: Text(
                                  stream.followed
                                      ? 'Unfollow author'
                                      : 'Follow author',
                                ),
                              ),
                            ],
                          );
                          if (chosen != true) return;
                          try {
                            if (!context.mounted) return;
                            final ref = ProviderScope.containerOf(
                              context,
                              listen: false,
                            );
                            await ref
                                .read(gamebaseRepositoryProvider)
                                .followGameVideoAuthor(
                                  stream.authorId!,
                                  !stream.followed,
                                );
                            ref.invalidate(gameVideoSourcesProvider);
                          } catch (_) {
                            if (context.mounted) {
                              showAppSnack(
                                context,
                                'Sign in to follow authors, then try again.',
                              );
                            }
                          }
                        },
                  child: Container(
                    width: 112,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      color: selected
                          ? Theme.of(
                              context,
                            ).colorScheme.primary.withValues(alpha: .14)
                          : null,
                      border: Border.all(
                        color: selected
                            ? Theme.of(context).colorScheme.primary
                            : Colors.transparent,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (stream.flagCode != null)
                          CountryFlag.fromCountryCode(
                            stream.flagCode!,
                            theme: const ImageTheme(width: 28, height: 20),
                          )
                        else
                          const Icon(Icons.language, size: 20),
                        const SizedBox(height: 3),
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 10, height: 1.5),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// One circle holding a finished game's live broadcasts ("+39"). Tapping it
/// lays them out after it; tapping again folds them back. It never hides the
/// video, so it stays out of the selected-chip dismissals.
class _BroadcastStack extends StatelessWidget {
  const _BroadcastStack({required this.session});
  final EventVideoSession session;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onSurface;
    final count = session.broadcastStreams.length;
    final expanded = session.broadcastsExpanded;
    final selected = session.selected;
    // A broadcast still playing from before the fold is inside the stack.
    final holdsSelection =
        !expanded &&
        selected != null &&
        session.broadcastStreams.any((s) => s.id == selected.id);
    final label = expanded ? 'Show less' : 'Live streams';
    return Semantics(
      button: true,
      selected: holdsSelection,
      expanded: expanded,
      label: expanded ? 'Hide $count live streams' : '$count more live streams',
      excludeSemantics: true,
      child: Tooltip(
        message: expanded ? 'Hide live streams' : 'Show $count live streams',
        child: InkWell(
          key: const ValueKey('video_broadcast_stack'),
          borderRadius: BorderRadius.circular(8),
          onTap: () => session.setBroadcastsExpanded(!expanded),
          child: Container(
            width: 112,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              color: holdsSelection
                  ? theme.colorScheme.primary.withValues(alpha: .14)
                  : null,
              border: Border.all(
                color: holdsSelection
                    ? theme.colorScheme.primary
                    : Colors.transparent,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Laid out in the flags' 20 px row, so this label shares
                // their baseline; the circle reaches 3 px past it each way.
                SizedBox(
                  height: 20,
                  child: OverflowBox(
                    maxHeight: 26,
                    child: Container(
                      key: const ValueKey('video_broadcast_stack_circle'),
                      width: 26,
                      height: 26,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: ink.withValues(alpha: .06),
                        border: Border.all(color: ink.withValues(alpha: .32)),
                      ),
                      // One piece of type in both states: "+39" folded,
                      // "−39" (a minus sign) open. No icon in the circle.
                      child: Text(
                        count > 99
                            ? '99+'
                            : '${expanded ? '\u2212' : '+'}$count',
                        // The circle is fixed; the label below scales.
                        textScaler: TextScaler.noScaling,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: count > 99 ? 8 : 10,
                          fontWeight: FontWeight.w700,
                          height: 1,
                          leadingDistribution: TextLeadingDistribution.even,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: ink,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10, height: 1.5),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Add Analysis" at the head of the stream picker: the flag chips' own box,
/// with the camera-plus where a flag sits and its label on the flags' line.
/// A tap and a long press both open the add-video sheet.
class EventVideoAddChip extends StatelessWidget {
  const EventVideoAddChip({
    super.key,
    required this.onPressed,
    this.label = 'Add Analysis',
  });
  final VoidCallback onPressed;
  final String label;

  @override
  Widget build(BuildContext context) {
    final ink = Theme.of(context).colorScheme.onSurface;
    return Semantics(
      button: true,
      label: '$label video',
      excludeSemantics: true,
      onTap: onPressed,
      onLongPress: onPressed,
      child: SizedBox(
        height: EventVideoFlagSlot.heightFor(context),
        child: Center(
          child: InkWell(
            key: const ValueKey('video_add_analysis'),
            borderRadius: BorderRadius.circular(8),
            onTap: onPressed,
            onLongPress: onPressed,
            child: Container(
              width: 112,
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.transparent),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // In the flags' 20 px row, centred on it like the live
                  // streams circle, so the labels share one baseline.
                  SizedBox(
                    height: 20,
                    child: OverflowBox(
                      maxHeight: 30,
                      // The board bar's camera-plus, at the chip's size.
                      child: Icon(
                        Icons.video_call_outlined,
                        size: 30,
                        color: ink,
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 10, height: 1.5),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class EventVideoFlagSlot extends StatelessWidget {
  const EventVideoFlagSlot({super.key, this.active = true, this.leading});

  final bool active;
  final Widget? leading;
  // Allow room for large system text in the stream picker.
  static double heightFor(BuildContext context) =>
      math.max(56, 32 + MediaQuery.textScalerOf(context).scale(10) * 1.5);

  @override
  Widget build(BuildContext context) {
    final session = EventVideoScope.maybeOf(context)?.session;
    if (session?.showVideo != true || !session!.flagsVisible) {
      return const SizedBox.shrink();
    }
    if (!active) return SizedBox(height: heightFor(context));
    final leading = this.leading;
    return EventVideoFlags(leading: leading);
  }
}

class EventVideoSurface extends StatelessWidget {
  const EventVideoSurface({
    super.key,
    this.expanded = false,
    this.active = true,
  });
  final bool active;
  final bool expanded;
  @override
  Widget build(BuildContext context) {
    final scope = EventVideoScope.maybeOf(context)!;
    final session = scope.session;
    if (!session.showVideo) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final twitch =
            session.selected!.source.platform == VideoPlatform.twitch;
        final height = expanded && constraints.hasBoundedHeight
            ? constraints.maxHeight
            : math.max(twitch ? 300.0 : 200.0, constraints.maxWidth * 9 / 16);
        // Never mount a second native view behind the expanded one.
        if (!active || (session.expanded && !expanded)) {
          return SizedBox(height: height);
        }
        return SizedBox(
          key: const ValueKey('event_video_surface'),
          height: height,
          child: _EventVideoPlayerBox(scope: scope, expanded: expanded),
        );
      },
    );
  }
}

/// The live player box shared by the inline surface and the expanded viewer.
class _EventVideoPlayerBox extends StatefulWidget {
  const _EventVideoPlayerBox({required this.scope, required this.expanded});
  final bool expanded;
  final EventVideoScope scope;
  @override
  State<_EventVideoPlayerBox> createState() => _EventVideoPlayerBoxState();
}

class _EventVideoPlayerBoxState extends State<_EventVideoPlayerBox> {
  /// Observe taps to reveal the stream selector without consuming player
  /// controls or treating seek gestures as taps.
  Offset? _pointerDown;

  static const double _tapSlop = 8;
  @override
  Widget build(BuildContext context) {
    final scope = widget.scope;
    final player = scope.player;
    return ColoredBox(
      color: Colors.black,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (event) {
          _pointerDown = event.position;
          scope.onVideoInteraction?.call();
        },
        onPointerUp: (event) {
          final down = _pointerDown;
          _pointerDown = null;
          if (down == null || (event.position - down).distance > _tapSlop) {
            return;
          }
          scope.session.revealFlags();
        },
        onPointerCancel: (_) => _pointerDown = null,
        child: player == null
            ? const Center(
                child: Text(
                  'Video is not configured',
                  style: TextStyle(color: Colors.white),
                ),
              )
            : ListenableBuilder(
                listenable: player,
                builder: (context, _) => Stack(
                  fit: StackFit.expand,
                  children: [
                    player.buildView(),
                    if (player.failed)
                      ColoredBox(
                        color: Colors.black,
                        child: Center(
                          child: TextButton.icon(
                            onPressed: player.retry,
                            // The player is black in both themes, so
                            // the light theme's deep teal would sink
                            // to ~2.9:1 here; keep the bright accent.
                            style: TextButton.styleFrom(
                              foregroundColor: kPrimaryColor,
                            ),
                            icon: const Icon(Icons.refresh),
                            label: const Text('Video unavailable · Retry'),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
      ),
    );
  }
}

class _ExpandedEventVideo extends StatelessWidget {
  const _ExpandedEventVideo();
  @override
  Widget build(BuildContext context) {
    final session = EventVideoScope.maybeOf(context)!.session;
    return Material(
      color: Colors.black,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => RotatedBox(
            quarterTurns: constraints.maxHeight > constraints.maxWidth ? 1 : 0,
            child: Column(
              children: [
                SizedBox(
                  height: 44,
                  child: Row(
                    children: [
                      IconButton(
                        key: const ValueKey('video_close_expanded'),
                        tooltip: 'Return to game',
                        onPressed: () => session.setExpanded(false),
                        icon: const Icon(Icons.arrow_back, color: Colors.white),
                      ),
                      Expanded(
                        child: Text(
                          session.selected?.label ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                ),
                const EventVideoFlagSlot(),
                Expanded(
                  child:
                      session.selected?.source.platform == VideoPlatform.twitch
                      ? const SingleChildScrollView(
                          child: EventVideoSurface(expanded: true),
                        )
                      : const EventVideoSurface(expanded: true),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Video makes the old pinned phone header too tall. Keep the complete board
/// and player scrollable, with the stream first and the reader's own engine
/// lines under it, followed by the notation/explorer panel at a bounded height.
///
/// Side by side (a tablet, an unfolded phone) the board column carries the
/// notation/explorer panel under the board, filling the rest of the height,
/// and the other column the stream and the engine lines. The panel used to
/// sit under the engine lines in that column's scroll, a fixed 55% tall, so
/// its lower half (where it centres the current move) was below the screen
/// while the space under the board stood empty.
class EventVideoGameLayout extends StatelessWidget {
  const EventVideoGameLayout({
    super.key,
    required this.board,
    required this.engine,
    required this.analysis,
    this.sideBySide = false,
    this.active = true,
    this.maxWidth,
    this.videoFlagsLeading,
  });
  final Widget board, engine, analysis;
  final bool sideBySide, active;
  final double? maxWidth;
  final Widget? videoFlagsLeading;

  /// The least height the notation/explorer panel keeps under the board when
  /// side by side, in a layout [height] tall. The board page caps the board
  /// with it, so the panel never shrinks to a sliver on a short window.
  static double sideBySideAnalysisMinHeight(double height) =>
      math.max(200.0, height * .3);

  /// Gap between the lower player row and the panel under it.
  static const double sideBySideAnalysisGap = 8;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // Each section stays mounted, preserving playback and notation scroll
      // position. The viewport paints only sections intersecting the screen.
      final lower = <Widget>[
        // Keep the player widget stable across board and engine updates.
        if (active) ...[
          SliverToBoxAdapter(
            child: EventVideoFlagSlot(leading: videoFlagsLeading),
          ),
          const SliverToBoxAdapter(
            child: RepaintBoundary(child: EventVideoSurface()),
          ),
        ] else ...const [
          SliverToBoxAdapter(child: EventVideoFlagSlot(active: false)),
          SliverToBoxAdapter(
            child: RepaintBoundary(child: EventVideoSurface(active: false)),
          ),
        ],
        SliverToBoxAdapter(child: RepaintBoundary(child: engine)),
      ];
      if (sideBySide && constraints.hasBoundedHeight) {
        final height = constraints.maxHeight;
        final boardMax = math.max(
          0.0,
          height - sideBySideAnalysisMinHeight(height) - sideBySideAnalysisGap,
        );
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                key: const ValueKey('video_board_column'),
                children: [
                  // The board page caps the board so this never scrolls; the
                  // scroll is only the fallback for very large text.
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: boardMax),
                    child: SingleChildScrollView(child: board),
                  ),
                  const SizedBox(height: sideBySideAnalysisGap),
                  Expanded(child: analysis),
                ],
              ),
            ),
            Expanded(child: CustomScrollView(slivers: lower)),
          ],
        );
      }
      lower.add(
        SliverToBoxAdapter(
          child: SizedBox(
            height: math.max(260, constraints.maxHeight * .55),
            child: analysis,
          ),
        ),
      );
      return Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth ?? double.infinity),
          child: CustomScrollView(
            key: const ValueKey('video_game_scroll'),
            slivers: [
              SliverToBoxAdapter(child: board),
              ...lower,
            ],
          ),
        ),
      );
    },
  );
}
