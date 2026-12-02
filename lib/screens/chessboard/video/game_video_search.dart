import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../repository/gamebase/collections/collections_models.dart';
import '../../../repository/gamebase/gamebase_repository.dart';
import '../../../repository/gamebase/youtube_video_search.dart';

/// YouTube search on the "Video analysis" screen. It searches the game's
/// players and event as soon as it opens; the reader can change the words.
/// Gamebase does the searching and leaves out streams, premieres and Shorts.
class GameVideoSearch extends ConsumerStatefulWidget {
  const GameVideoSearch({
    super.key,
    required this.pgn,
    required this.selectedId,
    required this.attachedIds,
    required this.onPick,
    required this.onPaste,
    this.enabled = true,
  });

  final String pgn;
  final String? selectedId;
  final Set<String> attachedIds;
  final ValueChanged<YoutubeSearchVideo> onPick;
  final VoidCallback onPaste;
  final bool enabled;

  @override
  ConsumerState<GameVideoSearch> createState() => _GameVideoSearchState();
}

class _GameVideoSearchState extends ConsumerState<GameVideoSearch> {
  final _query = TextEditingController();
  final _focus = FocusNode();
  List<YoutubeSearchVideo> _items = const [];
  bool _searching = false;
  bool _searched = false;
  bool _showAll = false;
  String? _error;
  String? _requestedQuery;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _search(fromGame: true);
  }

  Future<void> _search({bool fromGame = false}) async {
    final words = _query.text.trim();
    if (!fromGame && !_canSearch) return;
    _focus.unfocus();
    final request = ++_request;
    setState(() {
      _searching = true;
      _error = null;
      _requestedQuery = fromGame ? null : words;
    });
    try {
      final answer = await ref
          .read(gamebaseRepositoryProvider)
          .searchGameAnalysisVideos(
            query: fromGame ? null : words,
            pgn: widget.pgn,
          );
      if (!mounted || request != _request) return;
      setState(() {
        _items = answer.items;
        if (fromGame && _query.text.isEmpty) _query.text = answer.query;
        _searched = true;
        _showAll = false;
      });
    } on CollectionsRequestException catch (error) {
      if (!mounted || request != _request) return;
      setState(() {
        _searched = true;
        _items = const [];
        _error = switch (error.code) {
          'video_search_query_required' when fromGame => null,
          'video_search_query_required' ||
          'video_search_limit' => error.message,
          'auth_required' => 'Sign in again to search YouTube.',
          _ => _unavailable,
        };
      });
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() {
        _searched = true;
        _items = const [];
        _error = _unavailable;
      });
    } finally {
      if (mounted && request == _request) setState(() => _searching = false);
    }
  }

  bool get _canSearch {
    final words = _query.text.trim();
    return widget.enabled &&
        words.length >= 2 &&
        (!_searching || words != _requestedQuery);
  }

  static const _unavailable = "YouTube search is unavailable right now.";
  static const _initialCount = 5;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final results = _items
        .where((video) => !widget.attachedIds.contains(video.id))
        .toList(growable: false);
    var status = _error;
    if (status == null && _searched && !_searching && results.isEmpty) {
      status = _items.isNotEmpty
          ? 'These videos have already been added or submitted.'
          : _query.text.trim().isEmpty
          ? 'Enter a player, event or channel to search.'
          : 'No videos found. Try a different search.';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _query,
          focusNode: _focus,
          enabled: widget.enabled,
          textInputAction: TextInputAction.search,
          autocorrect: false,
          maxLength: 120,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _search(),
          decoration: InputDecoration(
            labelText: 'Search YouTube',
            hintText: 'Players, event or channel',
            counterText: '',
            suffixIcon: _searching && !_canSearch
                ? const Center(
                    widthFactor: 1,
                    child: SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        semanticsLabel: 'Searching YouTube',
                      ),
                    ),
                  )
                : IconButton(
                    tooltip: 'Search YouTube',
                    onPressed: _canSearch ? () => _search() : null,
                    icon: const Icon(Icons.search_rounded),
                  ),
          ),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            onPressed: widget.enabled ? widget.onPaste : null,
            child: const Text('Use a link'),
          ),
        ),
        if (status != null)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(status, style: TextStyle(color: muted)),
            ),
          ),
        for (final video in _showAll ? results : results.take(_initialCount))
          _GameVideoSearchRow(
            video: video,
            selected: video.id == widget.selectedId,
            onTap: widget.enabled && !_searching
                ? () => widget.onPick(video)
                : null,
          ),
        if (!_showAll && results.length > _initialCount)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: widget.enabled && !_searching
                  ? () => setState(() => _showAll = true)
                  : null,
              child: Text('Show ${results.length - _initialCount} more videos'),
            ),
          ),
      ],
    );
  }

  @override
  void dispose() {
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }
}

