import 'dart:async';
import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../providers/game_video_sources_provider.dart';
import '../../../providers/local_game_videos_provider.dart';
import '../../../repository/gamebase/collections/collections_models.dart';
import '../../../repository/gamebase/gamebase_repository.dart';
import '../../../theme/app_colors.dart';
import '../../../utils/haptic_feedback_service.dart';
import '../../../utils/responsive_helper.dart';
import '../../../utils/youtube_video.dart';
import '../../../widgets/app_button.dart';
import '../../../widgets/app_snack.dart';
import '../../../widgets/smooth_bottom_sheet.dart';
import '../../my_space/sheets/space_add_sheet.dart'
    show SpaceMetricsSheet, SpaceSheetDoneButton, SpaceSheetSearchField;
import '../../my_space/widgets/space_tile_content.dart' show spaceText;

/// Opens the add-video sheet over the board (the reader never leaves the
/// game) and answers the board stream id of the video added, if any.
///
/// The video is on the game on this device at once ([localGameVideosProvider]),
/// shown like every other video, and sent to ChessEver for review
/// (admin.chessever.com); once approved it is on the game for everyone.
Future<String?> showGameVideoSubmissionSheet(
  BuildContext context, {
  required String gameId,
  required String pgn,
  required String? videoSourcesPgn,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final container = ProviderScope.containerOf(context, listen: false);
  return showSmoothBottomSheet<String>(
    context: context,
    builder: (_) => GameVideoSubmissionSheet(
      gameId: gameId,
      pgn: pgn,
      videoSourcesPgn: videoSourcesPgn,
      submit: (video) => _sendForReview(
        container,
        messenger,
        gameId: gameId,
        pgn: pgn,
        video: video,
      ),
    ),
  );
}

/// Sends an added video to Gamebase's review queue. It stays on the game on
/// this device whatever the answer; only a refusal is worth a word.
Future<void> _sendForReview(
  ProviderContainer container,
  ScaffoldMessengerState? messenger, {
  required String gameId,
  required String pgn,
  required LocalGameVideo video,
}) async {
  try {
    await container
        .read(gamebaseRepositoryProvider)
        .submitGameAnalysisVideo(
          gameId: gameId,
          pgn: pgn,
          url: video.url,
          authorName: video.authorName,
          language: '',
        );
    container.invalidate(gameVideoSourcesProvider);
  } catch (error) {
    if (messenger == null || !messenger.mounted) return;
    showAppSnackOn(
      messenger,
      error is CollectionsRequestException
          ? "The video is on this game, but it couldn't be sent to ChessEver: ${error.message}"
          : "The video is on this game, but it couldn't be sent to ChessEver. Add it again later to retry.",
    );
  }
}

/// What YouTube says about a video (oEmbed: no key, no quota).
typedef YoutubeVideoInfo = ({String title, String channel});

/// Reads a video's title and channel; null when YouTube does not answer.
typedef YoutubeVideoInfoReader = Future<YoutubeVideoInfo?> Function(String url);

Future<YoutubeVideoInfo?> readYoutubeVideoInfo(String url) async {
  try {
    final response = await http
        .get(
          Uri.https('www.youtube.com', '/oembed', {
            'url': url,
            'format': 'json',
          }),
        )
        .timeout(const Duration(seconds: 6));
    if (response.statusCode != 200) return null;
    final body = jsonDecode(response.body);
    if (body is! Map) return null;
    final title = '${body['title'] ?? ''}'.trim();
    final channel = '${body['author_name'] ?? ''}'.trim();
    if (title.isEmpty && channel.isEmpty) return null;
    return (title: title, channel: channel);
  } catch (_) {
    return null;
  }
}

/// Paste a YouTube link (a live stream or an analysis of this game), see it,
/// add it: the field with its Paste button, the video's preview, and Add.
class GameVideoSubmissionSheet extends ConsumerStatefulWidget {
  const GameVideoSubmissionSheet({
    super.key,
    required this.gameId,
    required this.pgn,
    required this.videoSourcesPgn,
    required this.submit,
    this.readInfo = readYoutubeVideoInfo,
  });

  final String gameId, pgn;
  final String? videoSourcesPgn;

  /// Sends an added video for review; runs on after the sheet closes.
  final Future<void> Function(LocalGameVideo video) submit;
  final YoutubeVideoInfoReader readInfo;

  @override
  ConsumerState<GameVideoSubmissionSheet> createState() =>
      _GameVideoSubmissionSheetState();
}

class _GameVideoSubmissionSheetState
    extends ConsumerState<GameVideoSubmissionSheet> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  static const _maxAuthorLength = 80;

  YoutubeVideo? _video;
  YoutubeVideoInfo? _info;
  String? _infoFor;
  String? _notice;
  bool _adding = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_read);
  }

  @override
  void dispose() {
    _controller.removeListener(_read);
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _read() {
    final text = _controller.text.trim();
    YoutubeVideo? video;
    if (text.isNotEmpty) {
      try {
        video = YoutubeVideo.parse(text);
      } on FormatException {
        video = null;
      }
    }
    if (video?.id == _video?.id && _notice == null) return;
    setState(() {
      _video = video;
      _notice = null;
    });
    final id = video?.id;
    if (id == null || _infoFor == id) return;
    _infoFor = id;
    _info = null;
    unawaited(
      widget.readInfo(video!.url.toString()).then((info) {
        if (mounted && _infoFor == id) setState(() => _info = info);
      }),
    );
  }

  Future<void> _paste() async {
    HapticFeedbackService.buttonPress();
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (!mounted) return;
    if (text.isEmpty) {
      setState(() => _notice = 'Nothing to paste. Copy a YouTube link first.');
      return;
    }
    _controller.text = text;
    _controller.selection = TextSelection.collapsed(offset: text.length);
  }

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

  Future<void> _add() async {
    if (_adding) return;
    final video = _video;
    if (video == null) {
      setState(
        () => _notice = _controller.text.trim().isEmpty
            ? 'Paste a YouTube link first.'
            : 'That is not a YouTube video link.',
      );
      return;
    }
    _adding = true;
    // Credited to the channel when YouTube names it, else to the reader.
    var author = _fit(_info?.channel ?? '');
    if (author.length < 2) author = _fit(_readerName);
    if (author.length < 2) author = 'YouTube';
    final added = LocalGameVideo(
      youtubeId: video.id,
      url: video.url.toString(),
      authorName: author,
      addedAt: DateTime.now(),
    );
    HapticFeedbackService.success();
    await ref
        .read(localGameVideosProvider.notifier)
        .add(
          localGameVideoKey(gameId: widget.gameId, pgn: widget.videoSourcesPgn),
          added,
        );
    unawaited(widget.submit(added));
    if (mounted) Navigator.of(context).pop(added.toStream()['id'] as String);
  }

  void _close() => Navigator.of(context).maybePop();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final gutter = SpaceMetricsSheet.gutter;
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final video = _video;
    final notice = _notice;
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
                      'Add Video',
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
            padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 8.w),
            child: Text(
              'A YouTube live stream or analysis of this game.',
              style: spaceText(
                context,
                size: 13,
                line: 18,
                color: colors.textSecondary,
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: gutter),
            child: SpaceSheetSearchField(
              controller: _controller,
              focusNode: _focus,
              hint: 'Paste a YouTube link',
              icon: Icons.link_rounded,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.done,
              maxLength: 2048,
              onChanged: (_) {},
              onSubmitted: (_) => _add(),
              onClear: () {
                _controller.clear();
                if (!_focus.hasFocus) _focus.requestFocus();
              },
              trailing: _PasteButton(onTap: _paste),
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
          if (video != null)
            _VideoPreview(
              key: ValueKey('video_preview_${video.id}'),
              id: video.id,
              info: _infoFor == video.id ? _info : null,
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(gutter, 12.w, gutter, 16.w),
            child: AppButton.primary(
              key: const ValueKey('video_add_button'),
              text: 'Add',
              onPressed: _add,
            ),
          ),
        ],
      ),
    );
  }
}

