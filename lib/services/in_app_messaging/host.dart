import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chessever2/services/app_package_info.dart';
import 'package:flutter/material.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../screens/for_you/providers/for_you_tab_provider.dart';
import '../../screens/home/widget/bottom_nav_bar.dart';
import '../../widgets/hamburger_menu/hamburger_menu.dart'
    show openChessEverStoreListing;
import '../analytics/analytics_service.dart';
import '../deep_link_service.dart';
import '../editorial_link_service.dart';
import '../launch_prompts.dart';
import 'announcement_strip.dart';
import 'message.dart';
import 'modal.dart';
import 'picture.dart';
import 'surface.dart';

/// One host owns the active account, foreground refresh and dialog lifecycle.
class InAppMessagingHost extends ConsumerStatefulWidget {
  const InAppMessagingHost({
    required this.navigatorKey,
    required this.child,
    this.reduceMotion = false,
    super.key,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;
  final bool reduceMotion;

  @override
  ConsumerState<InAppMessagingHost> createState() => _InAppMessagingHostState();
}

class _InAppMessagingHostState extends ConsumerState<InAppMessagingHost>
    with WidgetsBindingObserver {
  final _client = Supabase.instance.client;
  final _analytics = AnalyticsService.instance;
  late final StreamSubscription<AuthState> _auth;
  late final StreamSubscription<
    ({String name, Map<String, dynamic> properties})
  >
  _events;
  late final Future<PackageInfo> _package;
  late final Future<SharedPreferences> _preferences;
  final _clock = Stopwatch()..start();
  final _sessionSeen = <String>{};
  final _memorySeen = <String>{};
  Timer? _poll;
  Timer? _boundary;
  Timer? _launchRetry;
  DateTime? _serverTime;
  Duration _anchor = Duration.zero;
  DateTime? _nextBoundary;
  Duration? _launchDeadline;
  Duration? _launchStarted;
  bool _launchFetched = false;
  List<InAppMessage> _messages = [];
  final _counted = <(String, String)>{};
  ModalRoute<Uri?>? _dialog;
  InAppMessage? _openMessage;
  String? _account;
  String? _zone;
  String? _visibleStrip;
  String? _pendingStripPublication;
  String? _messagesSignature;
  int _request = 0;
  bool _foreground = false;
  bool _ready = false;
  bool _loaded = false;
  bool _changeQueued = false;

  DateTime get _now =>
      _serverTime?.add(_clock.elapsed - _anchor) ?? DateTime.now().toUtc();

  @override
  void initState() {
    super.initState();
    if (!Platform.isIOS && !Platform.isAndroid) return;
    _package = appPackageInfo();
    _preferences = SharedPreferences.getInstance();
    _account = _client.auth.currentUser?.id;
    _auth = _client.auth.onAuthStateChange.listen((_) => _authChanged());
    _events = _analytics.inAppEvents.listen(_onEvent);
    inAppMessageRoutes.changes.addListener(_changed);
    WidgetsBinding.instance.addObserver(this);
    unawaited(_waitForApp());
  }

  Future<void> _waitForApp() async {
    await DeepLinkService.awaitAppReady();
    if (!mounted) return;
    _ready = true;
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      _resume();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_ready) return;
    if (state == AppLifecycleState.resumed) {
      _resume();
    } else {
      _foreground = false;
      _request++;
      _launchDeadline = null;
      _launchRetry?.cancel();
      _poll?.cancel();
      _boundary?.cancel();
    }
  }

  void _resume() {
    if (_foreground) return;
    _foreground = true;
    _launchStarted = _clock.elapsed;
    _launchDeadline = _launchStarted! + const Duration(seconds: 8);
    _launchFetched = false;
    _poll = Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(_refresh()),
    );
    unawaited(_refresh(refreshZone: true));
    _changed();
  }

  void _authChanged() {
    final next = _client.auth.currentUser?.id;
    if (next == _account) return;
    _account = next;
    _request++;
    _loaded = false;
    _messages = [];
    _messagesSignature = null;
    _nextBoundary = null;
    _visibleStrip = null;
    _pendingStripPublication = null;
    _closeDialog();
    _changed();
    if (_ready && _foreground) unawaited(_refresh(refreshZone: true));
  }

  Future<String?> _deviceZone() async {
    try {
      return (await FlutterTimezone.getLocalTimezone()).identifier;
    } catch (_) {
      return null;
    }
  }

