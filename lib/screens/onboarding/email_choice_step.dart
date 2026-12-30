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
  });

  final Future<void> Function(bool yes) onAnswer;
  final double topPadding;
  final double bottomPadding;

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
  Widget build(BuildContext context) => OnboardingSceneStep(
    art: PremiumArt.dusk,
    topPadding: widget.topPadding,
    bottomPadding: widget.bottomPadding + 16,
    // The email stands in the room the words leave; a short window has none.
    picture: (context, room) => room.height < 200
        ? const SizedBox.shrink()
        : Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(28, 16, 28, 14),
              child: FittedBox(
                child: ExcludeSemantics(
                  child: MediaQuery.withNoTextScaling(
                    child: Transform.rotate(
                      angle: -.028,
                      child: const _SampleEmail(),
                    ),
                  ),
                ),
              ),
            ),
          ),
    children: [
      // Two lines at any text size: a third pushes the answers off screen.
      const FittedBox(
        fit: BoxFit.scaleDown,
        child: PremiumHeadline('Their week,', 'in your inbox.', size: 48),
      ),
      const SizedBox(height: 10),
      EvenLines(
        TextSpan(
          text: 'We keep our emails quiet and worth opening:',
          style: PremiumInk.text(
            16,
            height: 1.4,
            color: const Color(0xFFE3EEF4),
          ),
        ),
        align: TextAlign.center,
      ),
      const SizedBox(height: 14),
      const _Promise('Sunday recap:', 'how your favorite players did'),
      const _Promise(
        'Big events:',
        'a heads-up before major tournaments start',
      ),
      const _Promise('ChessEver updates:', 'new features and Premium perks'),
      const SizedBox(height: 13),
      _AnswerButton(
        label: 'Yes, send them',
        filled: true,
        onTap: () => _answer(true),
      ),
      const SizedBox(height: 10),
      _AnswerButton(label: 'No thanks', onTap: () => _answer(false)),
      const SizedBox(height: 12),
      EvenLines(
        TextSpan(
          text: 'Change or stop anytime in Settings, or from any email.',
          style: PremiumInk.text(13, height: 1.4, color: PremiumInk.muted),
        ),
        align: TextAlign.center,
      ),
    ],
  );
}

class _Promise extends StatelessWidget {
  const _Promise(this.what, this.rest);

  final String what;
  final String rest;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // As tall as a line of the words, so it stands on the first one.
        Icon(
          Icons.check_rounded,
          size: MediaQuery.textScalerOf(context).scale(15) * 1.38,
          color: PremiumInk.accent,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: EvenLines(
              TextSpan(
                style: PremiumInk.text(
                  15,
                  height: 1.38,
                  color: const Color(0xFFE3EEF4),
                ),
                children: [
                  TextSpan(
                    text: '$what ',
                    style: PremiumInk.text(
                      15,
                      height: 1.38,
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

class _AnswerButton extends StatelessWidget {
  const _AnswerButton({
    required this.label,
    required this.onTap,
    this.filled = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: onTap,
    style: FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(54),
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
        17,
        weight: FontWeight.w700,
        color: filled ? const Color(0xFF0B1A24) : Colors.white,
      ),
    ),
  );
}

/// A drawing of the Sunday email, with the results of a real week: the Speed
/// Chess Championship and Freestyle Friday of December 2026.
class _SampleEmail extends StatelessWidget {
  const _SampleEmail();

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
        _line('Carlsen, Magnus', '1503014', 'Beat Abdusattorov 12½-10½'),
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
