import 'package:chessever2/screens/onboarding/notification_permission_step.dart'
    show NotificationStepPlayer;
import 'package:chessever2/screens/onboarding/widgets/onboarding_player_photo.dart';
import 'package:chessever2/screens/onboarding/widgets/scene_step.dart';
import 'package:chessever2/widgets/even_lines.dart';
import 'package:chessever2/widgets/paywall/premium_showcase.dart';
import 'package:flutter/material.dart';

/// The emails: what would come and two answers of one size.
/// Nothing is chosen for the reader: swiping past is no answer.
class EmailChoiceStep extends StatefulWidget {
  const EmailChoiceStep({
    super.key,
    required this.onAnswer,
    required this.topPadding,
    required this.bottomPadding,
    this.showStepBar = true,
  });

  final Future<void> Function(bool yes) onAnswer;
  final double topPadding;
  final double bottomPadding;

  /// False when opened standalone from Home (`EmailConsentScreen`) where a
  /// close button replaces the onboarding progress bar.
  final bool showStepBar;

  @override
  State<EmailChoiceStep> createState() => _EmailChoiceStepState();
}

class _EmailChoiceStepState extends State<EmailChoiceStep> {
  bool _answered = false;

  Future<void> _answer(bool yes) async {
    if (_answered) return;
    setState(() => _answered = true);
    try {
      await widget.onAnswer(yes);
    } finally {
      // Back on this step the answer can still be changed.
      if (mounted) setState(() => _answered = false);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final viewport = box.biggest;
      final sideBySide = OnboardingSceneStep.isSideBySide(viewport);
      final compact =
          sideBySide || OnboardingSceneStep.isCompactHeight(viewport);

      return OnboardingSceneStep(
        art: PremiumArt.dusk,
        topPadding: widget.topPadding,
        topReserve: widget.showStepBar ? 34 : (sideBySide ? 44 : 40),
        pictureTopReserve: widget.showStepBar ? 34 : (sideBySide ? 12 : 40),
        bottomPadding: widget.bottomPadding + (compact ? 10 : 16),
        minPictureHeight: 144,
        picture: (context, room) {
          if (room.height < 80 || room.width < 120) {
            return const SizedBox.shrink();
          }
          final compactCard = room.height < 195;
          return Align(
            alignment: sideBySide ? Alignment.center : Alignment.bottomCenter,
            child: Padding(
              padding: sideBySide
                  ? const EdgeInsets.symmetric(horizontal: 12, vertical: 8)
                  : EdgeInsets.fromLTRB(
                      24,
                      compact ? 4 : 12,
                      24,
                      compact ? 8 : 14,
                    ),
              child: FittedBox(
                fit: BoxFit.contain,
                child: ExcludeSemantics(
                  child: MediaQuery.withNoTextScaling(
                    child: Transform.rotate(
                      angle: -.028,
                      child: _SampleEmail(compact: compactCard),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
        children: [
          // Two lines at any text size: a third pushes the answers off screen.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: PremiumHeadline(
              'Their week,',
              'in your inbox.',
              size: compact ? 38 : 48,
            ),
          ),
          SizedBox(height: compact ? 6 : 10),
          EvenLines(
            TextSpan(
              text: 'We keep our emails quiet and worth opening:',
              style: PremiumInk.text(
                compact ? 14.5 : 16,
                height: compact ? 1.32 : 1.4,
                color: const Color(0xFFE3EEF4),
              ),
            ),
            align: TextAlign.center,
          ),
          SizedBox(height: compact ? 10 : 14),
          _Promise(
            'Sunday recap:',
            'how your favorite players did',
            compact: compact,
          ),
          _Promise(
            'Big events:',
            'a heads-up before major tournaments start',
            compact: compact,
          ),
          _Promise(
            'ChessEver updates:',
            'new features and Premium perks',
            compact: compact,
          ),
          SizedBox(height: compact ? 10 : 13),
          _AnswerButton(
            label: 'Yes, send them',
            filled: true,
            compact: compact,
            onTap: () => _answer(true),
          ),
          SizedBox(height: compact ? 8 : 10),
          _AnswerButton(
            label: 'No thanks',
            compact: compact,
            onTap: () => _answer(false),
          ),
          SizedBox(height: compact ? 8 : 12),
          EvenLines(
            TextSpan(
              text: 'Change or stop anytime in Settings, or from any email.',
              style: PremiumInk.text(
                compact ? 12 : 13,
                height: compact ? 1.32 : 1.4,
                color: PremiumInk.muted,
              ),
            ),
            align: TextAlign.center,
          ),
        ],
      );
    },
  );
}

class _Promise extends StatelessWidget {
  const _Promise(this.what, this.rest, {this.compact = false});

  final String what;
  final String rest;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final fontSize = compact ? 14.0 : 15.0;
    final lineHeight = compact ? 1.32 : 1.38;
    return Padding(
      padding: EdgeInsets.only(bottom: compact ? 5 : 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // As tall as a line of the words, so it stands on the first one.
          Icon(
            Icons.check_rounded,
            size: MediaQuery.textScalerOf(context).scale(fontSize) * lineHeight,
            color: PremiumInk.accent,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: EvenLines(
                TextSpan(
                  style: PremiumInk.text(
                    fontSize,
                    height: lineHeight,
                    color: const Color(0xFFE3EEF4),
                  ),
                  children: [
                    TextSpan(
                      text: '$what ',
                      style: PremiumInk.text(
                        fontSize,
                        height: lineHeight,
                        weight: FontWeight.w600,
                      ),
                    ),
                    TextSpan(text: rest),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AnswerButton extends StatelessWidget {
  const _AnswerButton({
    required this.label,
    required this.onTap,
    this.filled = false,
    this.compact = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool filled;
  final bool compact;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: onTap,
    style: FilledButton.styleFrom(
      minimumSize: Size.fromHeight(compact ? 48 : 54),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
      shape: const StadiumBorder(),
      backgroundColor: filled ? Colors.white : const Color(0x14FFFFFF),
      side: filled
          ? null
          : const BorderSide(color: Color(0x66FFFFFF), width: 1.5),
    ),
    child: Text(
      label,
      style: PremiumInk.text(
        compact ? 16 : 17,
        weight: FontWeight.w700,
        color: filled ? const Color(0xFF0B1A24) : Colors.white,
      ),
    ),
  );
}

/// A drawing of the Sunday email, with the results of a real week: the Speed
/// Chess Championship and Freestyle Friday of December 2026.
class _SampleEmail extends StatelessWidget {
  const _SampleEmail({this.compact = false});

  final bool compact;

  static const _ink = Color(0xFF0E1A1C);
  static const _quiet = Color(0xFF4C5E65);

  @override
  Widget build(BuildContext context) => Container(
    width: 330,
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      boxShadow: const [
        BoxShadow(
          color: Color(0x7300080E),
          blurRadius: 50,
          offset: Offset(0, 22),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'ChessEver',
              style: PremiumInk.text(
                13,
                weight: FontWeight.w600,
                color: const Color(0xFF0B6E90),
              ),
            ),
            Text('Sunday', style: PremiumInk.text(13, color: _quiet)),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Sindarov knocks out Firouzja, Carlsen edges Abdusattorov',
          style: PremiumInk.text(
            17,
            height: 1.25,
            weight: FontWeight.w700,
            color: _ink,
          ),
        ),
        const SizedBox(height: 5),
        _line('Sindarov, Javokhir', '14205483', 'Beat Firouzja 14-8'),
        _line(
          'Carlsen, Magnus',
          '1503014',
          'Beat Abdusattorov 12½-10½',
          last: compact,
        ),
        if (!compact)
          _line(
            'Nakamura, Hikaru',
            '2016192',
            '9½/11 in 3+0 Thursday, second',
            last: true,
          ),
      ],
    ),
  );

  Widget _line(String name, String id, String result, {bool last = false}) {
    final player = NotificationStepPlayer(name: name, fideId: id);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: last
          ? null
          : const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFFE3EAED))),
            ),
      child: Row(
        children: [
          OnboardingPlayerPhoto(player, size: 34),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  player.shortName,
                  style: PremiumInk.text(
                    15,
                    height: 1.3,
                    weight: FontWeight.w600,
                    color: _ink,
                  ),
                ),
                Text(
                  result,
                  style: PremiumInk.text(14, height: 1.3, color: _quiet),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