  Future<void> _refresh({bool refreshZone = false}) async {
    final request = ++_request;
    bool current() => mounted && _foreground && request == _request;
    var stateChanged = false;
    try {
      final zone = (refreshZone || _zone == null) ? await _deviceZone() : _zone;
      final package = await _package;
      _stripPreferences = await _preferences;
      if (!current()) return;
      if (zone != _zone) {
        _zone = zone;
        _messages = _messages.where((message) => !message.deviceLocal).toList();
        _messagesSignature = null;
        _changed();
      }
      final data =
          await _client
                  .rpc(
                    'chessever_in_app_messages_v1',
                    params: {
                      'p_platform': Platform.isIOS ? 'ios' : 'android',
                      'p_version': '${package.version}+${package.buildNumber}',
                      'p_zone': zone,
                    },
                  )
                  .timeout(const Duration(seconds: 6))
              as MessageJson;
      if (!current()) return;
      final serverTime = DateTime.parse(data['serverTime'] as String);
      final rawMessages = data['messages'] as List;
      final nextSignature = jsonEncode(rawMessages);
      final nextBoundary = DateTime.tryParse(
        data['nextBoundary'] as String? ?? '',
      );
      final wasLoaded = _loaded;
      final launchPending = _launchDeadline != null && !_launchFetched;
      _serverTime = serverTime;
      _anchor = _clock.elapsed;
      _nextBoundary = nextBoundary;
      _loaded = true;
      _launchFetched = true;
      if (!wasLoaded || nextSignature != _messagesSignature) {
        _messages = rawMessages
            .cast<MessageJson>()
            .map(InAppMessage.fromJson)
            .toList();
        _messagesSignature = nextSignature;
        stateChanged = true;
      } else if (launchPending) {
        stateChanged = true;
      }
    } catch (_) {
      // A cached publication can expire offline. Retry on the foreground poll.
      if (!current()) return;
      if (!_launchFetched) _launchDeadline = null;
    }
    _setBoundaryTimer();
    if (stateChanged) _changed();
  }

  void _setBoundaryTimer() {
    _boundary?.cancel();
    if (!_foreground) return;
    final now = _now;
    final boundary =
        [_nextBoundary, ..._messages.map((message) => message.endsAt)]
            .whereType<DateTime>()
            .where((date) => date.isAfter(now))
            .fold<DateTime?>(
              null,
              (earliest, date) =>
                  earliest == null || date.isBefore(earliest) ? date : earliest,
            );
    if (boundary == null) return;
    _boundary = Timer(boundary.difference(now), () {
      _setBoundaryTimer();
      _changed();
      unawaited(_refresh());
    });
  }

  bool get _canShowModal =>
      _foreground &&
      _loaded &&
      inAppMessageRoutes.ordinaryPage &&
      inAppMessageRoutes.isPageCurrent &&
      _dialog == null &&
      inAppMessageRoutes.page?.animation?.status == AnimationStatus.completed;

