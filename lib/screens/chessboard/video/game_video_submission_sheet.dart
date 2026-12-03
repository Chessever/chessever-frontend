import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../providers/game_video_sources_provider.dart';
import '../../../theme/app_colors.dart';
import '../../../utils/app_typography.dart';
import '../../../utils/responsive_helper.dart';
import '../../../widgets/smooth_bottom_sheet.dart';
import '../../../repository/gamebase/collections/collections_models.dart';
import '../../../repository/gamebase/gamebase_repository.dart';
import '../../../repository/gamebase/youtube_video_search.dart';
import '../../../utils/youtube_video.dart';
import '../../../widgets/app_snack.dart';
import '../../../widgets/youtube_video_fields.dart';
import 'game_video_search.dart';

/// Opens [GameVideoSubmissionSheet] over the board: the reader never leaves
/// the game to add a video. Same glass sheet as the app's other sheets.
Future<void> showGameVideoSubmissionSheet(
  BuildContext context, {
  required String gameId,
  required String pgn,
  required String? videoSourcesPgn,
}) => showGlassModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  constraints: BoxConstraints(maxWidth: ResponsiveHelper.bottomSheetMaxWidth),
  builder: (sheetContext) => GlassSheet(
    radius: 16.br,
    tone: sheetContext.colors.surface,
    inkSurface: true,
    child: GameVideoSubmissionSheet(
      gameId: gameId,
      pgn: pgn,
      videoSourcesPgn: videoSourcesPgn,
    ),
  ),
);

/// Sends a YouTube analysis of this game for review. The reader searches
/// YouTube here (or pastes a link); the playback settings are the ones
/// collection videos use. The details stay folded until a video is picked,
/// a link is asked for, or a submission is edited.
class GameVideoSubmissionSheet extends ConsumerStatefulWidget {
  const GameVideoSubmissionSheet({
    super.key,
    required this.gameId,
    required this.pgn,
    required this.videoSourcesPgn,
  });
  final String gameId, pgn;
  final String? videoSourcesPgn;

  @override
  ConsumerState<GameVideoSubmissionSheet> createState() =>
      _GameVideoSubmissionSheetState();
}