/// "Paste", inside the field's end: a 44pt target, the label in the accent.
class _PasteButton extends StatelessWidget {
  const _PasteButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Paste link',
    excludeSemantics: true,
    onTap: onTap,
    child: GestureDetector(
      key: const ValueKey('video_paste_button'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 56, minHeight: 44),
        child: Padding(
          padding: EdgeInsets.only(left: 8.w, right: 12.w),
          child: Center(
            widthFactor: 1,
            child: Text(
              'Paste',
              style: spaceText(
                context,
                size: 15,
                line: 20,
                weight: FontWeight.w600,
                color: context.colors.accentText,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The pasted video as a row of the sheet: thumbnail, title, channel.
class _VideoPreview extends StatelessWidget {
  const _VideoPreview({super.key, required this.id, required this.info});

  final String id;
  final YoutubeVideoInfo? info;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final gutter = SpaceMetricsSheet.gutter;
    final height = SpaceMetricsSheet.lead;
    final title = info?.title.isNotEmpty == true
        ? info!.title
        : 'YouTube video';
    final channel = info?.channel ?? '';
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: SpaceMetricsSheet.rowMin),
      child: Padding(
        padding: EdgeInsets.fromLTRB(gutter, 10.w, gutter, 0),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6.w),
              child: SizedBox(
                width: height * 16 / 9,
                height: height,
                child: ColoredBox(
                  color: colors.textPrimary.withValues(alpha: 0.08),
                  child: CachedNetworkImage(
                    imageUrl: 'https://i.ytimg.com/vi/$id/mqdefault.jpg',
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
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: spaceText(
                      context,
                      size: 15,
                      line: 20,
                      weight: FontWeight.w600,
                    ),
                  ),
                  if (channel.isNotEmpty)
                    Text(
                      channel,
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
          ],
        ),
      ),
    );
  }
}
