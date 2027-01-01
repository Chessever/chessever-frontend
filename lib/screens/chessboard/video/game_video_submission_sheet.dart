import 'package:chessever2/utils/own_route.dart';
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
import '../../../repository/gamebase/gamebase_repository.dart';
import '../../../theme/app_colors.dart';
import '../../../utils/haptic_feedback_service.dart';
import '../../../utils/pgn_export_utils.dart';
import '../../../utils/responsive_helper.dart';
import '../../../widgets/app_button.dart';
import '../../../widgets/smooth_bottom_sheet.dart';
import '../../../widgets/svg_widget.dart';
import '../../my_space/sheets/space_add_sheet.dart'
    show SpaceMetricsSheet, SpaceSheetDoneButton, SpaceSheetSearchField;
import '../../my_space/widgets/space_tile_content.dart' show spaceText;
import 'video_stream.dart';

/// Opens the add-video sheet over the board (the reader never leaves the
/// game) and answers the board stream id of the video added, if any.
///
/// The video is on the game on this device at once ([localGameVideosProvider],
/// under [gameKey]), shown like every other video. With [sendForReview] (a
/// game ChessEver provides, [gameVideoSendsForReview]) a YouTube video is
/// stored as still to be sent, and the board sends it to ChessEver for
/// review (admin.chessever.com), quietly, again on a new move or a sign-in
/// if that fails; once approved it is on the game for everyone. A Twitch or
/// Kick stream, and every video on a private game, never leaves the device.
/// The sheet says which, before the reader adds it.
Future<String?> showGameVideoSubmissionSheet(
  BuildContext context, {
  required String gameKey,
  required bool sendForReview,
  String title = 'Add Analysis',
  String about = _aboutGame,
}) => showSmoothBottomSheet<String>(
  context: context,
  builder: (_) => GameVideoSubmissionSheet(
    gameKey: gameKey,
    sendForReview: sendForReview,
    title: title,
    about: about,
  ),
);

const _aboutGame =
    'A live stream or an analysis of this game, from YouTube, Twitch or Kick.';