class _GameVideoSubmissionSheetState
    extends ConsumerState<GameVideoSubmissionSheet> {
  final _form = GlobalKey<FormState>();
  final _details = GlobalKey();
  final _name = TextEditingController();
  final _language = TextEditingController();
  String _url = '';
  YoutubeSearchVideo? _picked;
  bool _busy = false;
  bool _detailsOpen = false;
  String? _error, _editing;
  List<Map<String, dynamic>> _submissions = const [];
  static const _maxAuthorLength = 80;

  @override
  void initState() {
    super.initState();
    _name.text = _defaultAuthorName;
    _load();
  }

  Future<void> _load() async {
    try {
      final items = await ref
          .read(gamebaseRepositoryProvider)
          .getOwnGameAnalysisVideos(widget.gameId);
      if (mounted) setState(() => _submissions = items);
    } catch (_) {
      /* A failed history read never prevents a submission. */
    }
  }

  String get _defaultAuthorName {
    final metadata = Supabase.instance.client.auth.currentUser?.userMetadata;
    return _fitAuthorName(
      (metadata?['full_name'] ?? metadata?['name'] ?? '').toString(),
    );
  }

  static String _fitAuthorName(String name) {
    final result = StringBuffer();
    for (final character in name.trim().characters) {
      if (result.length + character.length > _maxAuthorLength) break;
      result.write(character);
    }
    return result.toString();
  }

  static String? _videoId(Object? url) {
    if (url is! String || url.isEmpty) return null;
    try {
      return YoutubeVideo.parse(url).id;
    } on FormatException {
      return null;
    }
  }

  void _pick(YoutubeSearchVideo video) {
    if (_picked?.id != video.id) {
      setState(() {
        _picked = video;
        _url = video.url;
        _error = null;
        _name.text = _fitAuthorName(video.channelTitle);
        _language.text = video.language ?? '';
      });
    }
    _showDetails();
  }

  void _changeLink(String url) {
    _url = url;
    final picked = _picked;
    if (picked == null || _videoId(url) == picked.id) return;
    setState(() {
      _picked = null;
      if (_name.text == _fitAuthorName(picked.channelTitle)) {
        _name.text = _defaultAuthorName;
      }
      if (_language.text == (picked.language ?? '')) _language.clear();
    });
  }

  void _edit(Map<String, dynamic> item) {
    setState(() {
      _editing = item['id'] as String;
      _picked = null;
      _url = item['url'] as String;
      _name.text = item['authorName'] as String;
      _language.text = item['language'] as String? ?? '';
      _error = null;
    });
    _showDetails();
  }

  void _cancelEdit() => setState(() {
    _editing = null;
    _detailsOpen = false;
    _picked = null;
    _url = '';
    _name.text = _defaultAuthorName;
    _language.clear();
    _error = null;
  });

  Future<void> _showDetails() async {
    FocusScope.of(context).unfocus();
    if (!_detailsOpen) setState(() => _detailsOpen = true);
    await WidgetsBinding.instance.endOfFrame;
    final details = _details.currentContext;
    if (details == null || !details.mounted) return;
    await Scrollable.ensureVisible(
      details,
      alignment: 0.04,
      duration: MediaQuery.disableAnimationsOf(details)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (_url.trim().isEmpty) {
      setState(() => _error = 'Pick a video, or paste its link.');
      return;
    }
    if (!_detailsOpen) {
      // Folded fields still have to pass: open them to show what is wrong.
      setState(() => _detailsOpen = true);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
    }
    if (!_form.currentState!.validate()) {
      _showDetails();
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final sent = await ref
          .read(gamebaseRepositoryProvider)
          .submitGameAnalysisVideo(
            gameId: widget.gameId,
            pgn: widget.pgn,
            url: _url,
            authorName: _name.text.trim(),
            language: _language.text.trim(),
            submissionId: _editing,
          );
      if (!mounted) return;
      // The board asks again, so the reader's video is there when they land.
      ref.invalidate(gameVideoSourcesProvider);
      final messenger = ScaffoldMessenger.of(context);
      showAppSnackOn(
        messenger,
        sent.existing
            ? 'You already sent this video for this game.'
            : 'Sent for review. You can watch it on this game now.',
        tone: AppSnackTone.success,
      );
      Navigator.of(context).pop();
    } on CollectionsRequestException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Could not send the video. Your edits are kept. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final attached = ref
        .watch(
          gameVideoSourcesProvider((
            gameId: widget.gameId,
            pgn: widget.videoSourcesPgn,
          )),
        )
        .valueOrNull;
    final attachedIds = {
      for (final item in [...?attached, ..._submissions])
        ?_videoId(item['url']),
    };
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom;
    // Tall enough for the results, never under the status bar or the
    // keyboard: the board stays in sight above it.
    final height = (media.size.height * 0.85).clamp(
      0.0,
      media.size.height - keyboard - media.padding.top - 24,
    );
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: SizedBox(
        height: height,
        child: Column(
          children: [
            Container(
              margin: EdgeInsets.only(top: 10.h, bottom: 12.h),
              width: 36.w,
              height: 3.h,
              decoration: BoxDecoration(
                color: context.colors.textPrimary.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2.br),
              ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 16.sp),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Add analysis video',
                      style: AppTypography.textMdBold.copyWith(
                        color: context.colors.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: Icon(
                      Icons.close,
                      color: context.colors.textPrimaryMuted,
                      size: 20.ic,
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(16.sp, 4.h, 16.sp, 16.h),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                child: Form(
                  key: _form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'You can watch your video on the board while it’s in review.',
                        style: AppTypography.textSmRegular.copyWith(
                          color: context.colors.textPrimaryMuted,
                        ),
                      ),
                      const SizedBox(height: 12),
                      GameVideoSearch(
                        pgn: widget.pgn,
                        selectedId: _picked?.id,
                        attachedIds: attachedIds,
                        enabled: !_busy,
                        onPick: _pick,
                        onPaste: _showDetails,
                      ),
                      if (_detailsOpen) ..._detailFields(context),
                      if (_submissions.isNotEmpty) ...[
                        const SizedBox(height: 28),
                        Text(
                          'Your submissions',
                          style: AppTypography.textSmMedium.copyWith(
                            color: context.colors.textPrimary,
                          ),
                        ),
                        for (final item in _submissions)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              item['authorName'] as String? ?? 'Video analysis',
                            ),
                            subtitle: Text(
                              '${_statusLabel(item['status'])}'
                              '${item['note'] == null ? '' : ' · ${item['note']}'}',
                            ),
                            trailing: TextButton(
                              onPressed: _busy ? null : () => _edit(item),
                              child: const Text('Edit'),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            // Always in reach, however long the results are.
            SafeArea(
              top: false,
              minimum: EdgeInsets.fromLTRB(16.sp, 8.h, 16.sp, 12.h),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: Text(
                      _busy
                          ? 'Sending…'
                          : _editing == null
                          ? 'Send for review'
                          : 'Resubmit for review',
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

  List<Widget> _detailFields(BuildContext context) => [
    const SizedBox(height: 24),
    Text(
      key: _details,
      _editing == null ? 'Video details' : 'Edit your submission',
      style: AppTypography.textSmMedium.copyWith(
        color: context.colors.textPrimary,
      ),
    ),
    if (_editing != null)
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton(
          onPressed: _busy ? null : _cancelEdit,
          child: const Text('Cancel edit'),
        ),
      ),
    const SizedBox(height: 8),
    YoutubeVideoFields(
      key: ValueKey(_editing),
      value: _url,
      urlLabel: 'YouTube video URL',
      enabled: !_busy,
      onChanged: _changeLink,
    ),
    const SizedBox(height: 16),
    TextFormField(
      controller: _name,
      enabled: !_busy,
      maxLength: _maxAuthorLength,
      decoration: const InputDecoration(labelText: 'Channel or author name'),
      validator: (value) => switch (value?.trim().length ?? 0) {
        < 2 => 'Enter the channel or author name.',
        > _maxAuthorLength => 'Use at most 80 characters.',
        _ => null,
      },
    ),
    const SizedBox(height: 8),
    TextFormField(
      controller: _language,
      enabled: !_busy,
      decoration: const InputDecoration(
        labelText: 'Spoken language (optional)',
        hintText: 'e.g. en or tr',
      ),
      validator: (value) =>
          value == null ||
              value.trim().isEmpty ||
              RegExp(
                r'^[A-Za-z]{2,3}(?:-[A-Za-z0-9]{2,8})*$',
              ).hasMatch(value.trim())
          ? null
          : 'Use a language code such as en or pt-BR.',
    ),
  ];

  static String _statusLabel(Object? status) => switch (status) {
    'pending' => 'Waiting for review',
    'published' => 'Approved',
    'rejected' => 'Needs changes',
    'archived' => 'Removed',
    _ => 'Sent',
  };

  @override
  void dispose() {
    _name.dispose();
    _language.dispose();
    super.dispose();
  }
}