  void _changed() {
    if (_changeQueued || !mounted) return;
    _changeQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _changeQueued = false;
      if (!mounted) return;
      final open = _openMessage;
      if (open != null &&
          !_messages.any(
            (item) =>
                item.publication == open.publication && item.activeAt(_now),
          )) {
        _closeDialog();
      }
      setState(() {});
      _maybeLaunch();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _maybeLaunch() {
    final deadline = _launchDeadline;
    if (deadline == null || !_launchFetched) return;
    if (_clock.elapsed > deadline) {
      _launchDeadline = null;
      return;
    }
    if (!_canShowModal) {
      _launchRetry?.cancel();
      _launchRetry = Timer(const Duration(milliseconds: 150), _maybeLaunch);
      return;
    }
    _launchDeadline = null;
    final launchAt = _now.subtract(_clock.elapsed - _launchStarted!);
    unawaited(
      _present(
        InAppMessageKind.launch,
        (message) => message.activeAt(launchAt),
      ),
    );
  }

  void _onEvent(({String name, Map<String, dynamic> properties}) event) {
    if (!_canShowModal || event.name.startsWith('In-app Message ')) return;
    final eventAt = _now;
    unawaited(
      _present(
        InAppMessageKind.event,
        (message) =>
            message.activeAt(eventAt) &&
            message.matches(event.name, event.properties),
      ),
    );
  }

  String _key(InAppMessage message) =>
      'in_app_message.${_account ?? 'guest'}.${message.publication}';

  /// A picture fills the screen, so it opens only on Home, when the reader is
  /// not on the way to somewhere else, and once a day at most. What it misses
  /// waits for the next launch. "Each time they open the app" is how the
  /// admin panel tries an ad on one phone, so the day does not hold it back.
  bool _mayShowPicture(InAppMessage message, SharedPreferences preferences) {
    final navigator = widget.navigatorKey.currentContext;
    return navigator != null &&
        inAppMessageRoutes.page?.settings.name == '/home_screen' &&
        !inAppMessageRoutes.hadSignIn &&
        !DeepLinkService.instance.mayBeOpening &&
        View.of(navigator).viewInsets.bottom == 0 &&
        (message.frequency == InAppMessageFrequency.session ||
            !FullScreenAds.hadOneToday(preferences));
  }

  bool _seen(InAppMessage message, SharedPreferences preferences) {
    final key = _key(message);
    return switch (message.frequency) {
      InAppMessageFrequency.publication =>
        _memorySeen.contains(key) || preferences.getBool(key) == true,
      InAppMessageFrequency.session => _sessionSeen.contains(key),
      InAppMessageFrequency.every => false,
    };
  }

  Future<void> _remember(String key) async {
    _memorySeen.add(key);
    try {
      await (await _preferences).setBool(key, true);
    } catch (_) {
      // The in-memory receipt still prevents repeats in this process.
    }
  }

  Future<void> _present(
    InAppMessageKind kind,
    bool Function(InAppMessage) matches,
  ) async {
    final account = _account;
    final preferences = await _preferences;
    final navigator = widget.navigatorKey.currentState;
    if (!mounted ||
        !_canShowModal ||
        navigator == null ||
        account != _account) {
      return;
    }
    final message = selectInAppMessage(
      _messages,
      kind,
      _now,
      (item) =>
          !_seen(item, preferences) &&
          matches(item) &&
          (item.picture == null || _mayShowPicture(item, preferences)),
    );
    if (message == null) return;
    final picture = message.picture;
    if (picture != null) {
      final section = ref.read(selectedBottomNavBarItemProvider);
      final loaded = await loadInAppPicture(navigator.context, picture);
      // The reader may have moved on while it loaded.
      if (!loaded ||
          !mounted ||
          !navigator.mounted ||
          !_canShowModal ||
          account != _account ||
          section != ref.read(selectedBottomNavBarItemProvider) ||
          !message.activeAt(_now) ||
          !_mayShowPicture(message, preferences)) {
        return;
      }
    }
    var completed = false;
    void onAction(BuildContext context, Uri? uri) {
      if (_dialog?.isCurrent != true || !message.activeAt(_now)) return;
      completed = true;
      _log(uri == null ? 'Dismissed' : 'CTA Tapped', message);
      if (uri != null && message.untilTapped) {
        unawaited(_remember(_key(message)));
      }
      Navigator.of(context).pop(uri);
    }

    final route = picture == null
        ? inAppMessageDialogRoute(
            context: navigator.context,
            message: message,
            onAction: onAction,
          )
        : inAppPictureRoute(
            context: navigator.context,
            picture: picture,
            onAction: onAction,
          );
    _dialog = route;
    _openMessage = message;
    final key = _key(message);
    if (picture != null && message.frequency != InAppMessageFrequency.session) {
      unawaited(FullScreenAds.remember(preferences));
    }
    if (message.frequency == InAppMessageFrequency.publication &&
        !(picture != null && message.untilTapped)) {
      unawaited(_remember(key));
    }
    if (message.frequency == InAppMessageFrequency.session) {
      _sessionSeen.add(key);
    }
    _log('Shown', message);
    LaunchPrompts.shown(LaunchPrompt.inAppMessage);
    final destination = await navigator.push(route);
    if (!mounted || _dialog != route) return;
    _dialog = null;
    _openMessage = null;
    if (!completed) _log('Dismissed', message);
    if (destination != null &&
        message.activeAt(_now) &&
        account == _account &&
        navigator.mounted) {
      await _open(navigator.context, destination);
    }
    _changed();
  }

  void _closeDialog() {
    final route = _dialog;
    _dialog = null;
    _openMessage = null;
    if (route != null && route.isActive) route.navigator?.removeRoute(route);
  }

  /// chessever.com/mobile is the website's page with both store buttons. The
  /// app knows which store this phone uses, so it goes straight there.
  Future<void> _open(BuildContext context, Uri destination) =>
      destination.host == 'chessever.com' && destination.path == '/mobile'
      ? openChessEverStoreListing()
      : ref.read(editorialLinkOpenerProvider)(context, destination);

  void _log(String action, InAppMessage message) {
    _analytics.trackEventDetached(
      'In-app Message $action',
      properties: {
        'publication_id': message.publication,
        'message_id': message.id,
        'kind': message.kind.name,
        if (message.picture != null) 'picture': true,
      },
    );
    unawaited(_count(action, message));
  }

  /// The results in the admin panel: how many people saw, tapped or closed a
  /// message. The server counts each person once, so one call a launch is
  /// enough. Without a session there is nobody to count.
  Future<void> _count(String action, InAppMessage message) async {
    if (_account == null) return;
    final counted = switch (action) {
      'Shown' => 'shown',
      'CTA Tapped' => 'tapped',
      _ => 'closed',
    };
    if (!_counted.add(('$_account/${message.publication}', counted))) return;
    try {
      await _client.rpc(
        'chessever_in_app_message_result_v1',
        params: {'p_publication': message.publication, 'p_action': counted},
      );
    } catch (_) {
      // A missed count is not worth a retry.
    }
  }

  String? _screen(WidgetRef watchRef) {
    if (inAppMessageRoutes.page?.settings.name != '/home_screen') {
      return inAppMessageRoutes.screen;
    }
    return switch (watchRef.watch(selectedBottomNavBarItemProvider)) {
      BottomNavBarItem.forYou => switch (watchRef.watch(
        selectedForYouTabProvider,
      )) {
        ForYouTab.mySpace => 'home.my-space',
        ForYouTab.today => 'home.today',
        ForYouTab.discovery => 'home.discovery',
      },
      BottomNavBarItem.tournaments => 'events',
      BottomNavBarItem.botvinnik => 'botvinnik',
      BottomNavBarItem.feed => 'feed',
      BottomNavBarItem.profile => 'profile',
    };
  }

  void _scheduleStripShownSync(InAppMessage? strip) {
    final nextPublication = strip?.publication;
    if (nextPublication == _pendingStripPublication) return;
    _pendingStripPublication = nextPublication;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _pendingStripPublication != nextPublication) return;
      if (_visibleStrip != nextPublication) {
        _visibleStrip = nextPublication;
        if (strip != null) _log('Shown', strip);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!Platform.isIOS && !Platform.isAndroid) {
      return widget.child;
    }
    final hasStrips =
        _ready &&
        _loaded &&
        inAppMessageRoutes.ordinaryPage &&
        _messages.any((m) => m.kind == InAppMessageKind.strip);
    final reduceMotion =
        widget.reduceMotion || MediaQuery.disableAnimationsOf(context);
    // Keep the navigator in the same slot when the strip enters or leaves,
    // and only subscribe to tab providers inside the inner Consumer when
    // strip messages actually exist.
    return Consumer(
      child: widget.child,
      builder: (context, stripRef, navigatorChild) {
        final strip = hasStrips
            ? selectInAppMessage(
                _messages,
                InAppMessageKind.strip,
                _now,
                (item) =>
                    item.appearsOn(_screen(stripRef)) &&
                    !_memorySeen.contains(_key(item)) &&
                    _stripPreferences?.getBool(_key(item)) != true,
              )
            : null;
        _scheduleStripShownSync(strip);
        final removeTop = strip != null;
        return Column(
          children: [
            RepaintBoundary(
              child: AnimatedSize(
                duration: reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                clipBehavior: Clip.hardEdge,
                child: strip == null
                    ? const SizedBox.shrink()
                    : InAppAnnouncementStrip(
                        key: ValueKey(strip.publication),
                        message: strip,
                        reduceMotion: reduceMotion,
                        open: (uri) {
                          final navigator = widget.navigatorKey.currentState;
                          if (navigator == null ||
                              !strip.activeAt(_now) ||
                              !inAppMessageRoutes.isPageCurrent) {
                            return;
                          }
                          _log('CTA Tapped', strip);
                          unawaited(_open(navigator.context, uri));
                        },
                        dismiss: () {
                          if (!inAppMessageRoutes.isPageCurrent) return;
                          _log('Dismissed', strip);
                          unawaited(_remember(_key(strip)));
                          _changed();
                        },
                      ),
              ),
            ),
            Expanded(
              key: const ValueKey('in-app-navigator'),
              child: MediaQuery.removePadding(
                context: context,
                removeTop: removeTop,
                child: Builder(
                  builder: (innerContext) => MediaQuery.removeViewPadding(
                    context: innerContext,
                    removeTop: removeTop,
                    child: navigatorChild!,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  SharedPreferences? _stripPreferences;

  @override
  void dispose() {
    if (Platform.isIOS || Platform.isAndroid) {
      WidgetsBinding.instance.removeObserver(this);
      inAppMessageRoutes.changes.removeListener(_changed);
      unawaited(_events.cancel());
      unawaited(_auth.cancel());
    }
    _boundary?.cancel();
    _launchRetry?.cancel();
    _poll?.cancel();
    super.dispose();
  }
}
