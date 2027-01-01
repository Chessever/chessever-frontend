import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:chessever2/repository/gamebase/memorial_player.dart';
import 'package:chessever2/screens/favorites/story/favorite_story.dart'
    show storyPlace;
import 'package:chessever2/screens/favorites/tabs/favorites_players_tab.dart'
    show playerPhotoProvider;
import 'package:chessever2/screens/standings/performance/performance_look.dart';
import 'package:chessever2/screens/standings/steps/standings_share_picture.dart';
import 'package:chessever2/screens/standings/steps/standings_share_story.dart';
import 'package:chessever2/screens/standings/steps/standings_steps.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/share_card.dart';
import 'package:chessever2/utils/share_poster.dart' show loadSharePhoto;
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/smooth_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Opens the pictures of a table: the podium, the first ten, one country and
/// the reader's players. The same two actions as every share preview: the
/// link, and the picture on screen.
Future<void> showStandingsShareSheet(
  BuildContext context, {
  required StandingsShareStory story,
  required String? shareUrl,
  required String subject,
  required String fileStem,

  /// The reader's country as an ISO2 code.
  required String country,
  StandingsPictureKind start = StandingsPictureKind.podium,
}) => showGlassModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  constraints: BoxConstraints(
    maxWidth: ResponsiveHelper.bottomSheetMaxWidth,
    maxHeight: MediaQuery.sizeOf(context).height * .94,
  ),
  builder: (context) => GlassSheet(
    radius: 16.br,
    tone: context.colors.surface,
    inkSurface: true,
    child: OutlastsDoubleTap(
      child: StandingsShareSheet(
        story: story,
        shareUrl: shareUrl,
        subject: subject,
        fileStem: fileStem,
        country: country,
        start: start,
      ),
    ),
  ),
);

class StandingsShareSheet extends ConsumerStatefulWidget {
  const StandingsShareSheet({
    super.key,
    required this.story,
    required this.shareUrl,
    required this.subject,
    required this.fileStem,
    required this.country,
    required this.start,
  });

  final StandingsShareStory story;
  final String? shareUrl;
  final String subject;
  final String fileStem;
  final String country;
  final StandingsPictureKind start;

  @override
  ConsumerState<StandingsShareSheet> createState() =>
      _StandingsShareSheetState();
}

class _StandingsShareSheetState extends ConsumerState<StandingsShareSheet> {
  late StandingsCountry? _country = widget.story.countryFor(widget.country);
  late final List<StandingsPictureKind> _kinds = [
    if (widget.story.hasPodium) StandingsPictureKind.podium,
    StandingsPictureKind.top,
    if (_country != null) StandingsPictureKind.country,
    if (widget.story.favorites.isNotEmpty) StandingsPictureKind.favorites,
  ];
  late int _at = math.max(0, _kinds.indexOf(widget.start));

  late final Map<StandingsPictureKind, GlobalKey> _chips = {
    for (final kind in _kinds) kind: GlobalKey(),
  };
  PageController? _pages;
  double _fraction = 0;
  bool _choosing = false;
  bool _busy = false;

  /// The podium's photos are large, and so is that of one player alone; the
  /// round faces do with the app's own.
  final Map<StandingsStepRow, ImageProvider> _large = {};
  final Map<StandingsStepRow, ImageProvider> _small = {};
  final Map<(StandingsStepRow, bool), Future<void>> _coming = {};

