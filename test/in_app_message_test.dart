import 'dart:async';

import 'package:chessever2/services/in_app_messaging/message.dart';
import 'package:chessever2/services/in_app_messaging/modal.dart';
import 'package:chessever2/services/in_app_messaging/surface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

InAppMessage event(String id) => InAppMessage.fromJson({
  'id': id,
  'publication': 'publication-$id',
  'kind': 'event',
  'frequency': 'publication',
  'startsAt': '2026-12-03T14:00:00Z',
  'endsAt': '2026-12-03T19:00:00Z',
  'content': {
    'trigger': {
      'name': 'Player Favorite Toggled',
      'properties': [
        {'key': 'is_favorited', 'value': true},
        {'key': 'total', 'value': 2},
        {'key': 'optional', 'value': null},
      ],
    },
  },
});

void main() {
  test('schedule includes its start and excludes its end', () {
    final message = event('one');
    expect(message.activeAt(DateTime.utc(2026, 12, 3, 13, 59)), isFalse);
    expect(message.activeAt(DateTime.utc(2026, 12, 3, 14)), isTrue);
    expect(message.activeAt(DateTime.utc(2026, 12, 3, 19)), isFalse);
  });

  test(
    'requires exact event and typed properties, and observes priority order',
    () {
      final first = event('first');
      final next = event('next');
      const name = 'Player Favorite Toggled';
      final now = DateTime.utc(2026, 12, 3, 15);
      final properties = {'is_favorited': true, 'total': 2, 'optional': null};
      expect(first.matches(name, {...properties, 'total': '2'}), isFalse);
      expect(first.matches(name, {'is_favorited': true, 'total': 2}), isFalse);
      expect(first.matches(name.toLowerCase(), properties), isFalse);
      expect(
        selectInAppMessage(
          [first, next],
          InAppMessageKind.event,
          now,
          (message) => message.matches(name, properties),
        ),
        same(first),
      );
      expect(
        selectInAppMessage(
          [first, next],
          InAppMessageKind.event,
          now,
          (message) => message != first && message.matches(name, properties),
        ),
        same(next),
      );
    },
  );

  testWidgets(
    'tracks pushed screens and suppresses modals while a sheet is open',
    (tester) async {
      final observer = InAppMessageRoutes();
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          navigatorObservers: [observer],
          home: const Scaffold(),
        ),
      );
      expect(observer.ordinaryPage, isFalse);
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (context) {
            observer.identify(context, 'inbox');
            return const Scaffold();
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(observer.ordinaryPage, isTrue);
      expect(observer.isPageCurrent, isTrue);
      expect(observer.screen, 'inbox');
      showDialog<void>(
        context: navigator.currentContext!,
        builder: (_) => const AlertDialog(title: Text('Existing dialog')),
      );
      await tester.pumpAndSettle();
      expect(observer.screen, 'inbox');
      expect(observer.isPageCurrent, isFalse);
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(observer.isPageCurrent, isTrue);
    },
  );

  testWidgets(
    'shows the default close control and dismisses on an outside tap',
    (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(navigatorKey: navigator, home: const Scaffold()),
      );
      final message = modalMessage({});
      unawaited(presentModal(navigator, message));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Close message'), findsOneWidget);
      await tester.tapAt(const Offset(8, 8));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
    },
  );

  testWidgets(
    'hides close, keeps the configured size, and opens a destination from HTML',
    (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(navigatorKey: navigator, home: const Scaffold()),
      );
      final message = modalMessage({
        'showCloseButton': false,
        'width': 280,
        'height': 300,
      });
      final result = presentModal(navigator, message);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Close message'), findsNothing);
      final modalSurface = find
          .descendant(of: find.byType(Dialog), matching: find.byType(Material))
          .first;
      expect(tester.getSize(modalSurface), const Size(280, 300));
      await tester.tapAt(const Offset(8, 8));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('Old separate action'), findsNothing);
      await tester.tap(find.widgetWithText(FilledButton, 'Open Feed'));
      await tester.pumpAndSettle();
      expect(await result, Uri.parse('https://chessever.com/app/feed'));
      expect(find.byType(Dialog), findsNothing);
    },
  );

  testWidgets(
    'supports an HTML close button when the corner control is hidden',
    (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(navigatorKey: navigator, home: const Scaffold()),
      );
      final result = presentModal(
        navigator,
        modalMessage({'showCloseButton': false}),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Done'));
      await tester.pumpAndSettle();
      expect(await result, isNull);
      expect(find.byType(Dialog), findsNothing);
    },
  );
}

InAppMessage modalMessage(MessageJson options) => InAppMessage.fromJson({
  'id': 'modal',
  'publication': 'modal-publication',
  'kind': 'launch',
  'frequency': 'publication',
  'content': {
    'markup': [
      {
        'tag': 'a',
        'button': true,
        'url': 'https://chessever.com/app/feed',
        'children': ['Open Feed'],
      },
      {
        'tag': 'button',
        'children': ['Done'],
      },
    ],
    'buttons': [
      {'label': 'Old separate action', 'action': 'close'},
    ],
    ...options,
  },
});

Future<Uri?> presentModal(
  GlobalKey<NavigatorState> navigator,
  InAppMessage message,
) => navigator.currentState!.push<Uri?>(
  inAppMessageDialogRoute(
    context: navigator.currentContext!,
    message: message,
    onAction: (context, destination) => Navigator.of(context).pop(destination),
  ),
);
