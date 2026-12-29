import 'dart:async';

import 'package:chessever2/repository/supabase/chess_player/chess_player_repository.dart';
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/text_limits.dart';
import 'package:chessever2/widgets/smooth_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Picks a player by name or FIDE id for the Reports player filter.
Future<ChessPlayer?> showReportsPlayerPicker(BuildContext context) {
  return showGlassModalBottomSheet<ChessPlayer>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (sheetContext) => GlassSheet(
      radius: 24,
      height: MediaQuery.sizeOf(sheetContext).height * 0.82,
      inkSurface: true,
      child: const _ReportsPlayerPickerSheet(),
    ),
  );
}

class _ReportsPlayerPickerSheet extends ConsumerStatefulWidget {
  const _ReportsPlayerPickerSheet();

  @override
  ConsumerState<_ReportsPlayerPickerSheet> createState() =>
      _ReportsPlayerPickerSheetState();
}

class _ReportsPlayerPickerSheetState
    extends ConsumerState<_ReportsPlayerPickerSheet> {
  final _field = TextEditingController();
  Timer? _debounce;
  String _query = '';
  int _searchId = 0;
  List<ChessPlayer>? _players;
  bool _failed = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _field.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    final query = value.trim();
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
      List<ChessPlayer> found;
      final numeric = RegExp(r'^\d{4,10}$').hasMatch(query);
      if (numeric) {
        final player = await repo.getPlayerByFideId(int.parse(query));
        found = player == null ? const [] : [player];
      } else {
        found = await repo.searchPlayersByNameWords(query: query, limit: 40);
        if (found.isEmpty) {
          found = await repo.searchAllPlayers(query: query, limit: 40);
        }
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
                  'Choose a player',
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
            key: const ValueKey('reports_player_search'),
            controller: _field,
            autofocus: true,
            onChanged: _onChanged,
            textInputAction: TextInputAction.search,
            style: AppTypography.textMdRegular.copyWith(
              color: colors.textPrimary,
            ),
            decoration: InputDecoration(
              hintText: 'Search players or FIDE ID',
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
        Expanded(child: _list(colors)),
      ],
    );
  }

  Widget _list(AppColors colors) {
    final players = _players;
    if (_query.isEmpty) {
      return Center(
        child: Text(
          'Search by name or FIDE ID',
          style: AppTypography.textSmRegular.copyWith(
            color: colors.textSecondary,
          ),
        ),
      );
    }
    if (players == null) {
      return Center(
        child: SizedBox(
          width: 24.sp,
          height: 24.sp,
          child: const CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    if (_failed) {
      return Center(
        child: Text(
          "Couldn't search players",
          style: AppTypography.textSmRegular.copyWith(
            color: colors.textSecondary,
          ),
        ),
      );
    }
    if (players.isEmpty) {
      return Center(
        child: Text(
          'No players found',
          style: AppTypography.textSmRegular.copyWith(
            color: colors.textSecondary,
          ),
        ),
      );
    }
    return ListView.separated(
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 4.h),
      itemCount: players.length,
      separatorBuilder: (_, __) => SizedBox(height: 4.h),
      itemBuilder: (context, index) {
        final player = players[index];
        return ListTile(
          key: ValueKey('reports_player_${player.fideid}'),
          dense: true,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10.br),
          ),
          title: Text(
            player.name,
            style: AppTypography.textSmMedium.copyWith(
              color: colors.textPrimary,
            ),
          ),
          subtitle: Text(
            [
              if (player.title?.trim().isNotEmpty == true)
                player.title!.trim(),
              if (player.country?.trim().isNotEmpty == true)
                player.country!.trim(),
              '${player.fideid}',
            ].join(' · '),
            style: AppTypography.textXsRegular.copyWith(
              color: colors.textSecondary,
            ),
          ),
          onTap: () => Navigator.of(context).pop(player),
        );
      },
    );
  }
}

typedef ReportsEventPick = ({String id, String name, List<String> tourIds});

/// Picks one event (its `group_broadcasts` row) and resolves all of its
/// category tours, because `p_tour_ids` filters by tour.
Future<ReportsEventPick?> showReportsEventPicker(BuildContext context) {
  return showGlassModalBottomSheet<ReportsEventPick>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (sheetContext) => GlassSheet(
      radius: 24,
      height: MediaQuery.sizeOf(sheetContext).height * 0.82,
      inkSurface: true,
      child: const _ReportsEventPickerSheet(),
    ),
  );
}

class _ReportsEventPickerSheet extends StatefulWidget {
  const _ReportsEventPickerSheet();

  @override
  State<_ReportsEventPickerSheet> createState() =>
      _ReportsEventPickerSheetState();
}

