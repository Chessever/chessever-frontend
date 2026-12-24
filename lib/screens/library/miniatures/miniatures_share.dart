import 'package:chessever2/utils/share_card.dart';
import 'package:chessever2/screens/library/miniatures/miniatures_mode_provider.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/tablet_safe_menu.dart';
import 'package:chessever2/utils/user_error_message.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/games_section_header.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

/// Dates are PGN calendar days, never instants converted to a local timezone.
Uri miniaturesShareUri(MiniaturesScreenMode tab, {String? date}) {
  if (date != null) {
    final parsed = DateTime.tryParse(date);
    if (tab != MiniaturesScreenMode.games ||
        !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) ||
        parsed == null ||
        !parsed.toIso8601String().startsWith('${date}T')) {
      throw ArgumentError.value(date, 'date', 'Expected a Games calendar day');
    }
  }
  return Uri.https(
    'chessever.com',
    '/app/miniatures/${tab.name}',
    date == null ? null : {'date': date},
  );
}

Future<void> showMiniaturesShareMenu(
  BuildContext context,
  MiniaturesScreenMode tab, {
  String? date,
}) async {
  final box = context.findRenderObject() as RenderBox?;
  final overlay =
      Navigator.of(context).overlay?.context.findRenderObject() as RenderBox?;
  if (box == null || overlay == null) return;
  final origin = box.localToGlobal(Offset.zero) & box.size;
  HapticFeedbackService.medium();
  // The one glass popup menu (tablet-safe against the phantom tap that
  // follows a long-press).
  final selected = await showTabletSafeMenu<bool>(
    context: context,
    position: RelativeRect.fromRect(origin, Offset.zero & overlay.size),
    items: const [PopupMenuItem(value: true, child: Text('Share'))],
  );
  if (selected != true || !context.mounted) return;
  try {
    final shared = await Share.share(
      miniaturesShareUri(tab, date: date).toString(),
      subject: 'ChessEver Miniatures · ${date ?? miniaturesModeNames[tab]}',
      sharePositionOrigin: origin,
    );
    logContentShared(
      object: 'miniature',
      method: 'system_sheet',
      contentKind: 'link',
      status: shared.status,
    );
  } catch (error) {
    if (context.mounted) {
      showAppSnack(context, userFacingError(error), tone: AppSnackTone.danger);
    }
  }
}

/// The date heading keeps its collapse tap and exposes sharing on hold. It
/// says no count: the loaded pages are only part of a day under active
/// filters, so a number would mislead.
class MiniaturesDateShareHeader extends StatelessWidget {
  const MiniaturesDateShareHeader({
    super.key,
    required this.date,
    required this.dateLabel,
    required this.isExpanded,
    this.onToggle,
  });
  final String? date;
  final String dateLabel;
  final bool isExpanded;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) => GamesSectionHeader(
    title: dateLabel,
    isExpanded: isExpanded,
    onToggle: onToggle,
    onLongPress: date == null
        ? null
        : () => showMiniaturesShareMenu(
            context,
            MiniaturesScreenMode.games,
            date: date,
          ),
  );
}
