import 'dart:async';
import 'dart:io' show SocketException;

import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever2/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever2/screens/group_event/directory/event_directory_models.dart';
import 'package:chessever2/screens/group_event/directory/event_directory_open.dart';
import 'package:chessever2/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever2/screens/group_event/widget/all_events_tab_widget.dart';
import 'package:chessever2/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/adaptive_window.dart';
import 'package:chessever2/widgets/event_card/event_card.dart';
import 'package:chessever2/widgets/event_card/event_context_menu.dart';
import 'package:chessever2/widgets/event_card/event_image_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../fixtures/screen_sizes.dart';

/// A server that takes its time.
class _SlowEvents extends Fake implements GroupBroadcastRepository {
  final answer = Completer<GroupBroadcast>();

  @override
  Future<GroupBroadcast> getGroupBroadcastById(String id) => answer.future;
}

/// No internet: no star can be given or taken.
class _OfflineStars extends FavoriteEventsNotifier {
  @override
  Future<List<FavoriteEvent>> build() async => [
    FavoriteEvent(
      id: 'fav',
      userId: 'u1',
      eventId: '54th_rilton_cup',
      eventName: 'Rilton Cup',
      metadata: const {},
      createdAt: DateTime(2026, 12, 27),
      updatedAt: DateTime(2026, 12, 27),
    ),
  ];

  @override
  Future<void> removeFavorite(String eventId, {String? eventName}) async =>
      throw const SocketException('Failed host lookup');
}

void main() {
  for (final window in duoWindowCases) {
    for (final light in [false]) {
      testWidgets('events cold starts in ${window.name}, '
          '${light ? 'light' : 'dark'} with navigation reserved', (
        tester,
      ) async {
        final scroll = ScrollController();
        addTearDown(scroll.dispose);
        String? selected;
        await _pump(
          tester,
          window,
          scroll,
          light: light,
          onSelect: (event) => selected = event.id,
        );
        expect(tester.takeException(), isNull);
        expect(find.byType(EventCard), findsWidgets);
        _expectCardsInsideWidth(tester);
        await tester.tap(find.byType(EventCard).hitTestable().first);
        expect(selected, isNotNull);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }

  testWidgets('a star that could not be saved says so', (tester) async {
    late WidgetRef ref;
    late BuildContext page;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [favoriteEventsProvider.overrideWith(_OfflineStars.new)],
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, r, _) {
                (page, ref) = (context, r);
                return const SizedBox();
              },
            ),
          ),
        ),
      ),
    );
    final changed = toggleEventFavorite(
      context: page,
      ref: ref,
      model: GroupEventCardModel.fromGroupBroadcast(
        GroupBroadcast(
          id: '54th_rilton_cup',
          createdAt: DateTime(2026, 12, 27),
          name: 'Rilton Cup',
          search: const [],
        ),
        const [],
      ),
    );
    await tester.pump();
    expect(await changed, isNull);
    await tester.pump();
    expect(find.textContaining('No internet connection'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 1));
  });

  testWidgets('a tapped event opens without waiting for a slow server', (
    tester,
  ) async {
    final events = _SlowEvents();
    final routes = <String?>[];
    late WidgetRef ref;
    late BuildContext page;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [groupBroadcastRepositoryProvider.overrideWithValue(events)],
        child: MaterialApp(
          onGenerateRoute: (settings) {
            routes.add(settings.name);
            return MaterialPageRoute<void>(
              settings: settings,
              builder: (_) => Consumer(
                builder: (context, r, _) {
                  if (settings.name == '/') (page, ref) = (context, r);
                  return const Scaffold();
                },
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    unawaited(
      openEventDirectoryCard(
        page,
        ref,
        EventCardData(const {
          'slug': 'rilton',
          'title': 'Rilton Cup',
          'state': 'current',
          'startsAt': '2026-12-27T12:00:00Z',
          'end': '2027-01-05',
          'groupIds': ['54th_rilton_cup'],
        }),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(routes, ['/', '/tournament_detail_screen']);
    final open = ref.read(selectedBroadcastModelProvider)!;
    expect(open.id, '54th_rilton_cup');
    expect(open.name, 'Rilton Cup');
    expect(open.dateStart, DateTime.utc(2026, 12, 27, 12));
    expect(open.dateEnd, DateTime.utc(2027, 1, 5));
    expect(open.writerKnown, isFalse);

    // A late no is not an error any more.
    events.answer.completeError(StateError('offline'));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });
}

Future<void> _pump(
  WidgetTester tester,
  DuoWindowCase window,
  ScrollController scroll, {
  bool light = false,
  ValueChanged<GroupEventCardModel>? onSelect,
}) async {
  tester.view.devicePixelRatio = 3;
  applyDuoWindow(tester, window);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        favoriteEventsProvider.overrideWith(_NoFavorites.new),
        eventImageProvider.overrideWith(
          (ref, id) async => const EventImageData(),
        ),
      ],
      child: MaterialApp(
        theme: light ? AppTheme.lightTheme : AppTheme.darkTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(1.3)),
          child: AdaptiveWindowScope(child: child!),
        ),
        home: Builder(
          builder: (context) {
            final size = MediaQuery.sizeOf(context);
            final reserved = size.width < 600
                ? 0.0
                : size.width > size.height
                ? 110.0
                : 90.0;
            return Scaffold(
              body: SafeArea(
                child: Padding(
                  padding: EdgeInsets.only(left: reserved),
                  child: SizedBox.expand(
                    key: const ValueKey('duo_content_body'),
                    child: AllEventsTabWidget(
                      filteredEvents: _events,
                      scrollController: scroll,
                      onSelect: onSelect ?? (_) {},
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void _expectCardsInsideWidth(WidgetTester tester) {
  final body = tester.getRect(find.byKey(const ValueKey('duo_content_body')));
  for (final element in find.byType(RichText).evaluate()) {
    final paragraph = element.renderObject! as RenderParagraph;
    if (!paragraph.attached || paragraph.size.isEmpty) continue;
    final rect = MatrixUtils.transformRect(
      paragraph.getTransformTo(null),
      Offset.zero & paragraph.size,
    );
    if (rect.bottom <= body.top || rect.top >= body.bottom) continue;
    final text = (element.widget as RichText).text.toPlainText();
    expect(rect.left, greaterThanOrEqualTo(body.left), reason: text);
    expect(rect.right, lessThanOrEqualTo(body.right), reason: text);
  }
}

final _events = List.generate(
  30,
  (index) => GroupEventCardModel(
    id: 'duo-event-$index',
    title: 'European Individual Chess Championship ${2000 + index}',
    dates: 'November 4 - 18, 2026',
    startDate: DateTime(2026, 11, 4),
    endDate: DateTime(2026, 11, 18),
    maxAvgElo: 2750,
    timeUntilStart: '',
    tourEventCategory: TourEventCategory.completed,
    timeControl: '90+30',
    eventSource: EventSource.lichessBroadcast,
  ),
);

class _NoFavorites extends FavoriteEventsNotifier {
  @override
  Future<List<FavoriteEvent>> build() async => const [];
}
