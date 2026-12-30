import 'package:chessever2/repository/gamebase/collections/collections_models.dart';
import 'package:chessever2/screens/collections/collection_author_star.dart';
import 'package:chessever2/services/analytics/analytics_service.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/player_initials_avatar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

/// "3 collections · 1,240 games"; null when the catalog counted nothing.
String? collectionAuthorTally(CollectionAuthor author) {
  final number = NumberFormat.decimalPattern();
  String plural(int n, String word) =>
      '${number.format(n)} ${n == 1 ? word : '${word}s'}';
  final parts = [
    if (author.bookCount > 0) plural(author.bookCount, 'collection'),
    if (author.gameCount > 0) plural(author.gameCount, 'game'),
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

String collectionAuthorInitials(String name) => name
    .split(RegExp(r'\s+'))
    .where((part) => part.isNotEmpty)
    .take(2)
    .map((part) => part.characters.first)
    .join();

/// The top of an author's About page: who they are, how much they have
/// published, where else to find them, and the one action, Subscribe.
class CollectionAuthorAboutHeader extends StatelessWidget {
  const CollectionAuthorAboutHeader({super.key, required this.author});

  final CollectionAuthor author;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tally = collectionAuthorTally(author);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            PlayerInitialsAvatar(
              photoUrl: author.avatarUrl,
              initials: collectionAuthorInitials(author.name),
              size: 76.w,
              isCircular: true,
            ),
            SizedBox(width: 16.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    author.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.textXlBold.copyWith(
                      color: colors.textPrimary,
                      height: 1.2,
                    ),
                  ),
                  if (tally != null) ...[
                    SizedBox(height: 4.sp),
                    Text(
                      tally,
                      style: AppTypography.textSmRegular.copyWith(
                        color: colors.textSecondary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        if (author.links.isNotEmpty) ...[
          SizedBox(height: 14.sp),
          AuthorChannelRow(author: author),
        ],
        if (canStarCollectionAuthor(author)) ...[
          SizedBox(height: author.links.isEmpty ? 20.sp : 14.sp),
          Row(
            children: [
              Expanded(child: CollectionAuthorSubscribeButton(author: author)),
              CollectionAuthorBell(author: author),
            ],
          ),
        ],
      ],
    );
  }
}

/// The author's channels as bare brand marks, one quiet tint, each a 44dp
/// target. The row is pulled left by the target's inset so the first mark
/// lines up with the avatar's edge above it.
class AuthorChannelRow extends StatelessWidget {
  const AuthorChannelRow({super.key, required this.author});

  final CollectionAuthor author;

  static const double _target = 44;
  static const double _mark = 22;

  @override
  Widget build(BuildContext context) {
    return Transform.translate(
      offset: const Offset(-(_target - _mark) / 2, 0),
      child: Wrap(
        children: [
          for (final entry in author.links.entries)
            _ChannelLink(
              author: author,
              channel: entry.key,
              uri: entry.value,
              target: _target,
              mark: _mark,
            ),
        ],
      ),
    );
  }
}

class _ChannelLink extends StatelessWidget {
  const _ChannelLink({
    required this.author,
    required this.channel,
    required this.uri,
    required this.target,
    required this.mark,
  });

  final CollectionAuthor author;
  final AuthorChannel channel;
  final Uri uri;
  final double target;
  final double mark;

  Future<void> _open(BuildContext context) async {
    HapticFeedbackService.buttonPress();
    final messenger = ScaffoldMessenger.maybeOf(context);
    AnalyticsService.instance.trackEventDetached(
      'Collection Author Channel Opened',
      properties: {'author_id': author.id, 'channel': channel.key},
    );
    var opened = false;
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      opened = false;
    }
    if (!opened && messenger != null && messenger.mounted) {
      showAppSnackOn(
        messenger,
        "Couldn't open ${channel.label}.",
        tone: AppSnackTone.danger,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: channel.label,
      child: Semantics(
        button: true,
        link: true,
        label: '${author.name} on ${channel.label}',
        excludeSemantics: true,
        child: InkResponse(
          key: ValueKey('author_channel_${channel.key}'),
          radius: target / 2,
          onTap: () => _open(context),
          child: SizedBox(
            width: target,
            height: target,
            child: Center(
              child: AuthorChannelMark(channel: channel, size: mark),
            ),
          ),
        ),
      ),
    );
  }
}

/// A channel's real brand mark, tinted [color] (the text ink by default):
/// Simple Icons' brand paths (CC0) for the social sites, the Lichess knight
/// and the Chess.com pawn the Prep sources already use, and the app's globe
/// for a website.
class AuthorChannelMark extends StatelessWidget {
  const AuthorChannelMark({
    super.key,
    required this.channel,
    this.size = 22,
    this.color,
  });

  final AuthorChannel channel;
  final double size;
  final Color? color;

  static String? svgOf(AuthorChannel channel) => switch (channel) {
    AuthorChannel.youtube => 'assets/svgs/brand_youtube.svg',
    AuthorChannel.twitch => 'assets/svgs/brand_twitch.svg',
    AuthorChannel.x => 'assets/svgs/brand_x.svg',
    AuthorChannel.instagram => 'assets/svgs/brand_instagram.svg',
    AuthorChannel.tiktok => 'assets/svgs/brand_tiktok.svg',
    AuthorChannel.lichess => 'assets/svgs/lichess_logo.svg',
    AuthorChannel.website => 'assets/svgs/website.svg',
    AuthorChannel.chesscom => null,
  };

  @override
  Widget build(BuildContext context) {
    final ink = color ?? context.colors.textPrimary;
    final svg = svgOf(channel);
    // The X glyph and the thin globe sit visually larger than the solid
    // marks at one box size; a small inset evens their optical weight.
    final inset = switch (channel) {
      AuthorChannel.x || AuthorChannel.website => size * 0.06,
      _ => 0.0,
    };
    return SizedBox.square(
      dimension: size,
      child: Padding(
        padding: EdgeInsets.all(inset),
        child: svg != null
            ? SvgPicture.asset(
                svg,
                fit: BoxFit.contain,
                colorFilter: ColorFilter.mode(ink, BlendMode.srcIn),
              )
            : Image.asset(
                'assets/pngs/chesscom_pawn.png',
                fit: BoxFit.contain,
                color: ink,
                colorBlendMode: BlendMode.srcIn,
                filterQuality: FilterQuality.medium,
              ),
      ),
    );
  }
}
