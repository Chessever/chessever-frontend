import 'dart:async';

import 'package:chessever2/repository/supabase/chess_player/chess_player_repository.dart';
import 'package:chessever2/screens/for_you/discovery/versus/versus_models.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/country_utils.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/text_limits.dart';
import 'package:chessever2/widgets/federation_flag.dart';
import 'package:chessever2/widgets/smooth_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Warmed when Head to Head opens and shared by both player pickers.
final versusPickerPlayersProvider =
    FutureProvider.autoDispose<List<ChessPlayer>>(
      (ref) =>
          ref.watch(chessPlayerRepositoryProvider).getTopPlayers(limit: 40),
    );

// Recognizable FIDE players to pick on the first frame or when offline.
// Their ratings come from the live list.
const _starterPlayers = [
  ChessPlayer(
    fideid: 4100018,
    name: 'Kasparov, Garry',
    title: 'GM',
    country: 'RUS',
  ),
  ChessPlayer(
    fideid: 1503014,
    name: 'Carlsen, Magnus',
    title: 'GM',
    country: 'NOR',
  ),
  ChessPlayer(
    fideid: 2016192,
    name: 'Nakamura, Hikaru',
    title: 'GM',
    country: 'USA',
  ),
  ChessPlayer(
    fideid: 2020009,
    name: 'Caruana, Fabiano',
    title: 'GM',
    country: 'USA',
  ),
  ChessPlayer(
    fideid: 14205483,
    name: 'Sindarov, Javokhir',
    title: 'GM',
    country: 'UZB',
  ),
];

/// Asks for one side of a [kind] matchup: a player found by name, or a
/// federation from the FIDE list. Null when the reader closes the sheet.
/// [exclude] is the other side, which cannot be picked again.
Future<VersusSide?> pickVersusSide(
  BuildContext context, {
  required VersusKind kind,
  VersusSide? exclude,
}) {
  HapticFeedbackService.selection();
  return showGlassModalBottomSheet<VersusSide>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (sheetContext) => GlassSheet(
      radius: 24,
      height: MediaQuery.sizeOf(sheetContext).height * 0.82,
      inkSurface: true,
      child: _VersusPickerSheet(kind: kind, exclude: exclude),
    ),
  );
}

class _VersusPickerSheet extends ConsumerStatefulWidget {
  const _VersusPickerSheet({required this.kind, this.exclude});

  final VersusKind kind;
  final VersusSide? exclude;

  @override
  ConsumerState<_VersusPickerSheet> createState() => _VersusPickerSheetState();
}

class _VersusPickerSheetState extends ConsumerState<_VersusPickerSheet> {
  final _field = TextEditingController();
  Timer? _debounce;
  String _query = '';

  /// The latest player search; an older one that lands later is dropped.
  int _searchId = 0;
  List<ChessPlayer>? _players;
  bool _failed = false;

  bool get _isPlayers => widget.kind == VersusKind.players;

  @override
  void dispose() {
    _debounce?.cancel();
    _field.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    final query = value.trim();
    if (!_isPlayers) {
      setState(() => _query = query);
      return;
    }
    if (query == _query) return;
    _debounce?.cancel();
    final id = ++_searchId;
    setState(() {
      _query = query;
      _players = null;
      _failed = false;
    });
    if (query.isNotEmpty) {
      _debounce = Timer(
        const Duration(milliseconds: 300),
        () => _searchPlayers(query, id),
      );
    }
  }

  Future<void> _searchPlayers(String query, int id) async {
    final repo = ref.read(chessPlayerRepositoryProvider);
    try {
      var found = await repo.searchPlayersByNameWords(query: query, limit: 40);
      // A title or a federation typed alone ("GM", "NOR") finds nobody by
      // name words; the general search reads those too.
      if (!mounted || id != _searchId) return;
      if (found.isEmpty) {
        found = await repo.searchAllPlayers(query: query, limit: 40);
      }
      if (!mounted || id != _searchId) return;
      setState(() => _players = found);
    } catch (_) {
      if (!mounted || id != _searchId) return;
      setState(() {
        _players = const [];
        _failed = true;
      });
    }
  }

