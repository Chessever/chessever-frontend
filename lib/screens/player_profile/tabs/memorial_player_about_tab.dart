import 'dart:math' as math;

import 'package:chessever2/repository/gamebase/memorial_player_about.dart';
import 'package:chessever2/screens/player_profile/widgets/player_about_story.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/country_utils.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:flutter/material.dart';

/// A Memorial player's life story, under the header of their About tab. The
/// ratings and statistics are on Overview.
class MemorialPlayerKnowledge extends StatelessWidget {
  const MemorialPlayerKnowledge({
    super.key,
    required this.overview,
    required this.fallbackName,
  });

  final MemorialPlayerOverview overview;
  final String fallbackName;

  @override
  Widget build(BuildContext context) {
    final player = overview.player;
    final about = overview.about;
    final name = memorialNaturalName(
      player.name.isEmpty ? fallbackName : player.name,
    );
    final summary = about?.summary.isNotEmpty == true
        ? about!.summary
        : memorialGeneratedSummary(overview: overview, name: name);
    final highlights = (about?.achievements ?? const [])
        .where((item) => !isMemorialPeakRatingAchievement(item.label))
        .toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PlayerAboutFacts(facts: _facts(overview)),
        SizedBox(height: 14.h),
        PlayerAboutStory(summary: summary, highlights: highlights),
        if (overview.sources.isNotEmpty) ...[
          SizedBox(height: 14.h),
          PlayerAboutSources(sources: overview.sources),
        ],
      ],
    );
  }

  static List<PlayerAboutFact> _facts(MemorialPlayerOverview overview) {
    final player = overview.player;
    final about = overview.about;
    final age = memorialAge(player.birthDate, player.deathDate);
    final honoraryTitle = memorialHonoraryTitle(about);
    final titleYear =
        honoraryTitle?.year ??
        memorialTitleAwardYear(about?.achievements ?? const [], player.title);
    final peakPeriod = overview.history?.peakPeriod;
    return [
      (
        label: 'Born',
        value: formatMemorialProfileDate(player.birthDate),
        detail: about?.birthPlace,
      ),
      (
        label: 'Died',
        value: formatMemorialProfileDate(player.deathDate),
        detail: [
          if (age != null) 'Aged $age',
          if (about?.deathPlace?.trim() case final place? when place.isNotEmpty)
            place,
        ].join(' · '),
      ),
      if (honoraryTitle != null || player.title?.trim().isNotEmpty == true)
        (
          label: 'Chess title',
          value: honoraryTitle?.label ?? memorialExpandedTitle(player.title),
          detail: titleYear == null ? null : 'Awarded $titleYear',
        ),
      if (player.ratingClassical > 0)
        (
          label: 'Peak classical',
          value: player.ratingClassical.toString(),
          detail: peakPeriod == null
              ? null
              : formatMemorialProfileDate(peakPeriod),
        ),
      // The row above the page shows the ID. A reused one leads to another
      // player's FIDE page, so say so.
      if (player.fideIdStatus?.trim().toLowerCase() == 'reused')
        (
          label: 'FIDE ID',
          value: player.fideId?.trim() ?? 'Not assigned',
          detail: memorialFideStatusLabel(player.fideIdStatus),
        ),
    ];
  }
}

/// The rating graph of a finished career, on the Overview tab.
class MemorialRatingsCard extends StatefulWidget {
  const MemorialRatingsCard({super.key, required this.overview});

  final MemorialPlayerOverview overview;

  @override
  State<MemorialRatingsCard> createState() => _MemorialRatingsCardState();
}

class _MemorialRatingsCardState extends State<MemorialRatingsCard> {
  MemorialRatingType _selectedType = MemorialRatingType.classical;

