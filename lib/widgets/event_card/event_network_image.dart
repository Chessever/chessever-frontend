import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart'
    show HttpExceptionWithStatus;

/// An event's picture from the network, wherever one is shown.
///
/// A [CachedNetworkImage] loads once: a download lost to a dropped connection
/// left the card without its picture for as long as it stayed on screen, on
/// Home until the app restarted. This one tries again, after a pause that
/// grows, and at once when the app comes back to the front. Meanwhile it
/// shows [errorWidget], never the loading shimmer again.
class EventNetworkImage extends StatefulWidget {
  const EventNetworkImage({
    super.key,
    required this.imageUrl,
    required this.errorWidget,
    this.placeholder,
    this.memCacheWidth,
    this.alignment = Alignment.center,
    this.fadeInDuration = const Duration(milliseconds: 300),
    this.fadeOutDuration = const Duration(milliseconds: 200),
  });

  final String imageUrl;
  final WidgetBuilder errorWidget;
  final WidgetBuilder? placeholder;
  final int? memCacheWidth;
  final Alignment alignment;
  final Duration fadeInDuration;
  final Duration fadeOutDuration;

  /// The pause before each new try; the last one repeats.
  static const List<Duration> retryDelays = [
    Duration(seconds: 3),
    Duration(seconds: 10),
    Duration(seconds: 30),
    Duration(minutes: 2),
  ];

  /// The server answered and has no such picture: asking again cannot help.
  static bool isGone(Object error) =>
      error is HttpExceptionWithStatus &&
      error.statusCode >= 400 &&
      error.statusCode < 500 &&
      error.statusCode != 408 &&
      error.statusCode != 429;

  @override
  State<EventNetworkImage> createState() => _EventNetworkImageState();
}

class _EventNetworkImageState extends State<EventNetworkImage>
    with WidgetsBindingObserver {
  int _attempt = 0;
  Timer? _retry;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didUpdateWidget(EventNetworkImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl == widget.imageUrl) return;
    _cancelRetry();
    _attempt = 0;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _retry != null) _tryAgain();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelRetry();
    super.dispose();
  }

  void _cancelRetry() {
    _retry?.cancel();
    _retry = null;
  }

  void _failed(Object error) {
    if (!mounted || _retry != null || EventNetworkImage.isGone(error)) return;
    const delays = EventNetworkImage.retryDelays;
    _retry = Timer(
      delays[_attempt < delays.length ? _attempt : delays.length - 1],
      _tryAgain,
    );
  }

  void _tryAgain() {
    _cancelRetry();
    if (mounted) setState(() => _attempt++);
  }

  @override
  Widget build(BuildContext context) {
    final waiting = _attempt == 0 ? widget.placeholder : widget.errorWidget;
    return CachedNetworkImage(
      // A new key is a new download.
      key: ValueKey(_attempt),
      imageUrl: widget.imageUrl,
      fit: BoxFit.cover,
      alignment: widget.alignment,
      memCacheWidth: widget.memCacheWidth,
      fadeInDuration: widget.fadeInDuration,
      fadeOutDuration: widget.fadeOutDuration,
      placeholder: waiting == null ? null : (context, _) => waiting(context),
      errorWidget: (context, _, _) => widget.errorWidget(context),
      errorListener: _failed,
    );
  }
}