  StandingsPictureKind get _kind => _kinds[_at];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      // The picture on screen first, its neighbors after it.
      await _photosOf(_kind);
      for (final kind in _kinds) {
        if (mounted) unawaited(_photosOf(kind));
      }
    });
  }

  @override
  void dispose() {
    _pages?.dispose();
    super.dispose();
  }

  Future<void> _photosOf(StandingsPictureKind kind) => Future.wait([
    for (final row in StandingsPicture.photosFor(
      kind,
      widget.story,
      country: _country,
    ))
      _load(row, large: _isLarge(kind)),
  ]);

  bool _isLarge(StandingsPictureKind kind) =>
      StandingsPicture.hasLargePhotos(kind, widget.story, country: _country);

  Future<void> _load(StandingsStepRow row, {required bool large}) =>
      _coming[(row, large)] ??= () async {
        final photo = await loadSharePhoto(context, _urlOf(row), large: large);
        if (photo == null || !mounted) return;
        setState(() => (large ? _large : _small)[row] = photo);
      }();

  Future<String?> _urlOf(StandingsStepRow row) {
    final player = row.player;
    if (player.memorialSourceIdentity?.isNotEmpty ?? false) {
      return Future.value(
        memorialPlayerPhotoUrl(
          playerName: player.name,
          sourceIdentity: player.memorialSourceIdentity,
        ),
      );
    }
    final url = Completer<String?>();
    final asked = ref.listenManual(playerPhotoProvider(player.fideId), (
      _,
      next,
    ) {
      if (url.isCompleted || next.isLoading) return;
      url.complete(next.valueOrNull);
    }, fireImmediately: true);
    return url.future.whenComplete(asked.close);
  }

  StandingsPicture _picture(StandingsPictureKind kind) => StandingsPicture(
    kind: kind,
    story: widget.story,
    photos: _isLarge(kind) ? _large : _small,
    country: _country,
  );

  String _nameOf(StandingsPictureKind kind) => switch (kind) {
    StandingsPictureKind.podium => 'Podium',
    StandingsPictureKind.top =>
      widget.story.table.rows.length >
              StandingsPicture.topOf(widget.story.table)
          ? 'Top ${StandingsPicture.topOf(widget.story.table)}'
          : 'Table',
    StandingsPictureKind.country => _country!.name,
    StandingsPictureKind.favorites =>
      widget.story.favorites.length == 1 ? 'My player' : 'My players',
  };

  void _turnedTo(int index) {
    setState(() => _at = index);
    // A long country name may push the last chip off the edge.
    if (_chips[_kind]?.currentContext case final chip?) {
      Scrollable.ensureVisible(
        chip,
        alignment: .5,
        duration: const Duration(milliseconds: 200),
      );
    }
  }

  void _choose(int index) {
    if (index == _at) {
      if (_kind == StandingsPictureKind.country &&
          widget.story.countries.length > 1) {
        HapticFeedbackService.selection();
        setState(() => _choosing = true);
      }
      return;
    }
    HapticFeedbackService.selection();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages?.jumpToPage(index);
    } else {
      _pages?.animateToPage(
        index,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _setCountry(StandingsCountry country) {
    HapticFeedbackService.selection();
    setState(() {
      _country = country;
      _choosing = false;
    });
    unawaited(_photosOf(StandingsPictureKind.country));
  }

  Future<void> _shareImage() async {
    if (_busy) return;
    setState(() => _busy = true);
    final kind = _kind;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final navigator = Navigator.of(context);
    try {
      await _photosOf(kind);
      if (!mounted) return;
      final bytes = await captureCardPng(
        context,
        width: StandingsPicture.width,
        pixelRatio: 3,
        child: _picture(kind),
      );
      if (bytes == null) throw StateError('The picture came out empty');
      final folder = await getTemporaryDirectory();
      final file = File('${folder.path}/${widget.fileStem}-${kind.name}.png');
      await file.writeAsBytes(bytes);
      // Closed meanwhile, or closing: a pop now would close the event under it.
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      navigator.pop();
      await shareFilesWithText(
        [XFile(file.path, mimeType: 'image/png')],
        text: widget.shareUrl,
        subject: widget.subject,
        sharePositionOrigin: sharePreviewOrigin(),
        telemetryObject: 'standings',
        telemetryPicture: kind.name,
      );
    } catch (error) {
      debugPrint('Failed to share standings: $error');
      if (mounted) setState(() => _busy = false);
      if (messenger != null) {
        showAppSnackOn(
          messenger,
          'Could not share standings. Please try again.',
          tone: AppSnackTone.danger,
        );
      }
    }
  }

  Future<void> _shareLink(String url) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    Navigator.of(context).pop();
    try {
      final shared = await Share.share(
        url,
        subject: widget.subject,
        sharePositionOrigin: sharePreviewOrigin(),
      );
      logContentShared(
        object: 'standings',
        method: 'system_sheet',
        contentKind: 'link',
        status: shared.status,
      );
    } catch (error) {
      debugPrint('Failed to share standings: $error');
      if (messenger != null && messenger.mounted) {
        showAppSnackOn(
          messenger,
          'Could not share standings. Please try again.',
          tone: AppSnackTone.danger,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Visibility(
        visible: !_choosing,
        maintainState: true,
        maintainAnimation: true,
        maintainSize: true,
        child: _pictures(context),
      ),
      if (_choosing) Positioned.fill(child: _countries(context)),
    ],
  );

  Widget _head(String title, {required Widget button}) => Column(
    children: [
      Container(
        margin: EdgeInsets.only(top: 10.h, bottom: 4.h),
        width: 36.w,
        height: 3.h,
        decoration: BoxDecoration(
          color: context.colors.textPrimary.withValues(alpha: .3),
          borderRadius: BorderRadius.circular(2.br),
        ),
      ),
      Padding(
        padding: EdgeInsets.only(left: 20.sp, right: 6.sp),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: AppTypography.textMdBold.copyWith(
                  fontSize: 17.f,
                  color: context.colors.textPrimary,
                ),
              ),
            ),
            button,
          ],
        ),
      ),
    ],
  );

  Widget _pictures(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final foot = MediaQuery.paddingOf(context).bottom + 16.h;
    final url = widget.shareUrl;
    return LayoutBuilder(
      builder: (context, box) {
        // Everything but the picture, so that a short phone shows it whole.
        final rest = 56.sp + 72.sp + 56.sp + foot + 24.h;
        final high = math.min(
          box.maxWidth * .73 * 1.25,
          math.max(200.0, screen.height * .92 - rest),
        );
        final wide = high / 1.25;
        final fraction = math.min(1.0, (wide + 12.sp) / box.maxWidth);
        if (_pages == null || (fraction - _fraction).abs() > .001) {
          _pages?.dispose();
          _fraction = fraction;
          _pages = PageController(viewportFraction: fraction, initialPage: _at);
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _head(
              'Share standings',
              button: IconButton(
                tooltip: 'Close',
                icon: Icon(
                  Icons.close,
                  size: 20.ic,
                  color: context.colors.textPrimaryMuted,
                ),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
            SizedBox(
              height: high,
              child: PageView.builder(
                key: ValueKey(fraction),
                controller: _pages,
                itemCount: _kinds.length,
                onPageChanged: _turnedTo,
                itemBuilder: (context, index) => _preview(index, wide),
              ),
            ),
            SizedBox(height: 14.h),
            SizedBox(
              height: 40.sp,
              child: Center(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.symmetric(horizontal: 14.sp),
                  child: Row(
                    children: [
                      for (final (index, kind) in _kinds.indexed) ...[
                        if (index > 0) SizedBox(width: 6.sp),
                        _chip(index, kind),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(16.sp, 16.h, 16.sp, foot),
              child: SharePreviewActions(
                busy: _busy,
                onShareImage: _shareImage,
                onShareLink: url == null ? null : () => _shareLink(url),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _preview(int index, double wide) {
    final kind = _kinds[index];
    final on = index == _at;
    return Center(
      child: Semantics(
        button: !on,
        selected: on,
        label: '${_nameOf(kind)} picture',
        excludeSemantics: true,
        onTap: on ? null : () => _choose(index),
        child: GestureDetector(
          onTap: on ? null : () => _choose(index),
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 200),
            opacity: on ? 1 : .45,
            child: Container(
              width: wide,
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14.br),
                border: Border.all(color: context.colors.divider),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14.br),
                child: AspectRatio(
                  aspectRatio: StandingsPicture.width / StandingsPicture.height,
                  child: FittedBox(child: _picture(kind)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _chip(int index, StandingsPictureKind kind) {
    final on = index == _at;
    final ink = on ? context.colors.background : context.colors.textPrimary;
    final country = kind == StandingsPictureKind.country ? _country : null;
    final more = country != null && widget.story.countries.length > 1;
    return Semantics(
      key: _chips[kind],
      button: true,
      selected: on,
      label: on && more ? '${country.name}, choose a country' : _nameOf(kind),
      excludeSemantics: true,
      onTap: () => _choose(index),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _choose(index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          height: 38.sp,
          padding: EdgeInsets.symmetric(horizontal: 11.sp),
          decoration: ShapeDecoration(
            color: on
                ? context.colors.textPrimary
                : context.colors.textPrimary.withValues(alpha: .1),
            shape: const StadiumBorder(),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (country != null) ...[
                PerformanceFlag(country.federation, height: 13.sp),
                SizedBox(width: 6.sp),
              ],
              Text(
                _nameOf(kind),
                maxLines: 1,
                textScaler: TextScaler.noScaling,
                style: AppTypography.textSmSemiBold.copyWith(
                  fontSize: 13.5.f,
                  height: 1.2,
                  color: ink,
                ),
              ),
              if (more) ...[
                SizedBox(width: 2.sp),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 17.ic,
                  color: ink,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _countries(BuildContext context) {
    final countries = widget.story.countries;
    return Column(
      children: [
        _head(
          'Choose a country',
          button: IconButton(
            tooltip: 'Back',
            icon: Icon(
              Icons.arrow_back_rounded,
              size: 20.ic,
              color: context.colors.textPrimaryMuted,
            ),
            onPressed: () => setState(() => _choosing = false),
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: EdgeInsets.fromLTRB(
              0,
              4.sp,
              0,
              MediaQuery.paddingOf(context).bottom + 16.sp,
            ),
            itemCount: countries.length,
            itemBuilder: (context, index) {
              final country = countries[index];
              final count = country.rows.length;
              return Semantics(
                button: true,
                child: InkWell(
                  onTap: () => _setCountry(country),
                  child: Container(
                    constraints: BoxConstraints(minHeight: 46.sp),
                    padding: EdgeInsets.symmetric(horizontal: 20.sp),
                    child: Row(
                      children: [
                        PerformanceFlag(country.federation, height: 17.sp),
                        SizedBox(width: 12.sp),
                        Expanded(
                          child: Text(
                            country.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.textSmSemiBold.copyWith(
                              fontSize: 16.f,
                              color: context.colors.textPrimary,
                            ),
                          ),
                        ),
                        SizedBox(width: 10.sp),
                        Text(
                          '$count ${count == 1 ? 'player' : 'players'}, '
                          'best ${storyPlace(country.rows.first.place)}',
                          style: AppTypography.textXsMedium.copyWith(
                            fontSize: 13.5.f,
                            color: context.colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
