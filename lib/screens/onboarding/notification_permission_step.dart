import 'package:chessever2/screens/onboarding/widgets/onboarding_player_photo.dart';
import 'package:chessever2/screens/onboarding/widgets/onboarding_ui.dart';
import 'package:chessever2/screens/onboarding/widgets/picture_step.dart';
import 'package:chessever2/widgets/paywall/premium_showcase.dart';
import 'package:chessever2/widgets/player_initials_avatar.dart';
import 'package:flutter/material.dart';

/// One favourite, reduced to what this step needs to draw it.
@immutable
class NotificationStepPlayer {
  const NotificationStepPlayer({
    required this.name,
    required this.fideId,
    this.title,
  });

  final String name;

  /// Used to resolve the FIDE headshot, the same way the selection list does.
  final String fideId;
  final String? title;

  /// Surname only — full names overrun the line once three are joined, and the
  /// surname is how these players are actually referred to.
  String get shortName {
    // "Carlsen, Magnus" and "Van Foreest, Jorden": the surname leads.
    final comma = name.indexOf(',');
    if (comma > 0) return name.substring(0, comma).trim();
    // "Magnus Carlsen", but "Praggnanandhaa R" ends in an initial.
    final parts = name.trim().split(RegExp(r'\s+'));
    return parts.lastWhere(
      (part) => part.replaceAll('.', '').length > 1,
      orElse: () => name.trim(),
    );
  }

  /// "Magnus Carlsen", as an alert writes it.
  String get fullName {
    final parts = name.split(',');
    return parts.length < 2
        ? name.trim()
        : '${parts[1].trim()} ${parts[0].trim()}'.trim();
  }

  /// Delegates to the app-wide helper so "Carlsen, Magnus" reads `MC` here
  /// exactly as it does everywhere else — given name first, then surname.
  String get initials => getPlayerInitials(name);
}

/// The step between picking favourites and the native permission dialog.
///
/// It exists because the OS prompt is one-shot: asked cold at launch it reads
/// as noise and a decline is permanent. Asked here it has an answer to "for
/// what" that the user just supplied themselves — so the step shows the
/// players they picked rather than a generic bell. [players] being empty is a
/// real state (the step is skippable upstream), and it degrades to the copy
/// alone rather than inventing stand-in faces.
class NotificationPermissionStep extends StatefulWidget {
  const NotificationPermissionStep({
    required this.onContinue,
    required this.topPadding,
    required this.bottomPadding,
    this.players = const <NotificationStepPlayer>[],
    super.key,
  });

  final Future<void> Function() onContinue;
  final double topPadding;
  final double bottomPadding;
  final List<NotificationStepPlayer> players;

  @override
  State<NotificationPermissionStep> createState() =>
      _NotificationPermissionStepState();
}

class _NotificationPermissionStepState
    extends State<NotificationPermissionStep> {
  bool _isContinuing = false;

  Future<void> _continue() async {
    if (_isContinuing) return;
    setState(() => _isContinuing = true);
    try {
      await widget.onContinue();
    } finally {
      if (mounted) setState(() => _isContinuing = false);
    }
  }

  /// "Magnus", "Magnus and Hikaru", "Magnus, Hikaru and Ding" — anything past
  /// three would wrap, so the rest are counted instead of listed.
  String _subtitle() {
    final names = widget.players
        .map((player) => player.shortName)
        .where((name) => name.isNotEmpty)
        .toList(growable: false);
    if (names.isEmpty) {
      return 'Know the moment your favorite players start a game.';
    }
    final String subject;
    if (names.length == 1) {
      subject = names.first;
    } else if (names.length <= 3) {
      subject =
          '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
    } else {
      final remaining = names.length - 2;
      subject = '${names.take(2).join(', ')} and $remaining others';
    }
    return 'Know the moment $subject start a game.';
  }

  @override
  Widget build(BuildContext context) {
    final players = widget.players;
    return OnboardingPictureStep(
      topPadding: widget.topPadding,
      bottomPadding: widget.bottomPadding,
      picture: const PremiumArtBackdrop(
        PremiumArt.board,
        fadeFrom: .3,
        fadeTo: .66,
      ),
      children: [
        // A short window keeps its room for the words and the button.
        if (MediaQuery.sizeOf(context).height >= 640) ...[
          ExcludeSemantics(child: _SampleAlerts(players: players)),
          const SizedBox(height: 40),
        ],
        const PremiumHeadline('Never miss', 'their games.', size: 54),
        const SizedBox(height: 12),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Text(
            _subtitle(),
            textAlign: TextAlign.center,
            style: PremiumInk.text(
              16.5,
              height: 1.44,
              color: const Color(0xFFE3EEF4),
            ),
          ),
        ),
        const SizedBox(height: 26),
        OnboardingPrimaryButton(
          label: 'Continue',
          onTap: _isContinuing ? null : _continue,
          isLoading: _isContinuing,
        ),
        const SizedBox(height: 10),
      ],
    );
  }
}

/// What the alerts look like, with the players just picked. A drawing only.
class _SampleAlerts extends StatelessWidget {
  const _SampleAlerts({required this.players});

  final List<NotificationStepPlayer> players;

  @override
  Widget build(BuildContext context) {
    final first = players.firstOrNull;
    final pair = players.length < 3 ? null : players.sublist(1, 3);
    return Stack(
      alignment: Alignment.bottomCenter,
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: 26,
          right: 26,
          bottom: -9,
          child: Container(
            height: 40,
            decoration: BoxDecoration(
              color: const Color(0x8A2B4654),
              borderRadius: BorderRadius.circular(20),
            ),
          ),
        ),
        Column(
          spacing: 9,
          children: [
            _SampleAlert(
              title: first == null
                  ? 'Your favorite is live'
                  : '${first.fullName} is live',
              body: 'World Rapid - Round 5',
              time: 'now',
              player: first,
            ),
            _SampleAlert(
              title: 'World Rapid - Round 6',
              body: pair == null
                  ? 'Starting in 15 minutes'
                  : '${pair[0].shortName} & ${pair[1].shortName} in 15 min.',
              time: '1h ago',
              player: pair?[1],
            ),
          ],
        ),
      ],
    );
  }
}

class _SampleAlert extends StatelessWidget {
  const _SampleAlert({
    required this.title,
    required this.body,
    required this.time,
    this.player,
  });

  final String title;
  final String body;
  final String time;
  final NotificationStepPlayer? player;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
    decoration: BoxDecoration(
      color: const Color(0xF0233944),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0x1FFFFFFF)),
      boxShadow: const [
        BoxShadow(
          color: Color(0x59000000),
          blurRadius: 24,
          offset: Offset(0, 10),
        ),
      ],
    ),
    child: Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(9.5),
          child: Image.asset('assets/app_icon.png', width: 40, height: 40),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PremiumInk.text(
                        15,
                        weight: FontWeight.w700,
                        height: 1.3,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    time,
                    style: PremiumInk.text(
                      12.5,
                      height: 1.3,
                      color: const Color(0xFF9FB2BD),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 1),
              Text(
                body,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: PremiumInk.text(
                  14.5,
                  height: 1.35,
                  color: const Color(0xFFDCE8EE),
                ),
              ),
            ],
          ),
        ),
        if (player case final player?) ...[
          const SizedBox(width: 10),
          OnboardingPlayerPhoto(
            player,
            key: ValueKey(player.fideId),
            size: 40,
            radius: 8,
          ),
        ],
      ],
    ),
  );
}