  List<MemorialRatingType> get _availableTypes {
    final history = widget.overview.history;
    if (history == null) return const [];
    return MemorialRatingType.values
        .where((type) => history.pointsFor(type).isNotEmpty)
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final history = widget.overview.history!;
    final availableTypes = _availableTypes;
    if (availableTypes.isEmpty) return const SizedBox.shrink();
    final selected = availableTypes.contains(_selectedType)
        ? _selectedType
        : availableTypes.first;
    final points = history.pointsFor(selected);
    final ratings = points
        .map((point) => point.ratingFor(selected))
        .whereType<int>()
        .toList(growable: false);
    final peak = ratings.reduce(math.max);
    final peakPeriod =
        history.peakPeriodFor(selected) ??
        _periodForPoint(
          points.firstWhere((point) => point.ratingFor(selected) == peak),
        );
    final games = points.fold<int>(
      0,
      (total, point) => total + (point.gamesFor(selected) ?? 0),
    );

    return PlayerAboutCard(
      title: 'Historical ratings',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (availableTypes.length > 1) ...[
            Row(
              children: [
                for (final type in availableTypes)
                  Expanded(
                    child: _RatingTypeTab(
                      type: type,
                      selected: type == selected,
                      onTap: () => setState(() => _selectedType = type),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 22),
          ],
          Wrap(
            spacing: 28,
            runSpacing: 14,
            children: [
              _RatingFact(label: 'Peak', value: peak.toString()),
              _RatingFact(
                label: 'Peak list',
                value: formatMemorialPeriod(peakPeriod),
              ),
              _RatingFact(label: 'Published lists', value: '${points.length}'),
              if (games > 0)
                _RatingFact(label: 'Rated games', value: games.toString()),
            ],
          ),
          const SizedBox(height: 22),
          Semantics(
            label: memorialRatingHistorySemantics(
              type: selected,
              points: points,
              peak: peak,
              peakPeriod: peakPeriod,
            ),
            image: true,
            child: SizedBox(
              height: 180,
              width: double.infinity,
              child: RepaintBoundary(
                child: CustomPaint(
                  isComplex: true,
                  painter: _RatingHistoryPainter(
                    points: points,
                    type: selected,
                    lineColor: context.colors.titleAccent,
                    guideColor: context.colors.textSecondary.withValues(
                      alpha: 0.18,
                    ),
                    labelColor: context.colors.textSecondary,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '${formatMemorialPeriod(_periodForPoint(points.first))} to '
            '${formatMemorialPeriod(_periodForPoint(points.last))}',
            style: AppTypography.textXsRegular.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _RatingTypeTab extends StatelessWidget {
  const _RatingTypeTab({
    required this.type,
    required this.selected,
    required this.onTap,
  });

  final MemorialRatingType type;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: '${memorialRatingTypeLabel(type)} rating history',
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 8, 6, 10),
          child: Column(
            children: [
              Text(
                memorialRatingTypeLabel(type),
                style: AppTypography.textSmMedium.copyWith(
                  color: selected
                      ? context.colors.textPrimary
                      : context.colors.textSecondary,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                height: 2,
                decoration: BoxDecoration(
                  color: selected
                      ? context.colors.titleAccent
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RatingFact extends StatelessWidget {
  const _RatingFact({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 100,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: AppTypography.textLgBold.copyWith(
              color: context.colors.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: AppTypography.textXsRegular.copyWith(
              color: context.colors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _RatingHistoryPainter extends CustomPainter {
  const _RatingHistoryPainter({
    required this.points,
    required this.type,
    required this.lineColor,
    required this.guideColor,
    required this.labelColor,
  });

  final List<MemorialRatingHistoryPoint> points;
  final MemorialRatingType type;
  final Color lineColor;
  final Color guideColor;
  final Color labelColor;

  @override
  void paint(Canvas canvas, Size size) {
    final values = points
        .map((point) => point.ratingFor(type))
        .whereType<int>()
        .toList(growable: false);
    if (values.isEmpty) return;

    final rawMin = values.reduce(math.min);
    final rawMax = values.reduce(math.max);
    final spread = math.max(100, rawMax - rawMin);
    final minValue = ((rawMin - spread * 0.12) / 50).floor() * 50;
    final maxValue = ((rawMax + spread * 0.12) / 50).ceil() * 50;
    const left = 2.0;
    const right = 42.0;
    const top = 8.0;
    const bottom = 12.0;
    final chartWidth = math.max(1.0, size.width - left - right);
    final chartHeight = math.max(1.0, size.height - top - bottom);
    final valueRange = math.max(1, maxValue - minValue);

    final guidePaint = Paint()
      ..color = guideColor
      ..strokeWidth = 1;
    for (var index = 0; index < 3; index++) {
      final fraction = index / 2;
      final y = top + chartHeight * fraction;
      canvas.drawLine(
        Offset(left, y),
        Offset(left + chartWidth, y),
        guidePaint,
      );
      final label = (maxValue - valueRange * fraction).round().toString();
      _paintLabel(canvas, label, Offset(size.width - right + 7, y - 7));
    }

    final path = Path();
    for (var index = 0; index < values.length; index++) {
      final x =
          left +
          (values.length == 1 ? 0 : chartWidth * index / (values.length - 1));
      final y =
          top + chartHeight * (1 - (values[index] - minValue) / valueRange);
      if (index == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.25
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  void _paintLabel(Canvas canvas, String label, Offset offset) {
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(color: labelColor, fontSize: 10),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    try {
      painter.paint(canvas, offset);
    } finally {
      painter.dispose();
    }
  }

  @override
  bool shouldRepaint(covariant _RatingHistoryPainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.type != type ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.guideColor != guideColor ||
      oldDelegate.labelColor != labelColor;
}

String memorialRatingTypeLabel(MemorialRatingType type) => switch (type) {
  MemorialRatingType.classical => 'Classical',
  MemorialRatingType.rapid => 'Rapid',
  MemorialRatingType.blitz => 'Blitz',
};

String memorialRatingHistorySemantics({
  required MemorialRatingType type,
  required List<MemorialRatingHistoryPoint> points,
  required int peak,
  required String peakPeriod,
}) {
  return '${memorialRatingTypeLabel(type)} rating history from '
      '${formatMemorialPeriod(_periodForPoint(points.first))} to '
      '${formatMemorialPeriod(_periodForPoint(points.last))}. '
      'Peak $peak in ${formatMemorialPeriod(peakPeriod)}.';
}

final _memorialProfileDateRegex = RegExp(
  r'^(\d{4})(?:-(\d{2})(?:-(\d{2}))?)?$',
);
final _memorialPeriodRegex = RegExp(r'^(\d{4})-(\d{2})$');
final _memorialDayRegex = RegExp(r'^\d{4}-\d{2}-\d{2}$');
final _leadingVowelRegex = RegExp(r'^[AEIOU]', caseSensitive: false);
final _honoraryTitleRegex = RegExp(
  r'honorary\s+Grandmaster|Grandmaster\s+honoris causa',
  caseSensitive: false,
);
final _yearRegex = RegExp(r'\b(?:19|20)\d{2}\b');
final _honoraryYearRegex = RegExp(
  r'honorary\s+Grandmaster\s+title\s+in\s+((?:19|20)\d{2})',
  caseSensitive: false,
);
final _peakRatingAchievementRegex = RegExp(
  r'^(?:Peak\b.*\brating\b|Reached a peak\b.*\brating\b)',
  caseSensitive: false,
);

String formatMemorialProfileDate(String? value) {
  final raw = value?.trim();
  if (raw == null || raw.isEmpty) return 'Unknown';
  final match = _memorialProfileDateRegex.firstMatch(raw);
  if (match == null) return raw;
  final year = int.tryParse(match.group(1) ?? '');
  final month = int.tryParse(match.group(2) ?? '');
  final day = int.tryParse(match.group(3) ?? '');
  if (year == null) return raw;
  if (month == null) return year.toString();
  const months = <String>[
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  if (month < 1 || month > 12) return raw;
  if (day == null) return '${months[month - 1]} $year';
  return '${months[month - 1]} $day, $year';
}

String formatMemorialPeriod(String value) {
  final raw = value.trim();
  final match = _memorialPeriodRegex.firstMatch(raw);
  if (match == null) return raw;
  final month = int.tryParse(match.group(2) ?? '');
  if (month == null || month < 1 || month > 12) return raw;
  const shortMonths = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${shortMonths[month - 1]} ${match.group(1)}';
}

/// The player's age at death, when both dates are known to the day.
int? memorialAge(String? born, String? died) {
  if (!_memorialDayRegex.hasMatch(born?.trim() ?? '') ||
      !_memorialDayRegex.hasMatch(died?.trim() ?? '')) {
    return null;
  }
  final from = DateTime.tryParse(born!.trim());
  final to = DateTime.tryParse(died!.trim());
  if (from == null || to == null || !to.isAfter(from)) return null;
  // January 1 often stands for a birthday nobody recorded.
  if (from.month == 1 && from.day == 1) return null;
  final beforeBirthday =
      to.month < from.month || to.month == from.month && to.day < from.day;
  return to.year - from.year - (beforeBirthday ? 1 : 0);
}

String _periodForPoint(MemorialRatingHistoryPoint point) =>
    '${point.year.toString().padLeft(4, '0')}-'
    '${point.month.toString().padLeft(2, '0')}';

String memorialNaturalName(String value) {
  final parts = value.split(',');
  if (parts.length < 2) return value.trim();
  return '${parts.skip(1).join(' ').trim()} ${parts.first.trim()}'.trim();
}

List<String> memorialGeneratedSummary({
  required MemorialPlayerOverview overview,
  required String name,
}) {
  final player = overview.player;
  final title = memorialExpandedTitle(player.title);
  final federationName = player.fed.trim().isEmpty
      ? ''
      : CountryUtils.getCountryName(player.fed).trim();
  final first =
      '$name was ${_leadingVowelRegex.hasMatch(title) ? 'an' : 'a'} '
      '${title == 'Not recorded' ? 'titled chess player' : title}'
      '${federationName.isEmpty ? '' : ' who represented $federationName in FIDE-rated chess'}.';
  final history = overview.history;
  if (player.ratingClassical <= 0) {
    return <String>[
      first,
      'The reviewed Memorial record includes a historical rating record for this player.',
    ];
  }
  final details = <String>[
    'The reviewed rating record shows a peak Classical rating of '
        '${player.ratingClassical} in '
        '${formatMemorialPeriod(history?.peakPeriod ?? 'the reviewed rating period')}.',
    if (player.ratingRapid > 0)
      'It also shows a peak Rapid rating of ${player.ratingRapid} in '
          '${formatMemorialPeriod(history?.peakRapidPeriod ?? 'the reviewed rating period')}.',
    if (player.ratingBlitz > 0)
      'It also shows a peak Blitz rating of ${player.ratingBlitz} in '
          '${formatMemorialPeriod(history?.peakBlitzPeriod ?? 'the reviewed rating period')}.',
  ];
  return <String>[first, details.join(' ')];
}

String? memorialTitleAwardYear(
  List<MemorialPlayerAchievement> achievements,
  String? titleCode,
) {
  final title = memorialExpandedTitle(titleCode);
  if (title == 'Not recorded') return null;
  final pattern = RegExp(
    '\\b${RegExp.escape(title)} title\\b',
    caseSensitive: false,
  );
  for (final achievement in achievements) {
    if (pattern.hasMatch(achievement.label)) {
      return achievement.year;
    }
  }
  return null;
}

String memorialExpandedTitle(String? code) {
  return switch (code?.trim().toUpperCase()) {
    'GM' => 'Grandmaster',
    'IM' => 'International Master',
    'FM' => 'FIDE Master',
    'CM' => 'Candidate Master',
    'WGM' => 'Woman Grandmaster',
    'WIM' => 'Woman International Master',
    'WFM' => 'Woman FIDE Master',
    'WCM' => 'Woman Candidate Master',
    null || '' => 'Not recorded',
    _ => code!.trim(),
  };
}

({String label, String? year})? memorialHonoraryTitle(
  MemorialPlayerAbout? about,
) {
  if (about == null) return null;
  MemorialPlayerAchievement? matchedAchievement;
  for (final achievement in about.achievements) {
    if (_honoraryTitleRegex.hasMatch(achievement.label)) {
      matchedAchievement = achievement;
      break;
    }
  }
  final text = <String>[
    ...about.summary,
    ...about.achievements.map((item) => item.label),
  ].join(' ');
  if (matchedAchievement == null && !_honoraryTitleRegex.hasMatch(text)) {
    return null;
  }
  final year =
      _yearRegex.firstMatch(matchedAchievement?.year ?? '')?.group(0) ??
      _honoraryYearRegex.firstMatch(text)?.group(1);
  return (label: 'Grandmaster (honorary)', year: year);
}

String? memorialFideStatusLabel(String? value) {
  final normalized = value?.trim().toLowerCase();
  return switch (normalized) {
    null || '' => null,
    'valid' || 'verified' => 'Verified historical identity',
    'missing' || 'unassigned' => 'No FIDE ID was assigned',
    'reused' => 'Legacy FIDE ID was later reused',
    'ambiguous' => 'Historical identity is ambiguous',
    _ => value!.trim(),
  };
}

bool isMemorialPeakRatingAchievement(String label) {
  return _peakRatingAchievementRegex.hasMatch(label);
}