/// A result: the thumbnail with its length, then title, channel and age.
class _GameVideoSearchRow extends StatelessWidget {
  const _GameVideoSearchRow({
    required this.video,
    required this.selected,
    required this.onTap,
  });

  final YoutubeSearchVideo video;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = scheme.onSurfaceVariant;
    final duration = video.durationSeconds;
    final details = [
      if (video.viewCount case final count?)
        count == 1 ? '1 view' : '${_compactCount.format(count)} views',
      if (video.publishedAt != null)
        _timeAgo(video.publishedAt!, DateTime.now()),
    ].join(' · ');
    return Semantics(
      button: true,
      enabled: onTap != null,
      selected: selected,
      onTap: onTap,
      label: [
        video.title,
        video.channelTitle,
        if (duration != null) 'Duration ${_videoLength(duration)}',
        details,
      ].where((part) => part.isNotEmpty).join(', '),
      excludeSemantics: true,
      child: Material(
        color: selected
            ? scheme.primary.withValues(alpha: 0.12)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  width: 108,
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ColoredBox(
                            color: scheme.onSurface.withValues(alpha: 0.08),
                          ),
                          if (video.thumbnailUrl != null)
                            CachedNetworkImage(
                              imageUrl: video.thumbnailUrl!,
                              fit: BoxFit.cover,
                              memCacheWidth: 384,
                              fadeInDuration: const Duration(milliseconds: 120),
                              errorWidget: (_, _, _) => const SizedBox(),
                            ),
                          if (duration != null)
                            PositionedDirectional(
                              start: 4,
                              end: 4,
                              bottom: 4,
                              child: Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(
                                        alpha: 0.78,
                                      ),
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 1,
                                      ),
                                      child: Text(
                                        _videoLength(duration),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          fontFeatures: [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        video.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        video.channelTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: muted,
                        ),
                      ),
                      if (details.isNotEmpty)
                        Text(
                          details,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                          ),
                        ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 24,
                  child: selected
                      ? Padding(
                          padding: const EdgeInsetsDirectional.only(start: 4),
                          child: Icon(
                            Icons.check_rounded,
                            size: 20,
                            color: scheme.primary,
                          ),
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "9:41", "1:02:03".
String _videoLength(int seconds) {
  final h = seconds ~/ 3600, m = seconds ~/ 60 % 60, s = seconds % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
}

/// "1.2K", "908K", "3.1M".
final _compactCount = NumberFormat.compact(locale: 'en');

/// "today", "yesterday", "3 days ago", "2 weeks ago", "5 months ago".
String _timeAgo(DateTime then, DateTime now) {
  final days = DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(then.year, then.month, then.day)).inDays;
  if (days <= 0) return 'today';
  if (days == 1) return 'yesterday';
  if (days < 14) return '$days days ago';
  if (days < 60) return '${days ~/ 7} weeks ago';
  if (days < 365) return '${days ~/ 30} months ago';
  final years = days ~/ 365;
  return years == 1 ? '1 year ago' : '$years years ago';
}
