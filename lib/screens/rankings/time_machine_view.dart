import 'dart:async';
import 'dart:convert';

import 'package:chessever2/screens/rankings/rankings_common.dart';
import 'package:chessever2/services/deep_link_service.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Every FIDE list since 1971, month by month: the website's own page, in
/// the app's colours. Its lists are files only a browser is given, so the
/// app cannot read them for a page of its own.
class TimeMachineView extends StatefulWidget {
  const TimeMachineView({super.key, required this.visible});

  /// The tab is the one open. Nothing loads before it first is.
  final bool visible;

  @override
  State<TimeMachineView> createState() => _TimeMachineViewState();
}

class _TimeMachineViewState extends State<TimeMachineView>
    with AutomaticKeepAliveClientMixin {
  static final _lists = Uri.https(
    'chessever.com',
    '/rankings-history/time-machine.html',
  );
  static final _game = Uri.https(
    'chessever.com',
    '/rankings-history/game.html',
  );

  WebViewController? _controller;
  bool _ready = false;
  bool _failed = false;
  bool _canGoBack = false;
  Color? _background;

  @override
  bool get wantKeepAlive => _controller != null;

  @override
  void didUpdateWidget(TimeMachineView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _startOnce();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final background = context.colors.background;
    if (_background == background) return;
    _background = background;
    _startOnce();
    unawaited(_controller?.setBackgroundColor(background));
    unawaited(_dress());
  }

  void _startOnce() {
    if (!widget.visible || _controller != null) return;
    final controller = _controller = WebViewController();
    unawaited(_start(controller));
  }

  Future<void> _start(WebViewController controller) async {
    try {
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setBackgroundColor(_background!);
      await controller.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: _onNavigation,
          onPageFinished: (_) async {
            await _dress();
            final canGoBack = await controller.canGoBack();
            if (!mounted) return;
            setState(() {
              _ready = true;
              _canGoBack = canGoBack;
            });
          },
          onWebResourceError: (error) {
            // -999: a load another one replaced.
            if (error.isForMainFrame == true && error.errorCode != -999) {
              _fail();
            }
          },
        ),
      );
      await controller.loadRequest(_lists);
    } catch (_) {
      _fail();
    }
  }

  void _fail() {
    if (mounted) setState(() => _failed = true);
  }

  void _retry() {
    setState(() {
      _failed = false;
      _ready = false;
    });
    unawaited(
      _controller?.loadRequest(_lists).catchError((Object _) => _fail()),
    );
  }

  /// The page and its game stay here; a player opens in the app, and the
  /// rest (a share to another app) outside it.
  NavigationDecision _onNavigation(NavigationRequest request) {
    final uri = Uri.tryParse(request.url);
    if (!request.isMainFrame) return NavigationDecision.navigate;
    if (uri == null || uri.scheme != 'https') return NavigationDecision.prevent;
    if (uri.host == _lists.host) {
      if (uri.path == _lists.path || uri.path == _game.path) {
        return NavigationDecision.navigate;
      }
      final page = switch (uri.path) {
        '/rankings/time-machine' => _lists,
        '/rankings/game' => _game,
        _ => null,
      };
      if (page != null) {
        unawaited(
          _controller?.loadRequest(
            uri.hasFragment ? page.replace(fragment: uri.fragment) : page,
          ),
        );
      } else if (uri.path.startsWith('/player/')) {
        DeepLinkService.instance.openLinkInPlace(uri);
      }
    } else {
      unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));
    }
    return NavigationDecision.prevent;
  }

  /// The app's theme and colours in place of the page's own.
  Future<void> _dress() async {
    final controller = _controller;
    if (controller == null || !mounted) return;
    final colors = context.colors;
    String css(Color color) =>
        'rgba(${(color.r * 255).round()},${(color.g * 255).round()},'
        '${(color.b * 255).round()},${color.a})';
    final tokens = jsonEncode({
      '--bg': css(colors.background),
      '--card': css(colors.surface),
      '--ink': css(colors.textPrimary),
      '--soft': css(colors.textSecondary),
      // Its cards stand apart by their fill, as the app's do, not by lines.
      '--line': css(colors.surface),
      '--edge': css(colors.surfaceRecessed),
      '--sel': css(colors.surfaceRecessed),
      '--hover': css(colors.surfaceRecessed),
    });
    try {
      await controller.runJavaScript(
        '(()=>{const r=document.documentElement;'
        "r.dataset.theme='${context.isLightTheme ? 'light' : 'dark'}';"
        'for(const [k,v] of Object.entries($tokens))r.style.setProperty(k,v)'
        '})()',
      );
    } catch (_) {
      // The page is already being replaced, and is dressed once it is in.
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final controller = _controller;
    if (_failed) {
      return RankingNote(
        "Couldn't open the Time Machine. Check your connection and try again.",
        action: 'Retry',
        onAction: _retry,
      );
    }
    return PopScope(
      // Back leaves the game for the lists before it leaves the screen.
      canPop: !(widget.visible && _canGoBack),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(controller?.goBack());
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (controller != null)
            Offstage(
              offstage: !_ready,
              child: WebViewWidget(
                controller: controller,
                // Following a player through the years is a sideways drag,
                // not a turn to the next tab.
                gestureRecognizers: {
                  Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
                },
              ),
            ),
          if (!_ready) const Align(child: RankingSpinner()),
        ],
      ),
    );
  }
}