/// Sends an added video to Gamebase's review queue, silently: it is on the
/// game on this device whatever the answer. Sent (or already there), it is
/// marked sent; otherwise (no account, offline, a live game with no moves
/// yet, a limit) it stays marked unsent and the board tries again on a later
/// visit. Answers whether it was sent.
Future<bool> sendGameVideoForReview(
  ProviderContainer container, {
  required String gameKey,
  required String gameId,
  required String pgn,
  required LocalGameVideo video,
}) async {
  final user = Supabase.instance.client.auth.currentUser;
  if (user == null || user.isAnonymous || pgn.trim().isEmpty) return false;
  try {
    await container
        .read(gamebaseRepositoryProvider)
        .submitGameAnalysisVideo(
          gameId: gameId,
          // The game's moves only: never the reader's own notes and lines.
          pgn: movesOnlyPgn(pgn),
          url: video.url,
          authorName: video.authorName,
          language: '',
        );
  } catch (_) {
    return false;
  }
  await container
      .read(localGameVideosProvider.notifier)
      .setUnsent(gameKey, video.videoId, false);
  container.invalidate(gameVideoSourcesProvider);
  return true;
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

/// Paste a YouTube, Twitch or Kick link (a live stream or an analysis of this
/// game), see it, add it: the field with its Paste button, the video's
/// preview, what happens to it, and Add.
class GameVideoSubmissionSheet extends ConsumerStatefulWidget {
  const GameVideoSubmissionSheet({
    super.key,
    required this.gameKey,
    required this.sendForReview,
    this.title = 'Add Analysis',
    this.about = _aboutGame,
    this.readInfo = readYoutubeVideoInfo,
  });

  /// The sheet's name, and what a link in it is for: a game unless said
  /// otherwise (an event's round).
  final String title, about;

  /// Where the game's added videos are kept ([localGameVideoKeyFor]).
  final String gameKey;

  /// A game ChessEver provides: the video is stored as still to be sent,
  /// and the board sends it. False for a private game: it stays here.
  final bool sendForReview;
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

  VideoSource? _video;
  YoutubeVideoInfo? _info;
  String? _infoFor;
  Future<YoutubeVideoInfo?>? _infoReading;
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

  static String? _idOf(VideoSource? video) =>
      video == null ? null : localVideoIdOf(video);

  void _read() {
    // A link, share text around one, or a link with no scheme.
    final video = videoLinkIn(_controller.text);
    if (_idOf(video) == _idOf(_video) && _notice == null) return;
    setState(() {
      _video = video;
      _notice = null;
    });
    // YouTube names a video and its channel; a Twitch or Kick link already
    // names its channel.
    if (video == null || video.platform != VideoPlatform.youtube) return;
    final id = video.id;
    if (_infoFor == id) return;
    _infoFor = id;
    _info = null;
    final reading = _infoReading = widget.readInfo(video.url.toString());
    unawaited(
      reading.then((info) {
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
      setState(() => _notice = 'Nothing to paste. Copy a video link first.');
      return;
    }
    _controller.text = text;
    _controller.selection = TextSelection.collapsed(offset: text.length);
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
            ? 'Paste a video link first.'
            : 'That is not a YouTube, Twitch or Kick link.',
      );
      return;
    }
    setState(() => _adding = true);
    try {
      // Credited to the channel, as YouTube names it: wait for YouTube's
      // answer if it is still on its way (it gives up after six seconds).
      final youtube = video.platform == VideoPlatform.youtube;
      var info = youtube && _infoFor == video.id ? _info : null;
      final reading = _infoReading;
      if (youtube && info == null && _infoFor == video.id && reading != null) {
        info = await reading;
        if (!mounted) return;
      }
      // A Twitch or Kick stream is its channel.
      var author = _fit(youtube ? info?.channel ?? '' : video.id);
      if (author.length < 2) author = video.providerName;
      final added = LocalGameVideo(
        videoId: localVideoIdOf(video),
        url: video.url.toString(),
        authorName: author,
        addedAt: DateTime.now(),
        // ChessEver's review takes YouTube only.
        unsent: widget.sendForReview && youtube,
      );
      HapticFeedbackService.success();
      await ref
          .read(localGameVideosProvider.notifier)
          .add(widget.gameKey, added);
      if (mounted) popOwnRoute(context, added.toStream()['id'] as String);
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  void _close() => Navigator.of(context).maybePop();

  /// What happens to the video, said before the reader adds it.
  String _whereItGoes(VideoSource? video) {
    if (!widget.sendForReview) {
      return 'It stays on this device only: nothing is sent to ChessEver.';
    }
    if (video != null && video.platform != VideoPlatform.youtube) {
      return 'It is on this game for you right away, on this device only.';
    }
    return 'It is on this game for you right away. ChessEver reviews it too, '
        'and once approved everyone watching this game sees it.';
  }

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
                      widget.title,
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
              widget.about,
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
              hint: 'Paste a video link',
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
              video: video,
              info: _infoFor == video.id ? _info : null,
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(gutter, 12.w, gutter, 0),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _whereItGoes(video),
                key: const ValueKey('video_where_it_goes'),
                style: spaceText(
                  context,
                  size: 13,
                  line: 18,
                  color: colors.textSecondary,
                ),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(gutter, 12.w, gutter, 16.w),
            child: AppButton.primary(
              key: const ValueKey('video_add_button'),
              text: 'Add',
              // Waiting for YouTube to name the channel.
              isLoading: _adding,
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

/// The pasted video as a row of the sheet: thumbnail, title, channel. A
/// Twitch or Kick stream shows its channel, and Twitch's live picture when
/// the channel is live.
class _VideoPreview extends StatelessWidget {
  const _VideoPreview({super.key, required this.video, required this.info});

  final VideoSource video;
  final YoutubeVideoInfo? info;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final gutter = SpaceMetricsSheet.gutter;
    final height = SpaceMetricsSheet.lead;
    final youtube = video.platform == VideoPlatform.youtube;
    final title = youtube
        ? (info?.title.isNotEmpty == true ? info!.title : 'YouTube video')
        : '${video.providerName} live stream';
    final channel = youtube ? info?.channel ?? '' : video.id;
    final mark = switch (video.platform) {
      VideoPlatform.twitch => SvgWidget(
        'assets/svgs/brand_twitch.svg',
        width: height * .5,
        height: height * .5,
        colorFilter: ColorFilter.mode(colors.textSecondary, BlendMode.srcIn),
      ),
      _ => Icon(
        Icons.live_tv_outlined,
        size: height * .5,
        color: colors.textSecondary,
      ),
    };
    final picture = switch (video.platform) {
      VideoPlatform.youtube =>
        'https://i.ytimg.com/vi/${video.id}/mqdefault.jpg',
      VideoPlatform.twitch =>
        'https://static-cdn.jtvnw.net/previews-ttv/live_user_${video.id}-320x180.jpg',
      VideoPlatform.kick => null,
    };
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
                  child: picture == null
                      ? Center(child: mark)
                      : CachedNetworkImage(
                          imageUrl: picture,
                          fit: BoxFit.cover,
                          memCacheWidth: 256,
                          fadeInDuration: const Duration(milliseconds: 120),
                          errorWidget: (_, _, _) =>
                              youtube ? const SizedBox() : Center(child: mark),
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
