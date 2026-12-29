import 'package:chessever2/repository/supabase/base_repository.dart';
import 'package:chessever2/repository/supabase/calendar_event/calendar_event.dart';
import 'package:chessever2/repository/supabase/fetch_all_pages.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final calendarEventRepositoryProvider =
    AutoDisposeProvider<CalendarEventRepository>((ref) {
      return CalendarEventRepository();
    });

class CalendarEventRepository extends BaseRepository {
  /// Fetch calendar events for a specific month
  Future<List<CalendarEvent>> getCalendarEventsForMonth({
    required int selectedYear,
    required int selectedMonth,
    int limit = 100,
    int? offset,
    String orderBy = 'start_date',
    bool ascending = true,
  }) async {
    return handleApiCall(() async {
      final supabaseClient = supabase;

      // Calculate first and last day of the selected month
      final startOfMonth = DateTime(selectedYear, selectedMonth, 1);
      final endOfMonth = DateTime(
        selectedYear,
        selectedMonth + 1,
        0,
        23,
        59,
        59,
      );

      // Build query to find events that overlap with the month
      // An event overlaps if: start_date <= month_end AND end_date >= month_start
      final startDateStr = startOfMonth.toIso8601String().split('T')[0];
      final endDateStr = endOfMonth.toIso8601String().split('T')[0];

      // Handle missing start/end dates by including:
      // - Events with both dates that overlap the month
      // - Events with only a start_date inside the month
      // - Events with only an end_date inside the month
      PostgrestTransformBuilder<PostgrestList> query = supabaseClient
          .from('calendar_events')
          .select()
          .or(
            'and(start_date.lte.$endDateStr,end_date.gte.$startDateStr),'
            'and(end_date.is.null,start_date.gte.$startDateStr,start_date.lte.$endDateStr),'
            'and(start_date.is.null,end_date.gte.$startDateStr,end_date.lte.$endDateStr)',
          )
          .order(orderBy, ascending: ascending)
          .limit(limit);

      if (offset != null) {
        query = query.range(offset, offset + limit - 1);
      }

      final response = await query;

      return (response as List)
          .map((json) => CalendarEvent.fromJson(json))
          .toList();
    });
  }

  /// Search calendar events by query string
  Future<List<CalendarEvent>> searchCalendarEvents(String query) async {
    final safe = query.trim().toLowerCase().replaceAll(RegExp(r'[,()]'), '');
    if (safe.isEmpty) return [];

    return handleApiCall(() async {
      final clauses = <String>{
        'name.ilike.%$safe%',
        'location.ilike.%$safe%',
        'country.ilike.%$safe%',
        'city.ilike.%$safe%',
        'time_control.ilike.%$safe%',
      };
      for (final variation
          in eventLocationCountryTerms(query.trim()) ?? const <String>[]) {
        final v = variation.trim().toLowerCase().replaceAll(
          RegExp(r'[,()]'),
          '',
        );
        if (v.length >= 4 && v != safe) {
          clauses.add('country.ilike.%$v%');
          clauses.add('location.ilike.%$v%');
        }
      }

      final response = await supabase
          .from('calendar_events')
          .select()
          .or(clauses.join(','));

      return (response as List)
          .map((json) => CalendarEvent.fromJson(json))
          .toList();
    });
  }

  /// Every calendar event that overlaps [year], read page by page.
  ///
  /// One capped request ordered by date silently drops the end of the year,
  /// which is every upcoming event, as soon as the year outgrows the cap.
  /// Rows come back ordered by `name`, the table's unique key, so paging is
  /// stable; callers sort them themselves.
  Future<List<CalendarEvent>> getCalendarEventsForYear({required int year}) {
    return fetchAllPages<CalendarEvent>(
      (offset, limit) => _getCalendarEventsForYearPage(
        year: year,
        offset: offset,
        limit: limit,
      ),
      keyOf: (event) => event.name,
    );
  }

  Future<List<CalendarEvent>> _getCalendarEventsForYearPage({
    required int year,
    required int offset,
    required int limit,
  }) async {
    return handleApiCall(() async {
      final startOfYear = DateTime(year, 1, 1);
      final endOfYear = DateTime(year, 12, 31, 23, 59, 59);

      final startDateStr = startOfYear.toIso8601String().split('T')[0];
      final endDateStr = endOfYear.toIso8601String().split('T')[0];

      final response = await supabase
          .from('calendar_events')
          .select()
          .or(
            'and(start_date.lte.$endDateStr,end_date.gte.$startDateStr),'
            'and(end_date.is.null,start_date.gte.$startDateStr,start_date.lte.$endDateStr),'
            'and(start_date.is.null,end_date.gte.$startDateStr,end_date.lte.$endDateStr)',
          )
          .order('name', ascending: true)
          .range(offset, offset + limit - 1);

      return (response as List)
          .map((json) => CalendarEvent.fromJson(json))
          .toList();
    });
  }
}
