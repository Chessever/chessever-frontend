import 'package:chessever2/providers/favorite_events_provider.dart';
import 'package:chessever2/repository/favorites/models/favorite_event.dart';
import 'package:chessever2/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever2/screens/group_event/widget/all_events_tab_widget.dart';
import 'package:chessever2/theme/app_theme.dart';
import 'package:chessever2/utils/adaptive_window.dart';
import 'package:chessever2/widgets/event_card/event_card.dart';
import 'package:chessever2/widgets/event_card/event_image_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../fixtures/screen_sizes.dart';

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
