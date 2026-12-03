import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../screens/for_you/providers/for_you_tab_provider.dart';
import '../../screens/home/widget/bottom_nav_bar.dart';
import '../analytics/analytics_service.dart';
import '../deep_link_service.dart';
import '../editorial_link_service.dart';
import 'message.dart';
import 'surface.dart';

/// One host owns the active account, foreground refresh and dialog lifecycle.
class InAppMessagingHost extends ConsumerStatefulWidget {
  const InAppMessagingHost({
    required this.navigatorKey,
    required this.child,
    super.key,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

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
  DialogRoute<Uri?>? _dialog;
  InAppMessage? _openMessage;
  String? _account;
  String? _zone;
  String? _visibleStrip;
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
    _package = PackageInfo.fromPlatform();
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
    unawaited(_refresh());
    _changed();
  }

  void _authChanged() {
    final next = _client.auth.currentUser?.id;
    if (next == _account) return;
    _account = next;
    _request++;
    _loaded = false;
    _messages = [];
    _nextBoundary = null;
    _visibleStrip = null;
    _closeDialog();
    _changed();
    if (_ready && _foreground) unawaited(_refresh());
  }

  Future<String?> _deviceZone() async {
    try {
      return (await FlutterTimezone.getLocalTimezone()).identifier;
    } catch (_) {
      return null;
    }
  }

  Future<void> _refresh() async {
    final request = ++_request;
    bool current() => mounted && _foreground && request == _request;
    try {
      final zone = await _deviceZone();
      final package = await _package;
      _stripPreferences = await _preferences;
      if (!current()) return;
      if (zone != _zone) {
        _zone = zone;
        _messages = _messages.where((message) => !message.deviceLocal).toList();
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
      final messages = (data['messages'] as List)
          .cast<MessageJson>()
          .map(InAppMessage.fromJson)
          .toList();
      _serverTime = serverTime;
      _anchor = _clock.elapsed;
      _nextBoundary = DateTime.tryParse(data['nextBoundary'] as String? ?? '');
      _messages = messages;
      _loaded = true;
      _launchFetched = true;
    } catch (_) {
      // A cached publication can expire offline. Retry on the foreground poll.
      if (!current()) return;
      if (!_launchFetched) _launchDeadline = null;
    }
    _setBoundaryTimer();
    _changed();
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
      (item) => !_seen(item, preferences) && matches(item),
    );
    if (message == null) return;
    var completed = false;
    final route = DialogRoute<Uri?>(
      context: navigator.context,
      builder: (context) => _MessageDialog(
        message: message,
        complete: (uri) {
          if (_dialog?.isCurrent != true || !message.activeAt(_now)) return;
          completed = true;
          _log(uri == null ? 'Dismissed' : 'CTA Tapped', message);
          Navigator.of(context).pop(uri);
        },
      ),
    );
    _dialog = route;
    _openMessage = message;
    final key = _key(message);
    if (message.frequency == InAppMessageFrequency.publication) {
      unawaited(_remember(key));
    }
    if (message.frequency == InAppMessageFrequency.session) {
      _sessionSeen.add(key);
    }
    _log('Shown', message);
    final destination = await navigator.push(route);
    if (!mounted || _dialog != route) return;
    _dialog = null;
    _openMessage = null;
    if (!completed) _log('Dismissed', message);
    if (destination != null &&
        message.activeAt(_now) &&
        account == _account &&
        navigator.mounted) {
      await ref.read(editorialLinkOpenerProvider)(
        navigator.context,
        destination,
      );
    }
    _changed();
  }

  void _closeDialog() {
    final route = _dialog;
    _dialog = null;
    _openMessage = null;
    if (route != null && route.isActive) route.navigator?.removeRoute(route);
  }

  void _log(String action, InAppMessage message) =>
      _analytics.trackEventDetached(
        'In-app Message $action',
        properties: {
          'publication_id': message.publication,
          'message_id': message.id,
          'kind': message.kind.name,
        },
      );

  String? _screen() {
    if (inAppMessageRoutes.page?.settings.name != '/home_screen') {
      return inAppMessageRoutes.screen;
    }
    return switch (ref.watch(selectedBottomNavBarItemProvider)) {
      BottomNavBarItem.forYou => switch (ref.watch(selectedForYouTabProvider)) {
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

  @override
  Widget build(BuildContext context) {
    if (!Platform.isIOS && !Platform.isAndroid) {
      return widget.child;
    }
    final screen = _screen();
    final strip = _ready && _loaded && inAppMessageRoutes.ordinaryPage
        ? selectInAppMessage(
            _messages,
            InAppMessageKind.strip,
            _now,
            (item) =>
                item.appearsOn(screen) &&
                !_memorySeen.contains(_key(item)) &&
                _stripPreferences?.getBool(_key(item)) != true,
          )
        : null;
    if (_visibleStrip != strip?.publication) {
      _visibleStrip = strip?.publication;
      if (strip != null) _log('Shown', strip);
    }
    // Keep the navigator in the same slot when the strip enters or leaves.
    return Column(
      children: [
        if (strip != null)
          _AnnouncementStrip(
            message: strip,
            open: (uri) {
              final navigator = widget.navigatorKey.currentState;
              if (navigator == null ||
                  !strip.activeAt(_now) ||
                  !inAppMessageRoutes.isPageCurrent) {
                return;
              }
              _log('CTA Tapped', strip);
              unawaited(
                ref.read(editorialLinkOpenerProvider)(navigator.context, uri),
              );
            },
            dismiss: () {
              if (!inAppMessageRoutes.isPageCurrent) return;
              _log('Dismissed', strip);
              unawaited(_remember(_key(strip)));
              _changed();
            },
          ),
        Expanded(
          key: const ValueKey('in-app-navigator'),
          child: MediaQuery.removePadding(
            context: context,
            removeTop: strip != null,
            child: widget.child,
          ),
        ),
      ],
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

class _AnnouncementStrip extends StatelessWidget {
  const _AnnouncementStrip({
    required this.message,
    required this.open,
    required this.dismiss,
  });
  final InAppMessage message;
  final ValueChanged<Uri> open;
  final VoidCallback dismiss;

  @override
  Widget build(BuildContext context) {
    final content = message.content;
    final color = Color(
      0xff000000 |
          int.parse((content['color'] as String).substring(1), radix: 16),
    );
    final textColor = color.computeLuminance() > .179
        ? Colors.black
        : Colors.white;
    return SafeArea(
      bottom: false,
      child: Material(
        color: color,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: (content['height'] as num).toDouble(),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextButton(
                  style: TextButton.styleFrom(foregroundColor: textColor),
                  onPressed: () => open(Uri.parse(content['url'] as String)),
                  child: Text(
                    content['text'] as String,
                    style: const TextStyle(
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
              ),
              Semantics(
                label: 'Dismiss announcement',
                child: IconButton(
                  color: textColor,
                  icon: const Icon(Icons.close),
                  onPressed: dismiss,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MessageDialog extends StatelessWidget {
  const _MessageDialog({required this.message, required this.complete});
  final InAppMessage message;
  final ValueChanged<Uri?> complete;

  @override
  Widget build(BuildContext context) {
    final buttons = (message.content['buttons'] as List).cast<MessageJson>();
    return AlertDialog(
      scrollable: true,
      titlePadding: const EdgeInsetsDirectional.only(top: 4, end: 4),
      title: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: IconButton(
          tooltip: 'Close message',
          icon: const Icon(Icons.close),
          onPressed: () => complete(null),
        ),
      ),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _MessageMarkup(
            nodes: message.content['markup'] as List,
            open: complete,
          ),
          const SizedBox(height: 12),
          for (final button in buttons)
            FilledButton(
              onPressed: () => complete(
                button['action'] == 'close'
                    ? null
                    : Uri.parse(button['url'] as String),
              ),
              child: Text(button['label'] as String),
            ),
        ],
      ),
    );
  }
}

class _MessageMarkup extends StatelessWidget {
  const _MessageMarkup({required this.nodes, required this.open});
  final List<dynamic> nodes;
  final ValueChanged<Uri> open;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final base = theme.bodyMedium ?? const TextStyle();
    final spans = <InlineSpan>[];
    void newline() {
      if (spans.isNotEmpty && spans.last is! WidgetSpan) {
        spans.add(const TextSpan(text: '\n'));
      }
    }

    void append(List<dynamic> nodes, TextStyle style, {bool ordered = false}) {
      var item = 0;
      for (final node in nodes) {
        if (node is String) {
          spans.add(
            TextSpan(
              text: node.replaceAll(RegExp(r'[ \t\r\n]+'), ' '),
              style: style,
            ),
          );
          continue;
        }
        final element = node as MessageJson;
        final children = element['children'] as List;
        final tag = element['tag'] as String;
        switch (tag) {
          case 'br':
            spans.add(const TextSpan(text: '\n'));
          case 'a':
            spans.add(
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: TextButton(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  onPressed: () => open(Uri.parse(element['url'] as String)),
                  child: Text(
                    _plainText(children),
                    style: style.copyWith(decoration: TextDecoration.underline),
                  ),
                ),
              ),
            );
          case 'strong' || 'b':
            append(children, style.copyWith(fontWeight: FontWeight.bold));
          case 'em' || 'i':
            append(children, style.copyWith(fontStyle: FontStyle.italic));
          case 'ul' || 'ol':
            append(children, style, ordered: tag == 'ol');
          case 'li':
            newline();
            spans.add(
              TextSpan(text: ordered ? '${++item}. ' : '• ', style: style),
            );
            append(children, style);
          case 'p':
            newline();
            append(children, style);
          default:
            newline();
            append(
              children,
              (tag == 'h1' ? theme.headlineSmall : theme.titleMedium) ?? style,
            );
        }
      }
    }

    append(nodes, base);
    return Text.rich(TextSpan(children: spans));
  }

  String _plainText(List<dynamic> nodes) => nodes
      .map(
        (node) => node is String
            ? node
            : _plainText((node as MessageJson)['children'] as List),
      )
      .join();
}
