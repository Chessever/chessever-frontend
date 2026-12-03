import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../providers/game_video_sources_provider.dart';
import '../../../repository/gamebase/collections/collections_models.dart';
import '../../../repository/gamebase/gamebase_repository.dart';
import '../../../repository/gamebase/youtube_video_search.dart';
import '../../../theme/app_colors.dart';
import '../../../utils/haptic_feedback_service.dart';
import '../../../utils/responsive_helper.dart';
import '../../../utils/youtube_video.dart';
import '../../../widgets/app_snack.dart';
import '../../../widgets/smooth_bottom_sheet.dart';
import '../../my_space/sheets/space_add_sheet.dart'
    show
        SpaceAddToggle,
        SpaceMetricsSheet,
        SpaceSheetDoneButton,
        SpaceSheetSearchField;
import '../../my_space/widgets/space_tile_content.dart' show spaceText;

/// Opens the add-analysis sheet over the board, so the reader never leaves
/// the game. It is My Space's add sheet: a title with Done, the search
/// field, and rows that each add with one tap. Whatever was sent is on the
/// board, marked "In review", when the sheet closes.
Future<void> showGameVideoSubmissionSheet(
  BuildContext context, {
  required String gameId,
  required String pgn,
  required String? videoSourcesPgn,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  var sent = 0;
  await showSmoothBottomSheet<void>(
    context: context,
    maxHeight: MediaQuery.sizeOf(context).height * 0.88,
    builder: (_) => GameVideoSubmissionSheet(
      gameId: gameId,
      pgn: pgn,
      videoSourcesPgn: videoSourcesPgn,
      onSent: () => sent++,
    ),
  );
  if (sent > 0 && messenger != null && messenger.mounted) {
    showAppSnackOn(
      messenger,
      sent == 1
          ? 'Sent for review. You can watch it on this game now.'
          : 'Sent $sent videos for review. You can watch them on this game now.',
      tone: AppSnackTone.success,
    );
  }
}

/// Search YouTube (the game's players and event to start with) or paste a
/// link, then add a video with its row's toggle. Each add is sent for
/// review at once, credited to the video's channel in its own language.
class GameVideoSubmissionSheet extends ConsumerStatefulWidget {
  /// YouTube search is off for now (2026-12-04): the shared YouTube key's
  /// daily search quota is spent by Hermes' streamer live monitor, so every
  /// search failed. The sheet adds pasted links only. Turn back on once
  /// Gamebase has a key of its own (`YOUTUBE_API_KEY`, Coolify).
  @visibleForTesting
  static bool youtubeSearchEnabled = false;

  const GameVideoSubmissionSheet({
    super.key,
    required this.gameId,
    required this.pgn,
    required this.videoSourcesPgn,
    this.onSent,
  });

  final String gameId, pgn;
  final String? videoSourcesPgn;

  /// Told about each video the sheet sent, for the closing snack.
  final VoidCallback? onSent;

  @override
  ConsumerState<GameVideoSubmissionSheet> createState() =>
      _GameVideoSubmissionSheetState();
}

class _GameVideoSubmissionSheetState
    extends ConsumerState<GameVideoSubmissionSheet> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  static const _maxAuthorLength = 80;

  List<YoutubeSearchVideo> _results = const [];
  bool _searching = false;
  int _request = 0;

  /// One line under the field: why an add was refused.
  String? _notice;

  /// Why the last search found nothing to show (search off, a limit).
  String? _searchError;

  /// The words the shown results (or [_searchError]) answer. Once the field
  /// says something else, the sheet asks for the search key instead of
  /// claiming there is nothing.
  String? _searchedFor;

  /// Sent from this sheet, and the one being sent now.
  final _sent = <String>{};
  String? _sending;

  /// The reader's own submissions for this game (any status).
  Set<String> _submitted = const {};

  @override
  void initState() {
    super.initState();
    if (GameVideoSubmissionSheet.youtubeSearchEnabled) _search(fromGame: true);
    _loadSubmitted();
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _loadSubmitted() async {
    try {
      final items = await ref
          .read(gamebaseRepositoryProvider)
          .getOwnGameAnalysisVideos(widget.gameId);
      if (!mounted) return;
      setState(
        () => _submitted = {for (final item in items) ?_videoId(item['url'])},
      );
    } catch (_) {
      /* Only marks rows as added; the server refuses a duplicate anyway. */
    }
  }

  static String? _videoId(Object? url) {
    if (url is! String || url.trim().isEmpty) return null;
    try {
      return YoutubeVideo.parse(url.trim()).id;
    } on FormatException {
      return null;
    }
  }

  /// A pasted YouTube link, as a row of its own.
  YoutubeSearchVideo? get _pasted {
    final id = _videoId(_controller.text);
    if (id == null) return null;
    return YoutubeSearchVideo(
      id: id,
      url: YoutubeVideo.parse(_controller.text.trim()).url.toString(),
      title: 'YouTube video',
      channelTitle: 'Link',
      thumbnailUrl: 'https://i.ytimg.com/vi/$id/mqdefault.jpg',
    );
  }

  Future<void> _search({bool fromGame = false}) async {
    final words = _controller.text.trim();
    if (!fromGame && (words.length < 2 || _pasted != null)) return;
    final request = ++_request;
    setState(() {
      _searching = true;
      _notice = null;
      _searchError = null;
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
        _results = answer.items;
        if (fromGame && _controller.text.isEmpty) {
          _controller.text = answer.query;
        }
        _searchedFor = fromGame ? answer.query.trim() : words;
      });
    } on CollectionsRequestException catch (error) {
      if (!mounted || request != _request) return;
      setState(() {
        _results = const [];
        _searchedFor = words;
        _searchError = switch (error.code) {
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
        _results = const [];
        _searchedFor = words;
        _searchError = _unavailable;
      });
    } finally {
      if (mounted && request == _request) setState(() => _searching = false);
    }
  }

  static const _unavailable =
      "YouTube search isn't available right now. Paste a video's link instead.";

  String get _readerName {
    final metadata = Supabase.instance.client.auth.currentUser?.userMetadata;
    return (metadata?['full_name'] ?? metadata?['name'] ?? '').toString();
  }

  static String _fit(String name) {
    final out = StringBuffer();
    for (final character in name.trim().characters) {
      if (out.length + character.length > _maxAuthorLength) break;
      out.write(character);
    }
    return out.toString();
  }

  Future<void> _send(YoutubeSearchVideo video, {required bool pasted}) async {
    if (_sending != null || _isAdded(video.id)) return;
    // A pasted link names no channel: it is credited to the reader.
    var author = _fit(pasted ? _readerName : video.channelTitle);
    if (author.length < 2) author = _fit(video.channelTitle);
    if (author.length < 2) author = 'ChessEver reader';
    setState(() {
      _sending = video.id;
      _notice = null;
    });
    try {
      await ref
          .read(gamebaseRepositoryProvider)
          .submitGameAnalysisVideo(
            gameId: widget.gameId,
            pgn: widget.pgn,
            url: video.url,
            authorName: author,
            language: video.language ?? '',
          );
      if (!mounted) return;
      HapticFeedbackService.success();
      setState(() => _sent.add(video.id));
      widget.onSent?.call();
      // The board asks again: the video is there, "In review", on close.
      ref.invalidate(gameVideoSourcesProvider);
    } on CollectionsRequestException catch (error) {
      if (mounted) setState(() => _notice = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _notice = "Couldn't send the video. Try again.");
      }
    } finally {
      if (mounted) setState(() => _sending = null);
    }
  }

  bool _isAdded(String id) => _sent.contains(id) || _submitted.contains(id);

  void _close() => Navigator.of(context).maybePop();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final gutter = SpaceMetricsSheet.gutter;
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final attached = ref
        .watch(
          gameVideoSourcesProvider((
            gameId: widget.gameId,
            pgn: widget.videoSourcesPgn,
          )),
        )
        .valueOrNull;
    final onGame = {
      for (final item in [...?attached]) ?_videoId(item['url']),
    };
    final pasted = _pasted;
    final rows = pasted != null ? [pasted] : _results;

    final words = _controller.text.trim();
    final answered = pasted != null || _searching || words == _searchedFor;
    final notice = _notice ?? (answered ? _searchError : null);
    String? note;
    if (notice == null && rows.isEmpty) {
      note = _searching
          ? 'Searching YouTube'
          : words.isEmpty
          ? GameVideoSubmissionSheet.youtubeSearchEnabled
                ? "Search a player, event or channel, or paste a video's link."
                : "Paste a YouTube video's link to add it to this game."
          : !GameVideoSubmissionSheet.youtubeSearchEnabled
          ? 'That is not a YouTube video link.'
          : !answered
          ? 'Tap search on your keyboard to look for “$words”.'
          : 'No videos found';
    }

    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 4.w),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      'Add Analysis',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: spaceText(
                        context,
                        size: 18,
                        line: 24,
                        weight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                SpaceSheetDoneButton(onTap: _close),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(gutter, 4.w, gutter, 0),
            child: SpaceSheetSearchField(
              controller: _controller,
              focusNode: _focus,
              hint: GameVideoSubmissionSheet.youtubeSearchEnabled
                  ? 'Search YouTube or paste a link'
                  : 'Paste a YouTube link',
              maxLength: 300,
              // Each search spends shared YouTube quota: it runs on the
              // search key, not on every pause in typing. A pasted link
              // shows its row at once.
              onChanged: (_) => setState(() => _notice = null),
              onSubmitted: (_) {
                if (GameVideoSubmissionSheet.youtubeSearchEnabled) _search();
              },
              onClear: () {
                _controller.clear();
                setState(() => _notice = null);
                if (!_focus.hasFocus) _focus.requestFocus();
              },
            ),
          ),
          if (notice != null)
            Padding(
              padding: EdgeInsets.fromLTRB(gutter, 8.w, gutter, 0),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  notice,
                  style: spaceText(
                    context,
                    size: 13,
                    line: 18,
                    color: colors.textSecondary,
                  ),
                ),
              ),
            ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.only(top: 8.w, bottom: 16.w),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                if (note != null)
                  Padding(
                    padding: EdgeInsets.fromLTRB(gutter, 12.w, gutter, 12.w),
                    child: Text(
                      note,
                      style: spaceText(
                        context,
                        size: 14,
                        line: 20,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                for (final video in rows)
                  _VideoRow(
                    key: ValueKey('video_add_${video.id}'),
                    video: video,
                    pasted: identical(video, pasted),
                    added: _isAdded(video.id) || onGame.contains(video.id),
                    sending: _sending == video.id,
                    onAdd: () => _send(video, pasted: identical(video, pasted)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A video to add, laid out as My Space's add rows: the thumbnail in the
/// lead column, title and one line of detail, the add toggle at the end.
/// The whole row adds; an added video's row is done.
class _VideoRow extends StatelessWidget {
  const _VideoRow({
    super.key,
    required this.video,
    required this.pasted,
    required this.added,
    required this.sending,
    required this.onAdd,
  });

  final YoutubeSearchVideo video;
  final bool pasted, added, sending;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final gutter = SpaceMetricsSheet.gutter;
    final thumbHeight = SpaceMetricsSheet.lead;
    final duration = video.durationSeconds;
    final meta = pasted
        ? video.url
        : [
            video.channelTitle,
            if (duration != null) _videoLength(duration),
            if (video.viewCount case final views?)
              views == 1 ? '1 view' : '${_compactCount.format(views)} views',
            if (video.publishedAt case final at?) _timeAgo(at, DateTime.now()),
          ].where((part) => part.isNotEmpty).join(' · ');
    void add() {
      if (added || sending) return;
      onAdd();
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: add,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: SpaceMetricsSheet.rowMin),
        child: Padding(
          padding: EdgeInsets.fromLTRB(gutter, 6.w, gutter - 8, 6.w),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6.w),
                child: SizedBox(
                  width: thumbHeight * 16 / 9,
                  height: thumbHeight,
                  child: ColoredBox(
                    color: colors.textPrimary.withValues(alpha: 0.08),
                    child: video.thumbnailUrl == null
                        ? null
                        : CachedNetworkImage(
                            imageUrl: video.thumbnailUrl!,
                            fit: BoxFit.cover,
                            memCacheWidth: 256,
                            fadeInDuration: const Duration(milliseconds: 120),
                            errorWidget: (_, _, _) => const SizedBox(),
                          ),
                  ),
                ),
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      pasted ? 'Add this link' : video.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: spaceText(
                        context,
                        size: 15,
                        line: 20,
                        weight: FontWeight.w600,
                      ),
                    ),
                    if (meta.isNotEmpty)
                      Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: spaceText(
                          context,
                          size: 13,
                          line: 18,
                          color: colors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
              if (sending)
                SizedBox.square(
                  dimension: SpaceMetricsSheet.toggle,
                  child: Center(
                    child: SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.textSecondary,
                        semanticsLabel: 'Sending',
                      ),
                    ),
                  ),
                )
              else
                SpaceAddToggle(
                  added: added,
                  onTap: add,
                  label: added
                      ? '${video.title} is added'
                      : 'Add ${pasted ? 'this link' : video.title}',
                ),
            ],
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
