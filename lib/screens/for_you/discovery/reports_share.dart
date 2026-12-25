import 'package:chessever2/screens/for_you/discovery/models/report_game_type.dart';
import 'package:chessever2/screens/for_you/discovery/models/reports_link.dart';
import 'package:chessever2/screens/for_you/discovery/models/reports_query.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/tablet_safe_menu.dart';
import 'package:chessever2/utils/user_error_message.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/games_section_header.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';

/// The legacy one-type, one-day link (`/app/reports/<type|all>?date=`) that
/// older builds shared and the web fixture pins. Dates identify the UTC
/// calendar day displayed by Reports. Shares now use [reportsLinkUri], which
/// reads these links the same way.
Uri reportsShareUri(ReportGameType? type, {String? date}) {
  if (date != null) {
    final parsed = DateTime.tryParse(date);
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) ||
        parsed == null ||
        !parsed.toIso8601String().startsWith('${date}T')) {
      throw ArgumentError.value(date, 'date', 'Expected a report calendar day');
    }
  }
  return Uri.https(
    'chessever.com',
    '/app/reports/${type?.key ?? 'all'}',
    date == null ? null : {'date': date},
  );
}

/// Shares exactly what Reports shows for [query]: the type chips, the search
/// text and every filter, as the shared codec writes it ([reportsLinkUri]).
Future<void> showReportsShareMenu(
  BuildContext context,
  ReportsQuery query,
) async {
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
    final types = query.types;
    final from = query.dateFrom;
    final day = from != null && from == query.dateTo
        ? formatReportDay(from)
        : null;
    final shareResult = await Share.share(
      reportsLinkUri(query).toString(),
      subject:
          'ChessEver Reports · ${types.length == 1 ? types.single.label : 'All'}${day == null ? '' : ' · $day'}',
      sharePositionOrigin: origin,
    );
    Telemetry.log(TelemetryEvents.contentShared, {
      'object': 'report',
      'method': 'system_sheet',
      'result': shareResult.status.name,
    });
  } catch (error) {
    if (context.mounted) {
      showAppSnack(context, userFacingError(error), tone: AppSnackTone.danger);
    }
  }
}

/// The date heading keeps its collapse tap and exposes sharing on hold: the
/// list's whole [query], narrowed to the heading's day.
class ReportsDateShareHeader extends StatelessWidget {
  const ReportsDateShareHeader({
    super.key,
    required this.date,
    required this.query,
    required this.dateLabel,
    required this.isExpanded,
    this.onToggle,
  });
  final String? date;
  final ReportsQuery query;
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
        : () => showReportsShareMenu(
            context,
            query.copyWith(
              dateFrom: parseReportDay(date),
              dateTo: parseReportDay(date),
            ),
          ),
  );
}