class _ReportsEventPickerSheetState extends State<_ReportsEventPickerSheet> {
  final _field = TextEditingController();
  Timer? _debounce;
  String _query = '';
  int _searchId = 0;
  List<Map<String, dynamic>>? _events;
  bool _failed = false;
  bool _picking = false;
  String? _pickError;

  @override
  void initState() {
    super.initState();
    _search('');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _field.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    final query = value.trim();
    if (query == _query) return;
    _debounce?.cancel();
    final id = ++_searchId;
    setState(() {
      _query = query;
      _events = null;
      _failed = false;
      _pickError = null;
    });
    _debounce = Timer(
      const Duration(milliseconds: 300),
      () => _search(query, id),
    );
  }

  Future<void> _search(String query, [int? id]) async {
    final searchId = id ?? ++_searchId;
    try {
      var builder = Supabase.instance.client
          .from('group_broadcasts')
          .select('id, name, date_start, date_end');
      if (query.isNotEmpty) {
        builder = builder.ilike('name', '%${query.replaceAll('%', '')}%');
      }
      final rows = await builder
          .order('date_start', ascending: false, nullsFirst: false)
          .limit(40);
      if (!mounted || searchId != _searchId) return;
      setState(() {
        _events = [
          for (final row in rows)
            if (row['id'] is String && row['name'] is String)
              Map<String, dynamic>.from(row),
        ];
      });
    } catch (_) {
      if (!mounted || searchId != _searchId) return;
      setState(() {
        _events = const [];
        _failed = true;
      });
    }
  }

  Future<void> _pick(Map<String, dynamic> event) async {
    if (_picking) return;
    setState(() {
      _picking = true;
      _pickError = null;
    });
    try {
      final rows = await Supabase.instance.client
          .from('tours')
          .select('id')
          .eq('group_broadcast_id', event['id'] as String);
      final tourIds = [
        for (final row in rows)
          if (row['id'] is String) row['id'] as String,
      ];
      if (!mounted) return;
      if (tourIds.isEmpty) {
        setState(() {
          _picking = false;
          _pickError = 'This event has no tours';
        });
        return;
      }
      Navigator.of(context).pop<ReportsEventPick>((
        id: event['id'] as String,
        name: event['name'] as String,
        tourIds: tourIds,
      ));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _picking = false;
        _pickError = "Couldn't load this event";
      });
    }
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
                  'Choose an event',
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
            key: const ValueKey('reports_event_search'),
            controller: _field,
            autofocus: true,
            onChanged: _onChanged,
            textInputAction: TextInputAction.search,
            style: AppTypography.textMdRegular.copyWith(
              color: colors.textPrimary,
            ),
            decoration: InputDecoration(
              hintText: 'Search events',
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
        if (_pickError != null)
          Padding(
            padding: EdgeInsets.fromLTRB(20.w, 8.h, 20.w, 0),
            child: Text(
              _pickError!,
              style: AppTypography.textXsMedium.copyWith(
                color: colors.danger,
              ),
            ),
          ),
        SizedBox(height: 8.h),
        Expanded(child: _list(colors)),
      ],
    );
  }

  Widget _list(AppColors colors) {
    final events = _events;
    if (events == null) {
      return Center(
        child: SizedBox(
          width: 24.sp,
          height: 24.sp,
          child: const CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    if (_failed) {
      return Center(
        child: Text(
          "Couldn't search events",
          style: AppTypography.textSmRegular.copyWith(
            color: colors.textSecondary,
          ),
        ),
      );
    }
    if (events.isEmpty) {
      return Center(
        child: Text(
          'No events found',
          style: AppTypography.textSmRegular.copyWith(
            color: colors.textSecondary,
          ),
        ),
      );
    }
    return ListView.separated(
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 4.h),
      itemCount: events.length,
      separatorBuilder: (_, __) => SizedBox(height: 4.h),
      itemBuilder: (context, index) {
        final event = events[index];
        final start = event['date_start']?.toString();
        final end = event['date_end']?.toString();
        final dates = {
          if (start != null && start.isNotEmpty) start.split('T').first,
          if (end != null && end.isNotEmpty) end.split('T').first,
        }.join(' – ');
        return ListTile(
          key: ValueKey('reports_event_${event['id']}'),
          dense: true,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10.br),
          ),
          title: Text(
            event['name'] as String,
            style: AppTypography.textSmMedium.copyWith(
              color: colors.textPrimary,
            ),
          ),
          subtitle: dates.isEmpty
              ? null
              : Text(
                  dates,
                  style: AppTypography.textXsRegular.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
          trailing: _picking
              ? SizedBox(
                  width: 16.sp,
                  height: 16.sp,
                  child: const CircularProgressIndicator(strokeWidth: 2),
                )
              : null,
          onTap: _picking ? null : () => _pick(event),
        );
      },
    );
  }
}
