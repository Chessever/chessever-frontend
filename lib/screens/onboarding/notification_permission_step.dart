import 'dart:math' as math;

import 'package:chessever2/screens/onboarding/widgets/onboarding_player_photo.dart';
import 'package:chessever2/screens/onboarding/widgets/onboarding_ui.dart';
import 'package:chessever2/screens/onboarding/widgets/picture_board.dart';
import 'package:chessever2/screens/onboarding/widgets/scene_step.dart';
import 'package:chessever2/widgets/paywall/premium_showcase.dart';
import 'package:chessever2/widgets/player_initials_avatar.dart';
import 'package:dartchess/dartchess.dart' show NormalMove;
import 'package:flutter/material.dart';

/// One favourite, reduced to what this step needs to draw it.
@immutable
class NotificationStepPlayer {
  const NotificationStepPlayer({
    required this.name,
    required this.fideId,
    this.title,
    this.federation,
    this.rating,
  });

  final String name;

  /// Used to resolve the FIDE headshot, the same way the selection list does.
  final String fideId;
  final String? title;
  final String? federation;
  final int? rating;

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
    final verb = names.length == 1 ? 'starts' : 'start';
    return 'Know the moment $subject $verb a game.';
  }

  @override
  Widget build(BuildContext context) {
    final players = widget.players;
    return LayoutBuilder(
      builder: (context, box) {
        final viewport = box.biggest;
        final sideBySide = OnboardingSceneStep.isSideBySide(viewport);
        final compact =
            sideBySide || OnboardingSceneStep.isCompactHeight(viewport);
        // A very short portrait window keeps its room for the words and button.
        final alerts = !sideBySide && viewport.height >= 500;
        return OnboardingSceneStep(
          art: PremiumArt.night,
          topPadding: widget.topPadding,
          bottomPadding: widget.bottomPadding + (compact ? 8 : 12),
          minPictureHeight: sideBySide ? 0 : 96,
          picture: (context, room) => sideBySide
              ? _SideBySideBoardAndAlerts(room: room, players: players)
              : (alerts ? _BoardBehind(room: room) : const SizedBox.shrink()),
          children: [
            if (alerts) ...[
              ExcludeSemantics(child: _alerts(context, players)),
              SizedBox(height: compact ? 22 : 40),
            ],
            FittedBox(
              fit: BoxFit.scaleDown,
              child: PremiumHeadline(
                'Never miss',
                'their games.',
                size: compact ? 42 : 54,
              ),
            ),
            SizedBox(height: compact ? 8 : 12),
            SceneSentence(_subtitle()),
            SizedBox(height: compact ? 16 : 26),
            OnboardingPrimaryButton(
              label: 'Continue',
              onTap: _isContinuing ? null : _continue,
              isLoading: _isContinuing,
            ),
            SizedBox(height: compact ? 6 : 10),
          ],
        );
      },
    );
  }
}

/// Side-by-side landscape composition placing the peeking board behind the
/// sample notification cards inside the left pane.
class _SideBySideBoardAndAlerts extends StatelessWidget {
  const _SideBySideBoardAndAlerts({required this.room, required this.players});

  final Size room;
  final List<NotificationStepPlayer> players;

  @override
  Widget build(BuildContext context) {
    if (room.width < 120 || room.height < 100) {
      return const SizedBox.shrink();
    }
    const width = 354.0;
    const boardWidth = 250.0;
    const boardEdge = 10.0;
    const boardSeen = 128.0;
    return ExcludeSemantics(
      child: Center(
        child: FittedBox(
          fit: BoxFit.contain,
          child: MediaQuery.withNoTextScaling(
            child: SizedBox(
              width: width,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SceneCard(
                    padding: const EdgeInsets.fromLTRB(
                      boardEdge,
                      boardEdge,
                      boardEdge,
                      0,
                    ),
                    child: ClipRRect(
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(5),
                      ),
                      child: SizedBox(
                        width: boardWidth,
                        height: boardSeen,
                        child: OverflowBox(
                          alignment: Alignment.topCenter,
                          maxHeight: boardWidth,
                          child: PictureBoard(
                            size: boardWidth,
                            fen:
                                '2R5/4bppk/1p1p3Q/5R1P/4P3/5P2/r4q1P/7K b - - 6 50',
                            move: NormalMove.fromUci('f4h6'),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Transform.translate(
                    offset: const Offset(0, -14),
                    child: _SampleAlerts(players: players),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A board that stands behind the first alert and shows its far ranks over it.
/// The position is the last move of the 2016 World Championship: Carlsen's
/// queen to h6.
class _BoardBehind extends StatelessWidget {
  const _BoardBehind({required this.room});

  static const _edge = 10.0;

  /// From the room's end to the alert, and how far the card runs on under it.
  static const _gap = 10.0;
  static const _under = 24.0;

  final Size room;

  @override
  Widget build(BuildContext context) {
    final width = math.min(room.width * .58, 380.0);
    final square = width / 8;
    final ranks = math.min(5, (room.height - _edge) ~/ square);
    if (ranks < 2) return const SizedBox.shrink();
    final seen = square * ranks;
    return ExcludeSemantics(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: (room.width - width) / 2 - _edge,
            top: room.height + _gap - seen - _edge,
            child: SceneCard(
              padding: const EdgeInsets.fromLTRB(_edge, _edge, _edge, 0),
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(5),
                ),
                child: SizedBox(
                  width: width,
                  height: seen + _under,
                  child: OverflowBox(
                    alignment: Alignment.topCenter,
                    maxHeight: width,
                    child: PictureBoard(
                      size: width,
                      fen: '2R5/4bppk/1p1p3Q/5R1P/4P3/5P2/r4q1P/7K b - - 6 50',
                      move: NormalMove.fromUci('f4h6'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The alerts at one width and text size, as a drawing: a narrow phone shows
/// them smaller rather than cutting their words off.
Widget _alerts(BuildContext context, List<NotificationStepPlayer> players) {
  const width = 354.0;
  final alerts = MediaQuery.withNoTextScaling(
    child: _SampleAlerts(players: players),
  );
  return MediaQuery.sizeOf(context).width >= width + 48
      ? alerts
      : FittedBox(
          child: SizedBox(width: width, child: alerts),
        );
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
              color: const Color(0xFF14202A),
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
                  ? 'Starting in 30 minutes'
                  : '${pair[0].shortName} & ${pair[1].shortName} in 30 min.',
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
      color: const Color(0xFF1E2C36),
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
          child: Image.asset(
            'assets/app_icon.png',
            width: 40,
            height: 40,
            cacheWidth: (40 * MediaQuery.devicePixelRatioOf(context)).ceil(),
          ),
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
            closer: true,
          ),
        ],
      ],
    ),
  );
}