  void _pick(VersusSide side) {
    HapticFeedbackService.selection();
    Navigator.of(context).pop(side);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      children: [
        SizedBox(height: 10.h),
        Container(
          width: 36,
          height: 4,
          decoration: BoxDecoration(
            color: colors.textPrimary.withValues(alpha: 0.2),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(20.w, 16.h, 20.w, 12.h),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _isPlayers ? 'Choose a player' : 'Choose a country',
                  style: AppTypography.textLgMedium.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 16.w),
          child: TextField(
            inputFormatters: shortTextOnly,
            key: ValueKey('versus_picker_search_${widget.kind.name}'),
            controller: _field,
            autofocus: true,
            onChanged: _onChanged,
            textInputAction: TextInputAction.search,
            style: AppTypography.textMdRegular.copyWith(
              color: colors.textPrimary,
            ),
            decoration: InputDecoration(
              hintText: _isPlayers ? 'Search players' : 'Search countries',
              hintStyle: AppTypography.textMdRegular.copyWith(
                color: colors.textTertiary,
              ),
              prefixIcon: Icon(
                Icons.search_rounded,
                size: 20.ic,
                color: colors.iconSecondary,
              ),
              filled: true,
              fillColor: colors.surfaceRecessed,
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        SizedBox(height: 8.h),
        Expanded(child: _isPlayers ? _playerList() : _countryList()),
      ],
    );
  }

  Widget _playerList() {
    final top = ref.watch(versusPickerPlayersProvider).valueOrNull;
    final suggestions = top == null || top.isEmpty ? _starterPlayers : top;
    final players = _query.isEmpty ? suggestions : _players;
    if (players == null) {
      return const Center(child: CircularProgressIndicator.adaptive());
    }
    final shown = [
      for (final p in players)
        if ('${p.fideid}' != widget.exclude?.id) p,
    ];
    if (shown.isEmpty) {
      return _empty(
        _failed ? "Couldn't search players" : 'No player found for "$_query"',
      );
    }
    return ListView.builder(
      padding: EdgeInsets.only(bottom: 24.h),
      itemCount: shown.length,
      itemBuilder: (context, index) {
        final p = shown[index];
        final side = VersusSide.player(
          fideId: p.fideid,
          name: p.name,
          title: p.title,
          rating: p.rating,
          federation: p.country,
        );
        return _Row(
          key: ValueKey('versus_pick_player_${p.fideid}'),
          federation: p.country,
          title: side.label,
          trailing: p.rating != null && p.rating! > 0 ? '${p.rating}' : null,
          onTap: () => _pick(side),
        );
      },
    );
  }

  Widget _countryList() {
    final query = _query.toLowerCase();
    final countries = versusCountries()
        .where(
          (c) =>
              c.id != widget.exclude?.id &&
              (query.isEmpty ||
                  c.name.toLowerCase().contains(query) ||
                  c.id.toLowerCase() == query),
        )
        .toList();
    if (countries.isEmpty) return _empty('No country found for "$_query"');
    return ListView.builder(
      padding: EdgeInsets.only(bottom: 24.h),
      itemCount: countries.length,
      itemBuilder: (context, index) {
        final c = countries[index];
        return _Row(
          key: ValueKey('versus_pick_country_${c.id}'),
          federation: c.id,
          title: c.name,
          trailing: c.id,
          onTap: () => _pick(c),
        );
      },
    );
  }

  Widget _empty(String text) => Padding(
    padding: EdgeInsets.all(24.w),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: AppTypography.textSmRegular.copyWith(
        color: context.colors.textSecondary,
      ),
    ),
  );
}

/// Every FIDE federation, by name.
List<VersusSide> versusCountries() {
  final list = [
    for (final code in {
      ...CountryUtils.fideCodeToCountryName.keys,
      ...VersusSide.historicalFederations.keys,
    })
      VersusSide.country(code),
  ]..sort((a, b) => a.name.compareTo(b.name));
  return list;
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.federation,
    required this.title,
    required this.onTap,
    this.trailing,
  });

  final String? federation;
  final String title;
  final String? trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 20.w, vertical: 10.h),
          child: Row(
            children: [
              FederationFlag(
                federation: federation,
                width: 22.w,
                height: 15.w,
                borderRadius: BorderRadius.circular(2),
              ),
              SizedBox(width: 12.w),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.textMdRegular.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
              ),
              if (trailing != null) ...[
                SizedBox(width: 12.w),
                Text(
                  trailing!,
                  style: AppTypography.textSmRegular.copyWith(
                    color: colors.textSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
